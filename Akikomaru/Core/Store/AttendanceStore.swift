import Foundation

public enum Attendance {
    public enum LocationStatus: Equatable, Sendable {
        case inside, insufficientAccuracy, outside
    }

    public static func points(at date: Date) -> Int {
        let calendar = Schedule.jstCalendar
        let day = calendar.startOfDay(for: date)
        func boundary(hour: Int, minute: Int) -> Date {
            day.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
        }

        let first = Rules.Attendance.firstClassCutoff
        if date <= boundary(hour: first.hour, minute: first.minute) { return first.points }
        for band in Rules.Attendance.laterBands where date < boundary(hour: band.hour, minute: band.minute) {
            return band.points
        }
        return Rules.Attendance.remainingPoints
    }

    public static func dayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Schedule.jstCalendar
        formatter.timeZone = Schedule.jstCalendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    public static func isFresh(locationTime: Date, requestedAt: Date, now: Date) -> Bool {
        locationTime >= requestedAt &&
            now.timeIntervalSince(locationTime) <= Rules.Attendance.maximumLocationAge
    }

    public static func locationStatus(distance: Double, horizontalAccuracy: Double) -> LocationStatus {
        guard (0...Rules.Attendance.maximumAccuracy).contains(horizontalAccuracy) else {
            return .insufficientAccuracy
        }
        return (0...Rules.Attendance.radius).contains(distance) ? .inside : .outside
    }

    static func demoTime(on date: Date) -> Date {
        let cutoff = Rules.Attendance.firstClassCutoff
        return Schedule.jstCalendar.startOfDay(for: date)
            .addingTimeInterval(TimeInterval(cutoff.hour * 3600 + cutoff.minute * 60))
    }
}

public struct AttendanceRecord: Codable, Equatable, Sendable {
    public let confirmedAt: Date
    public let points: Int
}

public struct AttendanceStore {
    public enum Outcome: Equatable, Sendable {
        case awarded(AttendanceRecord)
        case alreadyAwarded(AttendanceRecord)

        var isNewAward: Bool {
            if case .awarded = self { return true }
            return false
        }
    }

    private let file: JSONStore<StoredData>

    public init(directory: URL) {
        file = StoredData.file(in: directory)
    }

    public func record(on date: Date) throws -> AttendanceRecord? {
        try file.read(defaultValue: StoredData()).attendance?[Attendance.dayKey(for: date)]
    }

    @discardableResult
    public func checkIn(at date: Date) throws -> Outcome {
        try file.update(defaultValue: StoredData(), shouldSave: { (outcome: Outcome) in outcome.isNewAward }) { data in
            guard var player = data.player else { throw HistoryStore.RecordError.playerMissing }
            let outcome = Self.checkIn(at: date, records: &data.attendance)
            if outcome.isNewAward {
                player.totalXP = HistoryStore.totalXP(history: data.history, attendance: data.attendance)
                data.player = player
            }
            return outcome
        }
    }

    static func checkIn(at date: Date, records: inout [String: AttendanceRecord]?) -> Outcome {
        let day = Attendance.dayKey(for: date)
        if let existing = records?[day] { return .alreadyAwarded(existing) }
        let record = AttendanceRecord(confirmedAt: date, points: Attendance.points(at: date))
        if records == nil { records = [:] }
        records?[day] = record
        return .awarded(record)
    }
}
