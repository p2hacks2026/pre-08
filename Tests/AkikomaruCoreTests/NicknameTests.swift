import XCTest
@testable import AkikomaruCore

final class NicknameTests: XCTestCase {
    func testNicknameCanBeChangedWithoutChangingThePlayer() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let players = PlayerStore(directory: directory)
        let before = try players.loadOrCreate(nickname: "しんのすけ")
        let after = try players.updateNickname("  しん  ")
        XCTAssertEqual(after.id, before.id)
        XCTAssertEqual(try players.player()?.nickname, "しん")
        XCTAssertThrowsError(try players.updateNickname("   "))
        XCTAssertThrowsError(try players.updateNickname(String(repeating: "あ", count: Rules.maximumNicknameLength + 1)))
    }
}
