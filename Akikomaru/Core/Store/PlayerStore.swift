import Foundation

public struct PlayerStore {
    private let file: JSONStore<StoredData>

    public init(directory: URL) {
        file = StoredData.file(in: directory)
    }

    public func player() throws -> Player? {
        var player = try file.read(defaultValue: StoredData()).player
        if let profile = player?.profile {
            player?.profile = ProfileFields.migratingLegacyProfile(profile)
        }
        return player
    }

    @discardableResult
    public func loadOrCreate(nickname: String) throws -> Player {
        try create(id: UUID(), nickname: nickname)
    }

    @discardableResult
    public func updateProfile(_ fields: ProfileFields) throws -> ProfileFields {
        let cleaned = try fields.validated()
        return try file.update(defaultValue: StoredData()) { data in
            guard var player = data.player else { throw HistoryStore.RecordError.playerMissing }
            player.profile = cleaned.sharedProfile
            player.profileBio = cleaned.bio.isEmpty ? nil : cleaned.bio
            data.player = player
            return player.profileFields
        }
    }

    public enum NicknameError: Error, Equatable { case empty, tooLong }

    /// ニックネームを変える。IDは変えないので、記録やランキングは同じ人のまま続く。
    @discardableResult
    public func updateNickname(_ input: String) throws -> Player {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw NicknameError.empty }
        guard name.count <= Rules.maximumNicknameLength else { throw NicknameError.tooLong }
        return try file.update(defaultValue: StoredData()) { data in
            guard var player = data.player else { throw HistoryStore.RecordError.playerMissing }
            player.nickname = name
            data.player = player
            return player
        }
    }

    @discardableResult
    func create(id: PlayerID, nickname: String) throws -> Player {
        try file.update(defaultValue: StoredData()) { data in
            if var player = data.player {
                player.profile = ProfileFields.migratingLegacyProfile(player.profile)
                data.player = player
                return player
            }
            let player = Player(id: id, nickname: nickname,
                                profile: SampleData.profile(for: nickname), totalXP: 0)
            data.player = player
            return player
        }
    }
}
