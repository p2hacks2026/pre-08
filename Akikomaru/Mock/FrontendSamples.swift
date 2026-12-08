import Foundation

enum FrontendSamples {
    static let myProfile = SampleProfile(
        faculty: "システム情報科学部",
        grade: "2年",
        bio: "空きコマはだいたい図書館かラウンジにいます。ボドゲとカフェ巡りが好き。気軽に話しかけてください。",
        tags: ["数学総合演習Ⅰ落単", "ボードゲーム", "カフェ巡り"]
    )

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
        Achievement(id: "a2", title: "つながり10人", desc: "10人と触れ合った", icon: "person.3", unlocked: true),
        Achievement(id: "a3", title: "早起き", desc: "9:10の回に参加した", icon: "sunrise", unlocked: true),
        Achievement(id: "a4", title: "なぞの人", desc: "「？」で50点貯めた", icon: "questionmark.circle", unlocked: false, progress: "20/50"),
        Achievement(id: "a5", title: "再会", desc: "同じ相手と3回完成させた", icon: "arrow.triangle.2.circlepath", unlocked: false, progress: "2/3"),
        Achievement(id: "a6", title: "TOP3入り", desc: "週のランキングで3位以内", icon: "trophy", unlocked: false, progress: "4位"),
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
