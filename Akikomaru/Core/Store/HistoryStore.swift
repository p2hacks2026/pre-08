import Foundation

public struct HistoryStore {
    public enum RecordError: Error, Equatable {
        case playerMissing, wrongMode, mismatchedSessionID, duplicateJudgmentID
    }

    private let file: JSONStore<StoredData>

    public init(directory: URL) {
        file = StoredData.file(in: directory)
    }

    public func entries() throws -> [HistoryEntry] {
        Self.newestFirst(try file.read(defaultValue: StoredData()).history)
    }

    public func displayEntries() throws -> [HistoryEntry] {
        let data = try file.read(defaultValue: StoredData())
        return data.flags.usesSampleHistory ? SampleData.history : Self.newestFirst(data.history)
    }

    public func entry(sessionID: String) throws -> HistoryEntry? {
        try file.read(defaultValue: StoredData()).history.first { $0.session.id == sessionID }
    }

    public func partnerHistory() throws -> [PartnerHistory] {
        Self.completions(in: try entries())
    }

    public func displayPartnerHistory() throws -> [PartnerHistory] {
        Self.completions(in: try displayEntries())
    }

    /// hello でほかの端末に知らせる完成回数。回の途中で誰と誰が完成したか（棒と丸の組）が分からないよう、
    /// sessionResults で全員の終了を確かめた回と、親機が戻らず仮の結果で終わった回だけを数える。
    public func announcedPartnerHistory() throws -> [PartnerHistory] {
        let data = try file.read(defaultValue: StoredData())
        let shared = data.sharedSessionIDs ?? []
        return Self.completions(in: data.history.filter {
            shared.contains($0.session.id) || $0.result.isProvisional
        })
    }

    public func priorCompletions(for playerID: PlayerID) throws -> Set<PlayerPair> {
        Set(try partnerHistory().map { PlayerPair(playerID, $0.partnerID) })
    }

    private static func newestFirst(_ history: [HistoryEntry]) -> [HistoryEntry] {
        history.sorted { ($0.session.startedAt, $0.session.id) > ($1.session.startedAt, $1.session.id) }
    }

    /// points は GameEngine で倍率まで適用した内訳。contacts はその版の全件。
    @discardableResult
    public func record(session: Session, result: SessionResult, contacts: [Contact]) throws -> HistoryEntry {
        guard !session.isDemo else { throw RecordError.wrongMode }
        return try file.update(defaultValue: StoredData()) { data in
            guard var player = data.player else { throw RecordError.playerMissing }
            let entry = try Self.upsert(session: session, result: result, contacts: contacts,
                                        in: &data.history, startingXP: 0, attendance: data.attendance)
            player.totalXP = Self.totalXP(history: data.history, attendance: data.attendance)
            data.player = player
            return entry
        }
    }

    static func totalXP(history: [HistoryEntry], attendance: [String: AttendanceRecord]?,
                        startingXP: Int = 0) -> Int {
        history.reduce(startingXP + attendanceXP(attendance)) {
            Scoring.xp(after: $1.result.points, startingXP: $0)
        }
    }

    private static func attendanceXP(_ attendance: [String: AttendanceRecord]?,
                                     through date: Date = .distantFuture) -> Int {
        guard let attendance else { return 0 }
        var points = 0
        for record in attendance.values where record.confirmedAt <= date {
            points += record.points
        }
        return points * Rules.xpPerPoint
    }

    static func upsert(session: Session, result: SessionResult, contacts: [Contact],
                       in entries: inout [HistoryEntry], startingXP: Int,
                       attendance: [String: AttendanceRecord]? = nil) throws -> HistoryEntry {
        let existing = entries.firstIndex { $0.session.id == session.id }
        // 仕様外: 同じ確定状態の再送では最初の記録を保持する。
        if let existing, !(entries[existing].result.isProvisional && !result.isProvisional) {
            return entries[existing]
        }
        guard result.sessionID == session.id, contacts.allSatisfy({ $0.sessionID == session.id }) else {
            throw RecordError.mismatchedSessionID
        }
        guard Set(contacts.map(\.judgmentID)).count == contacts.count else {
            throw RecordError.duplicateJudgmentID
        }

        let entry = HistoryEntry(session: session, result: result, contacts: contacts)
        let index = existing ?? entries.count
        if let existing {
            entries[existing] = entry
        } else {
            entries.append(entry)
        }

        // 仕様外: レベル推移は端末で最初に保存した順。訂正後は後続分も計算し直す。
        var xp = startingXP
        for index in entries.indices {
            let priorAttendanceXP = attendanceXP(attendance, through: entries[index].session.startedAt)
            entries[index].result.levelBefore = Scoring.level(for: xp + priorAttendanceXP)
            xp = Scoring.xp(after: entries[index].result.points, startingXP: xp)
            entries[index].result.levelAfter = Scoring.level(for: xp + priorAttendanceXP)
        }
        return entries[index]
    }

    static func completions(in entries: [HistoryEntry]) -> [PartnerHistory] {
        var partners: [PlayerID: PartnerHistory] = [:]
        for entry in entries where entry.session.kind == .realtime && entry.result.finishReason == .completed {
            var counted: Set<PlayerID> = []
            for contact in entry.contacts {
                guard case .completed = contact.outcome, counted.insert(contact.partnerID).inserted else {
                    continue
                }
                let nickname = entry.session.participants.first { $0.id == contact.partnerID }?.nickname
                var partner = partners[contact.partnerID] ?? PartnerHistory(
                    partnerID: contact.partnerID, nickname: nickname ?? "",
                    completionCount: 0, lastCompletedAt: contact.occurredAt
                )
                partner.completionCount += 1
                if contact.occurredAt >= partner.lastCompletedAt {
                    partner.nickname = nickname ?? partner.nickname
                    partner.lastCompletedAt = contact.occurredAt
                }
                partners[contact.partnerID] = partner
            }
        }
        return partners.values.sorted { $0.partnerID.uuidString < $1.partnerID.uuidString }
    }
}
