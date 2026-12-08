import Foundation

public struct DemoStore {
    public enum StateError: Error, Equatable {
        case disabled, wrongSession
    }

    private let file: JSONStore<DemoData>

    public init(directory: URL) {
        file = JSONStore(directory: directory, filename: "demo.json")
    }

    public func load() throws -> DemoData {
        try file.read(defaultValue: DemoData())
    }

    public func setEnabled(_ enabled: Bool) throws {
        try file.update(defaultValue: DemoData()) { $0.isEnabled = enabled }
    }

    public func reset() throws {
        try file.update(defaultValue: DemoData()) { data in
            let enabled = data.isEnabled
            data = DemoData()
            data.isEnabled = enabled
        }
    }

    public func start(sessionID: String) throws {
        try file.update(defaultValue: DemoData()) { data in
            guard data.isEnabled else { throw StateError.disabled }
            data = DemoData()
            data.isEnabled = true
            data.sessionID = sessionID
        }
    }

    func importEntries(_ entries: [ScoreEntry], sessionID: String) throws {
        try file.update(defaultValue: DemoData()) { data in
            // 仕様外: 新しいデモを適用したあとに届いた前回分は破棄する。
            guard data.sessionID == sessionID else { return }
            for entry in entries where entry.isDemo && entry.sessionID == sessionID {
                Self.merge(entry, into: &data.scoreEntries)
            }
        }
    }

    @discardableResult
    public func record(session: Session, result: SessionResult,
                       contacts: [Contact], player: Player) throws -> HistoryEntry {
        guard session.isDemo else { throw HistoryStore.RecordError.wrongMode }
        return try file.update(defaultValue: DemoData()) { data in
            // 仕様外: 新しいデモの開始後に届いた前回の結果は破棄する。
            guard data.sessionID == session.id else { throw StateError.wrongSession }
            let entry = try HistoryStore.upsert(session: session, result: result, contacts: contacts,
                                                 in: &data.history, startingXP: Rules.demoStartXP)
            data.totalXP = Scoring.xp(after: entry.result.points, startingXP: Rules.demoStartXP)
            Self.merge(RankingStore.score(for: entry, player: player), into: &data.scoreEntries)
            return entry
        }
    }

    private static func merge(_ entry: ScoreEntry, into scores: inout [ScoreEntry]) {
        if let index = scores.firstIndex(where: { $0.scoreID == entry.scoreID }) {
            if scores[index].isProvisional { scores[index] = entry }
        } else {
            scores.append(entry)
        }
    }
}
