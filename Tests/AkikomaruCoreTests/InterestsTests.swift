import XCTest
@testable import AkikomaruCore

final class InterestsTests: XCTestCase {
    func testItemsAreUniqueAndFitProfileTagLimit() {
        let items = Interests.genres.flatMap(\.items)
        XCTAssertEqual(Set(items).count, items.count)
        for item in items {
            XCTAssertLessThanOrEqual(item.count, Rules.maximumProfileTagLength, item)
        }
    }

    func testQuestionGenresAreUnique() {
        XCTAssertEqual(Set(Interests.questionGenres).count, Interests.questionGenres.count)
    }

    func testCommonChoicesAreBroadGenresThatFitATag() {
        XCTAssertEqual(Interests.commonChoices.count, Interests.genres.count)
        XCTAssertEqual(Set(Interests.commonChoices).count, Interests.commonChoices.count)
        XCTAssertEqual(Interests.commonGroups.flatMap(\.genres).map(\.name), Interests.commonChoices)
        for name in Interests.commonChoices {
            XCTAssertLessThanOrEqual(name.count, Rules.maximumProfileTagLength, name)
        }
    }
}
