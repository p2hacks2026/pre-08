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

    // 参加者一覧に載せるのは ID とニックネームだけ。開始XPやプロフィールは載せない（§10）。
    struct Member: Codable, Equatable {
        let id: PlayerID
        let nickname: String
    }

    struct Lineup: Codable, Equatable {
        let kind: SessionKind
        let host: PlayerID
        let candidates: [Member]
    }

    // start は宛先ごとに組み立てる。startingXP と isQuestion は受け取る本人の分だけ。
    struct Start: Codable, Equatable {
        let participants: [Member]
        let startingXP: Int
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
        // 本人の XP とレベル（前後）。親機の Core（Scoring）で確定した値。
        let xpBefore: Int
        let xpAfter: Int
        let levelBefore: Int
        let levelAfter: Int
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
        // 仕様外: プレイ中の人の ID の一覧（役・点・終わり方は入れない）。終わる人が出るたびに親機が配り、
        // 各端末は一覧にない相手を近さの表示と触れ合いの候補から外す。
        case activePlayers([PlayerID])
        // 仕様外: 手動開始の予告。押した端末が親機の候補として送り、Rules.startAnnouncementWait だけ待つ。
        case startAnnounce(candidate: PlayerID)
        // 仕様外: 相手と一度離れたときに、まだ判定されていない自分の報告を取り消す。
        case touchReportCancel(reportID: UUID)
    }
}

// 手動開始の親機の決め方。§5.1 と同じく、プレイヤーIDがいちばん小さい端末を親機にする。
enum HostElection {
    /// candidate が other より親機として優先されるか（IDが小さいほうが優先）。
    static func isPreferred(_ candidate: PlayerID, over other: PlayerID) -> Bool {
        candidate.uuidString < other.uuidString
    }

    /// 候補の中で親機になる ID。
    static func host(among candidates: [PlayerID]) -> PlayerID? {
        candidates.min { isPreferred($0, over: $1) }
    }

    /// 開始の予告の待ち時間に届いた予告や start の送り主の中に、自分より優先される端末がいれば、自分の開始をやめる。
    static func shouldYield(_ own: PlayerID, to rivals: [PlayerID]) -> Bool {
        rivals.contains { isPreferred($0, over: own) }
    }
}
