import Foundation
import XCTest
@testable import Quanty

final class PKCETests: XCTestCase {
    /// RFC 7636 Appendix B test vector.
    func testS256KnownVector() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let challenge = PKCE.challenge(for: verifier)
        XCTAssertEqual(challenge, "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        XCTAssertEqual(PKCE.method, "S256")
    }

    func testGeneratedVerifierAndChallengeLengthAndCharset() {
        let pair = PKCE.generatePair()
        XCTAssertGreaterThanOrEqual(pair.verifier.count, 43)
        XCTAssertLessThanOrEqual(pair.verifier.count, 128)
        XCTAssertEqual(pair.challenge, PKCE.challenge(for: pair.verifier))
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        XCTAssertTrue(pair.verifier.unicodeScalars.allSatisfy { allowed.contains($0) })

        let challengeAllowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        XCTAssertTrue(pair.challenge.unicodeScalars.allSatisfy { challengeAllowed.contains($0) })
        XCTAssertFalse(pair.challenge.contains("="))
        XCTAssertFalse(pair.challenge.contains("+"))
        XCTAssertFalse(pair.challenge.contains("/"))
    }

    func testBase64URLRoundTrip() {
        let original = Data([0xFB, 0xFF, 0xFE, 0x00, 0x01, 0x02, 0x7F])
        let encoded = PKCE.base64URLEncoded(original)
        XCTAssertFalse(encoded.contains("+"))
        XCTAssertFalse(encoded.contains("/"))
        XCTAssertFalse(encoded.contains("="))
        XCTAssertEqual(PKCE.base64URLDecoded(encoded), original)
    }

    func testJWTClaimsDecoding() {
        let header = PKCE.base64URLEncoded(Data("{\"alg\":\"none\"}".utf8))
        let payload = PKCE.base64URLEncoded(Data("{\"sub\":\"user-1\",\"nonce\":\"n-123\",\"email\":\"a@quantrinity.in\"}".utf8))
        let token = "\(header).\(payload).sig"
        let claims = JWTClaims.decodePayload(token)
        XCTAssertEqual(claims["sub"] as? String, "user-1")
        XCTAssertEqual(claims["nonce"] as? String, "n-123")
        XCTAssertEqual(claims["email"] as? String, "a@quantrinity.in")
        XCTAssertTrue(JWTClaims.decodePayload("garbage").isEmpty)
    }
}
