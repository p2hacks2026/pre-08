import Foundation

struct BoardQuestion: Codable, Equatable, Identifiable {
    let id: UUID
    let authorID: PlayerID
    let authorName: String
    let title: String
    let body: String
    let tags: [String]
    let createdAt: Date

    var expiresAt: Date { createdAt.addingTimeInterval(168 * 60 * 60) }
}

struct BoardAnswer: Codable, Equatable, Identifiable {
    let id: UUID
    let questionID: UUID
    let authorID: PlayerID
    let authorName: String
    let body: String
    let createdAt: Date

    func authorizedDeletionAuthors(questionAuthorID: PlayerID?) -> Set<PlayerID> {
        var authors: Set<PlayerID> = [authorID]
        if let questionAuthorID { authors.insert(questionAuthorID) }
        return authors
    }
}

struct BoardResolution: Codable, Equatable, Identifiable {
    let id: UUID
    let questionID: UUID
    let authorID: PlayerID
    let createdAt: Date
}

struct BoardDeletion: Codable, Equatable {
    let id: UUID
    let targetID: UUID
    let authorID: PlayerID
    let createdAt: Date
}

enum BoardRecord: Codable, Equatable, Identifiable {
    case question(BoardQuestion)
    case answer(BoardAnswer)
    case resolution(BoardResolution)
    case deletion(BoardDeletion)

    var id: UUID {
        switch self {
        case .question(let value): return value.id
        case .answer(let value): return value.id
        case .resolution(let value): return value.id
        case .deletion(let value): return value.id
        }
    }
}

struct QuestionDraft: Equatable {
    var title = ""
    var body = ""
    var tags: [String] = []

    var hasEdits: Bool { !title.isEmpty || !body.isEmpty || !tags.isEmpty }
}

enum BoardQuestionStatus: Equatable {
    case acceptingAnswers
    case resolved
    case expiredUnresolved
}

struct BoardQuestionDetail: Identifiable, Equatable {
    let question: BoardQuestion
    let answers: [BoardAnswer]
    let status: BoardQuestionStatus
    let canResolve: Bool

    var id: UUID { question.id }
    var expiresAt: Date { question.expiresAt }
    var canReply: Bool { status == .acceptingAnswers }
}

struct BoardHomePreview: Equatable {
    struct AnsweredQuestion: Equatable {
        let question: BoardQuestion
        let answer: BoardAnswer

        var questionID: UUID { question.id }
    }

    let myQuestion: AnsweredQuestion?
    let unansweredQuestion: BoardQuestion?
}

struct BoardNotification: Identifiable, Equatable {
    let id: UUID
    let questionID: UUID
    let questionTitle: String
    let answerAuthorName: String
    let createdAt: Date
    let isRead: Bool
}

enum QuestionBoardError: Error, Equatable {
    case playerUnavailable
    case invalidInput
    case questionNotFound
    case repliesClosed
    case notQuestionAuthor
    case answerNotFound
    case notAuthor
}

enum BoardInput {
    static func text(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func normalized(_ value: String) -> String {
        text(value).folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "ja_JP"))
    }

    static func tags(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.map(text).filter { !$0.isEmpty && seen.insert(normalized($0)).inserted }
    }

    // 仕様外: 同期する1件の最大サイズを抑える。
    static func validText(_ value: String, maxBytes: Int) -> Bool {
        !text(value).isEmpty && value.utf8.count <= maxBytes
    }

    static func validTags(_ tags: [String]) -> Bool {
        tags.count <= 8 && tags.allSatisfy { validText($0, maxBytes: 96) }
    }
}

struct BoardState: Codable {
    var records: [UUID: BoardRecord] = [:]
    var awaitingDelivery: Set<UUID> = []
    var expertiseTags: [String] = []
    var readNotificationIDs: Set<UUID> = []
}

struct BoardProjection {
    let questions: [BoardQuestionDetail]

    init(_ state: BoardState, playerID: PlayerID?, now: Date) {
        var questions: [BoardQuestion] = []
        var answers: [UUID: [BoardAnswer]] = [:]
        var resolutions: [UUID: [BoardResolution]] = [:]
        var deletionAuthors: [UUID: Set<PlayerID>] = [:]
        for record in state.records.values {
            switch record {
            case .question(let question): questions.append(question)
            case .answer(let answer): answers[answer.questionID, default: []].append(answer)
            case .resolution(let resolution): resolutions[resolution.questionID, default: []].append(resolution)
            case .deletion(let deletion): deletionAuthors[deletion.targetID, default: []].insert(deletion.authorID)
            }
        }
        self.questions = questions
            .filter { deletionAuthors[$0.id]?.contains($0.authorID) != true }
            .sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
            .map { question in
                let resolvedAt = resolutions[question.id]?.lazy
                    .filter { $0.authorID == question.authorID && $0.createdAt >= question.createdAt }
                    .map(\.createdAt).min()
                let replies = (answers[question.id] ?? []).filter { answer in
                    let authorizedAuthors = answer.authorizedDeletionAuthors(questionAuthorID: question.authorID)
                    let deletions = deletionAuthors[answer.id] ?? []
                    return deletions.isDisjoint(with: authorizedAuthors)
                        && answer.createdAt >= question.createdAt && answer.createdAt < question.expiresAt
                        && (resolvedAt.map { answer.createdAt < $0 } ?? true)
                }
                .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
                let status: BoardQuestionStatus
                if resolvedAt != nil { status = .resolved }
                else if now >= question.expiresAt { status = .expiredUnresolved }
                else { status = .acceptingAnswers }
                return BoardQuestionDetail(question: question, answers: replies, status: status,
                                           canResolve: playerID == question.authorID && resolvedAt == nil)
            }
    }

    func notifications(for playerID: PlayerID, readIDs: Set<UUID>) -> [BoardNotification] {
        questions.filter { $0.question.authorID == playerID }.flatMap { detail in
            detail.answers.filter { $0.authorID != playerID }.map { answer in
                BoardNotification(id: answer.id, questionID: detail.id, questionTitle: detail.question.title,
                                  answerAuthorName: answer.authorName, createdAt: answer.createdAt,
                                  isRead: readIDs.contains(answer.id))
            }
        }
        .sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }
}

struct QuestionBoardStore {
    private let file: JSONStore<BoardState>

    init(directory: URL) {
        file = JSONStore(directory: directory, filename: "question-board.json")
    }

    func load() throws -> BoardState { try file.read(defaultValue: BoardState()) }

    func update<T>(shouldSave: (T) -> Bool = { _ in true },
                   _ change: (inout BoardState) throws -> T) throws -> T {
        try file.update(defaultValue: BoardState(), shouldSave: shouldSave, change)
    }

    func importRecords(_ records: [BoardRecord]) throws -> (changed: Bool, rejectedIDs: [UUID]) {
        try update { state in
            var changed = false
            var rejectedIDs: [UUID] = []
            for record in records {
                if let previous = state.records[record.id] {
                    guard previous == record else {
                        rejectedIDs.append(record.id)
                        continue
                    }
                } else {
                    state.records[record.id] = record
                    changed = true
                }
                // 受信元が保存済みの記録を送ってきたので、そこへの到達は確認できた。
                state.awaitingDelivery.remove(record.id)
            }
            return (changed, rejectedIDs)
        }
    }
}
