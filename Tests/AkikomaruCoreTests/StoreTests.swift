import Foundation
import XCTest
@testable import AkikomaruCore

final class StoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    func testPlayerIdentitySurvivesReload() throws {
        let first = try PlayerStore(directory: directory).loadOrCreate(nickname: Rules.demoBarName)
        let restarted = PlayerStore(directory: directory)
        XCTAssertEqual(try restarted.player(), first)
        XCTAssertEqual(try restarted.loadOrCreate(nickname: "別の名前"), first)
        XCTAssertEqual(first.profile, SampleData.profile(for: Rules.demoDotName))
        XCTAssertEqual(first.profile, ["タグ:数学総合演習Ⅰ落単": "1"])
    }

    func testProfileUpdateSurvivesReloadAndInvalidUpdatePreservesSavedFields() throws {
        let store = PlayerStore(directory: directory)
        let old = try store.loadOrCreate(nickname: "学生")
        let edited = ProfileFields(faculty: " 情報 ", grade: " 2年 ", bio: " こんにちは\n", tags: [" ボードゲーム "])
        let saved = try store.updateProfile(edited)
        let restarted = try XCTUnwrap(PlayerStore(directory: directory).player())
        XCTAssertEqual(restarted.id, old.id)
        XCTAssertEqual(restarted.nickname, old.nickname)
        XCTAssertEqual(restarted.totalXP, old.totalXP)
        XCTAssertEqual(restarted.profileFields, saved)
        XCTAssertEqual(saved, ProfileFields(faculty: "情報", grade: "2年", bio: "こんにちは", tags: ["ボードゲーム"]))
        XCTAssertEqual(restarted.profile, ["学部": "情報", "学年": "2年", "タグ:ボードゲーム": "1"])

        let tooMany = (0...Rules.maximumProfileTags).map { "タグ\($0)" }
        XCTAssertThrowsError(try store.updateProfile(ProfileFields(tags: tooMany)))
        XCTAssertEqual(try store.player(), restarted)
    }

    func testLegacyProfileWithoutBioDecodesAndMigrates() throws {
        let file = StoredData.file(in: directory)
        let id = UUID()
        for (legacy, expected) in [("数学総合演習Ⅰ落単", ["タグ:数学総合演習Ⅰ落単": "1"]), ("", [:])] {
            try file.save(StoredData(player: Player(id: id, nickname: "学生",
                                                    profile: ["共通点": legacy], totalXP: 25)))
            let store = PlayerStore(directory: directory)
            let player = try XCTUnwrap(store.player())
            XCTAssertEqual(player.profile, expected)
            XCTAssertEqual(player.profileFields.bio, "")
            XCTAssertEqual(player.totalXP, 25)
            XCTAssertEqual(try store.loadOrCreate(nickname: "別の名前").profile, expected)
        }
    }

    func testInitialProfileForDemoNamesAndOtherPlayers() throws {
        let tag = "数学総合演習Ⅰ落単"
        for (nickname, tags) in [(Rules.demoBarName, [tag]), (Rules.demoDotName, [tag]), ("学生", [])] {
            let store = PlayerStore(directory: directory.appendingPathComponent(nickname))
            let player = try store.loadOrCreate(nickname: nickname)
            XCTAssertEqual(player.profileFields, ProfileFields(tags: tags))
        }
    }

    func testCancelledAndLeftSessionsAppearInHistory() throws {
        let player = try createPlayer()
        let history = HistoryStore(directory: directory)
        let cancelled = makeSession("cancelled", player: player)
        let left = makeSession("left", player: player)
        try history.record(session: cancelled,
                           result: SessionResult(sessionID: cancelled.id, finishReason: .cancelled,
                                                 points: Scoring.participationAward()), contacts: [])
        try history.record(session: left,
                           result: SessionResult(sessionID: left.id, finishReason: .ended(.left),
                                                 points: PointBreakdown(question: 1)), contacts: [])

        let restarted = HistoryStore(directory: directory)
        XCTAssertEqual(try restarted.entries().count, 2)
        XCTAssertEqual(try restarted.entry(sessionID: cancelled.id)?.result.finishReason, .cancelled)
        XCTAssertEqual(try restarted.entry(sessionID: left.id)?.result.finishReason, .ended(.left))
        XCTAssertTrue(try restarted.entries().allSatisfy { $0.contacts.isEmpty })
    }

    func testConfirmedResultReplacesProvisionalResultAndItsDerivedData() throws {
        let player = try createPlayer()
        let firstPartner = Participant(nickname: "仮の相手")
        let secondPartner = Participant(nickname: "確定した相手")
        let session = makeSession("corrected", player: player, partners: [firstPartner, secondPartner])
        let provisional = SessionResult(sessionID: session.id, finishReason: .completed,
                                        points: PointBreakdown(base: 10), isProvisional: true)
        let confirmed = SessionResult(sessionID: session.id, finishReason: .completed,
                                      points: PointBreakdown(base: 10, commonBonus: 5))
        let firstContact = completion(in: session, with: firstPartner)
        let secondContact = completion(in: session, with: secondPartner)
        let history = HistoryStore(directory: directory)

        try history.record(session: session, result: provisional, contacts: [firstContact])
        XCTAssertEqual(try history.partnerHistory().map(\.partnerID), [firstPartner.id])
        let later = makeSession("later", player: player)
        try history.record(session: later,
                           result: SessionResult(sessionID: later.id, finishReason: .ended(.timeUp),
                                                 points: PointBreakdown(base: 15)), contacts: [])
        XCTAssertEqual(try history.entry(sessionID: later.id)?.result.levelAfter, 1)
        try history.record(session: session, result: confirmed, contacts: [secondContact])
        try history.record(session: session, result: confirmed, contacts: [secondContact])
        try history.record(session: session, result: provisional, contacts: [firstContact])

        let restarted = HistoryStore(directory: directory)
        XCTAssertEqual(try restarted.entry(sessionID: session.id)?.result, confirmed)
        XCTAssertEqual(try restarted.entry(sessionID: session.id)?.contacts, [secondContact])
        XCTAssertEqual(try restarted.entry(sessionID: later.id)?.result.levelAfter, 2)
        XCTAssertEqual(try restarted.partnerHistory().map(\.partnerID), [secondPartner.id])
        XCTAssertEqual(try restarted.partnerHistory().map(\.completionCount), [1])
        XCTAssertEqual(try PlayerStore(directory: directory).player()?.totalXP, 30)
        let scores = try RankingStore(directory: directory).entries().filter { $0.sessionID == session.id }
        XCTAssertEqual(scores.map(\.points), [15])
        XCTAssertEqual(scores.map(\.isProvisional), [false])
    }

    func testImportIsIdempotentAndConfirmedWins() throws {
        let ranking = RankingStore(directory: directory)
        let playerID = UUID()
        let date = Date()
        let provisional = ScoreEntry(sessionID: "remote", playerID: playerID, nickname: "相手",
                                     points: 5, startedAt: date, isProvisional: true)
        let confirmed = ScoreEntry(sessionID: "remote", playerID: playerID, nickname: "相手",
                                   points: 10, startedAt: date)
        try ranking.importEntries([provisional, provisional])
        try ranking.importEntries([confirmed, confirmed])
        try ranking.importEntries([provisional, confirmed])

        let restarted = RankingStore(directory: directory)
        XCTAssertEqual(try restarted.entries(), [confirmed])
        XCTAssertEqual(try restarted.thisWeek(now: date).map(\.points), [10])
    }

    func testFirstLoadOfAMissingFileIsEmpty() throws {
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertNil(try JSONStore<StoredData>(directory: directory, filename: "store.json").load())
        XCTAssertNil(try PlayerStore(directory: directory).player())
        XCTAssertTrue(try RankingStore(directory: directory).entries().isEmpty)
        XCTAssertTrue(JSONStore<StoredData>.isMissingFile(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))))
        XCTAssertTrue(JSONStore<StoredData>.isMissingFile(
            NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadNoSuchFile.rawValue)))
        XCTAssertFalse(JSONStore<StoredData>.isMissingFile(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))))
    }

    func testOwnConfirmedScoreArrivingFirstDoesNotGetAheadOfResultAndXP() throws {
        let player = try createPlayer()
        let session = makeSession("own", player: player)
        let history = HistoryStore(directory: directory)
        let ranking = RankingStore(directory: directory)
        try history.record(session: session,
                           result: SessionResult(sessionID: session.id, finishReason: .completed,
                                                 points: PointBreakdown(base: 5), isProvisional: true),
                           contacts: [])
        // 確定の得点（10点）が確定のリザルトより先に届く。
        let confirmedScore = ScoreEntry(sessionID: session.id, playerID: player.id, nickname: player.nickname,
                                        points: 10, startedAt: session.startedAt)
        let other = ScoreEntry(sessionID: session.id, playerID: UUID(), nickname: "相手",
                               points: 7, startedAt: session.startedAt)
        try ranking.importEntries([confirmedScore, other])
        let own = try ranking.entries().filter { $0.playerID == player.id }
        XCTAssertEqual(own.map(\.points), [5])
        XCTAssertEqual(own.map(\.isProvisional), [true])
        XCTAssertEqual(try PlayerStore(directory: directory).player()?.totalXP, 5)
        XCTAssertEqual(try ranking.entries().filter { $0.playerID == other.playerID }.map(\.points), [7])

        // 確定のリザルトを保存すると、得点・XP・履歴が同じ更新で確定になる。
        try history.record(session: session,
                           result: SessionResult(sessionID: session.id, finishReason: .completed,
                                                 points: PointBreakdown(base: 10)),
                           contacts: [])
        let confirmed = try ranking.entries().filter { $0.playerID == player.id }
        XCTAssertEqual(confirmed.map(\.points), [10])
        XCTAssertEqual(confirmed.map(\.isProvisional), [false])
        XCTAssertEqual(try PlayerStore(directory: directory).player()?.totalXP, 10)
        XCTAssertEqual(try ranking.thisWeek(now: session.startedAt).first { $0.playerID == player.id }?.points, 10)
    }

    func testDemoIsIsolatedAndResetsOnEachStart() throws {
        let player = try createPlayer()
        let partner = Participant(nickname: Rules.demoDotName)
        // F10 の手動開始のデモ。再会の集計はリアルタイムの回だけなので空になる。
        let session = makeSession("demo", player: player, partners: [partner], kind: .manual, isDemo: true)
        let result = SessionResult(sessionID: session.id, finishReason: .completed,
                                   points: PointBreakdown(base: 10, commonBonus: 5))
        let demo = DemoStore(directory: directory)
        try demo.setEnabled(true)
        try demo.start(sessionID: session.id)
        try demo.record(session: session, result: result, contacts: [completion(in: session, with: partner)],
                        player: player)

        let played = try DemoStore(directory: directory).load()
        XCTAssertEqual(played.totalXP, 40)
        XCTAssertEqual(played.level, 2)
        XCTAssertTrue(played.partnerHistory.isEmpty)
        XCTAssertEqual(played.history.first?.session.kind, .manual)
        XCTAssertEqual(played.scoreEntries.map(\.points), [15])

        let ranking = RankingStore(directory: directory)
        try ranking.importEntries(played.scoreEntries)
        // 本人以外のデモ得点も、通常のランキングには入らない。
        let otherDemo = ScoreEntry(sessionID: session.id, playerID: partner.id, nickname: partner.nickname,
                                   points: 16, startedAt: session.startedAt, isDemo: true)
        try ranking.importEntries([otherDemo])
        XCTAssertTrue(try ranking.entries().isEmpty)
        XCTAssertTrue(try HistoryStore(directory: directory).entries().isEmpty)
        XCTAssertEqual(try PlayerStore(directory: directory).player()?.totalXP, 0)

        try demo.start(sessionID: "next-demo")
        let reset = try demo.load()
        XCTAssertTrue(reset.isEnabled)
        XCTAssertEqual(reset.totalXP, Rules.demoStartXP)
        XCTAssertTrue(reset.history.isEmpty)
        XCTAssertTrue(reset.partnerHistory.isEmpty)
        XCTAssertTrue(reset.scoreEntries.isEmpty)
    }

    func testSavedFallbackSwitchShowsSampleAndDisablesReunionBonus() throws {
        let player = try createPlayer()
        let partner = Participant(nickname: Rules.demoDotName, profile: SampleData.profile(for: Rules.demoDotName))
        let session = makeSession("previous", player: player, partners: [partner])
        let history = HistoryStore(directory: directory)
        try history.record(session: session,
                           result: SessionResult(sessionID: session.id, finishReason: .completed,
                                                 points: PointBreakdown(base: 10)),
                           contacts: [completion(in: session, with: partner)])
        try FeatureFlagsStore(directory: directory).save(FeatureFlags(usesSampleHistory: true))
        let flags = try FeatureFlagsStore(directory: directory).load()
        XCTAssertTrue(flags.usesSampleHistory)
        XCTAssertEqual(try history.displayEntries(), SampleData.history)
        XCTAssertEqual(try history.displayPartnerHistory().map(\.nickname), [Rules.demoDotName])
        XCTAssertEqual(try history.entry(sessionID: session.id)?.result.total, 10)

        var rng = SystemRandomNumberGenerator()
        let now = Date()
        let priorCompletions = try history.priorCompletions(for: player.id)
        XCTAssertTrue(priorCompletions.contains(PlayerPair(player.id, partner.id)))
        var engine = try GameEngine(
            participants: [player.participant(), partner], kind: .realtime, startedAt: now,
            priorCompletions: priorCompletions,
            reunionEnabled: flags.reunionEnabled, rng: &rng
        )
        _ = engine.process(.touch(player.id, partner.id, matchedAt: now.addingTimeInterval(1)))
        XCTAssertEqual(engine.players[player.id]?.finishReason, .completed)
        XCTAssertEqual(engine.players[player.id]?.points.reunionBonus, 0)
        XCTAssertEqual(engine.players[player.id]?.points.total, 15)
    }

    private func createPlayer() throws -> Player {
        try PlayerStore(directory: directory).loadOrCreate(nickname: Rules.demoBarName)
    }

    private func makeSession(_ id: String, player: Player, partners: [Participant] = [],
                             kind: SessionKind = .realtime, isDemo: Bool = false) -> Session {
        Session(id: id, kind: kind, startedAt: Date(), participants: [player.participant()] + partners,
                isDemo: isDemo)
    }

    private func completion(in session: Session, with partner: Participant) -> Contact {
        Contact(judgmentID: 1, sessionID: session.id, partnerID: partner.id,
                outcome: .completed(base: 10, commonBonus: 0, reunionBonus: 0),
                points: 10, lifeChange: 0, occurredAt: session.startedAt)
    }
}
