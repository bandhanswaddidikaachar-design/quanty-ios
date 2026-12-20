import Foundation
import UIKit
import Combine

struct PairingCodeInfo: Equatable {
    let code: String
    let expiresAt: String?
}

struct ConnectorActivity: Identifiable, Equatable {
    let id: String
    let command: String
    let ok: Bool
    let detail: String
    let at: Date
}

/// Quanty Mobile Connector client: pairing + durable polling queue + native
/// iOS command dispatcher.
///
/// Contract (Host 1 plugin, internal route namespace):
///   POST/GET {connector}/pair
///   POST     {connector}/devices/{device_id}/pending        [X-Hermes-Mobile-Device-Token]
///   POST     {connector}/devices/{device_id}/results/{reqId} [X-Hermes-Mobile-Device-Token]
///   GET      {connector}/requests/{reqId}
@MainActor
final class MobileConnectorService: ObservableObject {
    @Published private(set) var isPaired: Bool = false
    @Published private(set) var credentials: PairingCredentials?
    @Published private(set) var statusText: String = "Not paired"
    @Published private(set) var isPolling: Bool = false
    @Published private(set) var lastPollAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var processedCount: Int = 0
    @Published private(set) var recentActivity: [ConnectorActivity] = []
    @Published private(set) var pairingCode: PairingCodeInfo?

    private let api = QuantyAPI.shared
    private var pollTask: Task<Void, Never>?
    private let calendarService = CalendarService()
    private let remindersService = RemindersService()
    private let healthService = HealthService()
    private let contactsService = ContactsService()
    let locationService = LocationService()
    private let notificationService = NotificationService.shared

    init() {
        refreshPairingState()
    }

    // MARK: Pairing state

    func refreshPairingState() {
        PairingStore.shared.reload()
        credentials = PairingStore.shared.credentials
        isPaired = PairingStore.shared.isPaired
        if let credentials {
            statusText = "Paired as \(credentials.deviceName)"
        } else {
            statusText = "Not paired"
        }
    }

    /// Creates (or fetches) a pairing code using the signed-in dashboard session.
    func createPairingCode() async throws -> PairingCodeInfo {
        guard api.hasDashboardCredentials else { throw APIError.notAuthenticated }
        guard let url = AppConfig.connectorURL(path: "/pair") else {
            throw APIError.invalidURL("connector /pair")
        }
        let request = api.makeRequest(url: url, method: "POST", body: api.jsonBody([:]))
        let result = try await api.execute(request)
        if result.response.statusCode == 404 {
            throw APIError.http(status: 404, message: "Quanty Mobile Connector is not available on this host.")
        }
        if (200..<300).contains(result.response.statusCode) {
            if let info = Self.parsePairingCode(from: result.data) {
                pairingCode = info
                return info
            }
            throw APIError.decoding("Pairing response did not include a code.")
        }
        if result.response.statusCode == 405 {
            return try await fetchPairingCode()
        }
        throw APIError.http(
            status: result.response.statusCode,
            message: QuantyAPI.errorMessage(from: result.data, status: result.response.statusCode)
        )
    }

    func fetchPairingCode() async throws -> PairingCodeInfo {
        guard api.hasDashboardCredentials else { throw APIError.notAuthenticated }
        guard let url = AppConfig.connectorURL(path: "/pair") else {
            throw APIError.invalidURL("connector /pair")
        }
        let request = api.makeRequest(url: url)
        let result = try await api.execute(request)
        guard (200..<300).contains(result.response.statusCode) else {
            throw APIError.http(
                status: result.response.statusCode,
                message: QuantyAPI.errorMessage(from: result.data, status: result.response.statusCode)
            )
        }
        guard let info = Self.parsePairingCode(from: result.data) else {
            throw APIError.decoding("Pairing response did not include a code.")
        }
        pairingCode = info
        return info
    }

    /// Claims a scanned pairing payload. When the QR embeds a device token the
    /// device is paired locally; otherwise the app POSTs the code to `/pair`.
    func claimPairing(payload: PairingPayload) async throws -> PairingCredentials {
        let deviceName = Self.defaultDeviceName()
        if let token = payload.token, let deviceID = payload.deviceId, !token.isEmpty, !deviceID.isEmpty {
            let creds = PairingCredentials(
                baseURL: payload.baseURL ?? AppConfig.apiBaseURLString,
                deviceID: deviceID,
                deviceToken: token,
                deviceName: deviceName,
                pairedAt: Date()
            )
            try PairingStore.shared.save(creds)
            refreshPairingState()
            startPolling()
            return creds
        }

        guard let url = AppConfig.connectorURL(path: "/pair") else {
            throw APIError.invalidURL("connector /pair")
        }
        let body: [String: Any] = [
            "code": payload.code,
            "device_id": "ios-" + UUID().uuidString.lowercased(),
            "device_name": deviceName,
            "platform": "ios",
            "app_version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        ]
        let request = api.makeRequest(url: url, method: "POST", body: api.jsonBody(body))
        let result = try await api.execute(request)
        guard (200..<300).contains(result.response.statusCode) else {
            throw APIError.http(
                status: result.response.statusCode,
                message: QuantyAPI.errorMessage(from: result.data, status: result.response.statusCode)
            )
        }
        guard let object = try? JSONSerialization.jsonObject(with: result.data) as? [String: Any] else {
            throw APIError.decoding("Pairing response was not JSON.")
        }
        let nested = (object["device"] as? [String: Any]) ?? object
        let deviceID = Self.firstString(nested, keys: ["device_id", "deviceId", "id"]) ?? (object["device_id"] as? String) ?? ""
        let token = Self.firstString(nested, keys: ["device_token", "deviceToken", "token", "api_token"])
            ?? Self.firstString(object, keys: ["device_token", "deviceToken", "token"])
            ?? ""
        let baseURL = Self.firstString(object, keys: ["base_url", "baseUrl"]) ?? payload.baseURL ?? AppConfig.apiBaseURLString
        guard !deviceID.isEmpty, !token.isEmpty else {
            let message = Self.firstString(object, keys: ["error", "message", "detail"]) ?? "Pairing response did not include device credentials."
            throw APIError.decoding(message)
        }
        let creds = PairingCredentials(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: token,
            deviceName: deviceName,
            pairedAt: Date()
        )
        try PairingStore.shared.save(creds)
        refreshPairingState()
        startPolling()
        return creds
    }

    func unpair() {
        stopPolling()
        PairingStore.shared.clear()
        refreshPairingState()
        recentActivity = []
        lastError = nil
        processedCount = 0
    }

    // MARK: Polling

    func startPolling() {
        guard PairingStore.shared.isPaired else { return }
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollOnce()
                try? await Task.sleep(nanoseconds: 12_000_000_000)
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
        isPolling = false
    }

    func pollOnce() async {
        guard !isPolling else { return }
        guard let creds = PairingStore.shared.credentials, !creds.deviceID.isEmpty, !creds.deviceToken.isEmpty else { return }
        guard let base = PairingStore.shared.connectorBaseURL() else { return }

        isPolling = true
        defer {
            isPolling = false
            lastPollAt = Date()
        }

        let path = "/devices/\(QuantyAPI.encodePathComponent(creds.deviceID))/pending"
        guard let url = Self.join(base: base, path: path) else { return }
        let request = api.makeRequest(
            url: url,
            method: "POST",
            body: api.jsonBody(["limit": 10]),
            auth: .deviceToken(creds.deviceToken)
        )
        do {
            let result = try await api.execute(request)
            if result.response.statusCode == 401 || result.response.statusCode == 403 {
                lastError = "Pairing token was rejected. Pair this device again."
                return
            }
            if result.response.statusCode == 404 {
                lastError = "Connector pending endpoint was not found on this host."
                return
            }
            guard (200..<300).contains(result.response.statusCode) else {
                lastError = QuantyAPI.errorMessage(from: result.data, status: result.response.statusCode)
                return
            }
            lastError = nil
            let pending = ConnectorRequest.parseList(from: result.data) ?? []
            for item in pending {
                await handle(request: item, credentials: creds, base: base)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Dispatch

    private func handle(request: ConnectorRequest, credentials: PairingCredentials, base: URL) async {
        let started = Date()
        let succeeded: Bool
        let resultValue: Any?
        let errorText: String?

        do {
            let value = try await dispatch(request: request)
            succeeded = true
            resultValue = value
            errorText = nil
        } catch {
            succeeded = false
            resultValue = nil
            errorText = error.localizedDescription
        }

        let resultPath = "/devices/\(QuantyAPI.encodePathComponent(credentials.deviceID))/results/\(QuantyAPI.encodePathComponent(request.id))"
        if let resultURL = Self.join(base: base, path: resultPath) {
            let body: [String: Any] = [
                "request_id": request.id,
                "ok": succeeded,
                "result": resultValue ?? NSNull(),
                "error": errorText ?? NSNull(),
                "completed_at": ServiceDates.iso(Date())
            ]
            if let data = try? JSONSerialization.data(withJSONObject: body) {
                let urlRequest = api.makeRequest(url: resultURL, method: "POST", body: data, auth: .deviceToken(credentials.deviceToken))
                _ = try? await api.execute(urlRequest)
            }
        }

        processedCount += 1
        let activity = ConnectorActivity(
            id: "\(request.id)-\(started.timeIntervalSince1970)",
            command: request.type,
            ok: succeeded,
            detail: succeeded ? "Completed" : (errorText ?? "Failed"),
            at: started
        )
        recentActivity.insert(activity, at: 0)
        if recentActivity.count > 25 {
            recentActivity = Array(recentActivity.prefix(25))
        }
    }

    private func dispatch(request: ConnectorRequest) async throws -> Any {
        switch request.normalizedType {
        case "calendar_list", "list_calendar", "calendar_events", "list_events":
            let end = request.string("end", "until").flatMap(ServiceDates.parseISO) ?? Date().addingTimeInterval(7 * 86_400)
            let start = request.string("start", "since", "from").flatMap(ServiceDates.parseISO) ?? Date().addingTimeInterval(-3_600)
            let limit = request.int("limit", "count") ?? 25
            let events = try await calendarService.listEvents(start: start, end: end, limit: limit)
            return ["events": try jsonSafe(events), "count": events.count]

        case "calendar_create", "create_event", "calendar_add", "add_event":
            guard let title = request.string("title", "summary", "name") else {
                throw NativeServiceError.invalidInput("title is required")
            }
            guard let startRaw = request.string("start", "start_at", "startAt", "start_date"),
                  let start = ServiceDates.parseISO(startRaw) else {
                throw NativeServiceError.invalidInput("start (ISO-8601) is required")
            }
            let end = request.string("end", "end_at", "endAt", "end_date").flatMap(ServiceDates.parseISO)
                ?? start.addingTimeInterval(3_600)
            let event = try await calendarService.createEvent(
                title: title,
                start: start,
                end: end,
                notes: request.string("notes", "description"),
                location: request.string("location", "place"),
                allDay: request.bool("all_day", "allDay") ?? false
            )
            return ["event": try jsonSafe(event)]

        case "reminders_list", "list_reminders", "reminders":
            let includeCompleted = request.bool("include_completed", "includeCompleted") ?? false
            let limit = request.int("limit", "count") ?? 25
            let reminders = try await remindersService.listReminders(includeCompleted: includeCompleted, limit: limit)
            return ["reminders": try jsonSafe(reminders), "count": reminders.count]

        case "reminders_create", "create_reminder", "reminder_add", "add_reminder":
            guard let title = request.string("title", "summary", "name") else {
                throw NativeServiceError.invalidInput("title is required")
            }
            let due = request.string("due", "due_at", "dueAt", "when").flatMap(ServiceDates.parseISO)
            let reminder = try await remindersService.createReminder(title: title, notes: request.string("notes", "description"), due: due)
            return ["reminder": try jsonSafe(reminder)]

        case "health_summary", "health", "get_health", "health_steps":
            let summary = try await healthService.summary(days: request.int("days", "range") ?? 1)
            return try jsonSafe(summary)

        case "health_log_water", "log_water", "water":
            guard let liters = request.double("liters", "amount", "value") else {
                throw NativeServiceError.invalidInput("liters is required")
            }
            return try await healthService.logWater(liters: liters)

        case "health_log_weight", "log_weight", "log_body_mass", "body_mass":
            guard let kilograms = request.double("kilograms", "kg", "value", "amount") else {
                throw NativeServiceError.invalidInput("kilograms is required")
            }
            return try await healthService.logBodyMass(kilograms: kilograms)

        case "contacts_search", "search_contacts", "contacts":
            let query = request.string("query", "q", "name") ?? ""
            let contacts = try await contactsService.search(query: query, limit: request.int("limit", "count") ?? 10)
            return ["contacts": try jsonSafe(contacts), "count": contacts.count]

        case "location_current", "current_location", "location", "get_location":
            let payload = try await locationService.requestCurrentLocation()
            return try jsonSafe(payload)

        case "alarm_schedule", "schedule_alarm", "alarms_schedule", "alarm", "alarms", "timer_schedule", "timer":
            let title = request.string("title", "label", "message") ?? "Quanty alarm"
            let identifier = request.string("id", "identifier", "alarm_id", "alarmId")
            if let seconds = request.double("seconds", "duration_seconds", "durationSeconds") {
                let payload = try await notificationService.scheduleTimer(title: title, seconds: seconds, identifier: identifier)
                return ["alarm": try jsonSafe(payload)]
            }
            guard let fireRaw = request.string("fire_at", "fireAt", "at", "when", "time"),
                  let fireAt = ServiceDates.parseISO(fireRaw) else {
                throw NativeServiceError.invalidInput("seconds or fire_at (ISO-8601) is required")
            }
            let payload = try await notificationService.scheduleAlarm(title: title, fireAt: fireAt, identifier: identifier)
            return ["alarm": try jsonSafe(payload)]

        case "alarm_cancel", "cancel_alarm", "cancel_timer":
            guard let identifier = request.string("id", "identifier", "alarm_id", "alarmId") else {
                throw NativeServiceError.invalidInput("id is required")
            }
            notificationService.cancel(identifier: identifier)
            return ["cancelled": identifier]

        case "freefall_ripcord", "ripcord", "freefall_kill":
            guard let runID = request.string("run_id", "runId", "id", "run") else {
                throw NativeServiceError.invalidInput("run_id is required")
            }
            let message = try await api.ripcord(runID: runID)
            return ["ripcord": message, "run_id": runID]

        case "ping", "healthcheck", "device_info":
            return [
                "pong": true,
                "platform": "ios",
                "alarm_kit_detected": notificationService.supportsAlarmKit,
                "capabilities": Self.capabilities()
            ]

        default:
            throw NativeServiceError.invalidInput("Unsupported command: \(request.type)")
        }
    }

    nonisolated static func capabilities() -> [String] {
        [
            "calendar.list", "calendar.create",
            "reminders.list", "reminders.create",
            "health.summary", "health.logWater", "health.logBodyMass",
            "contacts.search", "location.current",
            "alarms.schedule", "alarms.cancel", "freefall.ripcord"
        ]
    }

    // MARK: Helpers

    private func jsonSafe<T: Encodable>(_ value: T) throws -> Any {
        let data = try JSONEncoder().encode(value)
        return try JSONSerialization.jsonObject(with: data)
    }

    private static func join(base: URL, path: String) -> URL? {
        var baseString = base.absoluteString
        while baseString.hasSuffix("/") { baseString.removeLast() }
        let suffix = path.hasPrefix("/") ? path : "/" + path
        return URL(string: baseString + suffix)
    }

    private static func defaultDeviceName() -> String {
        let name = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Quanty iPhone" : name
    }

    nonisolated private static func firstString(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    nonisolated static func parsePairingCode(from data: Data) -> PairingCodeInfo? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let nested = (object["pairing"] as? [String: Any]) ?? (object["data"] as? [String: Any]) ?? object
        guard let code = firstString(nested, keys: ["code", "pair_code", "pairing_code", "pairingCode"])
            ?? firstString(object, keys: ["code", "pair_code", "pairing_code", "pairingCode"]) else {
            return nil
        }
        let expires = firstString(nested, keys: ["expires_at", "expiresAt", "expiry"])
            ?? firstString(object, keys: ["expires_at", "expiresAt", "expiry"])
        return PairingCodeInfo(code: code, expiresAt: expires)
    }
}

