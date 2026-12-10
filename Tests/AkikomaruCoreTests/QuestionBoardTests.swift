import Foundation
import XCTest
@testable import AkikomaruCore

final class QuestionBoardTests: XCTestCase {
    @MainActor
    func testQuestionDeletionSyncsAndRemovesProjectedContent() async throws {
        let clock = TestClock()
        let (author, directory) = try makeBoard(name: "Author", clock: clock)
        let (peer, _) = try makeBoard(name: "Peer", clock: clock)
        let authorLink = TestTransport(id: try XCTUnwrap(author.currentPlayerID))
        let peerLink = TestTransport(id: try XCTUnwrap(peer.currentPlayerID))
        author.sync.transport = authorLink
        peer.sync.transport = peerLink
        connect(author, authorLink, peer, peerLink)

        var draft = QuestionDraft(title: "Swift question", body: "Details", tags: ["Swift"])
        let questionID = try author.postQuestion(draft: &draft)
        pump(author, peer)
        XCTAssertEqual(try peer.homePreview().unansweredQuestion?.id, questionID)
        let answerID = try peer.postAnswer(questionID: questionID, body: "Answer")
        pump(author, peer)
        clock.date = clock.date.addingTimeInterval(1)
        try author.markResolved(questionID: questionID)
        pump(author, peer)
        XCTAssertEqual(try peer.expertiseGenres(), ["Swift"])
        XCTAssertEqual(try author.homePreview().myQuestion?.answer.id, answerID)
        XCTAssertEqual(try author.notifications().map(\.id), [answerID])
        try author.markRead(notificationID: answerID)

        try author.deleteQuestion(questionID: questionID)
        try author.deleteQuestion(questionID: questionID)
        pump(author, peer)
        XCTAssertTrue(try author.questions().isEmpty)
        XCTAssertTrue(try author.questions(matching: "Swift").isEmpty)
        XCTAssertNil(try author.detail(questionID: questionID))
        XCTAssertNil(try author.homePreview().myQuestion)
        XCTAssertTrue(try author.notifications().isEmpty)
        XCTAssertNil(try peer.detail(questionID: questionID))
        XCTAssertNil(try peer.homePreview().unansweredQuestion)
        XCTAssertTrue(try peer.expertiseGenres().isEmpty)

        let state = try QuestionBoardStore(directory: directory).load()
        XCTAssertNotNil(state.records[answerID])
        XCTAssertTrue(state.readNotificationIDs.contains(answerID))
        let deletions = state.records.values.compactMap { record -> BoardDeletion? in
            guard case .deletion(let deletion) = record else { return nil }
            return deletion
        }
        XCTAssertEqual(deletions.map(\.targetID), [questionID])

        draft = QuestionDraft(title: "Unanswered", body: "Details")
        let unansweredID = try author.postQuestion(draft: &draft)
        pump(author, peer)
        XCTAssertEqual(try peer.homePreview().unansweredQuestion?.id, unansweredID)
        try author.deleteQuestion(questionID: unansweredID)
        pump(author, peer)
        XCTAssertNil(try peer.homePreview().unansweredQuestion)
    }

    @MainActor
    func testAnswerDeletionKeepsOtherAnswersAndRestoresUnansweredPreview() async throws {
        let clock = TestClock()
        let (author, directory) = try makeBoard(name: "Author", clock: clock)
        let first = service(directory, player: player("First"), clock: clock)
        let second = service(directory, player: player("Second"), clock: clock)
        var draft = QuestionDraft(title: "Question", body: "Details")
        let questionID = try author.postQuestion(draft: &draft)
        let firstID = try first.postAnswer(questionID: questionID, body: "First answer")
        let secondID = try second.postAnswer(questionID: questionID, body: "Second answer")
        XCTAssertNil(try first.homePreview().unansweredQuestion)
        try author.markRead(notificationID: firstID)

        XCTAssertThrowsError(try first.deleteQuestion(questionID: questionID)) {
            XCTAssertEqual($0 as? QuestionBoardError, .notAuthor)
        }
        XCTAssertThrowsError(try first.deleteAnswer(answerID: secondID)) {
            XCTAssertEqual($0 as? QuestionBoardError, .notAuthor)
        }
        XCTAssertThrowsError(try first.deleteAnswer(answerID: questionID)) {
            XCTAssertEqual($0 as? QuestionBoardError, .answerNotFound)
        }
        XCTAssertThrowsError(try first.deleteQuestion(questionID: firstID)) {
            XCTAssertEqual($0 as? QuestionBoardError, .questionNotFound)
        }

        try first.deleteAnswer(answerID: firstID)
        XCTAssertEqual(try author.detail(questionID: questionID)?.answers.map(\.id), [secondID])
        XCTAssertEqual(try author.notifications().map(\.id), [secondID])
        try second.deleteAnswer(answerID: secondID)
        XCTAssertEqual(try author.detail(questionID: questionID)?.answers, [])
        XCTAssertEqual(try first.homePreview().unansweredQuestion?.id, questionID)

        let resolvedAnswerID = try first.postAnswer(questionID: questionID, body: "Resolved answer")
        clock.date = clock.date.addingTimeInterval(1)
        try author.markResolved(questionID: questionID)
        try first.deleteAnswer(answerID: resolvedAnswerID)
        XCTAssertEqual(try author.detail(questionID: questionID)?.status, .resolved)
        XCTAssertEqual(try author.detail(questionID: questionID)?.answers, [])
    }

    @MainActor
    func testQuestionAuthorDeletesAnswerAcrossDevices() async throws {
        let clock = TestClock()
        let (author, directory) = try makeBoard(name: "Author", clock: clock)
        let (answerer, _) = try makeBoard(name: "Answerer", clock: clock)
        let authorLink = TestTransport(id: try XCTUnwrap(author.currentPlayerID))
        let answererLink = TestTransport(id: try XCTUnwrap(answerer.currentPlayerID))
        author.sync.transport = authorLink
        answerer.sync.transport = answererLink
        connect(author, authorLink, answerer, answererLink)

        var draft = QuestionDraft(title: "Question", body: "Details", tags: ["Swift"])
        let questionID = try author.postQuestion(draft: &draft)
        pump(author, answerer)
        let answerID = try answerer.postAnswer(questionID: questionID, body: "Answer")
        pump(author, answerer)
        clock.date = clock.date.addingTimeInterval(1)
        try author.markResolved(questionID: questionID)
        pump(author, answerer)
        XCTAssertEqual(try answerer.expertiseGenres(), ["Swift"])
        XCTAssertEqual(try author.homePreview().myQuestion?.answer.id, answerID)
        XCTAssertEqual(try author.notifications().map(\.id), [answerID])

        try author.deleteAnswer(answerID: answerID)
        try author.deleteAnswer(answerID: answerID)
        pump(author, answerer)
        try answerer.deleteAnswer(answerID: answerID)
        pump(author, answerer)
        XCTAssertEqual(try author.detail(questionID: questionID)?.answers, [])
        XCTAssertEqual(try answerer.detail(questionID: questionID)?.answers, [])
        XCTAssertNil(try author.homePreview().myQuestion)
        XCTAssertTrue(try author.notifications().isEmpty)
        XCTAssertTrue(try answerer.expertiseGenres().isEmpty)
        let deletions = try QuestionBoardStore(directory: directory).load().records.values.filter {
            if case .deletion = $0 { return true }
            return false
        }
        XCTAssertEqual(deletions.count, 1)
    }

    @MainActor
    func testSyncAppliesOnlyAuthorsDeletionEvenIfItArrivesBeforeThePost() async throws {
        let clock = TestClock()
        let (board, directory) = try makeBoard(name: "Receiver", clock: clock)
        let peer = UUID()
        let authorID = UUID()
        let keptID = UUID()
        let deletedID = UUID()
        let answerID = UUID()
        let keptAnswerID = UUID()
        let answerAuthorID = UUID()
        board.sync.connection(peer, connected: true)
        let deletions: [BoardRecord] = [
            .deletion(BoardDeletion(id: UUID(), targetID: keptID, authorID: peer, createdAt: clock.date)),
            .deletion(BoardDeletion(id: UUID(), targetID: deletedID, authorID: authorID, createdAt: clock.date)),
            .deletion(BoardDeletion(id: UUID(), targetID: answerID, authorID: authorID, createdAt: clock.date)),
            .deletion(BoardDeletion(id: UUID(), targetID: keptAnswerID, authorID: peer, createdAt: clock.date))
        ]
        let message = BoardSyncMessage.batch(id: UUID(), records: deletions, isLast: false)
        XCTAssertEqual(BoardSyncMessage.version, 2)
        let decoded = try JSONDecoder().decode(BoardSyncMessage.self, from: JSONEncoder().encode(message))
        XCTAssertEqual(decoded, message)
        board.sync.receive(decoded, from: peer)
        XCTAssertTrue(board.sync.rejectedRecordIDs.isEmpty)
        XCTAssertEqual(try QuestionBoardStore(directory: directory).load().records.count, 4)

        let questions: [BoardRecord] = [keptID, deletedID].map { id in
            .question(BoardQuestion(id: id, authorID: authorID, authorName: "Author",
                                    title: "Question", body: "Details", tags: [], createdAt: clock.date))
        }
        let answers: [BoardRecord] = [answerID, keptAnswerID].map { id in
            .answer(BoardAnswer(id: id, questionID: keptID, authorID: answerAuthorID,
                                authorName: "Answerer", body: "Answer", createdAt: clock.date))
        }
        board.sync.receive(.batch(id: UUID(), records: questions + answers, isLast: true), from: peer)
        XCTAssertEqual(try board.questions().map(\.id), [keptID])
        XCTAssertEqual(try board.detail(questionID: keptID)?.answers.map(\.id), [keptAnswerID])
        XCTAssertNil(try board.homePreview().unansweredQuestion)
    }

    @MainActor
    func testSyncRejectsDeletionWithSelfTargetOrNonFiniteDate() async throws {
        let (board, directory) = try makeBoard(name: "Receiver")
        let peer = UUID()
        let selfTargetID = UUID()
        let invalidDateID = UUID()
        board.sync.connection(peer, connected: true)
        let records: [BoardRecord] = [
            .deletion(BoardDeletion(id: selfTargetID, targetID: selfTargetID, authorID: peer, createdAt: Date())),
            .deletion(BoardDeletion(id: invalidDateID, targetID: UUID(), authorID: peer,
                                    createdAt: Date(timeIntervalSinceReferenceDate: .infinity)))
        ]
        board.sync.receive(.batch(id: UUID(), records: records, isLast: true), from: peer)
        XCTAssertEqual(board.sync.rejectedRecordIDs, [selfTargetID, invalidDateID])
        XCTAssertTrue(try QuestionBoardStore(directory: directory).load().records.isEmpty)
    }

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
    func testConflictingRecordDoesNotBlockLaterBatches() async throws {
        try assertSyncContinuesAfterRejectingRecord(title: "異なる内容", existingTitle: "保存済み")
    }

    @MainActor
    func testInvalidRecordDoesNotBlockLaterBatches() async throws {
        try assertSyncContinuesAfterRejectingRecord(title: " ", existingTitle: nil)
    }

    @MainActor
    func testPausedSyncSendsAcknowledgementsAndResumesBatchRetries() async throws {
        let (board, _) = try makeBoard(name: "質問者")
        let link = TestTransport(id: try XCTUnwrap(board.currentPlayerID))
        let peer = UUID()
        board.sync.transport = link
        board.sync.connection(peer, connected: true)

        board.tick(uptime: 0, sendingPaused: true)
        XCTAssertTrue(link.sentMessages.isEmpty)
        let incomingID = UUID()
        board.sync.receive(.batch(id: incomingID, records: [], isLast: true), from: peer)
        XCTAssertEqual(link.sentMessages, [.acknowledgement(incomingID)])

        board.tick(uptime: 1)
        guard case .batch? = link.sentMessages.last else {
            return XCTFail("Expected an outgoing batch after resuming")
        }
        let sent = link.sentMessages
        board.tick(uptime: 10, sendingPaused: true)
        XCTAssertEqual(link.sentMessages, sent)
        board.tick(uptime: 11)
        XCTAssertEqual(link.sentMessages, sent + Array(sent.suffix(1)))
    }

    @MainActor
    func testBoardSendingResumesOnResultWithoutDuplicateOnDismissal() async throws {
        let (board, _) = try makeBoard(name: "質問者")
        let link = TestTransport(id: try XCTUnwrap(board.currentPlayerID))
        board.sync.transport = link
        board.sync.connection(UUID(), connected: true)
        var draft = QuestionDraft(title: "質問", body: "本文")
        try board.postQuestion(draft: &draft)

        board.tick(uptime: 0, sendingPaused: isBoardSendingPaused(
            isParticipating: true, hasShownResult: false
        ))
        XCTAssertTrue(link.sentMessages.isEmpty)

        board.tick(uptime: 1, sendingPaused: isBoardSendingPaused(
            isParticipating: true, hasShownResult: true
        ))
        guard link.sentMessages.count == 1, case .batch? = link.sentMessages.first else {
            return XCTFail("Expected one batch when the result is shown")
        }
        let sent = link.sentMessages

        let pausedAfterDismissal = isBoardSendingPaused(isParticipating: false, hasShownResult: false)
        board.tick(uptime: 2, sendingPaused: pausedAfterDismissal)
        board.tick(uptime: 5.9, sendingPaused: pausedAfterDismissal)
        XCTAssertEqual(link.sentMessages, sent)
        board.tick(uptime: 6, sendingPaused: pausedAfterDismissal)
        XCTAssertEqual(link.sentMessages, sent + sent)
    }

    @MainActor
    private func assertSyncContinuesAfterRejectingRecord(title: String, existingTitle: String?) throws {
        let clock = TestClock()
        let (sender, senderDirectory) = try makeBoard(name: "送信側", clock: clock)
        let (receiver, receiverDirectory) = try makeBoard(name: "受信側", clock: clock)
        let senderLink = TestTransport(id: try XCTUnwrap(sender.currentPlayerID))
        let receiverLink = TestTransport(id: try XCTUnwrap(receiver.currentPlayerID))
        sender.sync.transport = senderLink
        receiver.sync.transport = receiverLink

        // UUID順で最初のバッチに入る記録を用意する。
        let id = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000000"))
        func question(title: String) -> BoardRecord {
            .question(BoardQuestion(id: id, authorID: senderLink.id, authorName: "送信側",
                                    title: title, body: "本文", tags: [], createdAt: clock.date))
        }
        try QuestionBoardStore(directory: senderDirectory).update {
            $0.records[id] = question(title: title)
        }
        if let existingTitle {
            try QuestionBoardStore(directory: receiverDirectory).update {
                $0.records[id] = question(title: existingTitle)
            }
        }
        for index in 1...12 {
            var draft = QuestionDraft(title: "質問\(index)", body: "本文")
            try sender.postQuestion(draft: &draft)
        }

        connect(sender, senderLink, receiver, receiverLink)
        sender.tick(uptime: 0)
        guard case let .batch(batchID, _, false)? = senderLink.sentMessages.first else {
            return XCTFail("Expected a non-final first batch")
        }
        XCTAssertEqual(receiverLink.sentMessages, [.acknowledgement(batchID)])
        XCTAssertEqual(receiver.sync.rejectedRecordIDs, [id])
        XCTAssertEqual(try receiver.detail(questionID: id)?.question.title, existingTitle)
        XCTAssertEqual(try receiver.questions().filter { $0.id != id }.count, 11)

        receiver.tick(uptime: 0)
        sender.tick(uptime: 1)
        receiver.tick(uptime: 1)
        // 最後の確認応答を受けた送信側は、次の tick で送るものが無いと確かめてから synced になる。
        sender.tick(uptime: 2)
        XCTAssertEqual(try receiver.questions().filter { $0.id != id }.count, 12)
        XCTAssertEqual(sender.syncStatus, .synced)
        XCTAssertEqual(receiver.syncStatus, .synced)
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
        XCTAssertEqual(try board.homePreview().unansweredQuestion?.id, unanswered)
        try board.setExpertiseTags([" Swift ", "swift"])
        XCTAssertEqual(try board.expertiseTags(), ["Swift"])
        XCTAssertEqual(try board.homePreview().myQuestion?.questionID, mine)
        XCTAssertEqual(try board.homePreview().unansweredQuestion?.id, unanswered)
        clock.date = clock.date.addingTimeInterval(168 * 60 * 60)
        XCTAssertNil(try board.homePreview().unansweredQuestion)
    }

    @MainActor
    func testHomePreviewPrefersMatchingUnansweredQuestionAndFallsBack() async throws {
        let clock = TestClock()
        let (board, directory) = try makeBoard(name: "質問者", clock: clock)
        let other = service(directory, player: player("他の参加者"), clock: clock)
        try board.setExpertiseTags(["Swift"])

        var draft = QuestionDraft(title: "期限切れの質問", body: "本文", tags: ["Swift"])
        try other.postQuestion(draft: &draft)
        clock.date = clock.date.addingTimeInterval(168 * 60 * 60)

        draft = QuestionDraft(title: "得意分野の質問", body: "本文", tags: ["Ｓｗｉｆｔ"])
        let matching = try other.postQuestion(draft: &draft)
        clock.date = clock.date.addingTimeInterval(1)
        draft = QuestionDraft(title: "ほかの分野の質問", body: "本文", tags: ["数学"])
        let fallback = try other.postQuestion(draft: &draft)
        clock.date = clock.date.addingTimeInterval(1)
        draft = QuestionDraft(title: "自分の質問", body: "本文", tags: ["Swift"])
        try board.postQuestion(draft: &draft)

        XCTAssertEqual(try board.homePreview().unansweredQuestion?.id, matching)
        try board.postAnswer(questionID: matching, body: "回答")
        XCTAssertEqual(try board.homePreview().unansweredQuestion?.id, fallback)
        try board.postAnswer(questionID: fallback, body: "回答")
        XCTAssertNil(try board.homePreview().unansweredQuestion)
    }

    @MainActor
    func testExpertiseGenresRanksResolvedQuestionsAnsweredByCurrentPlayer() async throws {
        let clock = TestClock()
        let (board, directory) = try makeBoard(name: "回答者", clock: clock)
        let author = service(directory, player: player("質問者"), clock: clock)
        let someoneElse = service(directory, player: player("別の回答者"), clock: clock)

        for tags in [["数学", "プログラミング"], ["プログラミング"]] {
            var draft = QuestionDraft(title: "解決済み", body: "本文", tags: tags)
            let id = try author.postQuestion(draft: &draft)
            try board.postAnswer(questionID: id, body: "回答")
            clock.date = clock.date.addingTimeInterval(1)
            try author.markResolved(questionID: id)
        }

        var draft = QuestionDraft(title: "未解決", body: "本文", tags: ["物理・理科"])
        let open = try author.postQuestion(draft: &draft)
        try board.postAnswer(questionID: open, body: "回答")

        draft = QuestionDraft(title: "別の人が回答", body: "本文", tags: ["英語・語学"])
        let other = try author.postQuestion(draft: &draft)
        try someoneElse.postAnswer(questionID: other, body: "回答")
        clock.date = clock.date.addingTimeInterval(1)
        try author.markResolved(questionID: other)

        try board.setExpertiseTags(["数学", "旧設定"])
        XCTAssertEqual(try board.expertiseGenres(), ["プログラミング", "数学", "旧設定"])
    }

    @MainActor
    func testExpertiseGenresIgnoresAnswersHiddenByResolution() async throws {
        let clock = TestClock()
        let (board, directory) = try makeBoard(name: "回答者", clock: clock)
        let author = service(directory, player: player("質問者"), clock: clock)

        var draft = QuestionDraft(title: "同時刻に解決", body: "本文", tags: ["数学"])
        let id = try author.postQuestion(draft: &draft)
        try board.postAnswer(questionID: id, body: "回答")
        // 解決と同じ時刻の回答は表示されないので、得意分野にも数えない
        try author.markResolved(questionID: id)

        XCTAssertEqual(try board.expertiseGenres(), [])
    }

    @MainActor
    func testHomePreviewPrefersExpertiseThenAnswerHistoryThenOtherQuestions() async throws {
        let clock = TestClock()
        let (board, directory) = try makeBoard(name: "回答者", clock: clock)
        let author = service(directory, player: player("質問者"), clock: clock)

        @MainActor
        func post(_ genre: String) throws -> UUID {
            clock.date = clock.date.addingTimeInterval(1)
            var draft = QuestionDraft(title: genre, body: "本文", tags: [genre])
            return try author.postQuestion(draft: &draft)
        }

        let resolved = try post("数学")
        try board.postAnswer(questionID: resolved, body: "回答")
        clock.date = clock.date.addingTimeInterval(1)
        try author.markResolved(questionID: resolved)
        let open = try post("プログラミング")
        try board.postAnswer(questionID: open, body: "回答")

        let expertise = try post("数学")
        let experience = try post("プログラミング")
        let fallback = try post("その他")

        XCTAssertEqual(try board.homePreview().unansweredQuestion?.id, expertise)
        try author.markResolved(questionID: expertise)
        XCTAssertEqual(try board.homePreview().unansweredQuestion?.id, experience)
        try author.markResolved(questionID: experience)
        XCTAssertEqual(try board.homePreview().unansweredQuestion?.id, fallback)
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
    private(set) var sentMessages: [BoardSyncMessage] = []

    init(id: PlayerID) { self.id = id }

    func sendQuestionBoard(_ message: BoardSyncMessage, to peer: PlayerID) {
        sentMessages.append(message)
        if dropAcknowledgements, case .acknowledgement = message { return }
        receiver?.receive(message, from: id)
    }
}
