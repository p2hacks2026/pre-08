import Foundation

enum QuestFlow {
    static func profileForHello(sentProfile: [String: String]?, inRound: Bool,
                                loadProfile: () -> [String: String]) -> [String: String] {
        if inRound, let sentProfile { return sentProfile }
        return loadProfile()
    }

    static func cancelled(now: Date, deadline: Date, committed: Bool) -> Bool {
        !committed && now.timeIntervalSince(deadline) >= Rules.startReceiptLimit
    }

    static func acceptsAck(now: Date, deadline: Date) -> Bool {
        now.timeIntervalSince(deadline) < Rules.lineupAckWindow
    }

    static func confirmedParticipants(host: PlayerID, candidates: [PlayerID], acknowledgements: Set<PlayerID>,
                                      maximumPlayers: Int = Rules.maximumPlayers) -> Set<PlayerID>? {
        let confirmed = Set(candidates).intersection(acknowledgements).union([host])
        return (Rules.minimumPlayers...maximumPlayers).contains(confirmed.count) ? confirmed : nil
    }

    static func expired(since: TimeInterval?, now: TimeInterval) -> Bool {
        since.map { now - $0 >= Rules.disconnectGrace } ?? false
    }

    static func roundID(slot: String, host: PlayerID) -> String {
        "\(slot)/\(host.uuidString)"
    }

    static func slotID(_ start: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Schedule.jstCalendar
        format.timeZone = Schedule.jstCalendar.timeZone
        format.dateFormat = "yyyyMMdd-HHmmss"
        return format.string(from: start)
    }

    enum Ending: Equatable {
        case ignore, deferUntilAcknowledged, completion, ended(EndReason), result
    }

    // current が仮の終わり方（親機と60秒つながらず時間切れ扱いにしたもの）で、S07 をまだ閉じていなければ、
    // 親機が確定した終わり方で置き換える。S07 を閉じて S08・S10 に進んだあとは置き換えない（§6.2）。
    static func ending(_ incoming: FinishReason, current: FinishReason?, currentIsProvisional: Bool = false,
                       showingOutcome: Bool) -> Ending {
        guard current == nil || (currentIsProvisional && showingOutcome) else { return .ignore }
        switch incoming {
        case .completed: return .completion
        case .ended where showingOutcome: return .deferUntilAcknowledged
        case .ended(.left), .cancelled: return .result
        case let .ended(reason): return .ended(reason)
        }
    }

    // 受け取った touchResolved の点を種類ごとに足す（仮の結果の内訳に使う、§5.8）。
    static func accumulate(_ breakdown: inout PointBreakdown, outcome: TouchOutcome, pointsAdded: Int) {
        switch outcome {
        case let .completed(base, commonBonus, reunionBonus):
            breakdown.base += base
            breakdown.commonBonus += commonBonus
            breakdown.reunionBonus += reunionBonus
        case .gainedAsQuestion:
            breakdown.question += pointsAdded
        case .sameMark, .touchedQuestion, .alreadyTouched:
            breakdown.base += pointsAdded
        }
    }

    // 親機と60秒つながらないときの仮の結果。まだ終わっていなければ時間切れと同じく終了の点を足し（§5.1）、
    // 対象の回なら1.5倍をかける（§5.8）。受け取った内訳の種類は分けたまま残す。
    static func provisionalBreakdown(received: PointBreakdown, ended: Bool, timeBonus: Bool,
                                     rules: Rules = .realtime) -> PointBreakdown {
        var breakdown = received
        breakdown.timeBonus = 0
        if !ended { breakdown.base += rules.ending }
        guard timeBonus else { return breakdown }
        return Scoring.finalized(breakdown, kind: .realtime, slot: Rules.slots.first(where: { $0.hasTimeBonus }))
    }
}

// 参加者側の「どの親機の候補に加わるか」。リアルタイムの lineup と手動開始の両方で使う。
// 自分が知るいちばん小さいIDの候補だけを待ち、そこからの lineup にだけ lineupAck を返し、
// lineupAck を返した親機からの start だけを受け取る。乗り換えるときは元の親機に取り消し（withdraw）を送る。
struct LineupChoice: Equatable {
    struct Ack: Equatable, Hashable {
        let host: PlayerID
        let session: String
    }

    enum Action: Equatable {
        case acknowledge(Ack)
        case withdraw(Ack)
    }

    let own: PlayerID
    private(set) var waitingFor: PlayerID?
    private(set) var acknowledged: Ack?
    private(set) var committed: Ack?
    // リアルタイムでは締切の処理（見えている同じ開催枠の参加者の確定）を終えるまで lineupAck を返さない。
    private(set) var settled = true
    private var heldLineups: [Ack] = []

    init(own: PlayerID) { self.own = own }

    // リアルタイムクエストに参加したとき。締切の処理まで lineup を預かる。
    mutating func awaitDeadline() {
        guard committed == nil else { return }
        settled = false
    }

    // 締切の処理。見えている参加者のうちいちばん小さいIDを候補にしてから、預かった lineup に答える。
    mutating func settle(smallestVisible: PlayerID?) -> [Action] {
        guard !settled else { return [] }
        settled = true
        var actions = smallestVisible.map { hear($0) } ?? []
        let held = heldLineups
        heldLineups = []
        for ack in held { actions += receiveLineup(host: ack.host, session: ack.session) }
        return actions
    }

    var isOwnCandidate: Bool { committed == nil && waitingFor == own }

    // 候補を知る（開始の予告、取り消しで示された候補、締切で見えたいちばん小さいID、自分）。
    mutating func hear(_ candidate: PlayerID) -> [Action] {
        guard committed == nil else { return [] }
        guard waitingFor.map({ HostElection.isPreferred(candidate, over: $0) }) ?? true else { return [] }
        waitingFor = candidate
        guard let acknowledged, acknowledged.host != candidate else { return [] }
        self.acknowledged = nil
        return [.withdraw(acknowledged)]
    }

    mutating func receiveLineup(host: PlayerID, session: String) -> [Action] {
        guard committed == nil, host != own else { return [] }
        let ack = Ack(host: host, session: session)
        guard settled else {
            if !heldLineups.contains(ack) { heldLineups.append(ack) }
            return []
        }
        var actions = hear(host)
        guard waitingFor == host else { return actions }
        guard acknowledged != ack else { return actions }
        if let acknowledged { actions.append(.withdraw(acknowledged)) }
        acknowledged = ack
        actions.append(.acknowledge(ack))
        return actions
    }

    // 受け取れば true。受け取れない start に自分が載っていれば、その親機に取り消しを返す。
    mutating func receiveStart(host: PlayerID, session: String) -> (accepted: Bool, actions: [Action]) {
        let ack = Ack(host: host, session: session)
        if committed == ack { return (false, []) }
        guard committed == nil, acknowledged == ack else { return (false, [.withdraw(ack)]) }
        committed = ack
        return (true, [])
    }

    // 自分が親機として start を送ったとき。
    mutating func commitAsHost(session: String) {
        guard committed == nil else { return }
        waitingFor = own
        acknowledged = nil
        committed = Ack(host: own, session: session)
    }

    // 待っていた親機の候補が、より小さいIDの候補に譲ったとき。
    mutating func receiveCancel(from host: PlayerID, preferred: PlayerID) -> [Action] {
        guard committed == nil, HostElection.isPreferred(preferred, over: host),
              waitingFor == host || acknowledged?.host == host else { return [] }
        if acknowledged?.host == host { acknowledged = nil }
        if waitingFor == host { waitingFor = nil }
        return hear(preferred)
    }

    mutating func reset() {
        waitingFor = nil
        acknowledged = nil
        committed = nil
        settled = true
        heldLineups = []
    }
}

// 親機側の lineup。lineupAck を返した端末と、その開始XPを持つ（開始XPは親機にだけ届く）。
struct HostLineup: Equatable {
    let session: String
    let candidates: [PlayerID]
    private(set) var acks: [PlayerID: Int] = [:]

    init(session: String, candidates: [PlayerID]) {
        self.session = session
        self.candidates = candidates
    }

    mutating func acknowledge(_ player: PlayerID, startingXP: Int) {
        guard candidates.contains(player) else { return }
        acks[player] = max(0, startingXP)
    }

    mutating func withdraw(_ player: PlayerID) { acks[player] = nil }

    func confirmed(host: PlayerID, maximumPlayers: Int = Rules.maximumPlayers) -> Set<PlayerID>? {
        QuestFlow.confirmedParticipants(host: host, candidates: candidates, acknowledgements: Set(acks.keys),
                                        maximumPlayers: maximumPlayers)
    }
}
