import Foundation

/// Dynamic coding key used for tolerant decoding of real server payloads whose
/// field names vary across plugins.
struct AnyCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }

    init(_ string: String) {
        self.stringValue = string
        self.intValue = nil
    }
}

extension KeyedDecodingContainer where Key == AnyCodingKey {
    func firstString(_ keys: [String]) -> String? {
        for key in keys {
            guard let codingKey = AnyCodingKey(stringValue: key) else { continue }
            if let text = try? decodeIfPresent(String.self, forKey: codingKey) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let number = try? decodeIfPresent(Double.self, forKey: codingKey) {
                return String(number)
            }
            if let flag = try? decodeIfPresent(Bool.self, forKey: codingKey) {
                return flag ? "true" : "false"
            }
        }
        return nil
    }

    func firstInt(_ keys: [String]) -> Int? {
        for key in keys {
            guard let codingKey = AnyCodingKey(stringValue: key) else { continue }
            if let number = try? decodeIfPresent(Int.self, forKey: codingKey) {
                return number
            }
            if let text = try? decodeIfPresent(String.self, forKey: codingKey), let number = Int(text) {
                return number
            }
        }
        return nil
    }

    func firstDouble(_ keys: [String]) -> Double? {
        for key in keys {
            guard let codingKey = AnyCodingKey(stringValue: key) else { continue }
            if let number = try? decodeIfPresent(Double.self, forKey: codingKey) {
                return number
            }
        }
        return nil
    }

    func flexibleEvidence(keys: [String]) -> [EvidenceItem] {
        for key in keys {
            guard let codingKey = AnyCodingKey(stringValue: key) else { continue }
            if let list = try? decodeIfPresent([EvidenceItem].self, forKey: codingKey), !list.isEmpty {
                return list
            }
            if let single = try? decodeIfPresent(String.self, forKey: codingKey), !single.isEmpty {
                return [EvidenceItem(label: "Evidence", detail: single, url: nil)]
            }
        }
        return []
    }
}

enum RiskLevel: String, Codable, CaseIterable, Equatable {
    case low
    case medium
    case high
    case critical
    case unknown

    init(anyValue: String?, number: Int? = nil) {
        if let anyValue {
            let normalized = anyValue.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            switch normalized {
            case "low", "l", "green", "safe", "routine", "read", "0":
                self = .low
            case "medium", "med", "m", "moderate", "amber", "yellow", "caution", "write", "1":
                self = .medium
            case "high", "h", "elevated", "orange", "danger", "destructive", "execute", "2":
                self = .high
            case "critical", "crit", "c", "severe", "red", "blocker", "p0", "3":
                self = .critical
            default:
                if let number {
                    self = RiskLevel(anyValue: nil, number: number)
                } else {
                    self = .unknown
                }
            }
            return
        }
        if let number {
            switch number {
            case ..<1: self = .low
            case 1: self = .medium
            case 2: self = .high
            default: self = .critical
            }
            return
        }
        self = .unknown
    }

    var label: String {
        switch self {
        case .low: return "Low risk"
        case .medium: return "Medium risk"
        case .high: return "High risk"
        case .critical: return "Critical risk"
        case .unknown: return "Review"
        }
    }
}

struct EvidenceItem: Codable, Equatable, Identifiable, Hashable {
    let label: String
    let detail: String?
    let url: String?

    var id: String { "\(label)|\(detail ?? "")|\(url ?? "")" }

    init(label: String, detail: String? = nil, url: String? = nil) {
        self.label = label
        self.detail = detail
        self.url = url
    }

    enum CodingKeys: String, CodingKey {
        case label, detail, url
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let text = try? single.decode(String.self) {
            self.label = text
            self.detail = nil
            self.url = nil
            return
        }
        let container = try decoder.container(keyedBy: AnyCodingKey.self)
        let label = container.firstString(["label", "title", "name", "summary", "kind", "type", "check"])
            ?? "Evidence"
        let detail = container.firstString(["detail", "value", "description", "text", "result", "output", "message", "status"])
        let url = container.firstString(["url", "href", "link", "artifact_url", "artifactUrl"])
        self.label = label
        self.detail = detail
        self.url = url
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(label, forKey: .label)
        try container.encodeIfPresent(detail, forKey: .detail)
        try container.encodeIfPresent(url, forKey: .url)
    }
}

/// A structured approval / decision card rendered in the Decisions deck.
/// Decodes tolerantly from real approval payloads emitted by Quanty plugins.
struct DecisionCard: Codable, Equatable, Identifiable {
    let id: String
    let title: String
    let summary: String
    let actionKind: String?
    let source: String
    let risk: RiskLevel
    let evidence: [EvidenceItem]
    let status: String?
    let createdAt: String?
    let expiresAt: String?
    let target: String?
    let steerPrompt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, summary, actionKind, source, risk, evidence, status, createdAt, expiresAt, target, steerPrompt
    }

    init(
        id: String,
        title: String,
        summary: String,
        actionKind: String? = nil,
        source: String = "quantos-ecosystem",
        risk: RiskLevel = .unknown,
        evidence: [EvidenceItem] = [],
        status: String? = nil,
        createdAt: String? = nil,
        expiresAt: String? = nil,
        target: String? = nil,
        steerPrompt: String? = nil
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.actionKind = actionKind
        self.source = source
        self.risk = risk
        self.evidence = evidence
        self.status = status
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.target = target
        self.steerPrompt = steerPrompt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: AnyCodingKey.self)

        let title = container.firstString(["title", "action_summary", "actionSummary", "subject", "name", "action", "heading"])
            ?? "Approval request"
        let summary = container.firstString(["summary", "description", "detail", "details", "body", "message", "prompt", "rationale", "reason"])
            ?? title
        let rawID = container.firstString(["id", "approval_id", "approvalId", "ticket_id", "ticketId", "request_id", "requestId", "run_id", "runId"])
        let sourceRaw = container.firstString(["plugin", "source", "plugin_id", "pluginId", "origin", "service", "app", "category"])
        let riskText = container.firstString(["risk", "risk_level", "riskLevel", "severity", "tier", "risk_tier", "riskTier"])
        let riskNumber = container.firstInt(["risk", "risk_level", "riskLevel", "severity", "tier"])

        self.id = rawID ?? Self.fallbackID(title: title, summary: summary)
        self.title = title
        self.summary = summary
        self.actionKind = container.firstString(["actionKind", "action_type", "actionType", "tool", "operation", "command", "capability", "kind", "type"])
        self.source = Self.normalizeSource(sourceRaw)
        self.risk = RiskLevel(anyValue: riskText, number: riskNumber)
        self.evidence = container.flexibleEvidence(keys: [
            "evidence", "evidence_items", "evidenceItems", "proof", "artifacts",
            "checks", "test_results", "testResults", "signals", "attachments"
        ])
        self.status = container.firstString(["status", "state"])
        self.createdAt = container.firstString(["created_at", "createdAt", "issued_at", "issuedAt", "timestamp"])
        self.expiresAt = container.firstString(["expires_at", "expiresAt", "expiry", "deadline"])
        self.target = container.firstString(["target", "repo", "repository", "url", "link", "recipient", "destination", "resource"])
        self.steerPrompt = container.firstString(["steer_prompt", "steerPrompt", "instructions", "steer_hint"])
    }

    /// Normalizes the plugin id used to route approve / reject / steer POSTs.
    static func normalizeSource(_ raw: String?) -> String {
        guard let raw else { return "quantos-ecosystem" }
        let lowered = raw.lowercased()
        if lowered.contains("quantcode") { return "quantcode-bridge" }
        if lowered.contains("ecosystem") { return "quantos-ecosystem" }
        if lowered.contains("phone") { return "quanty-phone-control" }
        if lowered.contains("freefall") { return "freefall-bridge" }
        if lowered.contains("mobile") { return "hermes-mobile-app-connector" }
        return raw
    }

    private static func fallbackID(title: String, summary: String) -> String {
        let seed = "\(title)|\(summary)"
        var hash: UInt64 = 1469598103934665603
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return "card-\(String(hash, radix: 16))"
    }
}

enum ApprovalDecision: String, Codable, Equatable {
    case approve
    case reject
    case steer
}

/// Compact signed action ticket issued by the FreeFall policy gate.
///
/// Wire format (client-side envelope): `<version>.<base64url(payload)>.<signature>`.
/// The HMAC-SHA256 signature is verified server-side when the ticket is
/// consumed; the app parses the envelope so it can display ticket claims and
/// refuse malformed tickets before sending them.
struct ApprovalTicket: Codable, Equatable {
    let version: String
    let ticketID: String?
    let runID: String?
    let action: String?
    let issuedAt: Double?
    let expiresAt: Double?
    let tenant: String?
    let signature: String

    static func parse(_ compact: String) -> ApprovalTicket? {
        let trimmed = compact.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else { return nil }

        let version = parts[0]
        let payloadPart = parts[1]
        let signature = parts[2]

        guard !version.isEmpty, version.count <= 16 else { return nil }
        guard version.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else { return nil }
        guard !payloadPart.isEmpty, !signature.isEmpty else { return nil }
        let signatureAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard signature.count >= 16, signature.unicodeScalars.allSatisfy({ signatureAllowed.contains($0) }) else { return nil }

        guard let data = PKCE.base64URLDecoded(payloadPart),
              let raw = try? JSONSerialization.jsonObject(with: data),
              let dict = raw as? [String: Any] else {
            return nil
        }

        func string(_ keys: String...) -> String? {
            for key in keys {
                if let value = dict[key] as? String, !value.isEmpty { return value }
            }
            return nil
        }
        func number(_ keys: String...) -> Double? {
            for key in keys {
                if let value = dict[key] as? Double { return value }
                if let value = dict[key] as? Int { return Double(value) }
                if let value = dict[key] as? String, let parsed = Double(value) { return parsed }
            }
            return nil
        }

        return ApprovalTicket(
            version: version,
            ticketID: string("ticket_id", "ticketId", "jti", "id"),
            runID: string("run_id", "runId", "run"),
            action: string("action", "scope", "capability", "tool"),
            issuedAt: number("iat", "issued_at", "issuedAt"),
            expiresAt: number("exp", "expires_at", "expiresAt"),
            tenant: string("tenant", "tenant_id", "tenantId", "sub"),
            signature: signature
        )
    }
}
