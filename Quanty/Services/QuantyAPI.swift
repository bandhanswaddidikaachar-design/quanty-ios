import Foundation

enum APIError: Error, LocalizedError {
    case invalidURL(String)
    case notAuthenticated
    case http(status: Int, message: String)
    case transport(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let path):
            return "Invalid endpoint URL for \(path)."
        case .notAuthenticated:
            return "Sign in with QuantID to continue."
        case .http(let status, let message):
            return message.isEmpty ? "Server returned HTTP \(status)." : "HTTP \(status): \(message)"
        case .transport(let message):
            return message
        case .decoding(let message):
            return "Unexpected server response: \(message)"
        }
    }
}

enum AuthMode {
    case dashboard
    case none
    case deviceToken(String)
}

struct HTTPResult {
    let data: Data
    let response: HTTPURLResponse
}

struct ProfileSummary: Identifiable, Equatable {
    let id: String
    let displayName: String
    let isDefault: Bool

    static func parseList(from data: Data) -> [ProfileSummary] {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var rawList: [Any] = []
        if let array = object as? [Any] {
            rawList = array
        } else if let dict = object as? [String: Any], let array = dict["profiles"] as? [Any] {
            rawList = array
        }
        return rawList.compactMap { item in
            guard let dict = item as? [String: Any], let name = dict["name"] as? String, !name.isEmpty else { return nil }
            let display = (dict["display_name"] as? String) ?? (dict["displayName"] as? String) ?? name
            let isDefault = (dict["is_default"] as? Bool) ?? (dict["isDefault"] as? Bool) ?? (name == "default")
            return ProfileSummary(id: name, displayName: display, isDefault: isDefault)
        }
    }
}

struct HostStatus: Equatable {
    let reachable: Bool
    let authRequired: Bool
    let detail: String
}

/// Networking client for Quanty (`https://quanty.quantrinity.in`).
/// Uses bearer tokens from the Keychain plus cookies mirrored from the native
/// web session so the native tabs reuse the dashboard login.
final class QuantyAPI {
    static let shared = QuantyAPI()

    private let session: URLSession
    private let decoder = JSONDecoder()

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: Auth helpers

    var hasDashboardCredentials: Bool {
        if AuthStore.shared.accessToken != nil { return true }
        return !dashboardCookies(for: AppConfig.apiBaseURL).isEmpty
    }

    func dashboardCookies(for url: URL) -> [HTTPCookie] {
        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        let host = url.host?.lowercased() ?? ""
        let rootHost = AppConfig.apiBaseURL.host?.lowercased() ?? "quanty.quantrinity.in"
        return cookies.filter { cookie in
            let domain = cookie.domain.lowercased().replacingOccurrences(of: ".", with: "")
            return domain.contains(rootHost.replacingOccurrences(of: ".", with: "")) || host.contains(cookie.domain.lowercased())
        }
    }

    // MARK: Request plumbing

    func makeRequest(
        url: URL,
        method: String = "GET",
        body: Data? = nil,
        contentType: String? = "application/json",
        auth: AuthMode = .dashboard
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        request.httpBody = body

        switch auth {
        case .none:
            break
        case .deviceToken(let token):
            request.setValue(token, forHTTPHeaderField: AppConfig.connectorDeviceTokenHeader)
            applyCookies(to: &request, url: url)
        case .dashboard:
            if let token = AuthStore.shared.accessToken {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            applyCookies(to: &request, url: url)
        }
        return request
    }

    private func applyCookies(to request: inout URLRequest, url: URL) {
        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        guard !cookies.isEmpty else { return }
        for (header, value) in HTTPCookie.requestHeaderFields(with: cookies) {
            request.setValue(value, forHTTPHeaderField: header)
        }
    }

    func execute(_ request: URLRequest) async throws -> HTTPResult {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.transport("No HTTP response from server.")
            }
            return HTTPResult(data: data, response: http)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
    }

    @discardableResult
    func requireSuccess(_ result: HTTPResult) throws -> Data {
        guard (200..<300).contains(result.response.statusCode) else {
            if result.response.statusCode == 401 || result.response.statusCode == 403 {
                // Surface the real server message when present, but mark the session issue.
                let message = Self.errorMessage(from: result.data, status: result.response.statusCode)
                throw APIError.http(status: result.response.statusCode, message: message)
            }
            throw APIError.http(
                status: result.response.statusCode,
                message: Self.errorMessage(from: result.data, status: result.response.statusCode)
            )
        }
        return result.data
    }

    static func errorMessage(from data: Data, status: Int) -> String {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["error_description", "message", "detail", "error"] {
                if let value = object[key] as? String, !value.isEmpty { return value }
                if let nested = object[key] as? [String: Any], let message = nested["message"] as? String, !message.isEmpty {
                    return message
                }
            }
        }
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty, text.count < 240, !text.hasPrefix("<") { return text }
        switch status {
        case 401, 403:
            return "Sign in with QuantID to continue."
        case 404:
            return "Endpoint not available on this server."
        default:
            return "Server returned HTTP \(status)."
        }
    }

    static func encodePathComponent(_ value: String) -> String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    func jsonBody(_ object: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: object)
    }

    // MARK: Host status

    func probeHostStatus() async -> HostStatus {
        guard let url = AppConfig.endpoint(path: "/api/status") else {
            return HostStatus(reachable: false, authRequired: false, detail: "Invalid host configuration")
        }
        let request = makeRequest(url: url, auth: .none)
        do {
            let result = try await execute(request)
            if result.response.statusCode == 401 || result.response.statusCode == 403 {
                return HostStatus(reachable: true, authRequired: true, detail: "Quanty host reachable")
            }
            guard (200..<300).contains(result.response.statusCode) else {
                return HostStatus(reachable: false, authRequired: false, detail: Self.errorMessage(from: result.data, status: result.response.statusCode))
            }
            if let object = try? JSONSerialization.jsonObject(with: result.data) as? [String: Any] {
                let authRequired = (object["auth_required"] as? Bool) ?? (object["authRequired"] as? Bool) ?? false
                let version = (object["version"] as? String).map { "v\($0)" } ?? ""
                return HostStatus(reachable: true, authRequired: authRequired, detail: version.isEmpty ? "Quanty host reachable" : "Quanty host \(version)")
            }
            return HostStatus(reachable: true, authRequired: false, detail: "Quanty host reachable")
        } catch {
            return HostStatus(reachable: false, authRequired: false, detail: error.localizedDescription)
        }
    }

    // MARK: Decisions / approvals

    static let approvalPlugins = ["quantos-ecosystem", "quantcode-bridge", "quanty-phone-control", "freefall-bridge"]

    func fetchApprovals() async throws -> [DecisionCard] {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        var cards: [DecisionCard] = []
        var seen = Set<String>()
        var unauthorized = false
        var notFoundCount = 0
        var lastMessage: String?

        for plugin in Self.approvalPlugins {
            guard let url = AppConfig.endpoint(path: "/api/plugins/\(plugin)/approvals") else { continue }
            let request = makeRequest(url: url)
            do {
                let result = try await execute(request)
                if result.response.statusCode == 401 || result.response.statusCode == 403 {
                    unauthorized = true
                    continue
                }
                if result.response.statusCode == 404 {
                    notFoundCount += 1
                    continue
                }
                guard (200..<300).contains(result.response.statusCode) else {
                    lastMessage = Self.errorMessage(from: result.data, status: result.response.statusCode)
                    continue
                }
                let parsed = try Self.parseDecisionCards(from: result.data, defaultSource: plugin)
                for card in parsed where !seen.contains(card.id) {
                    seen.insert(card.id)
                    cards.append(card)
                }
            } catch {
                lastMessage = error.localizedDescription
            }
        }

        if cards.isEmpty {
            if unauthorized { throw APIError.notAuthenticated }
            if notFoundCount == Self.approvalPlugins.count {
                throw APIError.http(status: 404, message: "No approvals endpoint is available on this server yet.")
            }
            if let lastMessage {
                throw APIError.transport(lastMessage)
            }
        }
        return cards.sorted { $0.risk.sortWeight > $1.risk.sortWeight }
    }

    static func parseDecisionCards(from data: Data, defaultSource: String) throws -> [DecisionCard] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            throw APIError.decoding("Approvals response is not JSON.")
        }
        let items = extractArray(from: json)
        let localDecoder = JSONDecoder()
        var cards: [DecisionCard] = []
        for item in items {
            guard item is [String: Any] else { continue }
            guard let objectData = try? JSONSerialization.data(withJSONObject: item) else { continue }
            guard let decoded = try? localDecoder.decode(DecisionCard.self, from: objectData) else { continue }
            cards.append(decoded.routingSource(defaultSource))
        }
        return cards
    }

    static func extractArray(from object: Any) -> [Any] {
        if let array = object as? [Any] { return array }
        guard let dict = object as? [String: Any] else { return [] }
        for key in ["approvals", "cards", "items", "pending", "requests", "queue", "data", "results"] {
            if let array = dict[key] as? [Any] { return array }
            if let nested = dict[key] as? [String: Any] {
                let inner = extractArray(from: nested)
                if !inner.isEmpty { return inner }
            }
        }
        return []
    }

    /// Sends Approve / Reject / Steer to the plugin approval endpoint that
    /// produced the card. Returns the server acknowledgement (may be empty).
    func submitDecision(card: DecisionCard, decision: ApprovalDecision, note: String) async throws -> String {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        let source = card.source.isEmpty ? "quantos-ecosystem" : card.source
        let id = Self.encodePathComponent(card.id)
        let plugin = Self.encodePathComponent(source)
        guard let url = AppConfig.endpoint(path: "/api/plugins/\(plugin)/approvals/\(id)/\(decision.rawValue)") else {
            throw APIError.invalidURL("/api/plugins/\(source)/approvals/\(card.id)/\(decision.rawValue)")
        }
        var body: [String: Any] = [
            "decision": decision.rawValue,
            "approval_id": card.id,
            "note": note
        ]
        if decision == .steer {
            body["instruction"] = note
            body["steer"] = note
        }
        let request = makeRequest(url: url, method: "POST", body: jsonBody(body))
        let result = try await execute(request)
        let data = try requireSuccess(result)
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["message", "detail", "status", "result"] {
                if let text = object[key] as? String, !text.isEmpty { return text }
            }
        }
        return "Submitted"
    }

    // MARK: Ecosystem connections

    func fetchConnections() async throws -> [EcosystemConnection] {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        guard let url = AppConfig.endpoint(path: "/api/plugins/quantos-ecosystem/connections") else {
            throw APIError.invalidURL("/api/plugins/quantos-ecosystem/connections")
        }
        let request = makeRequest(url: url)
        let result = try await execute(request)
        let data = try requireSuccess(result)
        guard let parsed = EcosystemConnection.parseList(from: data) else {
            throw APIError.decoding("Unrecognized connections payload.")
        }
        return parsed
    }

    // MARK: Routines (Feed)

    func fetchRoutines() async throws -> [RoutineJob] {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        guard let url = AppConfig.endpoint(path: "/api/cron/jobs") else {
            throw APIError.invalidURL("/api/cron/jobs")
        }
        let request = makeRequest(url: url)
        let result = try await execute(request)
        let data = try requireSuccess(result)
        guard let parsed = RoutineJob.parseList(from: data) else {
            throw APIError.decoding("Unrecognized routines payload.")
        }
        return parsed
    }

    // MARK: FreeFall

    func fetchFreeFallRuns() async throws -> [FreeFallRun] {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        guard let url = AppConfig.endpoint(path: "/v1/freefall/runs") else {
            throw APIError.invalidURL("/v1/freefall/runs")
        }
        let request = makeRequest(url: url)
        let result = try await execute(request)
        let data = try requireSuccess(result)
        guard let parsed = FreeFallRun.parseList(from: data) else {
            throw APIError.decoding("Unrecognized FreeFall runs payload.")
        }
        return parsed
    }

    func ripcord(runID: String) async throws -> String {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        let encoded = Self.encodePathComponent(runID)
        guard let url = AppConfig.endpoint(path: "/v1/freefall/runs/\(encoded)/ripcord") else {
            throw APIError.invalidURL("/v1/freefall/runs/\(runID)/ripcord")
        }
        let request = makeRequest(url: url, method: "POST", body: jsonBody(["reason": "Ripcord pulled from Quanty iOS"]))
        let result = try await execute(request)
        let data = try requireSuccess(result)
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["message", "status", "state", "result"] {
                if let text = object[key] as? String, !text.isEmpty { return text }
            }
        }
        return "Ripcord pulled for run \(runID)"
    }

    // MARK: Brain

    func fetchProfiles() async throws -> [ProfileSummary] {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        guard let url = AppConfig.endpoint(path: "/api/profiles") else {
            throw APIError.invalidURL("/api/profiles")
        }
        let request = makeRequest(url: url)
        let result = try await execute(request)
        let data = try requireSuccess(result)
        return ProfileSummary.parseList(from: data)
    }

    func fetchSoul(profile: String) async throws -> BrainDocument {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        let encoded = Self.encodePathComponent(profile)
        guard let url = AppConfig.endpoint(path: "/api/profiles/\(encoded)/soul") else {
            throw APIError.invalidURL("/api/profiles/\(profile)/soul")
        }
        let request = makeRequest(url: url)
        let result = try await execute(request)
        let data = try requireSuccess(result)
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let content = (object["content"] as? String) ?? (String(data: data, encoding: .utf8) ?? "")
        let exists = (object["exists"] as? Bool) ?? !content.isEmpty
        return BrainDocument(id: "SOUL.md", content: content, exists: exists, availability: .available, savedAt: nil)
    }

    func saveSoul(profile: String, content: String) async throws {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        let encoded = Self.encodePathComponent(profile)
        guard let url = AppConfig.endpoint(path: "/api/profiles/\(encoded)/soul") else {
            throw APIError.invalidURL("/api/profiles/\(profile)/soul")
        }
        let request = makeRequest(url: url, method: "PUT", body: jsonBody(["content": content, "text": content]))
        let result = try await execute(request)
        try requireSuccess(result)
    }

    private func brainCandidatePaths(profile: String, file: String) -> [String] {
        let encodedProfile = Self.encodePathComponent(profile)
        let encodedFile = Self.encodePathComponent(file)
        return [
            "/api/profiles/\(encodedProfile)/files/\(encodedFile)",
            "/api/memory/files/\(encodedFile)",
            "/api/files/\(encodedFile)"
        ]
    }

    /// Loads USER.md / MEMORY.md / GOALS.md from the first endpoint that
    /// answers 200. Servers that do not expose these files yield an honest
    /// `.unavailable` state instead of fabricated content.
    func fetchBrainFile(profile: String, file: String) async -> (BrainDocument, String?) {
        guard hasDashboardCredentials else {
            return (BrainDocument(id: file, content: "", exists: false, availability: .unavailable("Sign in with QuantID to load \(file)."), savedAt: nil), nil)
        }
        var sawUnsupported = false
        for path in brainCandidatePaths(profile: profile, file: file) {
            guard let url = AppConfig.endpoint(path: path) else { continue }
            let request = makeRequest(url: url)
            do {
                let result = try await execute(request)
                if result.response.statusCode == 404 || result.response.statusCode == 405 {
                    sawUnsupported = true
                    continue
                }
                if result.response.statusCode == 401 || result.response.statusCode == 403 {
                    return (BrainDocument(id: file, content: "", exists: false, availability: .unavailable("Sign in again to load \(file)."), savedAt: nil), nil)
                }
                guard (200..<300).contains(result.response.statusCode) else {
                    return (BrainDocument(id: file, content: "", exists: false, availability: .unavailable(Self.errorMessage(from: result.data, status: result.response.statusCode)), savedAt: nil), nil)
                }
                let trimmed = String(data: result.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                var content = ""
                var exists = true
                if let object = try? JSONSerialization.jsonObject(with: result.data) as? [String: Any] {
                    if let text = object["content"] as? String { content = text }
                    else if let text = object["text"] as? String { content = text }
                    if let flag = object["exists"] as? Bool { exists = flag }
                } else if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                    return (BrainDocument(id: file, content: "", exists: false, availability: .unavailable("Unexpected response for \(file)."), savedAt: nil), nil)
                } else {
                    content = String(data: result.data, encoding: .utf8) ?? ""
                }
                return (BrainDocument(id: file, content: content, exists: exists, availability: .available, savedAt: nil), path)
            } catch {
                return (BrainDocument(id: file, content: "", exists: false, availability: .unavailable(error.localizedDescription), savedAt: nil), nil)
            }
        }
        let message = sawUnsupported ? "This server does not expose \(file) yet." : "Could not load \(file)."
        return (BrainDocument(id: file, content: "", exists: false, availability: .unavailable(message), savedAt: nil), nil)
    }

    func saveBrainFile(path: String, content: String) async throws {
        guard hasDashboardCredentials else { throw APIError.notAuthenticated }
        guard let url = AppConfig.endpoint(path: path) else { throw APIError.invalidURL(path) }
        let request = makeRequest(url: url, method: "PUT", body: jsonBody(["content": content, "text": content]))
        let result = try await execute(request)
        try requireSuccess(result)
    }
}

extension DecisionCard {
    func routingSource(_ source: String) -> DecisionCard {
        DecisionCard(
            id: id,
            title: title,
            summary: summary,
            actionKind: actionKind,
            source: source,
            risk: risk,
            evidence: evidence,
            status: status,
            createdAt: createdAt,
            expiresAt: expiresAt,
            target: target,
            steerPrompt: steerPrompt
        )
    }
}

extension RiskLevel {
    var sortWeight: Int {
        switch self {
        case .critical: return 4
        case .high: return 3
        case .medium: return 2
        case .low: return 1
        case .unknown: return 0
        }
    }
}
