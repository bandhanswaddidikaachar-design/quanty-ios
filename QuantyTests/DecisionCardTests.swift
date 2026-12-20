import Foundation
import XCTest
@testable import Quanty

final class DecisionCardTests: XCTestCase {
    func testDecodesCanonicalApprovalPayload() throws {
        let json = """
        {
          "id": "apr_123",
          "title": "Create pull request in quantgit/quanty-ios",
          "summary": "QuantCode wants to open a PR with 4 changed files.",
          "action_type": "quantcode.pr.create",
          "plugin": "quantcode-bridge",
          "risk": "high",
          "status": "pending",
          "created_at": "2026-12-20T08:00:00Z",
          "expires_at": "2026-12-20T09:00:00Z",
          "target": "quantgit/quanty-ios#42",
          "evidence": [
            "xcodebuild test: 6 tests passed",
            {"label": "Diff", "value": "+184 -12 across 4 files", "url": "https://quantgit.example/pr/42"}
          ]
        }
        """.data(using: .utf8)!

        let card = try JSONDecoder().decode(DecisionCard.self, from: json)
        XCTAssertEqual(card.id, "apr_123")
        XCTAssertEqual(card.title, "Create pull request in quantgit/quanty-ios")
        XCTAssertEqual(card.actionKind, "quantcode.pr.create")
        XCTAssertEqual(card.source, "quantcode-bridge")
        XCTAssertEqual(card.risk, .high)
        XCTAssertEqual(card.target, "quantgit/quanty-ios#42")
        XCTAssertEqual(card.evidence.count, 2)
        XCTAssertEqual(card.evidence[0].label, "xcodebuild test: 6 tests passed")
        XCTAssertNil(card.evidence[0].detail)
        XCTAssertEqual(card.evidence[1].label, "Diff")
        XCTAssertEqual(card.evidence[1].detail, "+184 -12 across 4 files")
        XCTAssertEqual(card.evidence[1].url, "https://quantgit.example/pr/42")
    }

    func testDecodesAlternateFieldNamesAndRiskNumbers() throws {
        let json = """
        {
          "approval_id": "ff-77",
          "action_summary": "FreeFall wants to send 2 emails",
          "description": "Guide mode step 3 of 5",
          "source": "freefall-bridge",
          "severity": 2,
          "proof": "Dry-run completed with 0 errors",
          "state": "open"
        }
        """.data(using: .utf8)!

        let card = try JSONDecoder().decode(DecisionCard.self, from: json)
        XCTAssertEqual(card.id, "ff-77")
        XCTAssertEqual(card.title, "FreeFall wants to send 2 emails")
        XCTAssertEqual(card.summary, "Guide mode step 3 of 5")
        XCTAssertEqual(card.source, "freefall-bridge")
        XCTAssertEqual(card.risk, .high)
        XCTAssertEqual(card.evidence.count, 1)
        XCTAssertEqual(card.evidence[0].detail, "Dry-run completed with 0 errors")
        XCTAssertEqual(card.status, "open")
    }

    func testRiskLevelMappingAndOrdering() {
        XCTAssertEqual(RiskLevel(anyValue: "low"), .low)
        XCTAssertEqual(RiskLevel(anyValue: "MEDIUM"), .medium)
        XCTAssertEqual(RiskLevel(anyValue: "critical"), .critical)
        XCTAssertEqual(RiskLevel(anyValue: "something-new"), .unknown)
        XCTAssertEqual(RiskLevel(anyValue: nil, number: 3), .critical)
        XCTAssertGreaterThan(RiskLevel.critical.sortWeight, RiskLevel.low.sortWeight)
    }

    func testParseDecisionCardsFromEnvelopeAndRoutesSource() throws {
        let json = """
        {
          "ok": true,
          "approvals": [
            {"id": "a1", "title": "Approve send", "risk": "medium"},
            {"approval_id": "a2", "action_summary": "Approve PR", "risk_level": "low"}
          ]
        }
        """.data(using: .utf8)!

        let cards = try QuantyAPI.parseDecisionCards(from: json, defaultSource: "quantos-ecosystem")
        XCTAssertEqual(cards.count, 2)
        XCTAssertEqual(cards[0].source, "quantos-ecosystem")
        XCTAssertEqual(cards[1].id, "a2")
        XCTAssertEqual(cards[1].source, "quantos-ecosystem")
    }

    func testDecisionCardRoundTripEncoding() throws {
        let card = DecisionCard(
            id: "c1",
            title: "Approve",
            summary: "Summary",
            actionKind: "mail.send",
            source: "quantos-ecosystem",
            risk: .medium,
            evidence: [EvidenceItem(label: "Recipients", detail: "2", url: nil)],
            status: "pending",
            createdAt: "2026-12-20T08:00:00Z",
            expiresAt: nil,
            target: "outbox",
            steerPrompt: nil
        )
        let data = try JSONEncoder().encode(card)
        let decoded = try JSONDecoder().decode(DecisionCard.self, from: data)
        XCTAssertEqual(decoded, card)
    }
}

final class ApprovalTicketTests: XCTestCase {
    private func makeTicket(version: String = "ff1", payload: [String: Any], signature: String = "0123456789abcdef") -> String {
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return "\(version).\(PKCE.base64URLEncoded(data)).\(signature)"
    }

    func testParsesSignedTicketEnvelope() {
        let compact = makeTicket(payload: [
            "ticket_id": "tkt_abc",
            "run_id": "run_42",
            "action": "mail.send",
            "iat": 1_766_000_000,
            "exp": 1_766_000_300,
            "tenant": "tenant_quantrinity"
        ])
        let ticket = ApprovalTicket.parse(compact)
        XCTAssertNotNil(ticket)
        XCTAssertEqual(ticket?.version, "ff1")
        XCTAssertEqual(ticket?.ticketID, "tkt_abc")
        XCTAssertEqual(ticket?.runID, "run_42")
        XCTAssertEqual(ticket?.action, "mail.send")
        XCTAssertEqual(ticket?.issuedAt, 1_766_000_000)
        XCTAssertEqual(ticket?.expiresAt, 1_766_000_300)
        XCTAssertEqual(ticket?.tenant, "tenant_quantrinity")
        XCTAssertEqual(ticket?.signature, "0123456789abcdef")
    }

    func testRejectsMalformedTickets() {
        XCTAssertNil(ApprovalTicket.parse("not-a-ticket"))
        XCTAssertNil(ApprovalTicket.parse("ff1.only-two-parts"))
        XCTAssertNil(ApprovalTicket.parse("ff1.!!!not-base64!!!.0123456789abcdef"))
        XCTAssertNil(ApprovalTicket.parse("ff1.\(PKCE.base64URLEncoded(Data("{\"a\":1}".utf8))).short"))
        XCTAssertNil(ApprovalTicket.parse("ff 1.\(PKCE.base64URLEncoded(Data("{\"a\":1}".utf8))).0123456789abcdef"))
    }
}
