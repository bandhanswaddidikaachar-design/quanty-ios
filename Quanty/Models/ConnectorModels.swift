import Foundation

/// One pending command from the Quanty Mobile Connector
/// (`POST /api/plugins/hermes-mobile-app-connector/devices/{id}/pending`).
struct ConnectorRequest: Identifiable, Equatable {
    let id: String
    let type: String
    let payload: [String: Any]

    static func == (lhs: ConnectorRequest, rhs: ConnectorRequest) -> Bool {
        lhs.id == rhs.id && lhs.type == rhs.type
    }

    static func parseList(from data: Data) -> [ConnectorRequest]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return parseList(from: object)
    }

    static func parseList(from object: Any) -> [ConnectorRequest]? {
        if let array = object as? [Any] {
            return array.compactMap { parseItem($0) }
        }
        guard let dict = object as? [String: Any] else { return nil }
        for key in ["requests", "pending", "items", "jobs", "queue", "data"] {
            if let array = dict[key] as? [Any] {
                return array.compactMap { parseItem($0) }
            }
            if let nested = dict[key] as? [String: Any] {
                for innerKey in ["requests", "pending", "items"] {
                    if let array = nested[innerKey] as? [Any] {
                        return array.compactMap { parseItem($0) }
                    }
                }
            }
        }
        return nil
    }

    static func parseItem(_ item: Any) -> ConnectorRequest? {
        guard let dict = item as? [String: Any] else { return nil }
        let source = (dict["request"] as? [String: Any]) ?? dict

        func string(_ keys: String...) -> String? {
            for key in keys {
                if let value = source[key] as? String, !value.isEmpty { return value }
            }
            return nil
        }

        guard let id = string("id", "request_id", "requestId", "req_id", "reqId") else { return nil }
        let type = string("type", "kind", "command", "action", "method")
            ?? (source["type"] as? String)
            ?? "unknown"

        var payload: [String: Any] = [:]
        for key in ["payload", "params", "arguments", "args", "input", "data", "body"] {
            if let nested = source[key] as? [String: Any] {
                payload.merge(nested) { _, new in new }
            }
        }
        // Also keep flat fields for connectors that send {id,type,title,start,end}.
        for (key, value) in source where !["id", "request_id", "requestId", "req_id", "reqId", "type", "kind", "command", "action", "method"].contains(key) {
            if payload[key] == nil { payload[key] = value }
        }

        return ConnectorRequest(id: id, type: type, payload: payload)
    }

    func string(_ keys: String...) -> String? {
        for key in keys {
            if let value = payload[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    func double(_ keys: String...) -> Double? {
        for key in keys {
            if let value = payload[key] as? Double { return value }
            if let value = payload[key] as? Int { return Double(value) }
            if let value = payload[key] as? String, let parsed = Double(value) { return parsed }
        }
        return nil
    }

    func int(_ keys: String...) -> Int? {
        for key in keys {
            if let value = payload[key] as? Int { return value }
            if let value = payload[key] as? Double { return Int(value) }
            if let value = payload[key] as? String, let parsed = Int(value) { return parsed }
        }
        return nil
    }

    func bool(_ keys: String...) -> Bool? {
        for key in keys {
            if let value = payload[key] as? Bool { return value }
            if let value = payload[key] as? String {
                let lowered = value.lowercased()
                if ["true", "1", "yes"].contains(lowered) { return true }
                if ["false", "0", "no"].contains(lowered) { return false }
            }
        }
        return nil
    }

    /// Normalized command name: lowercased, dots/dashes collapsed to `_`.
    var normalizedType: String {
        type.lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: ".", with: "_")
            .replacingOccurrences(of: ":", with: "_")
    }
}

/// Result body posted to
/// `POST /api/plugins/hermes-mobile-app-connector/devices/{id}/results/{reqId}`.
struct ConnectorResult: Codable, Equatable {
    let ok: Bool
    let result: JSONValue?
    let error: String?
    let completedAt: String
}

/// Lightweight JSON value for encoding heterogeneous connector results.
enum JSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null; return }
        if let value = try? container.decode(Bool.self) { self = .bool(value); return }
        if let value = try? container.decode(Double.self) { self = .number(value); return }
        if let value = try? container.decode(String.self) { self = .string(value); return }
        if let value = try? container.decode([String: JSONValue].self) { self = .object(value); return }
        if let value = try? container.decode([JSONValue].self) { self = .array(value); return }
        self = .null
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    static func from(_ any: Any) -> JSONValue {
        if any is NSNull { return .null }
        if let value = any as? Bool { return .bool(value) }
        if let value = any as? Int { return .number(Double(value)) }
        if let value = any as? Double { return .number(value) }
        if let value = any as? NSNumber { return .number(value.doubleValue) }
        if let value = any as? String { return .string(value) }
        if let value = any as? [String: Any] {
            var mapped: [String: JSONValue] = [:]
            for (key, item) in value { mapped[key] = JSONValue.from(item) }
            return .object(mapped)
        }
        if let value = any as? [Any] {
            return .array(value.map { JSONValue.from($0) })
        }
        return .string(String(describing: any))
    }
}
