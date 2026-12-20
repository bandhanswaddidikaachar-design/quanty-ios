import Foundation
import XCTest
@testable import Quanty

final class DeepLinkTests: XCTestCase {
    func testParsesAuthCallback() throws {
        let url = try XCTUnwrap(URL(string: "quanty://auth/callback?code=abc123&state=state-xyz"))
        XCTAssertEqual(
            QuantyDeepLink.parse(url),
            .authCallback(code: "abc123", state: "state-xyz", error: nil, errorDescription: nil)
        )
    }

    func testParsesAuthError() throws {
        let url = try XCTUnwrap(URL(string: "quanty://auth/callback?error=access_denied&error_description=User%20denied"))
        let parsed = QuantyDeepLink.parse(url)
        XCTAssertEqual(
            parsed,
            .authCallback(code: "", state: nil, error: "access_denied", errorDescription: "User denied")
        )
    }

    func testParsesPairLink() throws {
        let url = try XCTUnwrap(URL(string: "quanty://pair?code=PAIR-42&device_id=ios-1&token=tok%2B1"))
        XCTAssertEqual(
            QuantyDeepLink.parse(url),
            .pair(code: "PAIR-42", deviceId: "ios-1", token: "tok+1", baseURL: nil)
        )
    }

    func testRejectsForeignSchemesAndUnknownHosts() throws {
        XCTAssertNil(QuantyDeepLink.parse(try XCTUnwrap(URL(string: "https://quanty.quantrinity.in/auth/callback?code=a"))))
        XCTAssertNil(QuantyDeepLink.parse(try XCTUnwrap(URL(string: "quanty://unknown?code=a"))))
        XCTAssertNil(QuantyDeepLink.parse(try XCTUnwrap(URL(string: "quanty://pair"))))
    }

    func testParsesOpenRoute() throws {
        XCTAssertEqual(
            QuantyDeepLink.parse(try XCTUnwrap(URL(string: "quanty://open/decisions"))),
            .open(path: "/decisions")
        )
    }

    func testPairingPayloadParsesJSONAndBareCode() throws {
        let json = #"{"code":"QR-9","device_id":"ios-9","token":"secret-token","base_url":"https://quanty.quantrinity.in"}"#
        let parsed = try XCTUnwrap(PairingPayload.parse(raw: json))
        XCTAssertEqual(parsed.code, "QR-9")
        XCTAssertEqual(parsed.deviceId, "ios-9")
        XCTAssertEqual(parsed.token, "secret-token")
        XCTAssertEqual(parsed.baseURL, "https://quanty.quantrinity.in")

        let bare = try XCTUnwrap(PairingPayload.parse(raw: "ABCD-1234"))
        XCTAssertEqual(bare.code, "ABCD-1234")
        XCTAssertNil(bare.token)

        XCTAssertNil(PairingPayload.parse(raw: ""))
        XCTAssertNil(PairingPayload.parse(raw: "has spaces in it"))
        XCTAssertNil(PairingPayload.parse(raw: "quanty://pair"))
    }
}
