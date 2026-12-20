import Foundation

struct OIDCDiscovery: Codable, Equatable {
    let issuer: String
    let authorizationEndpoint: String
    let tokenEndpoint: String
    let userinfoEndpoint: String?
    let revocationEndpoint: String?
    let endSessionEndpoint: String?
    let jwksURI: String?

    enum CodingKeys: String, CodingKey {
        case issuer
        case authorizationEndpoint = "authorization_endpoint"
        case tokenEndpoint = "token_endpoint"
        case userinfoEndpoint = "userinfo_endpoint"
        case revocationEndpoint = "revocation_endpoint"
        case endSessionEndpoint = "end_session_endpoint"
        case jwksURI = "jwks_uri"
    }
}

struct OIDCTokenResponse: Codable, Equatable {
    let accessToken: String
    let tokenType: String?
    let expiresIn: Double?
    let refreshToken: String?
    let idToken: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case idToken = "id_token"
        case scope
    }

    init(accessToken: String, tokenType: String?, expiresIn: Double?, refreshToken: String?, idToken: String?, scope: String?) {
        self.accessToken = accessToken
        self.tokenType = tokenType
        self.expiresIn = expiresIn
        self.refreshToken = refreshToken
        self.idToken = idToken
        self.scope = scope
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try container.decode(String.self, forKey: .accessToken)
        tokenType = try container.decodeIfPresent(String.self, forKey: .tokenType)
        refreshToken = try container.decodeIfPresent(String.self, forKey: .refreshToken)
        idToken = try container.decodeIfPresent(String.self, forKey: .idToken)
        scope = try container.decodeIfPresent(String.self, forKey: .scope)
        if let number = try? container.decodeIfPresent(Double.self, forKey: .expiresIn) {
            expiresIn = number
        } else if let text = try? container.decodeIfPresent(String.self, forKey: .expiresIn) {
            expiresIn = Double(text)
        } else {
            expiresIn = nil
        }
    }
}

struct StoredAuthSession: Codable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var idToken: String?
    var expiresAt: Date?
    var scope: String?
    var subject: String?
    var email: String?
    var name: String?
    var clientID: String?
    var issuer: String?
    var tokenType: String?

    var displayName: String {
        if let name, !name.isEmpty { return name }
        if let email, !email.isEmpty { return email }
        return "Quantrinity account"
    }

    var isExpired: Bool {
        guard let expiresAt else { return false }
        return expiresAt <= Date().addingTimeInterval(15)
    }
}

/// Persists the OIDC session in the Keychain (not UserDefaults).
final class AuthStore {
    static let shared = AuthStore()

    private let account = "oidc.session.v1"
    private let lock = NSLock()
    private var cached: StoredAuthSession?

    private init() {
        reload()
    }

    func reload() {
        lock.lock()
        defer { lock.unlock() }
        if let data = KeychainStore.load(account: account),
           let decoded = try? JSONDecoder().decode(StoredAuthSession.self, from: data) {
            cached = decoded
        } else {
            cached = nil
        }
    }

    var session: StoredAuthSession? {
        lock.lock()
        defer { lock.unlock() }
        return cached
    }

    var accessToken: String? {
        lock.lock()
        defer { lock.unlock() }
        guard let cached else { return nil }
        if cached.isExpired { return nil }
        return cached.accessToken
    }

    var hasStoredSession: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cached != nil
    }

    var isAccessTokenValid: Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let cached else { return false }
        return !cached.isExpired
    }

    func save(_ session: StoredAuthSession) throws {
        let data = try JSONEncoder().encode(session)
        lock.lock()
        defer { lock.unlock() }
        try KeychainStore.save(data, account: account)
        cached = session
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        KeychainStore.delete(account: account)
        cached = nil
    }
}

enum OIDCError: Error, LocalizedError, Equatable {
    case discoveryFailed(String)
    case invalidAuthorizationURL
    case userCancelled
    case stateMismatch
    case nonceMismatch
    case missingCode
    case tokenExchangeFailed(String)

    var errorDescription: String? {
        switch self {
        case .discoveryFailed(let detail):
            return "Could not load QuantID discovery: \(detail)"
        case .invalidAuthorizationURL:
            return "QuantID authorization URL is invalid."
        case .userCancelled:
            return "Sign-in was cancelled."
        case .stateMismatch:
            return "Sign-in state did not match. Please try again."
        case .nonceMismatch:
            return "Sign-in nonce did not match. Please try again."
        case .missingCode:
            return "QuantID did not return an authorization code."
        case .tokenExchangeFailed(let detail):
            return "QuantID token exchange failed: \(detail)"
        }
    }
}
