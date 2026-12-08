import Foundation

/// 時刻の表示はすべて日本標準時（Asia/Tokyo）。端末のタイムゾーン設定に関係なくJSTで出す（要件定義書 §0、F1）。
enum JST {
    static let timeZone = TimeZone(identifier: "Asia/Tokyo")!
    static let locale = Locale(identifier: "ja_JP")

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.locale = locale
        c.firstWeekday = 2 // 週は月曜始まり
        return c
    }

    private static var cache: [String: DateFormatter] = [:]

    static func format(_ date: Date, _ pattern: String) -> String {
        let f: DateFormatter
        if let cached = cache[pattern] {
            f = cached
        } else {
            f = DateFormatter()
            f.calendar = Calendar(identifier: .gregorian)
            f.locale = locale
            f.timeZone = timeZone
            f.dateFormat = pattern
            cache[pattern] = f
        }
        return f.string(from: date)
    }

    /// 13:20
    static func time(_ date: Date) -> String { format(date, "H:mm") }
    /// 12月6日 土曜日
    static func dayHeader(_ date: Date) -> String { format(date, "M月d日 EEEE") }
    /// 12/6（土）
    static func shortDay(_ date: Date) -> String { format(date, "M/d（E）") }
    /// 12/6（土）13:20
    static func dayTime(_ date: Date) -> String { format(date, "M/d（E）H:mm") }

    /// 今日か明日か（「今日」「明日」それ以外は日付）
    static func relativeDay(_ date: Date, now: Date = Date()) -> String {
        let cal = calendar
        if cal.isDate(date, inSameDayAs: now) { return "今日" }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: tomorrow) {
            return "明日"
        }
        return shortDay(date)
    }

    /// 秒 → 09:58（残り時間）
    static func countdown(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// 秒 → 「3分12秒」「45秒」「1時間5分」
    static func duration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 3600 { return "\(s / 3600)時間\((s % 3600) / 60)分" }
        if s >= 60 { return "\(s / 60)分\(s % 60)秒" }
        return "\(s)秒"
    }
}
