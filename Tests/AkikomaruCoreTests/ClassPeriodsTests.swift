import Foundation
import XCTest
@testable import AkikomaruCore

final class ClassPeriodsTests: XCTestCase {
    func testFirstPeriodAndMorningBreak() {
        XCTAssertEqual(ClassPeriods.status(at: date(0)), .beforePeriod(number: 1, startsAt: date(9)))
        XCTAssertEqual(ClassPeriods.status(at: date(9)), .inPeriod(number: 1, endsAt: date(10, 30)))
        XCTAssertEqual(ClassPeriods.status(at: date(10, 29, 59)), .inPeriod(number: 1, endsAt: date(10, 30)))
        XCTAssertEqual(ClassPeriods.status(at: date(10, 30)), .beforePeriod(number: 2, startsAt: date(10, 40)))
        XCTAssertEqual(ClassPeriods.status(at: date(10, 39)), .beforePeriod(number: 2, startsAt: date(10, 40)))
        XCTAssertEqual(ClassPeriods.status(at: date(10, 40)), .inPeriod(number: 2, endsAt: date(12, 10)))
    }

    func testLunchBreakAndAfternoonPeriods() {
        XCTAssertEqual(ClassPeriods.status(at: date(12, 10)), .beforePeriod(number: 3, startsAt: date(13, 10)))
        XCTAssertEqual(ClassPeriods.status(at: date(13, 9, 59)), .beforePeriod(number: 3, startsAt: date(13, 10)))
        XCTAssertEqual(ClassPeriods.status(at: date(13, 10)), .inPeriod(number: 3, endsAt: date(14, 40)))
        XCTAssertEqual(ClassPeriods.status(at: date(14, 40)), .beforePeriod(number: 4, startsAt: date(14, 50)))
        XCTAssertEqual(ClassPeriods.status(at: date(14, 50)), .inPeriod(number: 4, endsAt: date(16, 20)))
        XCTAssertEqual(ClassPeriods.status(at: date(16, 20)), .beforePeriod(number: 5, startsAt: date(16, 30)))
        XCTAssertEqual(ClassPeriods.status(at: date(16, 30)), .inPeriod(number: 5, endsAt: date(18)))
        XCTAssertEqual(ClassPeriods.status(at: date(18)), .beforePeriod(number: 6, startsAt: date(18, 10)))
        XCTAssertEqual(ClassPeriods.status(at: date(18, 10)), .inPeriod(number: 6, endsAt: date(19, 40)))
        XCTAssertEqual(ClassPeriods.status(at: date(19, 40)), .finished)
    }

    func testWeekendStartsAtJSTMidnight() {
        let saturday = ISO8601DateFormatter().date(from: "2026-12-11T15:00:00Z")!
        XCTAssertEqual(ClassPeriods.status(at: saturday.addingTimeInterval(-1)), .finished)
        XCTAssertEqual(ClassPeriods.status(at: saturday), .noClasses)
        XCTAssertEqual(ClassPeriods.status(at: saturday.addingTimeInterval(9 * 3600)), .noClasses)
        XCTAssertEqual(ClassPeriods.status(at: saturday.addingTimeInterval(33 * 3600)), .noClasses)
    }

    private func date(_ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        Schedule.jstCalendar.date(from: DateComponents(year: 2026, month: 12, day: 11,
                                                        hour: hour, minute: minute, second: second))!
    }
}
