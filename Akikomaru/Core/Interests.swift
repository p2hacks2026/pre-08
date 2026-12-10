public enum Interests {
    public struct Genre: Identifiable, Hashable {
        public var id: String { name }
        public let name: String
        public let symbol: String
        public let items: [String]
    }

    public static let genres: [Genre] = [
        Genre(name: "数学", symbol: "function",
              items: ["数学総合演習", "解析学", "線形代数", "確率・統計", "離散数学"]),
        Genre(name: "プログラミング", symbol: "chevron.left.forwardslash.chevron.right",
              items: ["Swift", "Python", "Java", "C言語", "Web開発", "競技プログラミング"]),
        Genre(name: "AI・データ", symbol: "brain",
              items: ["機械学習", "深層学習", "生成AI", "データ分析", "画像認識"]),
        Genre(name: "情報デザイン", symbol: "paintpalette",
              items: ["UI/UXデザイン", "グラフィックデザイン", "3DCG", "映像制作", "Figma"]),
        Genre(name: "英語・語学", symbol: "character.book.closed",
              items: ["英会話", "TOEIC", "韓国語", "中国語", "留学"]),
        Genre(name: "物理・理科", symbol: "atom",
              items: ["物理学", "化学", "生物学", "電子工学", "ロボット"]),
        Genre(name: "音楽", symbol: "music.note",
              items: ["J-POP", "ロック", "ボカロ", "アニソン", "K-POP", "楽器演奏"]),
        Genre(name: "ゲーム", symbol: "gamecontroller",
              items: ["スマホゲーム", "対戦ゲーム", "RPG", "音ゲー", "ボードゲーム", "ゲーム制作"]),
        Genre(name: "スポーツ", symbol: "figure.run",
              items: ["サッカー", "バスケットボール", "野球", "バレーボール", "筋トレ", "ランニング"]),
        Genre(name: "アニメ・漫画", symbol: "sparkles.tv",
              items: ["アニメ", "漫画", "ライトノベル", "映画", "VTuber"]),
        Genre(name: "部活・サークル", symbol: "person.3",
              items: ["運動系サークル", "文化系サークル", "学園祭", "ボランティア"]),
        Genre(name: "就活・インターン", symbol: "briefcase",
              items: ["インターン", "就活", "資格勉強", "大学院進学"]),
        Genre(name: "函館の暮らし", symbol: "house",
              items: ["カフェめぐり", "ラーメン", "函館観光", "一人暮らし", "アルバイト"])
    ]

    public static let questionGenres: [String] = genres.prefix(6).map(\.name)
        + ["履修・単位", "課題・レポート", "学内生活", "就活・インターン", "その他"]
}
