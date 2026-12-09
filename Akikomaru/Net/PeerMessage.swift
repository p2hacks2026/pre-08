import Foundation

// 全メッセージに共通のヘッダー。
struct PeerMessage: Codable, Equatable {
    // 仕様外: 回が未確定の hello に使う回 ID。
    static let lobbyID = "lobby"

    let sessionID: String
    let rulesVersion: Int
    let body: Body
    // 仕様外: 台帳の往復を識別し、前回の応答を今回の同期数に含めない。
    let ledgerExchange: LedgerExchange?

    enum LedgerExchange: Codable, Equatable {
        case request(UUID)
        case reply(UUID)
    }

    init(sessionID: String, rulesVersion: Int = Rules.rulesVersion, body: Body,
         ledgerExchange: LedgerExchange? = nil) {
        self.sessionID = sessionID
        self.rulesVersion = rulesVersion
        self.body = body
        self.ledgerExchange = ledgerExchange
    }

    struct Hello: Codable, Equatable {
        let id: PlayerID
        let nickname: String
        let joinedSlot: String?
        let profile: [String: String]
        let priorCompletions: [PlayerID: Int]
        var questionBoardVersion: Int? = nil
        // hello はつながっている全員に届くので、XP とレベルは入れない（点が推測できるため）。
        // 開始XPは lineupAck で親機にだけ送る。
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
        // 仕様外: 結果をデモ用の記録に渡すため、開始時にデモかどうか知らせる。
        var isDemo: Bool = false
        // 仕様外: つなぎ直した端末に送り直すとき、開始からの経過秒数（開始前は0）。
        var elapsed: TimeInterval = 0
        // 仕様外: 履歴と週ランキングで同じ開始時刻を使う。
        var startedAt: Date? = nil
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
        // 仕様外: 遅れて届いた判定と現在の報告を区別する。
        var reportID: UUID? = nil
        // 仕様外: 仮の履歴に保存する本人の触れ合い。
        var contact: Contact? = nil
    }

    enum RejectionReason: String, Codable {
        case oneSided, deadline, inactive
    }

    struct Result: Codable, Equatable {
        let role: Role?
        let reason: FinishReason
        let breakdown: PointBreakdown
        let total: Int
        let partners: [PartnerSummary]
        // 本人の XP とレベル（前後）。親機の Core（Scoring）で確定した値。
        let xpBefore: Int
        let xpAfter: Int
        var levelBefore: Int
        var levelAfter: Int
        // 仕様外: 仮の履歴を確定結果で訂正するための本人の触れ合い。
        var contacts: [Contact]? = nil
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
        // 仕様外: 確定結果の受信を回ごとに通知し、再接続で未受信分を補う。
        case resultReceipt(sessionResults: Bool)
        case away
        case back
        // 仕様外: 自分の開始XPは親機にだけ、この受け取りに入れて送る。
        case lineupAck(startingXP: Int)
        // 仕様外: lineupAck を返した親機の候補をやめる（より小さいIDの候補に乗り換えた、または受け取れない start が来た）。
        case lineupWithdraw
        // 仕様外: 親機が数秒ごとに配る、開始までと終わりまでの残り秒数。
        case clock(untilStart: TimeInterval, untilEnd: TimeInterval)
        // 仕様外: 候補を取り消すとき、譲った先を知らせる。
        case lineupCancelled(preferred: PlayerID)
        // 仕様外: 開始XPや配役を送らず、確定一覧から外れた端末へ通知する。
        case lineupExcluded
        // 仕様外: 自端末の開始失敗を画面側に流す。
        case startFailed(String)
        case ledgerSync([ScoreEntry])
        case questionBoard(BoardSyncMessage)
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
