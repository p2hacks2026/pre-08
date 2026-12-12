import Foundation

public enum ClassPeriods {
    public enum Status: Equatable, Sendable {
        case inPeriod(number: Int, endsAt: Date)
        case beforePeriod(number: Int, startsAt: Date)
        case finished
        case noClasses
    }

    private static let periods: [(start: (hour: Int, minute: Int), end: (hour: Int, minute: Int))] = [
        ((9, 0), (10, 30)),
        ((10, 40), (12, 10)),
        ((13, 10), (14, 40)),
        ((14, 50), (16, 20)),
        ((16, 30), (18, 0)),
        ((18, 10), (19, 40))
    ]

    public static func status(at date: Date) -> Status {
        let calendar = Schedule.jstCalendar
        let weekday = calendar.component(.weekday, from: date)
        if weekday == 1 || weekday == 7 { return .noClasses }

        let day = calendar.startOfDay(for: date)
        for (index, period) in periods.enumerated() {
            let number = index + 1
            let startsAt = calendar.date(bySettingHour: period.start.hour, minute: period.start.minute,
                                         second: 0, of: day)!
            if date < startsAt { return .beforePeriod(number: number, startsAt: startsAt) }

            let endsAt = calendar.date(bySettingHour: period.end.hour, minute: period.end.minute,
                                       second: 0, of: day)!
            if date < endsAt { return .inPeriod(number: number, endsAt: endsAt) }
        }
        return .finished
    }
}
