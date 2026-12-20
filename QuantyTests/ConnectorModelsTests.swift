import Foundation
import XCTest
@testable import Quanty

final class ConnectorModelsTests: XCTestCase {
    func testParsesPendingEnvelopeWithNestedPayload() throws {
        let json = """
        {
          "requests": [
            {
              "request_id": "req-1",
              "type": "calendar.list",
              "payload": {"start": "2026-12-20T00:00:00Z", "limit": 5}
            },
            {
              "id": "req-2",
              "command": "alarm.schedule",
              "title": "Tea",
              "seconds": 180
            }
          ]
        }
        """.data(using: .utf8)!

        let requests = try XCTUnwrap(ConnectorRequest.parseList(from: json))
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].id, "req-1")
        XCTAssertEqual(requests[0].normalizedType, "calendar_list")
        XCTAssertEqual(requests[0].int("limit"), 5)
        XCTAssertEqual(requests[0].string("start"), "2026-12-20T00:00:00Z")
        XCTAssertEqual(requests[1].id, "req-2")
        XCTAssertEqual(requests[1].normalizedType, "alarm_schedule")
        XCTAssertEqual(requests[1].string("title"), "Tea")
        XCTAssertEqual(requests[1].double("seconds"), 180)
    }

    func testParsesPairingCodeResponse() throws {
        let json = """
        {"ok": true, "pairing": {"code": "K7Q2-9Z", "expires_at": "2026-12-20T10:00:00Z"}}
        """.data(using: .utf8)!
        let info = try XCTUnwrap(MobileConnectorService.parsePairingCode(from: json))
        XCTAssertEqual(info.code, "K7Q2-9Z")
        XCTAssertEqual(info.expiresAt, "2026-12-20T10:00:00Z")
    }

    func testParsesConnectionsAndRoutines() throws {
        let connectionsJSON = """
        {
          "connections": [
            {"id": "quantmail", "name": "quantmail", "status": "connected", "detail": "2 scopes granted", "url": "https://quantmail.in"},
            {"app": "quantgit", "connected": false}
          ]
        }
        """.data(using: .utf8)!
        let connections = try XCTUnwrap(EcosystemConnection.parseList(from: connectionsJSON))
        XCTAssertEqual(connections.count, 2)
        XCTAssertEqual(connections[0].name, "QuantMail")
        XCTAssertTrue(connections[0].isHealthy)
        XCTAssertEqual(connections[1].name, "QuantGit & QuantCode")
        XCTAssertTrue(connections[1].isDisconnected)

        let routinesJSON = """
        {"jobs": [{"id": "job-1", "name": "Morning briefing", "schedule": "0 7 * * *", "last_status": "success", "next_run_at": "2026-12-21T07:00:00Z", "enabled": true}]}
        """.data(using: .utf8)!
        let routines = try XCTUnwrap(RoutineJob.parseList(from: routinesJSON))
        XCTAssertEqual(routines.count, 1)
        XCTAssertEqual(routines[0].name, "Morning briefing")
        XCTAssertEqual(routines[0].status, "success")
        XCTAssertTrue(routines[0].enabled)
    }

    func testParsesFreeFallRuns() throws {
        let json = """
        {"runs": [{"run_id": "run-1", "status": "running", "mode": "guide", "title": "Triage inbox"}]}
        """.data(using: .utf8)!
        let runs = try XCTUnwrap(FreeFallRun.parseList(from: json))
        XCTAssertEqual(runs.count, 1)
        XCTAssertEqual(runs[0].id, "run-1")
        XCTAssertTrue(runs[0].isActive)
    }

    func testServiceDateParsing() {
        XCTAssertNotNil(ServiceDates.parseISO("2026-12-20T08:00:00Z"))
        XCTAssertNotNil(ServiceDates.parseISO("2026-12-20T08:00:00.250Z"))
        XCTAssertNotNil(ServiceDates.parseISO("2026-12-20 08:00"))
        XCTAssertNil(ServiceDates.parseISO("not a date"))
    }
}
