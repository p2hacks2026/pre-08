import Foundation
import XCTest
@testable import AkikomaruCore

final class AttendanceTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    func testPointsAtJSTBoundaries() {
        let cases = [
            (8, 59, 0, 10), (9, 0, 0, 10), (9, 0, 1, 5), (9, 29, 59, 5),
            (9, 30, 0, 4), (10, 29, 59, 4), (10, 30, 0, 3), (11, 29, 59, 3),
            (11, 30, 0, 2), (12, 29, 59, 2), (12, 30, 0, 1), (23, 59, 0, 1)
        ]
        for (hour, minute, second, expected) in cases {
            XCTAssertEqual(Attendance.points(at: date(hour, minute, second)), expected,
                           "\(hour):\(minute):\(second) JST")
        }
        XCTAssertEqual(Attendance.points(at: date(9).addingTimeInterval(0.001)), 5)
    }

    func testJSTDayChangesAtMidnight() {
        let utc = ISO8601DateFormatter()
        let midnight = utc.date(from: "2026-12-10T15:00:00Z")!
        XCTAssertEqual(Attendance.dayKey(for: midnight.addingTimeInterval(-1)), "2026-12-10")
        XCTAssertEqual(Attendance.dayKey(for: midnight), "2026-12-11")
        XCTAssertEqual(Attendance.points(at: midnight), 10)
    }

    func testLocationFreshness() {
        let requestedAt = date(9)
        let now = requestedAt.addingTimeInterval(70)

        XCTAssertFalse(Attendance.isFresh(locationTime: requestedAt.addingTimeInterval(-1),
                                          requestedAt: requestedAt, now: requestedAt))
        XCTAssertTrue(Attendance.isFresh(locationTime: requestedAt.addingTimeInterval(11),
                                         requestedAt: requestedAt, now: now))
        XCTAssertFalse(Attendance.isFresh(locationTime: requestedAt.addingTimeInterval(9),
                                          requestedAt: requestedAt, now: now))
        XCTAssertTrue(Attendance.isFresh(locationTime: requestedAt.addingTimeInterval(10),
                                         requestedAt: requestedAt, now: now))
        XCTAssertTrue(Attendance.isFresh(locationTime: requestedAt, requestedAt: requestedAt, now: now.addingTimeInterval(-10)))
    }

    func testLocationRadiusAndAccuracy() {
        XCTAssertEqual(Attendance.locationStatus(distance: 0, horizontalAccuracy: 0), .inside)
        XCTAssertEqual(Attendance.locationStatus(distance: 299, horizontalAccuracy: 100), .inside)
        XCTAssertEqual(Attendance.locationStatus(distance: 300, horizontalAccuracy: 100), .inside)
        XCTAssertEqual(Attendance.locationStatus(distance: 301, horizontalAccuracy: 100), .outside)
        XCTAssertEqual(Attendance.locationStatus(distance: 0, horizontalAccuracy: 101), .insufficientAccuracy)
        XCTAssertEqual(Attendance.locationStatus(distance: 301, horizontalAccuracy: -1), .insufficientAccuracy)
    }

    func testAwardsOncePerJSTDayAcrossStoreInstances() throws {
        let players = PlayerStore(directory: directory)
        try players.loadOrCreate(nickname: "学生")
        let store = AttendanceStore(directory: directory)
        let first = date(23, 59, 59)
        let record = AttendanceRecord(confirmedAt: first, points: 1)
        XCTAssertEqual(try store.checkIn(at: first), .awarded(record))
        let restarted = AttendanceStore(directory: directory)
        XCTAssertEqual(try restarted.checkIn(at: first.addingTimeInterval(-60)), .alreadyAwarded(record))
        XCTAssertEqual(try players.player()?.totalXP, Rules.xpPerPoint)

        let next = first.addingTimeInterval(1)
        XCTAssertEqual(try restarted.checkIn(at: next), .awarded(.init(confirmedAt: next, points: 10)))
        XCTAssertEqual(try players.player()?.totalXP, 11 * Rules.xpPerPoint)
    }

    func testQuestAndAttendanceBothContributeToXPButOnlyQuestRanks() throws {
        let players = PlayerStore(directory: directory)
        let player = try players.loadOrCreate(nickname: "学生")
        let history = HistoryStore(directory: directory)
        let ranking = RankingStore(directory: directory)
        let first = Session(id: "first", kind: .realtime, startedAt: date(8), participants: [player.participant()])
        try history.record(session: first, result: result(for: first, points: 18), contacts: [])
        let scoresBefore = try ranking.entries()
        let exchangeBefore = try ranking.exchangeEntries()
        try AttendanceStore(directory: directory).checkIn(at: date(9))
        XCTAssertEqual(try players.player()?.totalXP, 28 * Rules.xpPerPoint)
        XCTAssertEqual(try ranking.entries(), scoresBefore)
        XCTAssertEqual(try ranking.exchangeEntries(), exchangeBefore)

        let second = Session(id: "second", kind: .realtime, startedAt: date(10), participants: [player.participant()])
        let secondEntry = try history.record(session: second, result: result(for: second, points: 4), contacts: [])
        XCTAssertEqual(try players.player()?.totalXP, 32 * Rules.xpPerPoint)
        XCTAssertEqual(try players.player()?.level, Scoring.level(for: 32 * Rules.xpPerPoint))
        XCTAssertEqual(secondEntry.result.levelAfter, Scoring.level(for: 32 * Rules.xpPerPoint))
        let scores = try ranking.entries()
        XCTAssertEqual(Set(scores.map(\.sessionID)), Set([first.id, second.id]))
        XCTAssertEqual(scores.reduce(0) { $0 + $1.points }, 22)
    }

    func testDecodesLegacySaveFilesWithoutAttendance() throws {
        let normalJSON = #"{"history":[],"importedScores":{},"flags":{"usesSampleHistory":false}}"#
        let demoJSON = #"{"isEnabled":true,"totalXP":25,"history":[],"scoreEntries":[]}"#
        XCTAssertNil(try JSONDecoder().decode(StoredData.self, from: Data(normalJSON.utf8)).attendance)
        XCTAssertNil(try JSONDecoder().decode(DemoData.self, from: Data(demoJSON.utf8)).attendance)
    }

    func testDemoAttendanceIsIsolatedAndResettable() throws {
        let players = PlayerStore(directory: directory)
        let player = try players.loadOrCreate(nickname: "学生")
        let normalFile = directory.appendingPathComponent("store.json")
        let originalSave = try Data(contentsOf: normalFile)
        let demo = DemoStore(directory: directory)
        try demo.setEnabled(true)

        let award = AttendanceRecord(confirmedAt: date(9), points: 10)
        XCTAssertEqual(try demo.checkIn(on: date(14)), .awarded(award))
        XCTAssertEqual(try demo.checkIn(on: date(15)), .alreadyAwarded(award))
        XCTAssertEqual(try demo.load().attendance?["2026-12-10"], award)
        XCTAssertEqual(try demo.load().totalXP, Rules.demoStartXP + 10 * Rules.xpPerPoint)
        XCTAssertTrue(try demo.load().scoreEntries.isEmpty)
        try demo.start(sessionID: "demo")
        let session = Session(id: "demo", kind: .realtime, startedAt: date(15),
                              participants: [player.participant()], isDemo: true)
        try demo.record(session: session, result: result(for: session, points: 4), contacts: [], player: player)
        XCTAssertEqual(try demo.load().totalXP, Rules.demoStartXP + 14 * Rules.xpPerPoint)

        try demo.reset()
        XCTAssertNil(try demo.load().attendance)
        XCTAssertEqual(try demo.load().totalXP, Rules.demoStartXP)
        XCTAssertEqual(try demo.checkIn(on: date(16)), .awarded(award))
        XCTAssertEqual(try Data(contentsOf: normalFile), originalSave)
        XCTAssertNil(try AttendanceStore(directory: directory).record(on: date(9)))
    }

    private func date(_ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        Schedule.jstCalendar.date(from: DateComponents(year: 2026, month: 12, day: 10,
                                                        hour: hour, minute: minute, second: second))!
    }

    private func result(for session: Session, points: Int) -> SessionResult {
        SessionResult(sessionID: session.id, finishReason: .completed, points: PointBreakdown(base: points))
    }
}
