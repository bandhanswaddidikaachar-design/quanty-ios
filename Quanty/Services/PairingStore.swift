import Foundation

struct PairingCredentials: Codable, Equatable {
    var baseURL: String
    var deviceID: String
    var deviceToken: String
    var deviceName: String
    var pairedAt: Date
}

/// Stores the Quanty Mobile Connector pairing credentials in the Keychain.
final class PairingStore {
    static let shared = PairingStore()

    private let account = "connector.pairing.v1"
    private let lock = NSLock()
    private var cached: PairingCredentials?

    private init() {
        reload()
    }

    func reload() {
        lock.lock()
        defer { lock.unlock() }
        if let data = KeychainStore.load(account: account),
           let decoded = try? JSONDecoder().decode(PairingCredentials.self, from: data) {
            cached = decoded
        } else {
            cached = nil
        }
    }

    var credentials: PairingCredentials? {
        lock.lock()
        defer { lock.unlock() }
        return cached
    }

    var isPaired: Bool {
        guard let credentials else { return false }
        return !credentials.deviceID.isEmpty && !credentials.deviceToken.isEmpty
    }

    func save(_ credentials: PairingCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        lock.lock()
        defer { lock.unlock() }
        try KeychainStore.save(data, account: account)
        cached = credentials
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        KeychainStore.delete(account: account)
        cached = nil
    }

    func connectorBaseURL() -> URL? {
        let base = credentials?.baseURL ?? AppConfig.apiBaseURLString
        guard let root = URL(string: base.isEmpty ? AppConfig.apiBaseURLString : base) else { return nil }
        return AppConfig.endpoint(path: AppConfig.connectorPluginPath, base: root)
    }
}
