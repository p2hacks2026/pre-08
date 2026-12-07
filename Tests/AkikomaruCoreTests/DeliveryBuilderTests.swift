import Foundation
import XCTest
@testable import AkikomaruCore

final class DeliveryBuilderTests: XCTestCase {
    func testDeliversOnlyOwnOutcomeAndEndsAfterResolution() throws {
        let participants = (0..<7).map { Participant(nickname: "Player \($0)") }
        let start = Date()
        var rng = SystemRandomNumberGenerator()
        var engine = try GameEngine(participants: participants, kind: .manual, startedAt: start, rng: &rng)
        let bars = engine.players.filter { $0.value.role == .bar }.map(\.key)
        let player = try XCTUnwrap(bars.first)
        let question = try XCTUnwrap(engine.players.first { $0.value.role == .question }?.key)
        let bystander = try XCTUnwrap(engine.players.first { $0.value.role == .dot }?.key)
        for other in bars.dropFirst() {
            engine.process(.touch(player, other, matchedAt: start))
        }
        let previousRemaining = engine.remainingPlayers
        let update = engine.process(.touch(player, question, matchedAt: start))
        let active = engine.players.filter { $0.value.finishReason == nil }.map(\.key)
            .sorted { $0.uuidString < $1.uuidString }
        let deliveries = DeliveryBuilder.build(sessionID: "test", update: update, engine: engine,
                                               previousRemaining: previousRemaining)
        func messages(to id: PlayerID) -> [PeerMessage.Body] {
            deliveries.filter { $0.recipient == id }.map(\.message.body)
        }

        let own = messages(to: player)
        XCTAssertEqual(own.count, 5)
        XCTAssertEqual(Array(own.prefix(2)), [
            .touchResolved(.init(judgmentID: 3, outcome: .touchedQuestion(livesLeft: 0),
                                 pointsAdded: 1, points: 1, lives: 0, isFinished: true)),
            .playerEnded(reason: .livesOut, pointsAdded: 5, points: 6)
        ])
        XCTAssertEqual(messages(to: question), [
            .touchResolved(.init(judgmentID: 3, outcome: .gainedAsQuestion(added: 5, total: 5, cap: 50),
                                 pointsAdded: 5, points: 5, lives: nil, isFinished: false)),
            .remainingPlayers(6), .activePlayers(active)
        ])
        XCTAssertEqual(messages(to: bystander), [.remainingPlayers(6), .activePlayers(active)])
        // プレイ中の一覧には終わった本人が入らない。
        XCTAssertFalse(active.contains(player))
        XCTAssertEqual(active.count, 6)

        guard case let .playerResult(result)? = own.dropFirst(2).first else {
            return XCTFail("Missing personal result")
        }
        XCTAssertEqual(result.role, .bar)
        XCTAssertEqual(result.total, 6)
        for delivery in deliveries {
            let data = try JSONEncoder().encode(delivery.message)
            XCTAssertEqual(try JSONDecoder().decode(PeerMessage.self, from: data), delivery.message)
            if case .touchResolved = delivery.message.body {
                let json = String(decoding: data, as: UTF8.self)
                XCTAssertFalse(json.contains("\"role\""))
                XCTAssertFalse(json.contains(question.uuidString))
                XCTAssertFalse(json.contains(player.uuidString))
            }
        }
    }

    func testCompletedPairReceivesMatchingOutcomeAndOwnResults() throws {
        let participants = [Participant(nickname: "A", startingXP: 25), Participant(nickname: "B", startingXP: 25)]
        let start = Date()
        var rng = SystemRandomNumberGenerator()
        var engine = try GameEngine(participants: participants, kind: .manual, startedAt: start, rng: &rng)
        let update = engine.process(.touch(participants[0].id, participants[1].id, matchedAt: start))
        let deliveries = DeliveryBuilder.build(sessionID: "test", update: update, engine: engine,
                                               previousRemaining: participants.count)
        for participant in participants {
            let messages = deliveries.filter { $0.recipient == participant.id }.map(\.message.body)
            guard messages.count == 4, case let .playerResult(result) = messages[1] else {
                return XCTFail("Missing personal result")
            }
            XCTAssertEqual(messages[0], .touchResolved(.init(
                judgmentID: 1, outcome: .completed(base: 10, commonBonus: 0, reunionBonus: 0),
                pointsAdded: 10, points: 10, lives: 3, isFinished: true
            )))
            XCTAssertEqual(result.role, engine.players[participant.id]?.role)
            XCTAssertEqual(result.total, 10)
            XCTAssertEqual([result.xpBefore, result.xpAfter, result.levelBefore, result.levelAfter], [25, 35, 1, 2])
            XCTAssertEqual(messages[2], .remainingPlayers(0))
            XCTAssertEqual(messages[3], .activePlayers([]))
        }
    }

    func testHostElectionPrefersTheSmallestID() throws {
        let small = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let large = try XCTUnwrap(UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000001"))
        XCTAssertTrue(HostElection.isPreferred(small, over: large))
        XCTAssertFalse(HostElection.isPreferred(large, over: small))
        XCTAssertEqual(HostElection.host(among: [large, small]), small)
        // 同時に押した2台: 大きいIDの端末は小さいIDの予告を受けて開始をやめ、小さいIDの端末は続ける。
        XCTAssertTrue(HostElection.shouldYield(large, to: [small]))
        XCTAssertFalse(HostElection.shouldYield(small, to: [large]))
        XCTAssertFalse(HostElection.shouldYield(small, to: []))
    }

    func testStartAndLineupCarryOnlyIDAndNickname() throws {
        let member = PeerMessage.Member(id: UUID(), nickname: "A")
        let start = PeerMessage(sessionID: "s", body: .start(.init(
            participants: [member], startingXP: 25, secondsUntilStart: 0, duration: 600, floor: 1,
            hasTimeBonus: false, isQuestion: false, lives: 3
        )))
        let json = String(decoding: try JSONEncoder().encode(start), as: UTF8.self)
        XCTAssertFalse(json.contains("profile"))
        XCTAssertEqual(json.components(separatedBy: "startingXP").count - 1, 1)
    }
}
