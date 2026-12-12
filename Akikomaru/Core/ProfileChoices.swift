import Foundation

/// プロフィールの所属の選択肢（プルダウン）。未来大の学部・コース・学年。
/// 選んだ文字列をそのまま ProfileFields に保存するので、通信と共通点の比べ方は変わらない。
public enum ProfileChoices {
    public static let faculties = ["システム情報科学部"]
    public static let courses = ["情報システムコース", "情報デザインコース", "高度ICTコース",
                                 "複雑系コース", "知能システムコース"]
    public static let grades = ["1年", "2年", "3年", "4年"]

    /// 選択肢。以前に自由に書いた値は、消えないように選択肢の最後に残す
    public static func options(_ base: [String], keeping current: String) -> [String] {
        current.isEmpty || base.contains(current) ? base : base + [current]
    }
}
