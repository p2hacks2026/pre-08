import Foundation

public struct FeatureFlags: Codable, Equatable, Sendable {
    public var usesSampleHistory: Bool
    public var reunionEnabled: Bool { !usesSampleHistory }

    public init(usesSampleHistory: Bool = false) {
        self.usesSampleHistory = usesSampleHistory
    }
}

public struct FeatureFlagsStore {
    private let file: JSONStore<StoredData>

    public init(directory: URL) {
        file = StoredData.file(in: directory)
    }

    public func load() throws -> FeatureFlags {
        try file.read(defaultValue: StoredData()).flags
    }

    public func save(_ flags: FeatureFlags) throws {
        try file.update(defaultValue: StoredData()) { $0.flags = flags }
    }
}
