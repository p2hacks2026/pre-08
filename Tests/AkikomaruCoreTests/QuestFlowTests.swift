import Foundation
import XCTest
@testable import AkikomaruCore

final class QuestFlowTests: XCTestCase {
    private let a = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let b = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let c = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!

    func testSmallerCandidateWinsAndCommitLocksRound() {
        XCTAssertEqual(HostElection.host(among: [c, b, a]), a)
        XCTAssertTrue(QuestFlow.candidate(b, replaces: c, committed: false))
        XCTAssertTrue(QuestFlow.candidate(a, replaces: b, committed: false))
        XCTAssertFalse(QuestFlow.candidate(b, replaces: a, committed: false))
        XCTAssertFalse(QuestFlow.candidate(a, replaces: b, committed: true))
    }

    func testFinalLineupUsesOnlyKnownAcknowledgements() {
        XCTAssertNil(QuestFlow.confirmedParticipants(host: a, candidates: [b], acknowledgements: [c]))
        XCTAssertEqual(QuestFlow.confirmedParticipants(host: a, candidates: [b, c], acknowledgements: [b]), [a, b])
    }

    func testManualStartIgnoresInterleavedStartFromAnotherCandidate() {
        XCTAssertTrue(QuestFlow.acceptsManualStart(from: a, yieldedTo: nil, announcingAs: c, committed: false))
        XCTAssertFalse(QuestFlow.acceptsManualStart(from: b, yieldedTo: a, announcingAs: nil, committed: false))
        XCTAssertTrue(QuestFlow.acceptsManualStart(from: a, yieldedTo: a, announcingAs: nil, committed: false))
        XCTAssertFalse(QuestFlow.acceptsManualStart(from: a, yieldedTo: nil, announcingAs: nil, committed: true))
    }

    func testAckAndStartReceiptBoundaries() {
        let deadline = Date(timeIntervalSince1970: 0)
        XCTAssertTrue(QuestFlow.acceptsAck(now: deadline.addingTimeInterval(9.99), deadline: deadline))
        XCTAssertFalse(QuestFlow.acceptsAck(now: deadline.addingTimeInterval(10), deadline: deadline))
        XCTAssertFalse(QuestFlow.cancelled(now: deadline.addingTimeInterval(19.99), deadline: deadline, committed: false))
        XCTAssertTrue(QuestFlow.cancelled(now: deadline.addingTimeInterval(20), deadline: deadline, committed: false))
        XCTAssertFalse(QuestFlow.cancelled(now: deadline.addingTimeInterval(20), deadline: deadline, committed: true))
        XCTAssertNotEqual(QuestFlow.roundID(slot: "slot", host: a), QuestFlow.roundID(slot: "slot", host: b))
        XCTAssertEqual(Scoring.participationAward().total, 1)
    }

    func testNextSlotAndRoundIdentifierUseJST() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-07T09:00:01Z"))
        let next = Schedule.next(from: now)
        XCTAssertEqual(QuestFlow.slotID(next.startAt), "20261208-091000")
        XCTAssertEqual(next.startAt.timeIntervalSince(next.deadlineAt), Rules.entryLeadTime)
    }

    func testFirstEndingWinsEvenWhenAnOutcomeIsOpen() {
        XCTAssertEqual(QuestFlow.ending(.ended(.noPair), current: nil, showingOutcome: false), .ended(.noPair))
        XCTAssertEqual(QuestFlow.ending(.ended(.livesOut), current: nil, showingOutcome: true), .deferUntilAcknowledged)
        XCTAssertEqual(QuestFlow.ending(.ended(.left), current: nil, showingOutcome: false), .result)
        XCTAssertEqual(QuestFlow.ending(.completed, current: nil, showingOutcome: true), .completion)
        XCTAssertEqual(QuestFlow.ending(.ended(.left), current: .completed, showingOutcome: true), .ignore)
        XCTAssertEqual(QuestFlow.ending(.completed, current: .ended(.left), showingOutcome: false), .ignore)
    }

    func testGraceUsesFirstMissingTimeAndExpiresAtSixtySeconds() {
        XCTAssertFalse(QuestFlow.expired(since: nil, now: 100))
        XCTAssertFalse(QuestFlow.expired(since: 10, now: 69.99))
        XCTAssertTrue(QuestFlow.expired(since: 10, now: 70))
    }

    func testStartingDeparturesAreAppliedTogetherAfterCasting() throws {
        var rng = SystemRandomNumberGenerator()
        let lineup = [Participant(id: a, nickname: Rules.demoBarName),
                      Participant(id: b, nickname: Rules.demoDotName), Participant(id: c, nickname: "C")]
        var engine = try GameEngine(participants: lineup, kind: .manual, startedAt: Date(), isDemo: true, rng: &rng)
        let update = engine.applyStartingDepartures([a, b])
        XCTAssertEqual(update.remainingPlayers, 0)
        XCTAssertEqual(engine.players[a]?.finishReason, .ended(.left))
        XCTAssertEqual(engine.players[b]?.finishReason, .ended(.left))
        XCTAssertEqual(engine.players[c]?.finishReason, .ended(.lastOne))
        XCTAssertEqual(engine.players[b]?.points.total, 0)
        XCTAssertEqual(engine.players[c]?.points.total, Rules.realtime.ending)
    }

    func testLineupJSONContainsOnlyPublicMemberFields() throws {
        let lineup = PeerMessage.Lineup(kind: .realtime, host: a,
                                        candidates: [.init(id: a, nickname: "A"), .init(id: b, nickname: "B")])
        let message = PeerMessage(sessionID: "slot", body: .lineup(lineup))
        let data = try JSONEncoder().encode(message)
        XCTAssertEqual(try JSONDecoder().decode(PeerMessage.self, from: data), message)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let body = try XCTUnwrap(json["body"] as? [String: Any])
        let envelope = try XCTUnwrap(body["lineup"] as? [String: Any])
        let payload = try XCTUnwrap(envelope["_0"] as? [String: Any])
        let members = try XCTUnwrap(payload["candidates"] as? [[String: Any]])
        XCTAssertEqual(members.map { Set($0.keys) }, [Set(["id", "nickname"]), Set(["id", "nickname"])])
    }
}
