import Foundation
import XCTest
@testable import AkikomaruCore

final class StoreResultSinkTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    func testDemoScriptPersistsEachPlayersResultAndKeepsNormalRankingEmpty() throws {
        let names = [Rules.demoBarName, Rules.demoDotName, "3人目"]
        let stores = names.indices.map { StoreResultSink(directory: directory.appendingPathComponent(String($0))) }
        let players = try zip(stores, names).map { try $0.0.players.loadOrCreate(nickname: $0.1) }
        let participants = players.map { $0.participant() }
        let sessionID = "demo"
        let start = Date()
        var rng = SystemRandomNumberGenerator()
        var engine = try GameEngine(participants: participants, kind: .manual, startedAt: start,
                                    isDemo: true, sessionID: sessionID, rng: &rng)
        _ = engine.process(.touch(players[2].id, players[1].id, matchedAt: start))
        let update = engine.process(.touch(players[0].id, players[1].id, matchedAt: start))
        let deliveries = DeliveryBuilder.build(sessionID: sessionID, update: update,
                                               engine: engine, previousRemaining: players.count)
        var scores: [PeerMessage.SessionResult] = []
        for (index, expected) in [15, 16, 10].enumerated() {
            let player = players[index]
            let store = stores[index]
            let delivery = try XCTUnwrap(deliveries.first {
                guard $0.recipient == player.id, case .playerResult = $0.message.body else { return false }
                return true
            })
            guard case let .playerResult(value) = delivery.message.body else {
                return XCTFail("Missing playerResult")
            }
            let session = Session(id: sessionID, kind: .manual, startedAt: start, floor: engine.floor,
                                  participants: participants, role: value.role, isDemo: true)
            try store.demo.setEnabled(true)
            try store.demo.start(sessionID: sessionID)
            let saved = try store.save(value, session: session, provisional: false)
            XCTAssertEqual(saved.result.total, expected)
            XCTAssertEqual(saved.result.levelBefore, 1)
            XCTAssertEqual(saved.result.levelAfter, 2)
            XCTAssertEqual(saved.contacts.count, index == 1 ? 2 : 1)
            XCTAssertEqual(try store.demo.load().totalXP, [40, 41, 35][index])
            XCTAssertEqual(try store.players.player()?.totalXP, 0)
            XCTAssertTrue(try store.history.entries().isEmpty)
            let score = try XCTUnwrap(store.demo.load().scoreEntries.first)
            scores.append(.init(score: score, role: try XCTUnwrap(value.role)))
        }

        for store in stores {
            let session = try XCTUnwrap(store.demo.load().history.first?.session)
            try store.importResults(scores, session: session)
            XCTAssertEqual(try store.demo.load().scoreEntries.count, players.count)
            try store.ranking.importEntries(scores.map(\.score))
            XCTAssertTrue(try store.ranking.entries().isEmpty)
            XCTAssertTrue(try store.ranking.exchangeEntries().isEmpty)
        }
    }

    func testConfirmedResultReplacesProvisionalAndIsSharedAfterSessionResults() throws {
        let store = StoreResultSink(directory: directory)
        let player = try store.players.loadOrCreate(nickname: Rules.demoBarName)
        let session = Session(id: "round", kind: .realtime, startedAt: Date(),
                              participants: [player.participant()], role: .bar)
        func result(points: Int) -> PeerMessage.Result {
            .init(role: .bar, reason: .ended(.timeUp), breakdown: .init(base: points), total: points,
                  partners: [], xpBefore: 0, xpAfter: points, levelBefore: 1, levelAfter: 1)
        }
        _ = try store.save(result(points: 5), session: session, provisional: true)
        XCTAssertEqual(try store.ranking.exchangeEntries().map(\.points), [5])
        _ = try store.save(result(points: 15), session: session, provisional: false)
        _ = try store.save(result(points: 15), session: session, provisional: false)
        XCTAssertEqual(try store.history.entries().count, 1)
        XCTAssertEqual(try store.players.player()?.totalXP, 15)
        XCTAssertEqual(try store.ranking.entries().map(\.points), [15])
        XCTAssertTrue(try store.ranking.exchangeEntries().isEmpty)
        let confirmed = try XCTUnwrap(store.ranking.entries().first)
        try store.importResults([.init(score: confirmed, role: .bar)], session: session)
        XCTAssertEqual(try store.ranking.exchangeEntries().map(\.points), [15])
    }

    func testReceivingSameLedgerTwiceDoesNotDoubleCount() throws {
        let store = StoreResultSink(directory: directory)
        let now = Date()
        let score = ScoreEntry(sessionID: "round", playerID: UUID(), nickname: "相手",
                               points: 15, startedAt: now)
        let message = PeerMessage(sessionID: PeerMessage.lobbyID, body: .ledgerSync([score]))
        let bytes = try JSONEncoder().encode(message)
        for _ in 0..<2 {
            let received = try JSONDecoder().decode(PeerMessage.self, from: bytes)
            guard case let .ledgerSync(scores) = received.body else { return XCTFail("Missing ledgerSync") }
            try store.ranking.importEntries(scores)
        }
        XCTAssertEqual(try store.ranking.entries(), [score])
        XCTAssertEqual(try store.ranking.thisWeek(now: now).map(\.points), [15])
    }

    // hello で知らせる完成回数は、sessionResults で全員の終了を確かめた回だけを数える。
    func testAnnouncedCompletionsWaitForSessionResults() throws {
        let store = StoreResultSink(directory: directory)
        let player = try store.players.loadOrCreate(nickname: "A")
        let partner = UUID()
        let start = Date()
        let session = Session(id: "round", kind: .realtime, startedAt: start,
                              participants: [player.participant()], role: .bar)
        let contact = Contact(judgmentID: 1, sessionID: "round", partnerID: partner,
                              outcome: .completed(base: 10, commonBonus: 0, reunionBonus: 0),
                              points: 10, lifeChange: 0, occurredAt: start)
        let value = PeerMessage.Result(role: .bar, reason: .completed, breakdown: .init(base: 10), total: 10,
                                       partners: [], xpBefore: 0, xpAfter: 10, levelBefore: 1, levelAfter: 1,
                                       contacts: [contact])
        _ = try store.save(value, session: session, provisional: false)
        XCTAssertEqual(try store.history.partnerHistory().count, 1)
        XCTAssertTrue(try store.history.announcedPartnerHistory().isEmpty)
        let own = try XCTUnwrap(store.ranking.entries().first)
        try store.importResults([.init(score: own, role: .bar)], session: session)
        XCTAssertEqual(try store.history.announcedPartnerHistory().map(\.completionCount), [1])
    }
}
