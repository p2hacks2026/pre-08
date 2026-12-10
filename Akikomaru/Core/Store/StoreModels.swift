import Foundation

public struct Player: Codable, Equatable, Sendable {
    public let id: PlayerID
    public internal(set) var nickname: String
    public internal(set) var profile: [String: String]
    public internal(set) var totalXP: Int
    var profileBio: String?

    public var profileFields: ProfileFields {
        ProfileFields(sharedProfile: profile, bio: profileBio ?? "")
    }

    public var level: Int { Scoring.level(for: totalXP) }

    public func participant(startingXP: Int? = nil) -> Participant {
        Participant(id: id, nickname: nickname, profile: profile, startingXP: startingXP ?? totalXP)
    }
}

public struct Session: Codable, Equatable, Sendable {
    public let id: String
    public let kind: SessionKind
    public let slot: Rules.Slot?
    public let startedAt: Date
    public let floor: Int?
    public let participants: [Participant]
    public let role: Role?
    public let hasTimeMultiplier: Bool
    public let isDemo: Bool

    public init(id: String, kind: SessionKind, slot: Rules.Slot? = nil, startedAt: Date,
                floor: Int? = nil, participants: [Participant], role: Role? = nil, isDemo: Bool = false) {
        self.id = id
        self.kind = kind
        self.slot = slot
        self.startedAt = startedAt
        self.floor = floor
        self.participants = participants
        self.role = role
        self.isDemo = isDemo
        self.hasTimeMultiplier = kind == .realtime && !isDemo && slot?.hasTimeBonus == true
    }
}

// §8 の Result。Swift.Result と区別する。
public struct SessionResult: Codable, Equatable, Sendable {
    public let sessionID: String
    public let finishReason: FinishReason
    public let points: PointBreakdown
    public let isProvisional: Bool
    public internal(set) var levelBefore: Int
    public internal(set) var levelAfter: Int

    public var total: Int { points.total }

    public init(sessionID: String, finishReason: FinishReason, points: PointBreakdown,
                isProvisional: Bool = false) {
        self.sessionID = sessionID
        self.finishReason = finishReason
        self.points = points
        self.isProvisional = isProvisional
        self.levelBefore = Rules.firstLevel
        self.levelAfter = Rules.firstLevel
    }
}

public struct Contact: Codable, Equatable, Sendable {
    public let judgmentID: Int
    public let sessionID: String
    public let partnerID: PlayerID
    public let outcome: TouchOutcome
    public let points: Int
    public let lifeChange: Int
    public let occurredAt: Date

    public init(judgmentID: Int, sessionID: String, partnerID: PlayerID, outcome: TouchOutcome,
                points: Int, lifeChange: Int, occurredAt: Date) {
        self.judgmentID = judgmentID
        self.sessionID = sessionID
        self.partnerID = partnerID
        self.outcome = outcome
        self.points = points
        self.lifeChange = lifeChange
        self.occurredAt = occurredAt
    }
}

public struct PartnerHistory: Codable, Equatable, Sendable {
    public let partnerID: PlayerID
    public internal(set) var nickname: String
    public internal(set) var completionCount: Int
    public internal(set) var lastCompletedAt: Date
}

public struct HistoryEntry: Codable, Equatable, Sendable {
    public let session: Session
    public internal(set) var result: SessionResult
    public let contacts: [Contact]
}

public struct DemoData: Codable, Equatable, Sendable {
    public internal(set) var isEnabled = false
    public internal(set) var sessionID: String?
    public internal(set) var totalXP = Rules.demoStartXP
    public internal(set) var history: [HistoryEntry] = []
    public internal(set) var scoreEntries: [ScoreEntry] = []
    public internal(set) var attendance: [String: AttendanceRecord]?

    public var level: Int { Scoring.level(for: totalXP) }
    public var partnerHistory: [PartnerHistory] { HistoryStore.completions(in: history) }

    public init() {}
}
