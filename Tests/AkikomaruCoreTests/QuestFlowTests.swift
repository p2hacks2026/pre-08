import Foundation
import XCTest
@testable import AkikomaruCore

final class QuestFlowTests: XCTestCase {
    private let a = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let b = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let c = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!

    func testHelloKeepsSentProfileUntilRoundEnds() {
        let sent = ["タグ:ゲーム": "1"]
        let saved = ["タグ:映画": "1"]
        XCTAssertEqual(QuestFlow.profileForHello(sentProfile: sent, inRound: true) { saved }, sent)
        XCTAssertEqual(QuestFlow.profileForHello(sentProfile: sent, inRound: false) { saved }, saved)
    }

    func testHelloLoadsProfileOnlyIfNoProfileWasSentDuringRound() {
        let saved = ["タグ:映画": "1"]
        XCTAssertEqual(QuestFlow.profileForHello(sentProfile: nil, inRound: true) { saved }, saved)
        XCTAssertEqual(QuestFlow.profileForHello(sentProfile: [:], inRound: true) { saved }, [:])
    }

    func testHostElectionPrefersSmallerID() {
        XCTAssertEqual(HostElection.host(among: [c, b, a]), a)
    }

    func testFinalLineupUsesOnlyKnownAcknowledgements() {
        XCTAssertNil(QuestFlow.confirmedParticipants(host: a, candidates: [b], acknowledgements: [c]))
        XCTAssertEqual(QuestFlow.confirmedParticipants(host: a, candidates: [b, c], acknowledgements: [b]), [a, b])
    }

    // C は B に lineupAck を返したあと、より小さい A の lineup を受けたら B に取り消しを送り、B の一覧から外れる。
    func testSwitchingCandidateWithdrawsFromFormerHost() {
        var choice = LineupChoice(own: c)
        var hostB = HostLineup(session: "b", candidates: [a, c])
        let first = choice.receiveLineup(host: b, session: "b")
        XCTAssertEqual(first, [.acknowledge(.init(host: b, session: "b"))])
        hostB.acknowledge(c, startingXP: 30)
        let second = choice.receiveLineup(host: a, session: "a")
        XCTAssertEqual(second, [.withdraw(.init(host: b, session: "b")), .acknowledge(.init(host: a, session: "a"))])
        hostB.withdraw(c)
        XCTAssertNil(hostB.confirmed(host: b))
        // 大きいIDの候補には戻らない。B の start は受け取らず、取り消しを返す。
        XCTAssertEqual(choice.receiveLineup(host: b, session: "b"), [])
        let start = choice.receiveStart(host: b, session: "b")
        XCTAssertFalse(start.accepted)
        XCTAssertEqual(start.actions, [.withdraw(.init(host: b, session: "b"))])
        XCTAssertTrue(choice.receiveStart(host: a, session: "a").accepted)
        // 開始後は乗り換えない。
        XCTAssertEqual(choice.hear(UUID(uuidString: "00000000-0000-0000-0000-000000000000")!), [])
    }

    // 3台 A<B<C の手動同時押し。B の start が A の予告より先に C に届く場合: B と C の1つの回になり、A は開始できない。
    func testThreeManualPressesWhenStartArrivesFirst() {
        var choiceA = LineupChoice(own: a), choiceB = LineupChoice(own: b), choiceC = LineupChoice(own: c)
        _ = choiceA.hear(a)
        _ = choiceB.hear(b)
        _ = choiceC.hear(b)                                   // B の予告が C に届く
        var hostB = HostLineup(session: "b", candidates: [a, c])
        if choiceC.receiveLineup(host: b, session: "b").contains(.acknowledge(.init(host: b, session: "b"))) {
            hostB.acknowledge(c, startingXP: 0)
        }
        XCTAssertEqual(choiceA.receiveLineup(host: b, session: "b"), [])   // A は自分のほうが小さいので返さない
        let roundB = hostB.confirmed(host: b)
        XCTAssertEqual(roundB, [b, c])
        choiceB.commitAsHost(session: "b")
        XCTAssertTrue(choiceC.receiveStart(host: b, session: "b").accepted)
        // そのあと A の予告と lineup が届いても、B と C は動かない。
        XCTAssertEqual(choiceB.hear(a), [])
        XCTAssertEqual(choiceC.hear(a), [])
        var hostA = HostLineup(session: "a", candidates: [b, c])
        for (player, actions) in [(b, choiceB.receiveLineup(host: a, session: "a")),
                                  (c, choiceC.receiveLineup(host: a, session: "a"))]
            where actions.contains(.acknowledge(.init(host: a, session: "a"))) {
            hostA.acknowledge(player, startingXP: 0)
        }
        XCTAssertNil(hostA.confirmed(host: a))
        XCTAssertTrue(choiceA.isOwnCandidate)
    }

    // A の予告が B の start より先に届く場合: B は自分の lineup を取り消し、A・B・C の1つの回になる。
    func testThreeManualPressesWhenSmallerAnnouncementArrivesFirst() {
        var choiceA = LineupChoice(own: a), choiceB = LineupChoice(own: b), choiceC = LineupChoice(own: c)
        _ = choiceA.hear(a)
        _ = choiceB.hear(b)
        _ = choiceC.hear(b)
        var hostB = HostLineup(session: "b", candidates: [a, c])
        if !choiceC.receiveLineup(host: b, session: "b").isEmpty { hostB.acknowledge(c, startingXP: 0) }
        // A の予告が C に届く: C は B に取り消しを送る。
        XCTAssertEqual(choiceC.hear(a), [.withdraw(.init(host: b, session: "b"))])
        hostB.withdraw(c)
        // A の予告が B に届く: B は候補でなくなり、lineup を取り消して A を知らせる。
        _ = choiceB.hear(a)
        XCTAssertFalse(choiceB.isOwnCandidate)
        XCTAssertEqual(choiceC.receiveCancel(from: b, preferred: a), [])
        XCTAssertNil(hostB.confirmed(host: b))
        var hostA = HostLineup(session: "a", candidates: [b, c])
        for (player, actions) in [(b, choiceB.receiveLineup(host: a, session: "a")),
                                  (c, choiceC.receiveLineup(host: a, session: "a"))] {
            XCTAssertEqual(actions, [.acknowledge(.init(host: a, session: "a"))])
            hostA.acknowledge(player, startingXP: 0)
        }
        XCTAssertEqual(hostA.confirmed(host: a), [a, b, c])
        choiceA.commitAsHost(session: "a")
        XCTAssertTrue(choiceB.receiveStart(host: a, session: "a").accepted)
        XCTAssertTrue(choiceC.receiveStart(host: a, session: "a").accepted)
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

    // S07 を開いたまま仮の時間切れになっても、閉じる前に届いた親機の確定（left）で置き換える。
    func testProvisionalEndingIsReplacedWhileOutcomeIsOpen() {
        XCTAssertEqual(QuestFlow.ending(.ended(.left), current: .ended(.timeUp), currentIsProvisional: true,
                                        showingOutcome: true), .deferUntilAcknowledged)
        XCTAssertEqual(QuestFlow.ending(.ended(.left), current: .ended(.timeUp), currentIsProvisional: true,
                                        showingOutcome: false), .ignore)
        XCTAssertEqual(QuestFlow.ending(.ended(.left), current: .ended(.timeUp), currentIsProvisional: false,
                                        showingOutcome: true), .ignore)
    }

    func testProvisionalBreakdownKeepsReceivedKinds() {
        var received = PointBreakdown()
        QuestFlow.accumulate(&received, outcome: .completed(base: 10, commonBonus: 5, reunionBonus: 0), pointsAdded: 15)
        QuestFlow.accumulate(&received, outcome: .touchedQuestion(livesLeft: 2), pointsAdded: 1)
        XCTAssertEqual(received, PointBreakdown(base: 11, commonBonus: 5))
        var question = PointBreakdown()
        QuestFlow.accumulate(&question, outcome: .gainedAsQuestion(added: 5, total: 5, cap: 50), pointsAdded: 5)
        XCTAssertEqual(question, PointBreakdown(question: 5))

        let open = QuestFlow.provisionalBreakdown(received: question, ended: false, timeBonus: false)
        XCTAssertEqual(open, PointBreakdown(base: Rules.realtime.ending, question: 5))
        let ended = QuestFlow.provisionalBreakdown(received: received, ended: true, timeBonus: true)
        XCTAssertEqual(ended.base, 11)
        XCTAssertEqual(ended.commonBonus, 5)
        XCTAssertEqual(ended.total, 24)   // (11 + 5) × 1.5
    }

    // hello はつながっている全員に届くので、XP やレベルを入れない。開始XPは lineupAck で親機にだけ送る。
    func testHelloCarriesNoExperienceAndAckCarriesStartingXP() throws {
        let hello = PeerMessage.Hello(id: a, nickname: "A", joinedSlot: "20261207-091000", profile: [:], priorCompletions: [:])
        let data = try JSONEncoder().encode(PeerMessage(sessionID: PeerMessage.lobbyID, body: .hello(hello)))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let body = try XCTUnwrap(json["body"] as? [String: Any])
        let envelope = try XCTUnwrap(body["hello"] as? [String: Any])
        let payload = try XCTUnwrap(envelope["_0"] as? [String: Any])
        XCTAssertEqual(Set(payload.keys), ["id", "nickname", "joinedSlot", "profile", "priorCompletions"])

        let ack = PeerMessage(sessionID: "a", body: .lineupAck(startingXP: 42))
        XCTAssertEqual(try JSONDecoder().decode(PeerMessage.self, from: JSONEncoder().encode(ack)), ack)
    }

    // リアルタイムでは、締切の処理より先に届いた lineup に答えず、見えているいちばん小さいIDの親機にだけ返す。
    func testRealtimeLineupWaitsForDeadlineAndSmallestVisibleHost() {
        var choice = LineupChoice(own: c)
        choice.awaitDeadline()
        XCTAssertEqual(choice.receiveLineup(host: b, session: "b"), [])
        XCTAssertEqual(choice.settle(smallestVisible: a), [])
        XCTAssertEqual(choice.waitingFor, a)
        XCTAssertFalse(choice.receiveStart(host: b, session: "b").accepted)
        XCTAssertEqual(choice.receiveLineup(host: a, session: "a"), [.acknowledge(.init(host: a, session: "a"))])

        var alone = LineupChoice(own: c)
        alone.awaitDeadline()
        XCTAssertEqual(alone.receiveLineup(host: b, session: "b"), [])
        XCTAssertEqual(alone.settle(smallestVisible: b), [.acknowledge(.init(host: b, session: "b"))])
    }
}
