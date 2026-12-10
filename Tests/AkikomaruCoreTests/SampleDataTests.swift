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

        // 締切は固定の日付なので、日がたつと次のサンプルに切り替わる
        let nextDay = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-12T09:00:00Z"))
        XCTAssertEqual(SampleData.nearestAssignment(now: nextDay)?.title, "中間テスト")
        let afterAll = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-02-01T00:00:00Z"))
        XCTAssertNil(SampleData.nearestAssignment(now: afterAll))
    }
}
