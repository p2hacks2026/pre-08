import Foundation

public struct JSONStore<Value: Codable> {
    private let directory: URL
    private let file: URL

    public init(directory: URL, filename: String) {
        self.directory = directory
        self.file = directory.appendingPathComponent(filename)
    }

    public func load() throws -> Value? {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as NSError
            where error.domain == NSCocoaErrorDomain && error.code == CocoaError.fileReadNoSuchFile.rawValue {
            return nil
        }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    public func save(_ value: Value) throws {
        let data = try JSONEncoder().encode(value)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }
}

// 仕様外: 同一プロセス内では読み取りと読み取り・変更・書き込みを直列化する。
private let storeLock = NSLock()

extension JSONStore {
    func read(defaultValue: @autoclosure () -> Value) throws -> Value {
        storeLock.lock()
        defer { storeLock.unlock() }
        return try load() ?? defaultValue()
    }

    func update<Output>(defaultValue: @autoclosure () -> Value,
                        _ change: (inout Value) throws -> Output) throws -> Output {
        storeLock.lock()
        defer { storeLock.unlock() }
        var value = try load() ?? defaultValue()
        let output = try change(&value)
        try save(value)
        return output
    }
}

struct StoredData: Codable {
    var player: Player?
    var history: [HistoryEntry] = []
    var importedScores: [String: ScoreEntry] = [:]
    var flags = FeatureFlags()

    static func file(in directory: URL) -> JSONStore<StoredData> {
        JSONStore(directory: directory, filename: "store.json")
    }
}
