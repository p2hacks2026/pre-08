import XCTest
@testable import AkikomaruCore

final class InterestCatalogTests: XCTestCase {
    func testItemsAreUniqueAndFitInATag() {
        let items = InterestCatalog.all.flatMap(\.items)
        XCTAssertEqual(Set(items).count, items.count, "項目名がジャンルをまたいで重なっている")
        XCTAssertTrue(items.allSatisfy { !$0.isEmpty && $0.count <= Rules.maximumProfileTagLength })
    }

    func testGenreLookupAndKinds() {
        XCTAssertEqual(InterestCatalog.genre(of: "線形代数")?.name, "数学")
        XCTAssertEqual(InterestCatalog.genre(of: "ボカロ")?.kind, .lifestyle)
        XCTAssertNil(InterestCatalog.genre(of: "自由に書いたタグ"))
        XCTAssertTrue(InterestCatalog.academicItems.contains("Swift"))
        XCTAssertFalse(InterestCatalog.academicItems.contains("ラーメン"))
    }

    func testSelectedItemsSurviveAsProfileTags() throws {
        let fields = try ProfileFields(tags: ["微積分", "ボードゲーム"]).validated()
        XCTAssertEqual(ProfileFields(sharedProfile: fields.sharedProfile).tags.sorted(), ["ボードゲーム", "微積分"].sorted())
    }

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
