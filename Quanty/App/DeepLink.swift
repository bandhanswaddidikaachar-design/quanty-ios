import Foundation

/// Parsed `quanty://` deep links: OIDC callback, QR pairing and in-app routes.
enum QuantyDeepLink: Equatable {
    case authCallback(code: String, state: String?, error: String?, errorDescription: String?)
    case pair(code: String, deviceId: String?, token: String?, baseURL: String?)
    case open(path: String)

    static func parse(_ url: URL) -> QuantyDeepLink? {
        guard let scheme = url.scheme?.lowercased(), scheme == AppConfig.oidcCallbackScheme else {
            return nil
        }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        func value(_ names: String...) -> String? {
            for name in names {
                if let match = items.first(where: { $0.name.lowercased() == name.lowercased() }),
                   let raw = match.value {
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            return nil
        }

        switch host {
        case "auth":
            // quanty://auth/callback?code=...&state=...
            if path == "/callback" || path.isEmpty {
                return .authCallback(
                    code: value("code") ?? "",
                    state: value("state"),
                    error: value("error"),
                    errorDescription: value("error_description", "errorDescription")
                )
            }
            return nil
        case "pair":
            // quanty://pair?code=... [&device_id=...&token=...&base_url=...]
            guard let code = value("code", "pairing_code", "pairingCode") else { return nil }
            return .pair(
                code: code,
                deviceId: value("device_id", "deviceId", "device"),
                token: value("token", "device_token", "deviceToken"),
                baseURL: value("base_url", "baseUrl", "host")
            )
        case "open", "app":
            return .open(path: path.isEmpty ? "/" : path)
        default:
            return nil
        }
    }
}

/// A pairing target decoded from a QR string or manual paste.
struct PairingPayload: Equatable {
    let code: String
    let deviceId: String?
    let token: String?
    let baseURL: String?

    /// Accepts `quanty://pair?code=...`, JSON `{code, device_id, token, base_url}`
    /// or a bare pairing code.
    static func parse(raw: String) -> PairingPayload? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed), url.scheme?.lowercased() == "quanty" {
            if case .pair(let code, let deviceId, let token, let baseURL)? = QuantyDeepLink.parse(url) {
                return PairingPayload(code: code, deviceId: deviceId, token: token, baseURL: baseURL)
            }
            return nil
        }

        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data),
           let dict = object as? [String: Any] {
            let code = stringValue(dict, keys: ["code", "pairing_code", "pairingCode"])
            guard let code, !code.isEmpty else { return nil }
            return PairingPayload(
                code: code,
                deviceId: stringValue(dict, keys: ["device_id", "deviceId", "device"]),
                token: stringValue(dict, keys: ["device_token", "deviceToken", "token"]),
                baseURL: stringValue(dict, keys: ["base_url", "baseUrl", "url", "host"])
            )
        }

        // Bare code: allow URL-safe tokens without whitespace.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        if trimmed.count >= 4, trimmed.count <= 256, trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) {
            return PairingPayload(code: trimmed, deviceId: nil, token: nil, baseURL: nil)
        }
        return nil
    }

    private static func stringValue(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }
}

extension PairingPayload: Identifiable {
    var id: String { code + "|" + (deviceId ?? "") }
}
