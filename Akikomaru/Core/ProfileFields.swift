import Foundation

public struct ProfileFields: Codable, Hashable, Sendable {
    public var faculty: String
    public var course: String
    public var grade: String
    public var bio: String
    public var tags: [String]

    private static let tagPrefix = "タグ:"

    public init(faculty: String = "", course: String = "", grade: String = "", bio: String = "",
                tags: [String] = []) {
        self.faculty = faculty
        self.course = course
        self.grade = grade
        self.bio = bio
        self.tags = tags
    }

    public init(sharedProfile: [String: String], bio: String = "") {
        let profile = Self.migratingLegacyProfile(sharedProfile)
        self.init(faculty: profile["学部"] ?? "", course: profile["コース"] ?? "", grade: profile["学年"] ?? "",
                  bio: bio,
                  tags: profile.compactMap { key, value in
                      value.isEmpty ? nil : Self.tagName(for: key)
                  }.sorted())
    }

    public var sharedProfile: [String: String] {
        var profile: [String: String] = [:]
        if !faculty.isEmpty { profile["学部"] = faculty }
        if !course.isEmpty { profile["コース"] = course }
        if !grade.isEmpty { profile["学年"] = grade }
        for tag in tags where !tag.isEmpty { profile[Self.tagPrefix + tag] = "1" }
        return profile
    }

    public func validated() throws -> Self {
        var cleaned = self
        cleaned.faculty = faculty.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.course = course.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.grade = grade.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen: Set<String> = []
        cleaned.tags = tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }

        guard cleaned.tags.count <= Rules.maximumProfileTags else { throw ValidationError.tooManyTags }
        guard cleaned.tags.allSatisfy({ $0.count <= Rules.maximumProfileTagLength }) else {
            throw ValidationError.tagTooLong
        }
        guard cleaned.bio.count <= Rules.maximumProfileBioLength else { throw ValidationError.bioTooLong }
        return cleaned
    }

    // コースを足す前に送られた・保存されたデータも読めるように、無い項目は空にする。
    private enum CodingKeys: String, CodingKey { case faculty, course, grade, bio, tags }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(faculty: try c.decodeIfPresent(String.self, forKey: .faculty) ?? "",
                  course: try c.decodeIfPresent(String.self, forKey: .course) ?? "",
                  grade: try c.decodeIfPresent(String.self, forKey: .grade) ?? "",
                  bio: try c.decodeIfPresent(String.self, forKey: .bio) ?? "",
                  tags: try c.decodeIfPresent([String].self, forKey: .tags) ?? [])
    }

    public enum ValidationError: Error, Equatable {
        case tooManyTags
        case tagTooLong
        case bioTooLong
    }

    public static func tagName(for key: String) -> String? {
        guard key.hasPrefix(tagPrefix), key.count > tagPrefix.count else { return nil }
        return String(key.dropFirst(tagPrefix.count))
    }

    static func migratingLegacyProfile(_ profile: [String: String]) -> [String: String] {
        var migrated = profile
        if let legacy = migrated.removeValue(forKey: "共通点") {
            let tag = legacy.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tag.isEmpty { migrated[tagPrefix + tag] = "1" }
        }
        return migrated
    }
}
