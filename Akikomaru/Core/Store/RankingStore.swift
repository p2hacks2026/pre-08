import Foundation

public struct RankingStore {
    private let file: JSONStore<StoredData>

    public init(directory: URL) {
        file = StoredData.file(in: directory)
    }

    /// 通常モードの台帳を返す。後半の ledgerSync の送信元にも使う。
    public func entries() throws -> [ScoreEntry] {
        try Self.entries(in: file.read(defaultValue: StoredData()), exchanging: false)
    }

    func exchangeEntries() throws -> [ScoreEntry] {
        try Self.entries(in: file.read(defaultValue: StoredData()), exchanging: true)
    }

    private static func entries(in data: StoredData, exchanging: Bool) -> [ScoreEntry] {
        var scores: [String: ScoreEntry] = [:]
        if let player = data.player {
            for entry in data.history {
                // 仕様外: 全員終了前に、通常回の本人の確定点を台帳で公開しない。
                if exchanging && !entry.result.isProvisional && entry.result.finishReason != .cancelled
                    && data.sharedSessionIDs?.contains(entry.session.id) != true {
                    continue
                }
                Self.merge(Self.score(for: entry, player: player), into: &scores)
            }
        }
        // 自分の得点は保存したリザルトからだけ作る。確定の得点は HistoryStore.record で確定のリザルトと
        // 同じ更新で置き換わるので、ランキングの点と XP・履歴がずれない（§5.8）。
        for entry in data.importedScores.values where entry.playerID != data.player?.id {
            Self.merge(entry, into: &scores)
        }
        return scores.values.sorted { $0.scoreID < $1.scoreID }
    }

    public func thisWeek(now: Date = Date()) throws -> [Ranking.Row] {
        Ranking.thisWeek(try entries(), now: now)
    }

    /// 通常モードの sessionResults / ledgerSync から受け取った得点を取り込む。
    /// 自分（PlayerStore の ID）の記録は取り込まない。自分の結果が仮の間は仮の記録が残り、
    /// 確定の得点は HistoryStore.record で確定のリザルトを保存するときに一緒に置き換わる。
    /// 他人の記録は確定を優先して取り込む。
    public func importEntries(_ entries: [ScoreEntry]) throws {
        try importEntries(entries, sessionEnded: false)
    }

    func importSessionEntries(_ entries: [ScoreEntry]) throws {
        try importEntries(entries, sessionEnded: true)
    }

    private func importEntries(_ entries: [ScoreEntry], sessionEnded: Bool) throws {
        guard !entries.isEmpty else { return }
        try file.update(defaultValue: StoredData()) { data in
            let me = data.player?.id
            for entry in entries where !entry.isDemo {
                if entry.playerID != me {
                    Self.merge(entry, into: &data.importedScores)
                } else if sessionEnded {
                    var sessions = data.sharedSessionIDs ?? []
                    sessions.insert(entry.sessionID)
                    data.sharedSessionIDs = sessions
                }
            }
        }
    }

    static func score(for entry: HistoryEntry, player: Player) -> ScoreEntry {
        ScoreEntry(sessionID: entry.session.id, playerID: player.id, nickname: player.nickname,
                   points: entry.result.total, startedAt: entry.session.startedAt,
                   isProvisional: entry.result.isProvisional, isDemo: entry.session.isDemo)
    }

    private static func merge(_ entry: ScoreEntry, into scores: inout [String: ScoreEntry]) {
        // 仕様外: 同じ確定状態の取り込みでは最初の記録を保持する。
        if let existing = scores[entry.scoreID], !(existing.isProvisional && !entry.isProvisional) {
            return
        }
        scores[entry.scoreID] = entry
    }
}
