import XCTest
@testable import AkikomaruCore

final class ProfileChoicesTests: XCTestCase {
    func testOldFreeTextValueIsKeptAsAnOption() {
        XCTAssertEqual(ProfileChoices.options(ProfileChoices.grades, keeping: ""), ProfileChoices.grades)
        XCTAssertEqual(ProfileChoices.options(ProfileChoices.grades, keeping: "2年"), ProfileChoices.grades)
        XCTAssertEqual(ProfileChoices.options(ProfileChoices.grades, keeping: "M1").last, "M1")
    }

    func testChoicesAreUnique() {
        for list in [ProfileChoices.faculties, ProfileChoices.courses, ProfileChoices.grades] {
            XCTAssertEqual(Set(list).count, list.count)
        }
    }
}
