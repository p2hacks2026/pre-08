import Foundation

@MainActor
final class CoordinatorService {
    private struct Pending {
        let report: PeerMessage.Report
        let receivedAt: TimeInterval
    }

    let sessionID: String
    private var begun = false
    private var awaySince: [PlayerID: TimeInterval] = [:]
    private var disconnectedSince: [PlayerID: TimeInterval] = [:]
    private var startUptime: TimeInterval = 0
    private var participantIDs: [PlayerID] { participants.map(\.id) }
    private let host: PlayerID
    private let participants: [Participant]
    private var engine: GameEngine
    private var pending: [PlayerID: Pending] = [:]
    private var seenReports: Set<UUID> = []
    private var receivedResults: Set<PlayerID> = []
    private var receivedSessionResults: Set<PlayerID> = []
    // start の後に lineupWithdraw を送ってきた端末（別の回に入った、または中止にした）。開始の時点の「抜けた」として扱う。
    private var withdrawn: Set<PlayerID> = []
    private var lastClock: TimeInterval?
    private let send: (PeerMessage, PlayerID) -> Void

    var isRunning: Bool { engine.remainingPlayers > 0 }

    init(host: PlayerID, participants: [Participant], demo: Bool, scriptedDemo: Bool = true,
         sessionID: String = UUID().uuidString, slot: Rules.Slot? = nil,
         startedAt: Date = Date(), realtime: Bool = false,
         priorCompletions: Set<PlayerPair> = [], reunionEnabled: Bool = true,
         send: @escaping (PeerMessage, PlayerID) -> Void) throws {
        self.sessionID = sessionID
        self.host = host
        self.participants = participants
        self.send = send
        var rng = SystemRandomNumberGenerator()
        engine = try GameEngine(participants: participants, kind: realtime ? .realtime : .manual, startedAt: startedAt, slot: slot,
                                isDemo: demo, scriptedDemo: scriptedDemo, priorCompletions: priorCompletions, reunionEnabled: reunionEnabled,
                                sessionID: sessionID, rng: &rng)
    }

    func start(secondsUntilStart: Int = 0, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        // 開始と終わりは GameEngine の開始時刻（判定の締切と同じ基準）から決める。秒の切り上げは表示のときだけ。
        startUptime = uptime + max(0, engine.startedAt.timeIntervalSinceNow)
        // 自分宛ても参加者の受信経路を通す。
        let ordered = participants.filter { $0.id != host } + participants.filter { $0.id == host }
        for participant in ordered {
            if let start = startMessage(for: participant.id, uptime: uptime) { deliver(.start(start), to: participant.id) }
        }
        if uptime >= startUptime { begin() }
    }

    // 宛先ごとに組み立てる。開始XPと「？」かどうかは本人の分だけ。送り直すときは親機の時計で残りと経過を入れる。
    private func startMessage(for id: PlayerID, uptime: TimeInterval) -> PeerMessage.Start? {
        guard let player = engine.players[id] else { return nil }
        let members = participants.map { PeerMessage.Member(id: $0.id, nickname: $0.nickname) }
        return .init(
            participants: members, startingXP: player.startingXP,
            secondsUntilStart: Int(ceil(max(0, startUptime - uptime))), duration: engine.rules.duration,
            floor: engine.floor, hasTimeBonus: !engine.isDemo && engine.slot?.hasTimeBonus == true, isQuestion: player.role == .question,
            lives: player.role == .question ? nil : engine.rules.startingLives, isDemo: engine.isDemo,
            elapsed: max(0, uptime - startUptime), startedAt: engine.startedAt
        )
    }

    private func sendClock(uptime: TimeInterval) {
        lastClock = uptime
        // 判定の締切（engine.endsAt）と同じ基準で残り秒数を配る。
        let untilStart = max(0, startUptime - uptime)
        let untilEnd = max(0, startUptime - uptime + engine.rules.duration)
        for participant in participants where !withdrawn.contains(participant.id) && (!begun || isActive(participant.id)) {
            deliver(.clock(untilStart: untilStart, untilEnd: untilEnd), to: participant.id)
        }
    }

    // start を受け取れなかった端末が取り消してきたとき。開始前なら開始の時点の「抜けた」、開始後なら列で「抜けた」を処理する。
    func withdraw(_ player: PlayerID, at now: Date, uptime: TimeInterval) {
        guard player != host, participantIDs.contains(player), withdrawn.insert(player).inserted else { return }
        pending[player] = nil
        guard begun, isActive(player) else { return }
        tick(at: now, uptime: uptime)
        guard isActive(player) else { return }
        process(.leave(player, at: now))
        rejectInactivePending()
    }

    private func begin() {
        begun = true
        lastClock = nil  // 開始の直後の tick で残り秒数を配り直す。
        let update = engine.applyStartingDepartures(Set(disconnectedSince.keys).union(withdrawn))
        publish(update, previousRemaining: participants.count)
        if update.remainingPlayers == participants.count {
            for participant in participants {
                deliver(.activePlayers(participants.map(\.id)), to: participant.id)
            }
        }
    }

    func connection(_ player: PlayerID, connected: Bool, uptime: TimeInterval, resend: Bool = true) {
        guard player != host, participantIDs.contains(player) else { return }
        if connected {
            if begun { tick(at: Date(), uptime: uptime) }
            disconnectedSince[player] = nil
            if resend { recover(player) }
        } else {
            disconnectedSince[player] = disconnectedSince[player] ?? uptime
            pending[player] = nil
        }
    }

    private func recover(_ player: PlayerID) {
        guard let state = engine.players[player], !withdrawn.contains(player) else { return }
        // start を受け損ねた端末のために、まだプレイ中なら start を経過時間つきで送り直す（受け取り済みの端末は無視する）。
        let uptime = ProcessInfo.processInfo.systemUptime
        if isActive(player), let start = startMessage(for: player, uptime: uptime) { deliver(.start(start), to: player) }
        let result = DeliveryBuilder.result(for: state, contacts: engine.contacts[player])
        deliver(.stateReply(points: state.finishReason == nil ? state.points.beforeMultiplier : state.points.total,
                            lives: state.lives, result: result), to: player)
        if let result, !receivedResults.contains(player) { deliver(.playerResult(result), to: player) }
        let active = participants.map(\.id).filter { isActive($0) }
        deliver(.remainingPlayers(active.count), to: player)
        deliver(.activePlayers(active), to: player)
        if !isRunning, !receivedSessionResults.contains(player) { sendSessionResults(to: player) }
    }

    private func sendSessionResults(to player: PlayerID) {
        let results: [PeerMessage.SessionResult] = participants.compactMap { participant in
            guard let state = engine.players[participant.id] else { return nil }
            let entry = ScoreEntry(sessionID: sessionID, playerID: participant.id,
                                   nickname: participant.nickname, points: state.points.total,
                                   startedAt: engine.startedAt, isDemo: engine.isDemo)
            return .init(score: entry, role: state.role)
        }
        deliver(.sessionResults(results), to: player)
    }

    func receive(_ message: PeerMessage, from sender: PlayerID, at now: Date, uptime: TimeInterval) {
        guard message.sessionID == sessionID, message.rulesVersion == Rules.rulesVersion,
              engine.players[sender] != nil else { return }
        if case let .resultReceipt(sessionResults) = message.body {
            if sessionResults, !isRunning { receivedSessionResults.insert(sender) }
            else if !sessionResults, !isActive(sender) { receivedResults.insert(sender) }
            return
        }
        tick(at: now, uptime: uptime)
        switch message.body {
        case .away:
            awaySince[sender] = awaySince[sender] ?? uptime
            pending[sender] = nil
        case .back:
            awaySince[sender] = nil
        case .stateQuery:
            recover(sender)
        case let .touchReport(report):
            guard sender == report.player, sender != report.partner, engine.players[report.partner] != nil,
                  seenReports.insert(report.id).inserted else { return }
            guard begun else { return }
            guard now < engine.endsAt else {
                reject(report, reason: .deadline)
                return
            }
            guard isActive(sender), isActive(report.partner),
                  awaySince[sender] == nil, awaySince[report.partner] == nil,
                  disconnectedSince[sender] == nil, disconnectedSince[report.partner] == nil else {
                reject(report, reason: .inactive)
                return
            }
            // 仕様外: 1人から同時に預かる報告は1件とし、待ち時間を延長しない。
            guard pending[sender] == nil else {
                reject(report, reason: .oneSided)
                return
            }
            // 両側の報告を待つ時間を過ぎた片側の報告は tick で捨てる（touchRejected を返す）。ここでも念のため確かめる。
            if let reciprocal = pending[report.partner], reciprocal.report.partner == sender,
               uptime - reciprocal.receivedAt <= engine.rules.reportsTimeout {
                pending[report.partner] = nil
                process(.touch(reciprocal.report.player, sender, matchedAt: now),
                        reportIDs: [sender: report.id, report.partner: reciprocal.report.id])
                rejectInactivePending()
            } else {
                pending[sender] = Pending(report: report, receivedAt: uptime)
            }
        case let .touchReportCancel(reportID):
            // 相手と離れた端末からの取り消し。まだ組になっていない報告だけを捨てる。
            if pending[sender]?.report.id == reportID { pending[sender] = nil }
        case .leave:
            guard begun else { return }
            process(.leave(sender, at: now))
            rejectInactivePending()
        default:
            break
        }
    }

    func tick(at now: Date, uptime: TimeInterval) {
        if isRunning, lastClock.map({ uptime - $0 >= Rules.clockSyncInterval }) ?? true { sendClock(uptime: uptime) }
        guard uptime >= startUptime else { return }
        if !begun { begin() }
        let expired = participantIDs.compactMap { player -> (PlayerID, TimeInterval)? in
            let since = min(awaySince[player] ?? uptime, disconnectedSince[player] ?? uptime)
            guard isActive(player), QuestFlow.expired(since: since, now: uptime) else { return nil }
            return (player, since)
        }.sorted { left, right in
            left.1 == right.1 ? HostElection.isPreferred(left.0, over: right.0) : left.1 < right.1
        }
        for (player, since) in expired {
            let deadline = now.addingTimeInterval(since + Rules.disconnectGrace - uptime)
            if deadline < engine.endsAt { process(.leave(player, at: deadline)) }
        }
        if now >= engine.endsAt, isRunning {
            for participant in participants {
                deliver(.timeUp, to: participant.id)
            }
            process(.timeUp(at: now))
            let unmatched = pending
            pending.removeAll()
            for entry in unmatched.values { reject(entry.report, reason: .deadline) }
        }
        rejectInactivePending()
        for (id, entry) in pending where uptime - entry.receivedAt > engine.rules.reportsTimeout {
            pending[id] = nil
            reject(entry.report, reason: .oneSided)
        }
    }

    private func rejectInactivePending() {
        for (id, entry) in pending where !isActive(id) || !isActive(entry.report.partner) {
            pending[id] = nil
            reject(entry.report, reason: .inactive)
        }
    }

    private func isActive(_ id: PlayerID) -> Bool {
        guard let player = engine.players[id] else { return false }
        return player.finishReason == nil
    }

    private func reject(_ report: PeerMessage.Report, reason: PeerMessage.RejectionReason) {
        // 仕様外: 組が成立しなかった場合は判定 ID の代わりに報告 ID を返す。
        deliver(.touchRejected(judgmentID: report.id.uuidString, reason: reason), to: report.player)
    }

    private func process(_ input: GameInput, reportIDs: [PlayerID: UUID] = [:]) {
        // メインアクターの同期処理なので、確定した入力を1件ずつ順番に反映する。
        let previousRemaining = engine.remainingPlayers
        let update = engine.process(input)
        publish(update, previousRemaining: previousRemaining, reportIDs: reportIDs)
    }

    private func publish(_ update: GameUpdate, previousRemaining: Int, reportIDs: [PlayerID: UUID] = [:]) {
        for item in DeliveryBuilder.build(sessionID: sessionID, update: update, engine: engine,
                                          previousRemaining: previousRemaining, reportIDs: reportIDs) {
            send(item.message, item.recipient)
        }
        if !isRunning, previousRemaining > 0 {
            for participant in participants { sendSessionResults(to: participant.id) }
        }
    }

    private func deliver(_ body: PeerMessage.Body, to player: PlayerID) {
        send(PeerMessage(sessionID: sessionID, body: body), player)
    }
}
