import Foundation
import Security
import CryptoKit

/// OAuth 2.0 PKCE (RFC 7636) helpers using S256.
struct PKCEPair: Equatable {
    let verifier: String
    let challenge: String
    let method: String
}

enum PKCE {
    static let method = "S256"

    /// Generates a high-entropy code verifier (43-128 unreserved characters).
    static func generateVerifier() -> String {
        randomURLSafeString(byteCount: 32)
    }

    /// S256 challenge: BASE64URL(SHA256(ASCII(verifier))).
    static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncoded(Data(digest))
    }

    static func generatePair() -> PKCEPair {
        let verifier = generateVerifier()
        return PKCEPair(verifier: verifier, challenge: challenge(for: verifier), method: method)
    }

    static func randomURLSafeString(byteCount: Int = 32) -> String {
        var bytes = [UInt8](repeating: 0, count: max(16, byteCount))
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for index in 0..<bytes.count {
                bytes[index] = UInt8.random(in: 0...255)
            }
        }
        return base64URLEncoded(Data(bytes))
    }

    static func base64URLEncoded(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func base64URLDecoded(_ string: String) -> Data? {
        var value = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = value.count % 4
        if remainder > 0 {
            value += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: value)
    }
}

/// Reads JWT claims without verifying the signature. The app only uses this for
/// nonce / display claims over TLS; the server remains the authority.
enum JWTClaims {
    static func decodePayload(_ token: String) -> [String: Any] {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2,
              let data = PKCE.base64URLDecoded(String(parts[1])),
              let raw = try? JSONSerialization.jsonObject(with: data),
              let dictionary = raw as? [String: Any] else {
            return [:]
        }
        return dictionary
    }
}
