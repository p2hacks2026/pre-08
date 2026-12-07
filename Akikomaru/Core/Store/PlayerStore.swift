import Foundation

public struct PlayerStore {
    private let file: JSONStore<StoredData>

    public init(directory: URL) {
        file = StoredData.file(in: directory)
    }

    public func player() throws -> Player? {
        try file.read(defaultValue: StoredData()).player
    }

    @discardableResult
    public func loadOrCreate(nickname: String) throws -> Player {
        try file.update(defaultValue: StoredData()) { data in
            if let player = data.player { return player }
            let player = Player(id: UUID(), nickname: nickname,
                                profile: SampleData.profile(for: nickname), totalXP: 0)
            data.player = player
            return player
        }
    }
}
