import Foundation

struct HostRecruit: Codable, Equatable, Identifiable {
    let id: UUID
    let title: String
    let place: String
    let category: String
    let body: String
    let startsAt: Date
    let capacity: Int
    let grades: [Int]
    let createdAt: Date
}

struct HostRecruitStore {
    enum ValidationError: Error {
        case invalidInput
    }

    private let file: JSONStore<[HostRecruit]>

    init(directory: URL) {
        file = JSONStore(directory: directory, filename: "host-recruits.json")
    }

    func load() throws -> [HostRecruit] {
        try file.read(defaultValue: [])
    }

    func add(_ recruit: HostRecruit) throws {
        guard BoardInput.validText(recruit.title, maxBytes: 480),
              recruit.body.utf8.count <= 12_000,
              (2...10).contains(recruit.capacity) else { throw ValidationError.invalidInput }
        _ = try file.update(defaultValue: [], shouldSave: { $0 }) { recruits in
            guard !recruits.contains(where: { $0.id == recruit.id }) else { return false }
            recruits.insert(recruit, at: 0)
            return true
        }
    }

    func delete(id: UUID) throws {
        _ = try file.update(defaultValue: [], shouldSave: { $0 }) { recruits in
            guard let index = recruits.firstIndex(where: { $0.id == id }) else { return false }
            recruits.remove(at: index)
            return true
        }
    }
}
