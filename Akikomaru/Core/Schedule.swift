import Foundation

public enum Schedule {
    public struct Occurrence: Codable, Equatable, Sendable {
        public let slot: Rules.Slot
        public let startAt: Date
        public let deadlineAt: Date
    }

    static var jstCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        calendar.firstWeekday = 2 // Monday (Gregorian weekday index)
        return calendar
    }

    public static func next(from now: Date) -> Occurrence {
        let calendar = jstCalendar
        let today = calendar.startOfDay(for: now)
        func occurrence(_ slot: Rules.Slot, on day: Date) -> Occurrence {
            let start = calendar.date(bySettingHour: slot.hour, minute: slot.minute, second: 0, of: day)!
            return Occurrence(slot: slot, startAt: start, deadlineAt: start.addingTimeInterval(-Rules.entryLeadTime))
        }

        // 仕様外: 開始時刻ちょうどは現在の開催枠を返す。参加可否は締切で判断する。
        for slot in Rules.slots {
            let candidate = occurrence(slot, on: today)
            if candidate.startAt >= now { return candidate }
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        return occurrence(Rules.slots[0], on: tomorrow)
    }
}
