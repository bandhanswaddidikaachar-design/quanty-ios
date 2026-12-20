import Foundation

/// Single source of truth for Quanty endpoints, bundle identity and static links.
///
/// The connector plugin keeps its historical internal identifier
/// (`hermes-mobile-app-connector`) as a technical route namespace on the
/// Quanty server. It is never shown to users; all user-facing copy says
/// "Quanty Mobile Connector".
enum AppConfig {
    static let appName = "Quanty"
    static let organizationName = "Quantrinity"
    static let bundleIdentifier = "in.quantrinity.quanty"
    static let userAgent = "Quanty-iOS/1.0 (in.quantrinity.quanty)"

    // MARK: Quanty host

    static let webAppURLString = "https://quanty.quantrinity.in"

    static var webAppURL: URL {
        URL(string: webAppURLString) ?? URL(fileURLWithPath: "/")
    }

    static var apiBaseURLString: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: "QuantyAPIBaseURL") as? String, !value.isEmpty {
            return value
        }
        return webAppURLString
    }

    static var apiBaseURL: URL {
        URL(string: apiBaseURLString) ?? webAppURL
    }

    /// Internal technical namespace of the Quanty Mobile Connector plugin.
    static let connectorPluginPath = "/api/plugins/hermes-mobile-app-connector"
    static let connectorDeviceTokenHeader = "X-Hermes-Mobile-Device-Token"

    // MARK: QuantID OIDC

    static let oidcIssuerString = "https://id.quantmail.in"
    static let oidcDiscoveryURLStrings = [
        "https://id.quantmail.in/oidc/.well-known/openid-configuration",
        "https://id.quantmail.in/.well-known/openid-configuration"
    ]
    static let oidcRedirectURI = "quanty://auth/callback"
    static let oidcCallbackScheme = "quanty"
    static let oidcScopes = ["openid", "profile", "email", "offline_access"]
    static let oidcDefaultClientID = "in.quantrinity.quanty"

    /// Public OAuth client id. Defaults to the iOS bundle id
    /// (`in.quantrinity.quanty`); override with `QuantyOIDCClientID` in
    /// Info.plist or the `quanty.oidcClientID` user default (for example
    /// `quanty-agent` if QuantID registers the shared public client).
    static var oidcClientID: String {
        if let override = UserDefaults.standard.string(forKey: "quanty.oidcClientID"),
           !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return override.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let plist = Bundle.main.object(forInfoDictionaryKey: "QuantyOIDCClientID") as? String,
           !plist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return plist.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return oidcDefaultClientID
    }

    // MARK: Pairing

    static let pairSchemePrefix = "quanty://pair"

    // MARK: Endpoint builders

    /// Joins an already-encoded endpoint path onto a base URL without
    /// re-encoding percent escapes produced by `QuantyAPI.encodePathComponent`.
    static func endpoint(path: String, base: URL? = nil, query: [URLQueryItem] = []) -> URL? {
        let root = base ?? apiBaseURL
        var baseString = root.absoluteString
        if let hashIndex = baseString.firstIndex(of: "#") {
            baseString = String(baseString[..<hashIndex])
        }
        if let queryIndex = baseString.firstIndex(of: "?") {
            baseString = String(baseString[..<queryIndex])
        }
        while baseString.hasSuffix("/") { baseString.removeLast() }
        let suffix = path.hasPrefix("/") ? path : "/" + path
        guard var url = URL(string: baseString + suffix) else { return nil }
        if !query.isEmpty, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = query
            if let rebuilt = components.url { url = rebuilt }
        }
        return url
    }

    static func connectorURL(path: String, query: [URLQueryItem] = []) -> URL? {
        endpoint(path: connectorPluginPath + path, query: query)
    }
}
