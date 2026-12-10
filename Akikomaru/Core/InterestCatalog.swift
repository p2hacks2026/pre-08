import Foundation

/// 共通点・得意分野・質問のジャンルに使う選択肢（自由記述をやめて、ジャンル → 項目の順に選ぶ）。
/// 選んだ項目は、いままでと同じく項目名のままプロフィールのタグ（`タグ:<項目>`）として保存・送信する。
/// 項目名はジャンルをまたいで重ならないようにする（どのジャンルの項目かを名前だけで決められるように）。
public enum InterestCatalog {
    public enum Kind: Sendable {
        /// 学業系：共通点・得意分野・質問のジャンルに使う
        case academic
        /// 趣味・生活系：共通点だけに使う
        case lifestyle
    }

    public struct Genre: Identifiable, Equatable, Sendable {
        public let name: String
        public let kind: Kind
        public let items: [String]
        public var id: String { name }
    }

    public static let academic: [Genre] = [
        Genre(name: "数学", kind: .academic, items: ["微積分", "線形代数", "統計", "数学総合演習", "離散数学"]),
        Genre(name: "プログラミング", kind: .academic, items: ["Swift", "Python", "Java", "C", "Web", "アルゴリズム"]),
        Genre(name: "AI・データ", kind: .academic, items: ["機械学習", "深層学習", "データ分析", "生成AI"]),
        Genre(name: "情報デザイン", kind: .academic, items: ["UI/UX", "グラフィック", "映像", "Figma"]),
        Genre(name: "情報システム・ネットワーク", kind: .academic, items: ["ネットワーク", "セキュリティ", "データベース", "OS"]),
        Genre(name: "複雑系・科学", kind: .academic, items: ["物理", "生物", "シミュレーション"]),
        Genre(name: "英語・語学", kind: .academic, items: ["英語", "TOEIC", "第二外国語"]),
        Genre(name: "プロジェクト学習", kind: .academic, items: ["プロジェクト学習", "発表・スライド", "チーム開発"]),
    ]

    public static let lifestyle: [Genre] = [
        Genre(name: "音楽", kind: .lifestyle, items: ["J-POP", "ロック", "ボカロ", "楽器", "ライブ", "フェス"]),
        Genre(name: "ゲーム", kind: .lifestyle, items: ["スマホ", "家庭用", "PC", "ボードゲーム", "FPS", "格ゲー"]),
        Genre(name: "アニメ・漫画", kind: .lifestyle, items: ["アニメ", "漫画", "ラノベ"]),
        Genre(name: "スポーツ", kind: .lifestyle, items: ["バスケ", "サッカー", "バレー", "ランニング", "筋トレ"]),
        Genre(name: "部活・サークル", kind: .lifestyle, items: ["運動系", "文化系", "学生団体"]),
        Genre(name: "函館・グルメ", kind: .lifestyle, items: ["ラーメン", "カフェ", "函館の観光"]),
        Genre(name: "進路", kind: .lifestyle, items: ["就活", "インターン", "院進学", "資格"]),
    ]

    public static var all: [Genre] { academic + lifestyle }

    /// 学業系の項目（得意分野と質問のジャンルの候補）
    public static var academicItems: [String] { academic.flatMap(\.items) }

    /// 項目が入っているジャンル。選択肢にない項目（以前の自由記述のタグなど）は nil
    public static func genre(of item: String) -> Genre? {
        all.first { $0.items.contains(item) }
    }
}
