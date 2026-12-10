import Foundation

func isBoardSendingPaused(isParticipating: Bool, hasShownResult: Bool) -> Bool {
    isParticipating && !hasShownResult
}

@MainActor
final class QuestionBoardService {
    private let store: QuestionBoardStore
    private let loadPlayer: () throws -> Player?
    private let now: () -> Date
    let sync: QuestionBoardSync
    var onChange: (() -> Void)?
    private var nextExpiration: Date?

    init(directory: URL, loadPlayer: @escaping () throws -> Player?, now: @escaping () -> Date = Date.init) {
        let store = QuestionBoardStore(directory: directory)
        self.store = store
        self.loadPlayer = loadPlayer
        self.now = now
        sync = QuestionBoardSync(store: store)
        sync.onChange = { [weak self] in self?.onChange?() }
    }

    var syncStatus: BoardSyncStatus { sync.status }
    var currentPlayerID: PlayerID? { try? loadPlayer()?.id }

    func questions(matching query: String = "") throws -> [BoardQuestionDetail] {
        let all = projection(try store.load()).questions
        let search = BoardInput.normalized(query)
        guard !search.isEmpty else { return all }
        return all.filter {
            let question = $0.question
            return ([question.title, question.body] + question.tags).contains {
                BoardInput.normalized($0).contains(search)
            }
        }
    }

    func detail(questionID: UUID) throws -> BoardQuestionDetail? {
        try questions().first { $0.id == questionID }
    }

    @discardableResult
    func postQuestion(draft: inout QuestionDraft) throws -> UUID {
        let player = try requirePlayer()
        let title = BoardInput.text(draft.title)
        let body = BoardInput.text(draft.body)
        let tags = BoardInput.tags(draft.tags)
        guard BoardInput.validText(title, maxBytes: 480), BoardInput.validText(body, maxBytes: 12_000),
              BoardInput.validTags(tags) else { throw QuestionBoardError.invalidInput }
        let question = BoardQuestion(id: UUID(), authorID: player.id, authorName: player.nickname,
                                     title: title, body: body, tags: tags, createdAt: now())
        try store.update { append(.question(question), to: &$0) }
        draft = QuestionDraft()
        didSaveRecord()
        return question.id
    }

    @discardableResult
    func postAnswer(questionID: UUID, body input: String) throws -> UUID {
        let player = try requirePlayer()
        let body = BoardInput.text(input)
        guard BoardInput.validText(body, maxBytes: 12_000) else { throw QuestionBoardError.invalidInput }
        let date = now()
        let answer = BoardAnswer(id: UUID(), questionID: questionID, authorID: player.id,
                                 authorName: player.nickname, body: body, createdAt: date)
        try store.update { state in
            guard let detail = BoardProjection(state, playerID: player.id, now: date).questions
                .first(where: { $0.id == questionID }) else { throw QuestionBoardError.questionNotFound }
            guard detail.canReply, date >= detail.question.createdAt else { throw QuestionBoardError.repliesClosed }
            append(.answer(answer), to: &state)
        }
        didSaveRecord()
        return answer.id
    }

    func markResolved(questionID: UUID) throws {
        let player = try requirePlayer()
        let date = now()
        let changed = try store.update { state in
            guard let detail = BoardProjection(state, playerID: player.id, now: date).questions
                .first(where: { $0.id == questionID }) else { throw QuestionBoardError.questionNotFound }
            guard detail.question.authorID == player.id else { throw QuestionBoardError.notQuestionAuthor }
            guard detail.canResolve else { return false }
            let resolution = BoardResolution(id: UUID(), questionID: questionID, authorID: player.id,
                                             createdAt: max(date, detail.question.createdAt))
            append(.resolution(resolution), to: &state)
            return true
        }
        if changed { didSaveRecord() }
    }

    func deleteQuestion(questionID: UUID) throws {
        try deletePost(targetID: questionID) { state in
            guard case .question(let question)? = state.records[questionID] else { throw QuestionBoardError.questionNotFound }
            return [question.authorID]
        }
    }

    func deleteAnswer(answerID: UUID) throws {
        try deletePost(targetID: answerID) { state in
            guard case .answer(let answer)? = state.records[answerID] else { throw QuestionBoardError.answerNotFound }
            if case .question(let question)? = state.records[answer.questionID] {
                return answer.authorizedDeletionAuthors(questionAuthorID: question.authorID)
            }
            return answer.authorizedDeletionAuthors(questionAuthorID: nil)
        }
    }

    private func deletePost(targetID: UUID, authorizedAuthors: (BoardState) throws -> Set<PlayerID>) throws {
        let player = try requirePlayer()
        let date = now()
        let changed = try store.update(shouldSave: { $0 }) { state in
            let authors = try authorizedAuthors(state)
            guard authors.contains(player.id) else { throw QuestionBoardError.notAuthor }
            let alreadyDeleted = state.records.values.contains { record in
                guard case .deletion(let deletion) = record else { return false }
                return deletion.targetID == targetID && authors.contains(deletion.authorID)
            }
            guard !alreadyDeleted else { return false }
            let deletion = BoardDeletion(id: UUID(), targetID: targetID, authorID: player.id, createdAt: date)
            append(.deletion(deletion), to: &state)
            return true
        }
        if changed { didSaveRecord() }
    }

    func expertiseTags() throws -> [String] { try store.load().expertiseTags }

    func expertiseGenres() throws -> [String] {
        let player = try requirePlayer()
        let data = try store.load()
        let answered = answeredQuestions(in: projection(data).questions, by: player.id)
        return expertiseGenres(answered: answered, saved: data.expertiseTags)
    }

    /// 自分の回答が表示されている質問だけを数える（解決後・期限後に届いた回答は表示されないので数えない）。
    private func answeredQuestions(in questions: [BoardQuestionDetail], by playerID: PlayerID) -> [BoardQuestionDetail] {
        questions.filter { detail in detail.answers.contains { $0.authorID == playerID } }
    }

    private func expertiseGenres(answered: [BoardQuestionDetail], saved: [String]) -> [String] {
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        for detail in answered where detail.status == .resolved {
            for tag in BoardInput.tags(detail.question.tags) {
                let key = BoardInput.normalized(tag)
                counts[key, default: 0] += 1
                names[key] = names[key] ?? tag
            }
        }
        let ranked = counts.sorted { lhs, rhs in
            lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
        }.compactMap { names[$0.key] }
        // BoardInput.tags removes normalized duplicates while keeping the input order.
        return BoardInput.tags(ranked + saved)
    }

    func setExpertiseTags(_ values: [String]) throws {
        _ = try requirePlayer()
        let tags = BoardInput.tags(values)
        guard BoardInput.validTags(tags) else { throw QuestionBoardError.invalidInput }
        try store.update { $0.expertiseTags = tags }
        onChange?()
    }

    func homePreview() throws -> BoardHomePreview {
        let player = try requirePlayer()
        let data = try store.load()
        let questions = projection(data).questions
        let mine = questions.lazy.filter { $0.question.authorID == player.id }.compactMap { detail in
            detail.answers.last.map { BoardHomePreview.AnsweredQuestion(question: detail.question, answer: $0) }
        }.first
        let answered = answeredQuestions(in: questions, by: player.id)
        let expertise = Set(expertiseGenres(answered: answered, saved: data.expertiseTags).map(BoardInput.normalized))
        let experience = Set(answered.flatMap { $0.question.tags }.map(BoardInput.normalized))
        let candidates = questions.filter {
            $0.question.authorID != player.id && $0.canReply && $0.answers.isEmpty
        }
        let matching = candidates.first {
            !expertise.isDisjoint(with: $0.question.tags.map(BoardInput.normalized))
        }
        let familiar = candidates.first {
            !experience.isDisjoint(with: $0.question.tags.map(BoardInput.normalized))
        }
        return BoardHomePreview(myQuestion: mine, unansweredQuestion: (matching ?? familiar ?? candidates.first)?.question)
    }

    func notifications() throws -> [BoardNotification] {
        let player = try requirePlayer()
        let state = try store.load()
        return projection(state).notifications(for: player.id, readIDs: state.readNotificationIDs)
    }

    var unreadCount: Int { (try? notifications().filter { !$0.isRead }.count) ?? 0 }

    func markRead(notificationID: UUID) throws {
        let player = try requirePlayer()
        let date = now()
        let changed = try store.update { state in
            let notifications = BoardProjection(state, playerID: player.id, now: date)
                .notifications(for: player.id, readIDs: state.readNotificationIDs)
            guard notifications.contains(where: { $0.id == notificationID }) else { return false }
            return state.readNotificationIDs.insert(notificationID).inserted
        }
        if changed { onChange?() }
    }

    func tick(uptime: TimeInterval, sendingPaused: Bool = false) {
        sync.tick(uptime: uptime, sendingPaused: sendingPaused)
        if let nextExpiration, now() >= nextExpiration {
            self.nextExpiration = nil
            onChange?()
        }
    }

    private func projection(_ state: BoardState) -> BoardProjection {
        let projection = BoardProjection(state, playerID: currentPlayerID, now: now())
        nextExpiration = projection.questions.lazy.filter(\.canReply).map(\.expiresAt).min()
        return projection
    }

    private func requirePlayer() throws -> Player {
        guard let player = try loadPlayer() else { throw QuestionBoardError.playerUnavailable }
        return player
    }

    private func append(_ record: BoardRecord, to state: inout BoardState) {
        state.records[record.id] = record
        state.awaitingDelivery.insert(record.id)
    }

    private func didSaveRecord() {
        sync.recordsChanged()
        onChange?()
    }
}
