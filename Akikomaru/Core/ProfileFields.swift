import Foundation

public struct ProfileFields: Codable, Hashable, Sendable {
    public var faculty: String
    public var course: String
    public var grade: String
    public var bio: String
    public var tags: [String]
    /// 共通点のジャンルごとの「詳しく」（例: 数学 → 微積分）。選ばなくてもよい。
    /// ジャンルが一致すると +5、詳しくまで一致するともう +5（別の項目として送るため）。
    public var details: [String: String]

    private static let tagPrefix = "タグ:"
    private static let detailPrefix = "詳しく:"

    public init(faculty: String = "", course: String = "", grade: String = "", bio: String = "",
                tags: [String] = [], details: [String: String] = [:]) {
        self.faculty = faculty
        self.course = course
        self.grade = grade
        self.bio = bio
        self.tags = tags
        self.details = details
    }

    public init(sharedProfile: [String: String], bio: String = "") {
        let profile = Self.migratingLegacyProfile(sharedProfile)
        self.init(faculty: profile["学部"] ?? "", course: profile["コース"] ?? "", grade: profile["学年"] ?? "",
                  bio: bio,
                  tags: profile.compactMap { key, value in
                      value.isEmpty ? nil : Self.tagName(for: key)
                  }.sorted(),
                  details: Dictionary(uniqueKeysWithValues: profile.compactMap { key, value in
                      guard !value.isEmpty, let genre = Self.detailGenre(for: key) else { return nil }
                      return (genre, value)
                  }))
    }

    public var sharedProfile: [String: String] {
        var profile: [String: String] = [:]
        if !faculty.isEmpty { profile["学部"] = faculty }
        if !course.isEmpty { profile["コース"] = course }
        if !grade.isEmpty { profile["学年"] = grade }
        for tag in tags where !tag.isEmpty {
            profile[Self.tagPrefix + tag] = "1"
            if let detail = details[tag], !detail.isEmpty { profile[Self.detailPrefix + tag] = detail }
        }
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

        // 選んでいないジャンルの「詳しく」は捨てる
        cleaned.details = details.reduce(into: [:]) { result, pair in
            let detail = pair.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.tags.contains(pair.key), !detail.isEmpty { result[pair.key] = detail }
        }

        guard cleaned.tags.count <= Rules.maximumProfileTags else { throw ValidationError.tooManyTags }
        guard cleaned.tags.allSatisfy({ $0.count <= Rules.maximumProfileTagLength }) else {
            throw ValidationError.tagTooLong
        }
        guard cleaned.details.values.allSatisfy({ $0.count <= Rules.maximumProfileTagLength }) else {
            throw ValidationError.tagTooLong
        }
        guard cleaned.bio.count <= Rules.maximumProfileBioLength else { throw ValidationError.bioTooLong }
        return cleaned
    }

    // コースを足す前に送られた・保存されたデータも読めるように、無い項目は空にする。
    private enum CodingKeys: String, CodingKey { case faculty, course, grade, bio, tags, details }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(faculty: try c.decodeIfPresent(String.self, forKey: .faculty) ?? "",
                  course: try c.decodeIfPresent(String.self, forKey: .course) ?? "",
                  grade: try c.decodeIfPresent(String.self, forKey: .grade) ?? "",
                  bio: try c.decodeIfPresent(String.self, forKey: .bio) ?? "",
                  tags: try c.decodeIfPresent([String].self, forKey: .tags) ?? [],
                  details: try c.decodeIfPresent([String: String].self, forKey: .details) ?? [:])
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

    static func detailGenre(for key: String) -> String? {
        guard key.hasPrefix(detailPrefix), key.count > detailPrefix.count else { return nil }
        return String(key.dropFirst(detailPrefix.count))
    }

    /// 一致した項目を画面に出すときの名前（タグはその名前、「詳しく」は項目名、ほかは「学部: 〜」）
    public static func commonLabel(key: String, value: String) -> String {
        if let tag = tagName(for: key) { return tag }
        if detailGenre(for: key) != nil { return value }
        return "\(key): \(value)"
    }

    /// 共通点を「数学・微積分」のように詳しくを付けて並べる
    public var displayTags: [String] {
        tags.map { tag in details[tag].map { "\(tag)・\($0)" } ?? tag }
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
