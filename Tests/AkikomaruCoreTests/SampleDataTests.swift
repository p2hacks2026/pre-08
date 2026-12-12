import Foundation
import XCTest
@testable import AkikomaruCore

final class SampleDataTests: XCTestCase {
    func testNearestAssignmentSkipsPastDeadlines() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-10T09:00:00Z"))
        let expectedDeadline = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-11T14:59:00Z"))
        let samples = SampleData.assignments(now: now)
        let nearest = try XCTUnwrap(SampleData.nearestAssignment(now: now))
        XCTAssertEqual(nearest.dueAt, expectedDeadline)
        XCTAssertEqual(nearest.title, "レポート2")

        let past = SampleAssignment(kind: .exam, course: "解析学II", title: "小テスト",
                                    dueAt: now.addingTimeInterval(-1))
        let unsorted = [past] + Array(samples.reversed())
        XCTAssertEqual(SampleData.nearestAssignment(in: unsorted, now: now), nearest)
        XCTAssertEqual(SampleData.nearestAssignment(in: unsorted, now: nearest.dueAt), nearest)
        XCTAssertNil(SampleData.nearestAssignment(in: [past], now: now))

        // 締切はその日から数えるので、いつ開いても翌日 23:59（JST）の締切が最も近い
        for iso in ["2026-12-11T14:59:59Z", "2026-12-11T15:00:00Z", "2027-02-01T00:00:00Z"] {
            let day = try XCTUnwrap(ISO8601DateFormatter().date(from: iso))
            let first = try XCTUnwrap(SampleData.nearestAssignment(now: day))
            XCTAssertEqual(first.title, "レポート2")
            XCTAssertTrue(first.dueAt > day)
            XCTAssertLessThanOrEqual(first.dueAt.timeIntervalSince(day), 48 * 3600)
            XCTAssertEqual(SampleData.assignments(now: day).count, 5)
        }
    }
}
