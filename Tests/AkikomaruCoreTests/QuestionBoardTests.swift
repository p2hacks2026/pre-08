import Foundation
import XCTest
@testable import AkikomaruCore

final class QuestionBoardTests: XCTestCase {
    @MainActor
    func testSearchAndDraftAfterSuccessfulSave() async throws {
        let (board, _) = try makeBoard(name: "質問者")
        var draft = QuestionDraft(title: " SwiftUI ", body: "プレビューでビルドが失敗します", tags: ["開発"])
        let id = try board.postQuestion(draft: &draft)
        XCTAssertFalse(draft.hasEdits)
        for query in ["swift", "ビルド", "開発", " "] {
            XCTAssertEqual(try board.questions(matching: query).map(\.id), [id])
        }
        XCTAssertTrue(try board.questions(matching: "その他").isEmpty)
        XCTAssertNil(try board.detail(questionID: UUID()))
    }

    @MainActor
    func testDraftSurvivesValidationAndDiskErrors() async throws {
        let (board, directory) = try makeBoard(name: "質問者")
        var draft = QuestionDraft(title: " ", body: "入力済み")
        XCTAssertThrowsError(try board.postQuestion(draft: &draft))
        XCTAssertEqual(draft.body, "入力済み")
        try Data("broken".utf8).write(to: directory.appendingPathComponent("question-board.json"))
        draft.title = "質問"
        XCTAssertThrowsError(try board.postQuestion(draft: &draft))
        XCTAssertEqual(draft.title, "質問")
        XCTAssertEqual(draft.body, "入力済み")
    }

    @MainActor
    func testDeadlineAndOwnership() async throws {
        let clock = TestClock()
        let (board, directory) = try makeBoard(name: "質問者", clock: clock)
        var draft = QuestionDraft(title: "質問", body: "本文")
        let id = try board.postQuestion(draft: &draft)
        let expires = clock.date.addingTimeInterval(168 * 60 * 60)
        let other = service(directory, player: player("他の参加者"), clock: clock)
        XCTAssertThrowsError(try other.markResolved(questionID: id)) {
            XCTAssertEqual($0 as? QuestionBoardError, .notQuestionAuthor)
        }
        clock.date = expires.addingTimeInterval(-1)
        try other.postAnswer(questionID: id, body: "期限内")
        clock.date = expires
        let atDeadline = try XCTUnwrap(board.detail(questionID: id))
        XCTAssertEqual(atDeadline.expiresAt, expires)
        XCTAssertEqual(atDeadline.status, .expiredUnresolved)
        XCTAssertFalse(atDeadline.canReply)
        XCTAssertThrowsError(try other.postAnswer(questionID: id, body: "期限ちょうど"))
        clock.date = expires.addingTimeInterval(1)
        XCTAssertThrowsError(try other.postAnswer(questionID: id, body: "期限後"))
        try board.markResolved(questionID: id)
        try board.markResolved(questionID: id)
        XCTAssertEqual(try board.detail(questionID: id)?.status, .resolved)
        XCTAssertEqual(try board.detail(questionID: id)?.answers.map(\.body), ["期限内"])
    }

    @MainActor
    func testOutOfOrderAndDuplicateReceptionPreservesNotificationAndReadState() async throws {
        let clock = TestClock()
        let (author, directory) = try makeBoard(name: "質問者", clock: clock)
        let authorID = try XCTUnwrap(author.currentPlayerID)
        let peer = UUID()
        author.sync.connection(peer, connected: true)
        let question = BoardQuestion(id: UUID(), authorID: authorID, authorName: "質問者",
                                     title: "質問", body: "本文", tags: [], createdAt: clock.date)
        let answer = BoardAnswer(id: UUID(), questionID: question.id, authorID: peer,
                                authorName: "回答者", body: "回答", createdAt: clock.date)
        let resolution = BoardResolution(id: UUID(), questionID: question.id, authorID: authorID,
                                         createdAt: clock.date.addingTimeInterval(2))
        author.sync.receive(.batch(id: UUID(), records: [.answer(answer), .resolution(resolution)], isLast: true), from: peer)
        XCTAssertTrue(try author.notifications().isEmpty)
        author.sync.receive(.batch(id: UUID(), records: [.question(question)], isLast: true), from: peer)
        author.sync.receive(.batch(id: UUID(), records: [.answer(answer)], isLast: true), from: peer)
        XCTAssertEqual(try author.notifications().map(\.questionID), [question.id])
        XCTAssertEqual(author.unreadCount, 1)
        try author.markRead(notificationID: answer.id)

        let reopened = service(directory, player: player("質問者", id: authorID), clock: clock)
        XCTAssertEqual(try reopened.detail(questionID: question.id)?.answers, [answer])
        XCTAssertEqual(try reopened.detail(questionID: question.id)?.status, .resolved)
        XCTAssertEqual(try reopened.notifications().map(\.isRead), [true])
        XCTAssertEqual(reopened.unreadCount, 0)
    }

    @MainActor
    func testRelayAndOfflineAnswerAfterDeadline() async throws {
        let clock = TestClock()
        let (a, _) = try makeBoard(name: "質問者", clock: clock)
        let (b, _) = try makeBoard(name: "中継", clock: clock)
        let (c, _) = try makeBoard(name: "回答者", clock: clock)
        let aid = try XCTUnwrap(a.currentPlayerID)
        let bid = try XCTUnwrap(b.currentPlayerID)
        let cid = try XCTUnwrap(c.currentPlayerID)
        let aLink = TestTransport(id: aid)
        let bLink = TestTransport(id: bid)
        let cLink = TestTransport(id: cid)
        a.sync.transport = aLink
        b.sync.transport = bLink
        c.sync.transport = cLink

        var draft = QuestionDraft(title: "質問", body: "本文")
        let qid = try a.postQuestion(draft: &draft)
        XCTAssertEqual(a.syncStatus, .pending)
        connect(a, aLink, b, bLink)
        pump(a, b)
        XCTAssertEqual(a.syncStatus, .synced)
        disconnect(a, aLink, b, bLink)
        connect(b, bLink, c, cLink)
        pump(b, c)
        XCTAssertEqual(try c.detail(questionID: qid)?.question.title, "質問")
        disconnect(b, bLink, c, cLink)
        try c.postAnswer(questionID: qid, body: "オフラインで書いた回答")
        XCTAssertEqual(c.syncStatus, .pending)
        clock.date = clock.date.addingTimeInterval(169 * 60 * 60)

        connect(b, bLink, c, cLink)
        pump(b, c)
        disconnect(b, bLink, c, cLink)
        connect(a, aLink, b, bLink)
        pump(a, b)
        XCTAssertEqual(try a.detail(questionID: qid)?.answers.first?.authorID, cid)
        XCTAssertEqual(a.unreadCount, 1)
        XCTAssertEqual(try a.detail(questionID: qid)?.status, .expiredUnresolved)
    }

    @MainActor
    func testLostAcknowledgementRetriesWithoutDuplicatingRecords() async throws {
        let clock = TestClock()
        let (a, _) = try makeBoard(name: "質問者", clock: clock)
        let (b, _) = try makeBoard(name: "相手", clock: clock)
        let aLink = TestTransport(id: try XCTUnwrap(a.currentPlayerID))
        let bLink = TestTransport(id: try XCTUnwrap(b.currentPlayerID))
        a.sync.transport = aLink
        b.sync.transport = bLink
        connect(a, aLink, b, bLink)
        bLink.dropAcknowledgements = true
        var draft = QuestionDraft(title: "質問", body: "本文")
        let id = try a.postQuestion(draft: &draft)
        pump(a, b)
        XCTAssertEqual(a.syncStatus, .failed)
        XCTAssertEqual(try b.questions().map(\.id), [id])

        bLink.dropAcknowledgements = false
        a.tick(uptime: 10)
        b.tick(uptime: 10)
        a.tick(uptime: 11)
        XCTAssertEqual(a.syncStatus, .synced)
        XCTAssertEqual(try b.questions().map(\.id), [id])
    }

    @MainActor
    func testSyncWaitsForLastBatchBeforeReportingCompletion() async throws {
        let clock = TestClock()
        let (a, _) = try makeBoard(name: "質問者", clock: clock)
        let (b, _) = try makeBoard(name: "相手", clock: clock)
        let aLink = TestTransport(id: try XCTUnwrap(a.currentPlayerID))
        let bLink = TestTransport(id: try XCTUnwrap(b.currentPlayerID))
        a.sync.transport = aLink
        b.sync.transport = bLink
        for index in 1...13 {
            var draft = QuestionDraft(title: "質問\(index)", body: "本文")
            try a.postQuestion(draft: &draft)
        }
        connect(a, aLink, b, bLink)
        a.tick(uptime: 0)
        b.tick(uptime: 0)
        XCTAssertEqual(try b.questions().count, 12)
        XCTAssertEqual(b.syncStatus, .syncing)
        a.tick(uptime: 1)
        b.tick(uptime: 1)
        XCTAssertEqual(try b.questions().count, 13)
        XCTAssertEqual(b.syncStatus, .synced)
    }

    @MainActor
    func testHomePreviewUsesOwnerAndSavedExpertise() async throws {
        let clock = TestClock()
        let (board, directory) = try makeBoard(name: "同じ表示名", clock: clock)
        let other = service(directory, player: player("同じ表示名"), clock: clock)
        var draft = QuestionDraft(title: "自分の質問", body: "本文", tags: ["Swift"])
        let mine = try board.postQuestion(draft: &draft)
        try other.postAnswer(questionID: mine, body: "回答")
        draft = QuestionDraft(title: "他の人の質問", body: "本文", tags: ["Ｓｗｉｆｔ"])
        let unanswered = try other.postQuestion(draft: &draft)
        XCTAssertNil(try board.homePreview().unansweredQuestion)
        try board.setExpertiseTags([" Swift ", "swift"])
        XCTAssertEqual(try board.expertiseTags(), ["Swift"])
        XCTAssertEqual(try board.homePreview().myQuestion?.questionID, mine)
        XCTAssertEqual(try board.homePreview().unansweredQuestion?.id, unanswered)
        clock.date = clock.date.addingTimeInterval(168 * 60 * 60)
        XCTAssertNil(try board.homePreview().unansweredQuestion)
    }

    @MainActor
    private func makeBoard(name: String, clock: TestClock = TestClock()) throws -> (QuestionBoardService, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return (service(directory, player: player(name), clock: clock), directory)
    }

    @MainActor
    private func service(_ directory: URL, player: Player, clock: TestClock) -> QuestionBoardService {
        QuestionBoardService(directory: directory, loadPlayer: { player }, now: { clock.date })
    }

    private func player(_ name: String, id: UUID = UUID()) -> Player {
        Player(id: id, nickname: name, profile: [:], totalXP: 0)
    }

    @MainActor
    private func connect(_ a: QuestionBoardService, _ aLink: TestTransport,
                         _ b: QuestionBoardService, _ bLink: TestTransport) {
        aLink.receiver = b.sync
        bLink.receiver = a.sync
        a.sync.connection(bLink.id, connected: true)
        b.sync.connection(aLink.id, connected: true)
    }

    @MainActor
    private func disconnect(_ a: QuestionBoardService, _ aLink: TestTransport,
                            _ b: QuestionBoardService, _ bLink: TestTransport) {
        aLink.receiver = nil
        bLink.receiver = nil
        a.sync.connection(bLink.id, connected: false)
        b.sync.connection(aLink.id, connected: false)
    }

    @MainActor
    private func pump(_ a: QuestionBoardService, _ b: QuestionBoardService) {
        for tick in 0..<6 {
            a.tick(uptime: Double(tick))
            b.tick(uptime: Double(tick))
        }
    }
}

private final class TestClock {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
}

@MainActor
private final class TestTransport: QuestionBoardTransport {
    let id: PlayerID
    weak var receiver: QuestionBoardSync?
    var dropAcknowledgements = false

    init(id: PlayerID) { self.id = id }

    func sendQuestionBoard(_ message: BoardSyncMessage, to peer: PlayerID) {
        if dropAcknowledgements, case .acknowledgement = message { return }
        receiver?.receive(message, from: id)
    }
}
