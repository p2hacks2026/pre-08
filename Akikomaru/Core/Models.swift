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

// 親機の列に入る1件。時刻はどれも親機の時計で、その件が確定した時刻（§5.4）。
public enum GameInput: Codable, Equatable, Sendable {
    /// 組がそろった時刻
    case touch(PlayerID, PlayerID, matchedAt: Date)
    /// 「抜けた」が確定した時刻（「抜ける」の確定、または60秒たっても戻らなかった時点）
    case leave(PlayerID, at: Date)
    /// 親機の時計で制限時間になった時刻
    case timeUp(at: Date)

    public var occurredAt: Date {
        switch self {
        case let .touch(_, _, matchedAt): return matchedAt
        case let .leave(_, at): return at
        case let .timeUp(at): return at
        }
    }
}

// この値は親機の中で使う全員分の知らせ。そのまま送らず、宛先ごとに本人の分だけ組み立てる（§7、2回目で行う）。
public enum PlayerNotice: Codable, Equatable, Sendable {
    case touchResolved(player: PlayerID, judgmentID: Int, outcome: TouchOutcome)
    case touchRejected(player: PlayerID, judgmentID: Int)
    case playerEnded(player: PlayerID, reason: EndReason)
}

// この値は全員分なので、そのまま送らず宛先ごとに組み立てる（2回目）。
// 本人には自分の touchResolved → playerEnded、ほかの参加者には残り人数の変化だけを送る（§7）。
public struct GameUpdate: Codable, Equatable, Sendable {
    public let notices: [PlayerNotice]
    public let remainingPlayers: Int
}
