import Foundation
import XCTest
@testable import AkikomaruCore

final class HostRecruitStoreTests: XCTestCase {
    func testAddLoadAndDeleteAcrossStoreInstances() throws {
        let directory = try makeDirectory()
        let store = HostRecruitStore(directory: directory)
        XCTAssertEqual(try store.load(), [])

        let first = recruit()
        let second = recruit(title: "Second")
        try store.add(first)
        try store.add(second)
        try store.add(first)

        let reopened = HostRecruitStore(directory: directory)
        XCTAssertEqual(try reopened.load(), [second, first])
        try reopened.delete(id: second.id)
        try reopened.delete(id: second.id)
        XCTAssertEqual(try store.load(), [first])
        try reopened.delete(id: first.id)
        XCTAssertEqual(try HostRecruitStore(directory: directory).load(), [])
    }

    func testValidatesTitleBodyAndCapacity() throws {
        let store = HostRecruitStore(directory: try makeDirectory())
        let valid = recruit(title: String(repeating: "あ", count: 160),
                            body: String(repeating: "あ", count: 4_000), capacity: 2)
        let validWithEmptyBody = recruit(body: "", capacity: 10)
        try store.add(valid)
        try store.add(validWithEmptyBody)
        for invalid in [
            recruit(title: " \n\t"),
            recruit(title: String(repeating: "あ", count: 161)),
            recruit(body: String(repeating: "あ", count: 4_001)),
            recruit(capacity: 1),
            recruit(capacity: 11)
        ] {
            XCTAssertThrowsError(try store.add(invalid)) {
                XCTAssertTrue($0 is HostRecruitStore.ValidationError)
            }
        }
        XCTAssertEqual(try store.load(), [validWithEmptyBody, valid])
    }

    private func recruit(title: String = "募集", body: String = "本文", capacity: Int = 4) -> HostRecruit {
        let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
        return HostRecruit(id: UUID(), title: title, place: "ラウンジ", category: "ゲーム", body: body,
                           startsAt: createdAt.addingTimeInterval(3_600), capacity: capacity,
                           grades: [1, 3], createdAt: createdAt)
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}
