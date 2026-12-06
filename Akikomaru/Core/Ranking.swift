import Foundation

public struct ScoreEntry: Codable, Equatable, Sendable {
    public let sessionID: String
    public let playerID: PlayerID
    public let nickname: String
    public let points: Int
    public let startedAt: Date
    public let isProvisional: Bool

    public var scoreID: String { "\(sessionID)/\(playerID.uuidString)" }

    public init(sessionID: String, playerID: PlayerID, nickname: String, points: Int,
                startedAt: Date, isProvisional: Bool = false) {
        self.sessionID = sessionID
        self.playerID = playerID
        self.nickname = nickname
        self.points = points
        self.startedAt = startedAt
        self.isProvisional = isProvisional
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
            if let existing = unique[entry.scoreID] {
                if existing.isProvisional != entry.isProvisional {
                    if entry.isProvisional { continue }
                } else {
                    // 仕様外: 同じ確定度の衝突では開始時刻、点、名前の順で大きい記録を採用する。
                    if (existing.startedAt, existing.points, existing.nickname)
                        >= (entry.startedAt, entry.points, entry.nickname) { continue }
                }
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
