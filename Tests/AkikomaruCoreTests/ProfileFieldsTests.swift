import XCTest
@testable import AkikomaruCore

final class ProfileFieldsTests: XCTestCase {
    func testSharedProfileRoundTripExcludesBioAndKeepsColonInTag() {
        let fields = ProfileFields(faculty: "情報", grade: "2年", bio: "端末内のみ", tags: ["ゲーム:協力"])
        let shared = fields.sharedProfile
        XCTAssertEqual(shared, ["学部": "情報", "学年": "2年", "タグ:ゲーム:協力": "1"])
        XCTAssertEqual(ProfileFields(sharedProfile: shared),
                       ProfileFields(faculty: "情報", grade: "2年", tags: ["ゲーム:協力"]))
        XCTAssertTrue(ProfileFields().sharedProfile.isEmpty)
    }

    func testCourseIsSharedAndOlderDataWithoutCourseStillDecodes() throws {
        let fields = ProfileFields(faculty: "システム情報科学部", course: "情報デザインコース", grade: "2年")
        XCTAssertEqual(fields.sharedProfile["コース"], "情報デザインコース")
        XCTAssertEqual(ProfileFields(sharedProfile: fields.sharedProfile), fields)
        XCTAssertEqual(try ProfileFields(faculty: "情報", course: " 複雑系コース\n").validated().course, "複雑系コース")
        let old = Data(#"{"faculty":"情報","grade":"1年","bio":"","tags":[]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(ProfileFields.self, from: old),
                       ProfileFields(faculty: "情報", grade: "1年"))
    }

    func testValidationTrimsAndRemovesEmptyAndDuplicateTagsBeforeCounting() throws {
        let fields = ProfileFields(faculty: " 情報\n", grade: " 2年 ", bio: " あいさつ\n",
                                   tags: [" A ", "\n", "A", " B", "C "])
        XCTAssertEqual(try fields.validated(),
                       ProfileFields(faculty: "情報", grade: "2年", bio: "あいさつ", tags: ["A", "B", "C"]))
    }

    func testValidationRejectsTooManyTagsAndOverlongText() throws {
        let tags = (0..<Rules.maximumProfileTags).map { "タグ\($0)" }
        let tag = String(repeating: "あ", count: Rules.maximumProfileTagLength)
        let bio = String(repeating: "あ", count: Rules.maximumProfileBioLength)
        XCTAssertNoThrow(try ProfileFields(bio: bio, tags: [tag]).validated())
        XCTAssertThrowsError(try ProfileFields(tags: tags + ["追加"]).validated()) {
            XCTAssertEqual($0 as? ProfileFields.ValidationError, .tooManyTags)
        }
        XCTAssertThrowsError(try ProfileFields(tags: [tag + "あ"]).validated()) {
            XCTAssertEqual($0 as? ProfileFields.ValidationError, .tagTooLong)
        }
        XCTAssertThrowsError(try ProfileFields(bio: bio + "あ").validated()) {
            XCTAssertEqual($0 as? ProfileFields.ValidationError, .bioTooLong)
        }
    }
}
