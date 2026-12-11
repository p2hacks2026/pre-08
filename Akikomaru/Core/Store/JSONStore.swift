import Foundation

public struct JSONStore<Value: Codable> {
    private let directory: URL
    private let file: URL

    public init(directory: URL, filename: String) {
        self.directory = directory
        self.file = directory.appendingPathComponent(filename)
    }

    /// まだ保存していなければ nil。権限エラーや壊れた JSON は呼び出し元に返す。
    public func load() throws -> Value? {
        // fileExists は親フォルダに権限がないときも false を返すので使わない。読み込みを試み、
        // ファイルがない種類のエラー（Mac は Cocoa の fileReadNoSuchFile、Linux の Foundation は POSIX の ENOENT）
        // だけを「まだない」にする。権限などほかのエラーはそのまま投げる。
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as NSError where Self.isMissingFile(error) {
            return nil
        }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    static func isMissingFile(_ error: NSError) -> Bool {
        (error.domain == NSCocoaErrorDomain && error.code == CocoaError.fileReadNoSuchFile.rawValue)
            || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT))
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
                        shouldSave: (Output) -> Bool = { _ in true },
                        _ change: (inout Value) throws -> Output) throws -> Output {
        storeLock.lock()
        defer { storeLock.unlock() }
        var value = try load() ?? defaultValue()
        let output = try change(&value)
        if shouldSave(output) { try save(value) }
        return output
    }
}

struct StoredData: Codable {
    var player: Player?
    var history: [HistoryEntry] = []
    var importedScores: [String: ScoreEntry] = [:]
    var flags = FeatureFlags()
    var sharedSessionIDs: Set<String>?
    var attendance: [String: AttendanceRecord]?

    static func file(in directory: URL) -> JSONStore<StoredData> {
        JSONStore(directory: directory, filename: "store.json")
    }
}
