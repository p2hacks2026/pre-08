import Foundation

public struct ScoreEntry: Codable, Equatable, Sendable {
    public let sessionID: String
    public let playerID: PlayerID
    public let nickname: String
    public let points: Int
    public let startedAt: Date
    public let isProvisional: Bool
    // 仕様外: 通常台帳への混入を防ぐ印。既存の得点JSONではこのキーを省略できる。
    private let demo: Bool?
    public var isDemo: Bool { demo == true }

    public var scoreID: String { "\(sessionID)/\(playerID.uuidString)" }

    public init(sessionID: String, playerID: PlayerID, nickname: String, points: Int,
                startedAt: Date, isProvisional: Bool = false, isDemo: Bool = false) {
        self.sessionID = sessionID
        self.playerID = playerID
        self.nickname = nickname
        self.points = points
        self.startedAt = startedAt
        self.isProvisional = isProvisional
        self.demo = isDemo ? true : nil
    }
}

public enum Ranking {
    public struct Row: Codable, Equatable, Sendable {
        public let rank: Int
        public let playerID: PlayerID
        public let nickname: String
        public let points: Int
    }

    public static func thisWeek(_ entries: [ScoreEntry], now: Date) -> [Row] {
        let week = Schedule.jstCalendar.dateInterval(of: .weekOfYear, for: now)!
        var unique: [String: ScoreEntry] = [:]
        for entry in entries {
            // 同じ得点IDがぶつかったら、確定を仮より優先する（§8）。
            // 仕様外: 同じ扱いどうしなら先に持っていた記録を残す。点の高さや時刻では選ばない。
            if let existing = unique[entry.scoreID],
               !(existing.isProvisional && !entry.isProvisional) {
                continue
            }
            unique[entry.scoreID] = entry
        }

        let weekly = unique.values.filter { $0.startedAt >= week.start && $0.startedAt < week.end }
        let totals = Dictionary(grouping: weekly, by: \.playerID).map { id, scores in
            // 仕様外: 名前は最新の記録から取得し、同時刻では得点ID順で決める。
            let latest = scores.max { ($0.startedAt, $0.scoreID) < ($1.startedAt, $1.scoreID) }!
            return (id: id, nickname: latest.nickname, points: scores.reduce(0) { $0 + $1.points })
        }.sorted {
            // 仕様外: 同順位の表示順はプレイヤーID順とする。
            if $0.points == $1.points { return $0.id.uuidString < $1.id.uuidString }
            return $0.points > $1.points
        }

        var rows: [Row] = []
        for (index, total) in totals.enumerated() {
            let rank = rows.last.flatMap { $0.points == total.points ? $0.rank : nil } ?? index + 1
            rows.append(Row(rank: rank, playerID: total.id, nickname: total.nickname, points: total.points))
        }
        return rows
    }
}
