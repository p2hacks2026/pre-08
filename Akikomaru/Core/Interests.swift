public enum Interests {
    public struct Genre: Identifiable, Hashable {
        public var id: String { name }
        public let name: String
        public let symbol: String
        public let items: [String]
    }

    // 学業系の8ジャンルは、知恵袋の質問ジャンルと得意分野にも使う。趣味・生活系は共通点だけ。
    public static let academicGenres: [Genre] = [
        Genre(name: "数学", symbol: "function",
              items: ["微積分", "線形代数", "統計", "数学総合演習", "離散数学"]),
        Genre(name: "プログラミング", symbol: "chevron.left.forwardslash.chevron.right",
              items: ["Swift", "Python", "Java", "C", "Web", "アルゴリズム"]),
        Genre(name: "AI・データ", symbol: "brain",
              items: ["機械学習", "深層学習", "データ分析", "生成AI"]),
        Genre(name: "情報デザイン", symbol: "paintpalette",
              items: ["UI/UX", "グラフィック", "映像", "Figma"]),
        Genre(name: "情報システム・ネットワーク", symbol: "network",
              items: ["ネットワーク", "セキュリティ", "データベース", "OS"]),
        Genre(name: "複雑系・科学", symbol: "atom",
              items: ["物理", "生物", "シミュレーション"]),
        Genre(name: "英語・語学", symbol: "character.book.closed",
              items: ["英語", "TOEIC", "第二外国語"]),
        Genre(name: "プロジェクト学習", symbol: "person.3.sequence",
              items: ["プロジェクト学習", "発表・スライド", "チーム開発"])
    ]

    public static let hobbyGenres: [Genre] = [
        Genre(name: "音楽", symbol: "music.note",
              items: ["J-POP", "ロック", "ボカロ", "楽器", "ライブ", "フェス"]),
        Genre(name: "ゲーム", symbol: "gamecontroller",
              items: ["スマホゲーム", "家庭用ゲーム", "PCゲーム", "ボードゲーム"]),
        Genre(name: "アニメ・漫画", symbol: "sparkles.tv",
              items: ["アニメ", "漫画", "ラノベ"]),
        Genre(name: "スポーツ", symbol: "figure.run",
              items: ["バスケ", "サッカー", "バレー", "ランニング", "筋トレ"]),
        Genre(name: "部活・サークル", symbol: "person.3",
              items: ["運動系", "文化系", "学生団体"]),
        Genre(name: "函館・グルメ", symbol: "fork.knife",
              items: ["ラーメン", "カフェ", "函館の観光"]),
        Genre(name: "進路", symbol: "briefcase",
              items: ["就活", "インターン", "院進学", "資格"])
    ]

    public static let genres: [Genre] = academicGenres + hobbyGenres

    public static let questionGenres: [String] = academicGenres.map(\.name)

    /// 共通点の選択肢。細かい項目ではなくジャンルそのものを選ぶ（広めにして、一致しやすくする）。
    /// 名前は質問のジャンル・得意分野と同じなので、学びの共通点と得意分野が同じことばになる。
    public struct CommonGroup: Identifiable, Hashable {
        public var id: String { title }
        public let title: String
        public let genres: [Genre]
    }

    public static let commonGroups: [CommonGroup] = [
        CommonGroup(title: "学び", genres: academicGenres),
        CommonGroup(title: "趣味・生活", genres: hobbyGenres)
    ]

    /// 共通点として選べる名前（15こ）
    public static let commonChoices: [String] = genres.map(\.name)
}
