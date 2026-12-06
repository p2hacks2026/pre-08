import Foundation

public typealias PlayerID = UUID

public enum Role: String, Codable, Sendable { case bar, dot, question }
public enum SessionKind: String, Codable, Sendable { case realtime, host, manual }
public enum EndReason: String, Codable, Sendable { case livesOut, timeUp, lastOne, noPair, left }
public enum FinishReason: Codable, Equatable, Sendable {
    case completed
    case ended(EndReason)
    case cancelled
}

public enum TouchOutcome: Codable, Equatable, Sendable {
    case completed(base: Int, commonBonus: Int, reunionBonus: Int)
    case sameMark(livesLeft: Int)
    case touchedQuestion(livesLeft: Int)
    case gainedAsQuestion(added: Int, total: Int, cap: Int)
    case alreadyTouched
}

public struct PointBreakdown: Codable, Equatable, Sendable {
    public var base = 0
    public var question = 0
    public var commonBonus = 0
    public var reunionBonus = 0
    public var timeBonus = 0
    public var participation = 0

    public init(base: Int = 0, question: Int = 0, commonBonus: Int = 0, reunionBonus: Int = 0,
                timeBonus: Int = 0, participation: Int = 0) {
        self.base = base
        self.question = question
        self.commonBonus = commonBonus
        self.reunionBonus = reunionBonus
        self.timeBonus = timeBonus
        self.participation = participation
    }

    public var beforeMultiplier: Int { base + question + commonBonus + reunionBonus + participation }
    public var total: Int { beforeMultiplier + timeBonus }
}

public struct Participant: Codable, Equatable, Sendable {
    public let id: PlayerID
    public let nickname: String
    public let profile: [String: String]
    public let startingXP: Int

    public init(id: PlayerID = UUID(), nickname: String, profile: [String: String] = [:], startingXP: Int = 0) {
        self.id = id
        self.nickname = nickname
        self.profile = profile
        self.startingXP = startingXP
    }
}

public struct PartnerSummary: Codable, Equatable, Sendable {
    public let id: PlayerID
    public let nickname: String
    public let profile: [String: String]
}

public struct PlayerPair: Codable, Equatable, Hashable, Sendable {
    public let first: PlayerID
    public let second: PlayerID

    public init(_ first: PlayerID, _ second: PlayerID) {
        let ordered = first.uuidString < second.uuidString
        self.first = ordered ? first : second
        self.second = ordered ? second : first
    }
}

public struct PlayerState: Codable, Equatable, Sendable {
    public let role: Role
    public let startingXP: Int
    public internal(set) var lives: Int?
    public internal(set) var points = PointBreakdown()
    public internal(set) var finishReason: FinishReason?
    public internal(set) var partners: [PartnerSummary] = []
}

public enum GameInput: Codable, Equatable, Sendable {
    case touch(PlayerID, PlayerID, matchedAt: Date)
    case leave(PlayerID)
    case timeUp
}

public enum PlayerNotice: Codable, Equatable, Sendable {
    case touchResolved(player: PlayerID, judgmentID: Int, outcome: TouchOutcome)
    case touchRejected(player: PlayerID, judgmentID: Int)
    case playerEnded(player: PlayerID, reason: EndReason)
}

public struct GameUpdate: Codable, Equatable, Sendable {
    public let notices: [PlayerNotice]
    public let remainingPlayers: Int
}
