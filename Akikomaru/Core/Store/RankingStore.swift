import Foundation

public struct RankingStore {
    private let file: JSONStore<StoredData>

    public init(directory: URL) {
        file = StoredData.file(in: directory)
    }

    /// 通常モードの台帳を返す。後半の ledgerSync の送信元にも使う。
    public func entries() throws -> [ScoreEntry] {
        let data = try file.read(defaultValue: StoredData())
        var scores: [String: ScoreEntry] = [:]
        if let player = data.player {
            for entry in data.history {
                Self.merge(Self.score(for: entry, player: player), into: &scores)
            }
        }
        // 仕様外: 同じ確定状態の自分の記録はローカルのリザルトを優先する。
        for entry in data.importedScores.values {
            Self.merge(entry, into: &scores)
        }
        return scores.values.sorted { $0.scoreID < $1.scoreID }
    }

    public func thisWeek(now: Date = Date()) throws -> [Ranking.Row] {
        Ranking.thisWeek(try entries(), now: now)
    }

    /// 通常モードの sessionResults / ledgerSync から受け取った得点を取り込む。
    public func importEntries(_ entries: [ScoreEntry]) throws {
        guard !entries.isEmpty else { return }
        try file.update(defaultValue: StoredData()) { data in
            for entry in entries where !entry.isDemo {
                Self.merge(entry, into: &data.importedScores)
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
