import Foundation

/// One Quantrinity app entry from `GET /api/plugins/quantos-ecosystem/connections`.
struct EcosystemConnection: Identifiable, Equatable {
    let id: String
    let name: String
    let status: String
    let detail: String?
    let url: String?
    let scopes: [String]

    var isHealthy: Bool {
        let lowered = status.lowercased()
        return ["connected", "ok", "healthy", "active", "ready", "online", "linked", "authorized"].contains(lowered)
    }

    var isDisconnected: Bool {
        let lowered = status.lowercased()
        return ["disconnected", "not_connected", "error", "unavailable", "revoked", "expired", "failed", "offline"].contains(lowered)
    }

    var displayStatus: String {
        if status.isEmpty { return "Unknown" }
        return status.replacingOccurrences(of: "_", with: " ").capitalized
    }

    static let knownApps: [(key: String, name: String)] = [
        ("quantmail", "QuantMail"),
        ("quantgit", "QuantGit & QuantCode"),
        ("quantcooks", "QuantCooks"),
        ("quantzing", "QuantZing")
    ]

    static func canonicalName(for key: String) -> String {
        let lowered = key.lowercased()
        if lowered.contains("quantmail") || lowered.contains("mail") { return "QuantMail" }
        if lowered.contains("quantgit") || lowered.contains("quantcode") || lowered.contains("git") { return "QuantGit & QuantCode" }
        if lowered.contains("quantcook") || lowered.contains("cook") { return "QuantCooks" }
        if lowered.contains("quantzing") || lowered.contains("zing") { return "QuantZing" }
        if lowered.contains("quantid") { return "QuantID" }
        return key.replacingOccurrences(of: "_", with: " ").capitalized
    }

    static func parseList(from data: Data) -> [EcosystemConnection]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return parseList(from: object)
    }

    static func parseList(from object: Any) -> [EcosystemConnection]? {
        if let array = object as? [Any] {
            return array.compactMap { parseItem($0, fallbackKey: nil) }
        }
        guard let dict = object as? [String: Any] else { return nil }

        for key in ["connections", "apps", "items", "services", "data", "results"] {
            if let value = dict[key] {
                if let array = value as? [Any] {
                    return array.compactMap { parseItem($0, fallbackKey: nil) }
                }
                if let nested = value as? [String: Any] {
                    let parsed = nested.compactMap { parseItem($0.value, fallbackKey: $0.key) }
                    if !parsed.isEmpty { return parsed }
                }
            }
        }

        // Dictionary keyed directly by app id: {"quantmail": {...}, ...}
        let keyed = dict.compactMap { key, value -> EcosystemConnection? in
            guard let valueDict = value as? [String: Any] else { return nil }
            return parseItem(valueDict, fallbackKey: key)
        }
        return keyed.isEmpty ? nil : keyed
    }

    static func parseItem(_ item: Any, fallbackKey: String?) -> EcosystemConnection? {
        guard let dict = item as? [String: Any] else {
            if let text = item as? String, let key = fallbackKey {
                return EcosystemConnection(id: key.lowercased(), name: canonicalName(for: key), status: text, detail: nil, url: nil, scopes: [])
            }
            return nil
        }

        func string(_ keys: String...) -> String? {
            for key in keys {
                if let value = dict[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return nil
        }

        let rawKey = string("id", "key", "slug", "app", "provider", "name") ?? fallbackKey ?? "app"
        let name = string("display_name", "displayName", "label") ?? canonicalName(for: string("name") ?? rawKey)

        var status = string("status", "state", "health")
        if status == nil {
            if let connected = dict["connected"] as? Bool {
                status = connected ? "connected" : "disconnected"
            } else if let healthy = dict["healthy"] as? Bool {
                status = healthy ? "healthy" : "error"
            } else if let ok = dict["ok"] as? Bool {
                status = ok ? "ok" : "error"
            } else if dict["linked"] as? Bool == true {
                status = "linked"
            }
        }

        let detail = string("detail", "message", "note", "description", "error", "last_error", "lastError")
        let url = string("url", "href", "link", "web_url", "webUrl", "launch_url", "launchUrl")
        var scopes: [String] = []
        if let rawScopes = dict["scopes"] as? [String] {
            scopes = rawScopes
        } else if let rawScopes = dict["scopes"] as? [Any] {
            scopes = rawScopes.compactMap { $0 as? String }
        }

        return EcosystemConnection(
            id: rawKey.lowercased(),
            name: name,
            status: status ?? "unknown",
            detail: detail,
            url: url,
            scopes: scopes
        )
    }
}

/// One scheduled routine from `GET /api/cron/jobs`.
struct RoutineJob: Identifiable, Equatable {
    let id: String
    let name: String
    let schedule: String?
    let status: String?
    let lastRunAt: String?
    let nextRunAt: String?
    let prompt: String?
    let enabled: Bool

    static func parseList(from data: Data) -> [RoutineJob]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return parseList(from: object)
    }

    static func parseList(from object: Any) -> [RoutineJob]? {
        if let array = object as? [Any] {
            return array.compactMap { parseItem($0) }
        }
        guard let dict = object as? [String: Any] else { return nil }
        for key in ["jobs", "items", "routines", "data", "results"] {
            if let array = dict[key] as? [Any] {
                return array.compactMap { parseItem($0) }
            }
            if let nested = dict[key] as? [String: Any], let array = nested["jobs"] as? [Any] {
                return array.compactMap { parseItem($0) }
            }
        }
        return nil
    }

    static func parseItem(_ item: Any) -> RoutineJob? {
        guard let dict = item as? [String: Any] else { return nil }

        func string(_ keys: String...) -> String? {
            for key in keys {
                if let value = dict[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return nil
        }

        let id = string("id", "job_id", "jobId", "name") ?? UUID().uuidString
        let name = string("name", "title", "label", "job_name", "jobName") ?? "Routine"
        let schedule = string("schedule", "cron", "interval", "schedule_display", "scheduleDisplay")
        let status = string("last_status", "lastStatus", "status", "state")
        let lastRun = string("last_run_at", "lastRunAt", "last_run", "lastRun", "last_executed_at")
        let nextRun = string("next_run_at", "nextRunAt", "next_run", "nextRun")
        let prompt = string("prompt", "command", "instruction", "description")
        let enabled = (dict["enabled"] as? Bool) ?? (dict["paused"] as? Bool).map { !$0 } ?? (dict["active"] as? Bool) ?? true

        return RoutineJob(
            id: id,
            name: name,
            schedule: schedule,
            status: status,
            lastRunAt: lastRun,
            nextRunAt: nextRun,
            prompt: prompt,
            enabled: enabled
        )
    }
}

/// Editable Brain markdown document.
struct BrainDocument: Identifiable, Equatable {
    enum Availability: Equatable {
        case available
        case missing
        case unavailable(String)
    }

    let id: String        // filename, e.g. "SOUL.md"
    var content: String
    var exists: Bool
    var availability: Availability
    var savedAt: Date?

    var isEditable: Bool {
        if case .available = availability { return true }
        if case .missing = availability { return true }
        return false
    }

    var statusNote: String? {
        switch availability {
        case .available:
            if let savedAt {
                return "Saved \(savedAt.formatted(date: .omitted, time: .shortened))"
            }
            return exists ? "Loaded from server" : "New document"
        case .missing:
            return "Not created yet on this server"
        case .unavailable(let reason):
            return reason
        }
    }

    static let canonicalFiles = ["SOUL.md", "USER.md", "MEMORY.md", "GOALS.md"]
}

struct FreeFallRun: Identifiable, Equatable {
    let id: String
    let status: String
    let mode: String?
    let title: String?
    let startedAt: String?

    var isActive: Bool {
        let lowered = status.lowercased()
        return ["running", "active", "in_progress", "paused", "waiting", "guided", "driving", "background"].contains(lowered)
    }

    static func parseList(from data: Data) -> [FreeFallRun]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return parseList(from: object)
    }

    static func parseList(from object: Any) -> [FreeFallRun]? {
        if let array = object as? [Any] {
            return array.compactMap { parseItem($0) }
        }
        guard let dict = object as? [String: Any] else { return nil }
        for key in ["runs", "items", "data", "results"] {
            if let array = dict[key] as? [Any] {
                return array.compactMap { parseItem($0) }
            }
        }
        return nil
    }

    static func parseItem(_ item: Any) -> FreeFallRun? {
        guard let dict = item as? [String: Any] else { return nil }
        func string(_ keys: String...) -> String? {
            for key in keys {
                if let value = dict[key] as? String, !value.isEmpty { return value }
            }
            return nil
        }
        guard let id = string("id", "run_id", "runId") else { return nil }
        return FreeFallRun(
            id: id,
            status: string("status", "state") ?? "unknown",
            mode: string("mode", "permission_tier", "permissionTier", "drop_zone", "dropZone"),
            title: string("title", "goal", "task", "summary"),
            startedAt: string("started_at", "startedAt", "created_at", "createdAt")
        )
    }
}
