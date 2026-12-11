import Foundation

struct QuestResultRecord: Equatable {
    let value: PeerMessage.Result
    let session: Session
}

protocol ResultSink: AnyObject {
    @MainActor
    func record(result: QuestResultRecord, provisional: Bool) throws -> HistoryEntry?
}

final class StoreResultSink: ResultSink {
    let players: PlayerStore
    let history: HistoryStore
    let ranking: RankingStore
    let demo: DemoStore
    let flags: FeatureFlagsStore

    init(directory: URL) {
        players = PlayerStore(directory: directory)
        history = HistoryStore(directory: directory)
        ranking = RankingStore(directory: directory)
        demo = DemoStore(directory: directory)
        flags = FeatureFlagsStore(directory: directory)
    }

    func record(result: QuestResultRecord, provisional: Bool) throws -> HistoryEntry? {
        try save(result.value, session: result.session, provisional: provisional)
    }

    func save(_ value: PeerMessage.Result, session: Session, provisional: Bool) throws -> HistoryEntry {
        let result = SessionResult(sessionID: session.id, finishReason: value.reason,
                                   points: value.breakdown, isProvisional: provisional)
        let contacts = value.contacts ?? []
        if session.isDemo {
            guard let player = try players.player() else { throw HistoryStore.RecordError.playerMissing }
            return try demo.record(session: session, result: result, contacts: contacts, player: player)
        }
        return try history.record(session: session, result: result, contacts: contacts)
    }

    func importResults(_ results: [PeerMessage.SessionResult], session: Session) throws {
        let scores = results.map(\.score).filter { $0.sessionID == session.id }
        if session.isDemo {
            try demo.importEntries(scores, sessionID: session.id)
        } else {
            try ranking.importSessionEntries(scores)
        }
    }
}
