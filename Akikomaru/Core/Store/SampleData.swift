import Foundation

public struct SampleAssignment: Hashable {
    public enum Kind: Hashable {
        case assignment
        case exam
    }

    public let kind: Kind
    public let course: String
    public let title: String
    public let dueAt: Date
}

public enum SampleData {
    /// 課題・テストのサンプル（仮実装）。締切は固定の日付（JST 23:59）なので、日がたつと次のものに切り替わる。
    public static func assignments(now: Date) -> [SampleAssignment] {
        let calendar = Schedule.jstCalendar
        let samples: [(month: Int, day: Int, kind: SampleAssignment.Kind, course: String, title: String)] = [
            (12, 11, .assignment, "情報表現基礎", "レポート2"),
            (12, 14, .exam, "解析学II", "中間テスト"),
            (12, 16, .assignment, "プログラミング基礎", "演習7"),
            (12, 21, .exam, "英語", "小テスト"),
            (1, 15, .exam, "数学総合演習", "期末テスト")
        ]
        return samples.compactMap { sample in
            let year = sample.month == 12 ? 2026 : 2027
            guard let dueAt = calendar.date(from: DateComponents(year: year, month: sample.month, day: sample.day,
                                                                 hour: 23, minute: 59)) else { return nil }
            return SampleAssignment(kind: sample.kind, course: sample.course, title: sample.title, dueAt: dueAt)
        }
    }

    public static func nearestAssignment(now: Date) -> SampleAssignment? {
        nearestAssignment(in: assignments(now: now), now: now)
    }

    static func nearestAssignment(in assignments: [SampleAssignment], now: Date) -> SampleAssignment? {
        assignments.filter { $0.dueAt >= now }.min { $0.dueAt < $1.dueAt }
    }

    // 仕様外: 比較する1項目と端末への割り当ては初回登録時のニックネームで決める。
    public static func profile(for nickname: String) -> [String: String] {
        let matchesScript = nickname == Rules.demoBarName || nickname == Rules.demoDotName
        return matchesScript ? ["タグ:数学総合演習Ⅰ落単": "1"] : [:]
    }

    public struct HostPost: Equatable, Sendable {
        public let title: String
        public let category: String
        public let location: String
        public let details: String
        public let capacity: Int
    }

    public static let hostPosts = [
        HostPost(title: "空きコマにボードゲーム", category: "ゲーム", location: "学生ラウンジ",
                 details: "短いゲームを持ち寄ります。", capacity: 4),
        HostPost(title: "数学の復習会", category: "勉強", location: "図書館",
                 details: "分からなかった問題を一緒に解きます。", capacity: 3)
    ]

    public static let profileSettings = ["ニックネーム": Rules.demoBarName, "自己紹介": "空きコマに参加します。"]
    public static let achievements = ["はじめての完成", "クエストに参加"]

    public static let history: [HistoryEntry] = {
        // 仕様外: サンプル履歴の表示日時と識別子は固定する。
        var components = DateComponents(year: 2026, month: 12, day: 9, hour: 13, minute: 20)
        components.timeZone = Schedule.jstCalendar.timeZone
        let date = Schedule.jstCalendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
        let partner = Participant(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)),
                                  nickname: Rules.demoDotName, profile: profile(for: Rules.demoDotName))
        let session = Session(id: "sample-completion", kind: .realtime, startedAt: date,
                              floor: Rules.floors.first, participants: [partner], role: .bar)
        let points = Scoring.completion(matchingItems: 1, previouslyCompleted: false, kind: .realtime,
                                       reunionEnabled: false, rules: .realtime)
        let contact = Contact(judgmentID: 1, sessionID: session.id, partnerID: partner.id,
                              outcome: .completed(base: points.base, commonBonus: points.commonBonus,
                                                  reunionBonus: points.reunionBonus),
                              points: points.total, lifeChange: 0, occurredAt: date)
        return [HistoryEntry(session: session,
                             result: SessionResult(sessionID: session.id, finishReason: .completed, points: points),
                             contacts: [contact])]
    }()
}
