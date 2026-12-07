import Foundation

// 全メッセージに共通のヘッダー。
struct PeerMessage: Codable, Equatable {
    // 仕様外: 回が未確定の hello に使う回 ID。
    static let lobbyID = "lobby"

    let sessionID: String
    let rulesVersion: Int
    let body: Body

    init(sessionID: String, rulesVersion: Int = Rules.rulesVersion, body: Body) {
        self.sessionID = sessionID
        self.rulesVersion = rulesVersion
        self.body = body
    }

    struct Hello: Codable, Equatable {
        let id: PlayerID
        let nickname: String
        let joinedSlot: String?
        let profile: [String: String]
        let priorCompletions: [PlayerID: Int]
    }

    struct Lineup: Codable, Equatable {
        let kind: SessionKind
        let host: PlayerID
        let candidates: [Participant]
    }

    struct Start: Codable, Equatable {
        let participants: [Participant]
        let secondsUntilStart: Int
        let duration: TimeInterval
        let floor: Int
        let hasTimeBonus: Bool
        let isQuestion: Bool
        let lives: Int?
    }

    struct Report: Codable, Equatable {
        let id: UUID
        let player: PlayerID
        let partner: PlayerID
    }

    struct Resolution: Codable, Equatable {
        let judgmentID: Int
        let outcome: TouchOutcome
        let pointsAdded: Int
        // 仕様外: 端末で点を計算せず表示できるよう、本人の現在点も通知する。
        let points: Int
        let lives: Int?
        let isFinished: Bool
    }

    enum RejectionReason: String, Codable {
        case oneSided, deadline, inactive
    }

    struct Result: Codable, Equatable {
        let role: Role
        let reason: FinishReason
        let breakdown: PointBreakdown
        let total: Int
        let partners: [PartnerSummary]
    }

    struct SessionResult: Codable, Equatable {
        let score: ScoreEntry
        let role: Role
    }

    enum Body: Codable, Equatable {
        case hello(Hello)
        case niToken(Data)
        case lineup(Lineup)
        case start(Start)
        case touchReport(Report)
        case touchResolved(Resolution)
        case touchRejected(judgmentID: String, reason: RejectionReason)
        case stateQuery
        case stateReply(points: Int, lives: Int?, result: Result?)
        case leave
        case playerEnded(reason: EndReason, pointsAdded: Int, points: Int)
        case timeUp
        case playerResult(Result)
        case sessionResults([SessionResult])
        case away
        case back
        case lineupAck
        case ledgerSync([ScoreEntry])
        // 仕様外: §7 の表に型がない残り人数の通知を追加する。
        case remainingPlayers(Int)
    }
}
