import Foundation

// 読み取り用のサンプル（要件定義書 §6.2 最後の項目）。
// ランキング（RankingStore）、履歴（HistoryStore）、ホスト、プロフィール、実績は、
// バックの窓口ができるまでここから表示する。本物ができたら差し替える。

// MARK: - 開催時刻（表示用）

enum Schedule {
    /// リアルタイムクエストの開催時刻（JST、§5.2。暫定）。
    /// 本来はRulesが持つ値。ホームの「今日の開催」の表示にだけ使う。
    static let slots: [(hour: Int, minute: Int)] = [
        (9, 10), (9, 40), (10, 50), (11, 20), (13, 20), (13, 50),
        (15, 0), (15, 30), (16, 40), (17, 10), (18, 0),
    ]

    /// 1.5倍の回（9:10と18:00）
    static func isBonusSlot(hour: Int, minute: Int) -> Bool {
        (hour == 9 && minute == 10) || (hour == 18 && minute == 0)
    }

    static func label(hour: Int, minute: Int) -> String {
        String(format: "%d:%02d", hour, minute)
    }

    /// 指定した日（JST）の各回の開始時刻
    static func dates(on day: Date) -> [Date] {
        let cal = JST.calendar
        let start = cal.startOfDay(for: day)
        return slots.compactMap { cal.date(bySettingHour: $0.hour, minute: $0.minute, second: 0, of: start) }
    }

    /// 次の開催（Mockで使う）。18:00を過ぎたら翌日の9:10。
    static func nextStart(after now: Date) -> Date {
        if let today = dates(on: now).first(where: { $0.addingTimeInterval(-60) > now }) {
            return today
        }
        let tomorrow = JST.calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return dates(on: tomorrow).first ?? tomorrow
    }
}

// MARK: - プロフィール

enum SampleData {
    static let myProfile = SampleProfile(
        faculty: "システム情報科学部",
        grade: "2年",
        bio: "空きコマはだいたい図書館かラウンジにいます。ボドゲとカフェ巡りが好き。気軽に話しかけてください。",
        tags: ["数学総合演習Ⅰ落単", "ボードゲーム", "カフェ巡り"]
    )

    static let minori = PartnerSummary(
        id: "p-minori", nickname: "みのり", level: 2,
        profile: SampleProfile(
            faculty: "システム情報科学部", grade: "2年",
            bio: "朝は弱いけど1限はがんばってます。おすすめのパン屋を教えてください。",
            tags: ["数学総合演習Ⅰ落単", "パン屋巡り", "軽音"]
        ),
        commonItems: ["数学総合演習Ⅰ落単"]
    )

    static let shinnosuke = PartnerSummary(
        id: "p-shinnosuke", nickname: "しんのすけ", level: 2,
        profile: SampleProfile(
            faculty: "システム情報科学部", grade: "2年",
            bio: "フロント担当。昼休みはだいたい食堂の窓ぎわにいます。",
            tags: ["数学総合演習Ⅰ落単", "写真", "ラーメン"]
        ),
        commonItems: ["数学総合演習Ⅰ落単"]
    )

    static let third = PartnerSummary(
        id: "p-hibiki", nickname: "ひびき", level: 2,
        profile: SampleProfile(
            faculty: "システム情報科学部", grade: "2年",
            bio: "音ゲーとボドゲが好きです。",
            tags: ["音ゲー", "ボードゲーム"]
        ),
        commonItems: []
    )

    // MARK: - ランキング（今週）

    struct RankEntry: Identifiable {
        var id: String
        var nickname: String
        var level: Int
        var points: Int
        var isMe: Bool = false
    }

    /// 今週のポイント（サンプル）。順位は同点を同じ順位にする（1、1、3）
    static func weeklyRanking(myName: String) -> [RankEntry] {
        [
            RankEntry(id: "r1", nickname: "こうじろう", level: 6, points: 128),
            RankEntry(id: "r2", nickname: "みのり", level: 5, points: 96),
            RankEntry(id: "r3", nickname: "かわかみ", level: 5, points: 96),
            RankEntry(id: "r4", nickname: myName.isEmpty ? "あなた" : myName, level: 4, points: 74, isMe: true),
            RankEntry(id: "r5", nickname: "ひびき", level: 4, points: 61),
            RankEntry(id: "r6", nickname: "さくら", level: 3, points: 45),
            RankEntry(id: "r7", nickname: "はると", level: 3, points: 40),
            RankEntry(id: "r8", nickname: "ゆい", level: 2, points: 22),
            RankEntry(id: "r9", nickname: "そうた", level: 2, points: 22),
            RankEntry(id: "r10", nickname: "りん", level: 1, points: 6),
        ]
    }

    /// 同点は同じ順位（1位が2人なら次は3位）。表示のための並べ替えだけで、点の計算はしない。
    static func ranks(of entries: [RankEntry]) -> [(rank: Int, entry: RankEntry)] {
        let sorted = entries.sorted { $0.points > $1.points }
        var result: [(Int, RankEntry)] = []
        for (i, e) in sorted.enumerated() {
            if i > 0, sorted[i - 1].points == e.points {
                result.append((result[i - 1].0, e))
            } else {
                result.append((i + 1, e))
            }
        }
        return result.map { (rank: $0.0, entry: $0.1) }
    }

    // MARK: - 履歴

    enum HistoryOutcome: String {
        case completed = "完成"
        case failed = "失敗"
        case left = "途中終了"
        case cancelled = "中止"
    }

    struct HistoryItem: Identifiable {
        var id: String
        var startAt: Date
        var slot: String
        var outcome: HistoryOutcome
        var detail: String
        var partners: [String]
        var breakdown: PointBreakdown
        var award: Int = 0
        var isProvisional: Bool = false

        var total: Int { breakdown.base + breakdown.question + breakdown.common + breakdown.reunion + breakdown.timeBonus + award }
    }

    static func history(now: Date = Date()) -> [HistoryItem] {
        let cal = JST.calendar
        func at(_ daysAgo: Int, _ h: Int, _ m: Int) -> Date {
            let day = cal.date(byAdding: .day, value: -daysAgo, to: now) ?? now
            return cal.date(bySettingHour: h, minute: m, second: 0, of: day) ?? now
        }
        return [
            HistoryItem(id: "h1", startAt: at(0, 9, 10), slot: "9:10", outcome: .completed, detail: "「！」完成",
                        partners: ["みのり", "ひびき"],
                        breakdown: PointBreakdown(base: 10, question: 1, common: 5, reunion: 2, timeBonus: 9)),
            HistoryItem(id: "h2", startAt: at(1, 13, 50), slot: "13:50", outcome: .failed, detail: "ライフ0",
                        partners: ["こうじろう", "さくら"],
                        breakdown: PointBreakdown(base: 5, question: 1, common: 0, reunion: 0, timeBonus: 0)),
            HistoryItem(id: "h3", startAt: at(1, 11, 20), slot: "11:20", outcome: .cancelled, detail: "参加者が2人に満たなかった",
                        partners: [],
                        breakdown: PointBreakdown(base: 0, question: 0, common: 0, reunion: 0, timeBonus: 0), award: 1),
            HistoryItem(id: "h4", startAt: at(2, 15, 30), slot: "15:30", outcome: .left, detail: "途中で抜けた",
                        partners: ["はると"],
                        breakdown: PointBreakdown(base: 0, question: 1, common: 0, reunion: 0, timeBonus: 0),
                        isProvisional: true),
            HistoryItem(id: "h5", startAt: at(3, 18, 0), slot: "18:00", outcome: .completed, detail: "「！」完成",
                        partners: ["みのり"],
                        breakdown: PointBreakdown(base: 10, question: 0, common: 5, reunion: 0, timeBonus: 7)),
        ]
    }

    /// 完成した相手ごとの回数（リアルタイムクエストのみ）
    static let completedPartners: [(name: String, count: Int)] = [
        ("みのり", 2), ("ひびき", 1),
    ]

    // MARK: - ホストの掲示板（F11、仮実装）

    enum Category: String, CaseIterable, Identifiable {
        case game = "ゲーム"
        case study = "勉強"
        case sport = "運動"
        case meal = "ごはん"
        case talk = "おしゃべり"
        var id: String { rawValue }
    }

    struct Recruit: Identifiable, Hashable {
        var id: String
        var title: String
        var host: String
        var hostLevel: Int
        var category: Category
        var activity: String
        var location: String
        var start: String
        var end: String
        var current: Int
        var capacity: Int
        var body: String
        var members: [String]
        var grades: String
        var postedAgo: String
    }

    static let recruits: [Recruit] = [
        Recruit(id: "r1", title: "スマブラ4人でワイワイ対戦しよう", host: "たくみ", hostLevel: 5, category: .game,
                activity: "Switchで大乱闘（初心者歓迎）", location: "学生ホール 2F ラウンジ", start: "12:40", end: "13:20",
                current: 2, capacity: 4,
                body: "コントローラーを2個持っていきます。上手い下手は関係なく楽しめればOK。昼ごはんを食べながらでも大丈夫です。",
                members: ["たくみ", "はると"], grades: "全学年", postedAgo: "5分前"),
        Recruit(id: "r2", title: "レポートもくもく会", host: "みお", hostLevel: 3, category: .study,
                activity: "各自のレポート・課題を進める", location: "図書館 グループ学習室", start: "13:20", end: "14:50",
                current: 3, capacity: 6,
                body: "締め切り前の人、一緒に集中しましょう。分からないところは教え合いもOK。途中参加・途中退出も自由です。",
                members: ["みお", "りん", "ゆい"], grades: "1・2年", postedAgo: "12分前"),
        Recruit(id: "r3", title: "体育館でバドミントン", host: "こうき", hostLevel: 2, category: .sport,
                activity: "ダブルスで軽く打ち合い", location: "体育館", start: "15:00", end: "16:30",
                current: 1, capacity: 4,
                body: "ラケットは貸し出しがあります。動きやすい服装でお願いします。運動不足を解消しましょう。",
                members: ["こうき"], grades: "全学年", postedAgo: "20分前"),
        Recruit(id: "r4", title: "食堂の新メニューを食べに行こう", host: "ゆい", hostLevel: 4, category: .meal,
                activity: "限定の担々麺を食べる", location: "食堂", start: "12:10", end: "12:50",
                current: 2, capacity: 3,
                body: "今週限定の担々麺が気になっています。一人だと行きづらいので、一緒に行ける人を募集します。",
                members: ["ゆい", "そうた"], grades: "全学年", postedAgo: "32分前"),
        Recruit(id: "r5", title: "TOEIC単語クイズを出し合おう", host: "りん", hostLevel: 3, category: .study,
                activity: "単語帳でクイズを出し合う", location: "モール 1F", start: "16:40", end: "17:20",
                current: 1, capacity: 3,
                body: "来月のTOEICに向けて、ゲーム感覚で単語を覚えたいです。レベルは問いません。",
                members: ["りん"], grades: "全学年", postedAgo: "1時間前"),
        Recruit(id: "r6", title: "初対面歓迎、ゆるっとおしゃべり", host: "はると", hostLevel: 3, category: .talk,
                activity: "お菓子をつまみながら雑談", location: "モール 3F", start: "13:20", end: "14:00",
                current: 3, capacity: 5,
                body: "学部・学年バラバラで集まって話しましょう。お菓子を持っていきます。",
                members: ["はると", "あおい", "けんと"], grades: "全学年", postedAgo: "1時間前"),
    ]

    // MARK: - 実績と報酬（F12、仮実装）

    struct Achievement: Identifiable {
        var id: String
        var title: String
        var desc: String
        var icon: String
        var unlocked: Bool
        var progress: String? = nil
    }

    static let achievements: [Achievement] = [
        Achievement(id: "a1", title: "はじめの一歩", desc: "初めて「！」を完成させた", icon: "figure.walk", unlocked: true),
        Achievement(id: "a2", title: "つながり10人", desc: "10人と触れ合った", icon: "person.3.fill", unlocked: true),
        Achievement(id: "a3", title: "早起き", desc: "9:10の回に参加した", icon: "sunrise.fill", unlocked: true),
        Achievement(id: "a4", title: "なぞの人", desc: "「？」で50点貯めた", icon: "questionmark.circle.fill", unlocked: false, progress: "20/50"),
        Achievement(id: "a5", title: "再会", desc: "同じ相手と3回完成させた", icon: "arrow.triangle.2.circlepath", unlocked: false, progress: "2/3"),
        Achievement(id: "a6", title: "TOP3入り", desc: "週のランキングで3位以内", icon: "trophy.fill", unlocked: false, progress: "4位"),
    ]

    struct Reward: Identifiable {
        var id: String
        var title: String
        var condition: String
        var owned: Bool
    }

    static let rewards: [Reward] = [
        Reward(id: "t1", title: "称号「スキマの達人」", condition: "週のランキング1位", owned: false),
        Reward(id: "t2", title: "称号「つなぐ人」", condition: "週のランキング3位以内", owned: false),
        Reward(id: "t3", title: "称号「ルーキー」", condition: "レベル2に到達", owned: true),
    ]
}
