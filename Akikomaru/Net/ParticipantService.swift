import Combine
import Foundation
import UIKit

@MainActor
final class ParticipantService: ObservableObject {
    struct LogEntry: Identifiable {
        let time = Date()
        let text: String
    }

    @Published var nickname = ""
    @Published var demo = false
    @Published private(set) var peers: [PlayerID: PeerMessage.Hello] = [:]
    @Published private(set) var proximity: Proximity = .none
    @Published private(set) var distance: Double?
    @Published private(set) var lives: Int?
    @Published private(set) var points = 0
    @Published private(set) var startingXP = 0
    @Published private(set) var secondsLeft = 0
    @Published private(set) var remainingPlayers = 0
    @Published private(set) var floor: Int?
    @Published private(set) var result: PeerMessage.Result?
    @Published private(set) var logs: [LogEntry] = []
    @Published private(set) var sessionID: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var isJudging = false
    @Published private(set) var isQuestion = false
    @Published private(set) var isAnnouncingStart = false

    private let id: PlayerID
    private let link: PeerLink
    private let ranging = QuestRanging()
    private var hostedRounds: [String: CoordinatorService] = [:]
    private var formerHosts: [String: PlayerID] = [:]
    private(set) var sessionResults: [String: [PeerMessage.SessionResult]] = [:]
    var onNotice: ((PeerMessage.Body, String) -> Void)?
    var onTick: (() -> Void)?
    var canReport: () -> Bool = { true }
    var canAcceptManual: () -> Bool = { true }
    var profile: [String: String] = [:]
    var xp = 0
    private(set) var joined: Schedule.Occurrence?
    private(set) var waitingCount = 0
    private(set) var waitingSeconds = 0
    private(set) var isWaiting = false
    private(set) var timeBonus = false
    private(set) var roundIsDemo = false
    private(set) var hostMissingSince: TimeInterval?
    private var backgrounded = false
    private var awaitingState = false
    private var roundReady = false
    private var reportAt: TimeInterval?
    private var manualCandidates: [PeerMessage.Hello] = []
    private var manualHost: PlayerID?
    private var lineupHost: PlayerID?
    private var lineupSent = false
    private var lineupCandidates: [PeerMessage.Hello] = []
    private var lineupAcks: Set<PlayerID> = []
    private var acknowledgedHost: PlayerID?
    private var startsAt: TimeInterval = 0

    var playerID: PlayerID { id }
    var isBusy: Bool { sessionID != nil || isAnnouncingStart || manualHost != nil }
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func enter(_ occurrence: Schedule.Occurrence) {
        guard !isBusy, joined == nil, Date() < occurrence.deadlineAt else { return }
        joined = occurrence
        publishNickname()
    }

    func cancelEntry() {
        guard let joined, Date() < joined.deadlineAt else { return }
        resetEntry()
    }

    private func resetEntry() {
        joined = nil
        lineupHost = nil
        lineupSent = false
        lineupCandidates = []
        lineupAcks = []
        acknowledgedHost = nil
        waitingCount = 0
        publishNickname()
    }

    private func settleEntry(at now: Date) {
        guard let joined, sessionID == nil, now >= joined.deadlineAt else { return }
        let slot = QuestFlow.slotID(joined.startAt)
        if QuestFlow.cancelled(now: now, deadline: joined.deadlineAt, committed: false) {
            cancelRound(slot)
            return
        }
        if lineupHost == nil {
            lineupCandidates = eligiblePeers.filter { $0.joinedSlot == slot }
            lineupHost = HostElection.host(among: lineupCandidates.map(\.id) + [id])
            waitingCount = lineupCandidates.count + 1
            if waitingCount < Rules.minimumPlayers { cancelRound(slot); return }
        }
        waitingSeconds = Int(ceil(max(0, joined.startAt.timeIntervalSince(now))))
        guard lineupHost == id else { return }
        let session = QuestFlow.roundID(slot: slot, host: id)
        if !lineupSent {
            lineupSent = true
            let names = lineupCandidates.map { PeerMessage.Member(id: $0.id, nickname: $0.nickname) }
            let lineup = PeerMessage.Lineup(kind: .realtime, host: id,
                                           candidates: [.init(id: id, nickname: name)] + names)
            for peer in names { send(.init(sessionID: session, body: .lineup(lineup)), to: peer.id) }
        }
        guard now.timeIntervalSince(joined.deadlineAt) >= Rules.lineupAckWindow else { return }
        guard let confirmed = QuestFlow.confirmedParticipants(host: id, candidates: lineupCandidates.map(\.id),
                                                              acknowledgements: lineupAcks) else {
            cancelRound(slot)
            return
        }
        let accepted = lineupCandidates.filter { confirmed.contains($0.id) }
        for peer in lineupCandidates where !lineupAcks.contains(peer.id) {
            send(.init(sessionID: session, body: .lineupExcluded), to: peer.id)
        }
        beginAsHost(with: accepted, occurrence: joined, now: now)
    }

    private func receiveLineup(_ lineup: PeerMessage.Lineup, session: String, from sender: PlayerID) {
        guard let joined, sessionID == nil, lineup.kind == .realtime, lineup.host == sender,
              lineup.candidates.contains(where: { $0.id == id }),
              lineup.candidates.contains(where: { $0.id == sender }),
              (Rules.minimumPlayers...Rules.maximumPlayers).contains(lineup.candidates.count),
              Set(lineup.candidates.map(\.id)).count == lineup.candidates.count else { return }
        let slot = QuestFlow.slotID(joined.startAt)
        guard session == QuestFlow.roundID(slot: slot, host: sender),
              !QuestFlow.cancelled(now: Date(), deadline: joined.deadlineAt, committed: false) else { return }
        let current = lineupHost ?? HostElection.host(among:
            eligiblePeers.filter { $0.joinedSlot == slot }.map(\.id) + [id])
        guard QuestFlow.candidate(sender, replaces: current, committed: false) else { return }
        if lineupHost == id, lineupSent {
            let ownSession = QuestFlow.roundID(slot: slot, host: id)
            for peer in lineupCandidates {
                send(.init(sessionID: ownSession, body: .lineupCancelled(preferred: sender)), to: peer.id)
            }
        }
        lineupHost = sender
        acknowledgedHost = sender
        waitingCount = lineup.candidates.count
        waitingSeconds = Int(ceil(max(0, joined.startAt.timeIntervalSinceNow)))
        send(.init(sessionID: session, body: .lineupAck), to: sender)
    }

    private func cancelRound(_ slot: String) {
        let session = QuestFlow.roundID(slot: slot, host: id)
        resetEntry()
        let points = PointBreakdown(participation: Rules.realtime.participationAward)
        let after = Scoring.xp(after: points, startingXP: xp)
        onNotice?(.playerResult(.init(role: nil, reason: .cancelled, breakdown: points,
                                     total: points.total, partners: [], xpBefore: xp, xpAfter: after,
                                     levelBefore: Scoring.level(for: xp), levelAfter: Scoring.level(for: after))), session)
    }

    func background() {
        guard !backgrounded else { return }
        backgrounded = true
        sendHost(.away)
        for peer in activeMembers where peer != id { cancelReport(to: peer) }
        ranging.stop()
    }

    func foreground() {
        guard backgrounded else { return }
        backgrounded = false
        awaitingState = sessionID != nil
        sendHost(.back)
        sendHost(.stateQuery)
    }

    private func sendHost(_ body: PeerMessage.Body) {
        guard let host, let sessionID else { return }
        send(.init(sessionID: sessionID, body: body), to: host)
    }

    func abandonRound() {
        resetRound()
        publishNickname()
    }
    private var timer: Timer?
    private var host: PlayerID?
    private var members: Set<PlayerID> = []
    // 親機が配るプレイ中の一覧。ない相手は近さの表示と触れ合いの候補から外す。
    private var activeMembers: Set<PlayerID> = []
    // まだ判定されていない自分の報告（相手と離れたら取り消す）。
    private var pendingReport: PeerMessage.Report?
    // 手動開始の予告の状態。
    private var announcedAt: TimeInterval?

    private var peerSessions: [PlayerID: String] = [:]
    private var endsAt: TimeInterval = 0
    private var savedIdleTimer: Bool?

    private var name: String { nickname.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var eligiblePeers: [PeerMessage.Hello] {
        peers.values.filter {
            peerSessions[$0.id] == PeerMessage.lobbyID && !$0.nickname.isEmpty
        }
    }

    var canStart: Bool {
        !isBusy && joined == nil && !name.isEmpty &&
            (Rules.minimumPlayers...Rules.maximumPlayers).contains(manualPeers.count + 1)
    }

    private var manualPeers: [PeerMessage.Hello] { eligiblePeers.filter { $0.joinedSlot == nil } }

    init(id: PlayerID = UUID()) {
        // 仕様外: 保存を伴わない試験のため、アプリを開き直すと端末 ID を作り直す。
        self.id = id
        link = PeerLink(id: id)
        link.onConnection = { [weak self] peer, connected in self?.connection(peer, connected: connected) }
        link.onMessage = { [weak self] message, peer in self?.receive(message, from: peer) }
        link.onWarning = { [weak self] warning in self?.log(warning) }
        ranging.onToken = { [weak self] token, peer in self?.sendToMember(.niToken(token), to: peer) }
        ranging.onReport = { [weak self] peer in self?.reportTouch(to: peer) }
        ranging.onApart = { [weak self] peer in self?.cancelReport(to: peer) }
        ranging.onStatus = { [weak self] stage, distance in
            guard let self else { return }
            if self.proximity != stage { self.proximity = stage }
            if self.distance != distance { self.distance = distance }
        }
        ranging.onWarning = { [weak self] warning in self?.log(warning) }
    }

    func open() {
        guard timer == nil else { return }
        link.start()
        let timer = Timer(timeInterval: Rules.rangingTick, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in self?.tick() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func close() {
        timer?.invalidate()
        timer = nil
        link.stop()
        peers.removeAll()
        peerSessions.removeAll()
        hostedRounds.removeAll()
        formerHosts.removeAll()
        resetRound()
        resetEntry()
    }

    func publishNickname() {
        for peer in link.connected.keys { sendHello(to: peer) }
    }

    func startManually() {
        guard canStart else { return }
        // 同時押しの調停: まず開始の予告を送り、Rules.startAnnouncementWait だけ待つ（§5.1 と同じくIDの小さい端末を親機にする）。
        isAnnouncingStart = true
        announcedAt = ProcessInfo.processInfo.systemUptime
        manualCandidates = manualPeers
        for peer in manualCandidates {
            send(PeerMessage(sessionID: PeerMessage.lobbyID, body: .startAnnounce(candidate: id)), to: peer.id)
        }
        log("開始の予告を送信")
    }

    private func finishAnnouncement(at uptime: TimeInterval) {
        guard isAnnouncingStart, let announcedAt, uptime - announcedAt >= Rules.startAnnouncementWait else { return }
        let candidates = manualCandidates
        cancelAnnouncement()
        guard sessionID == nil, manualHost == nil else { return }
        beginAsHost(with: candidates)
    }

    private func cancelAnnouncement() {
        isAnnouncingStart = false
        announcedAt = nil
        manualCandidates = []
    }

    private func beginAsHost(with candidates: [PeerMessage.Hello],
                             occurrence: Schedule.Occurrence? = nil, now: Date = Date()) {
        guard sessionID == nil, !name.isEmpty,
              (Rules.minimumPlayers...Rules.maximumPlayers).contains(candidates.count + 1),
              occurrence != nil || candidates.allSatisfy({ peers[$0.id] != nil }) else {
            onNotice?(.startFailed("開始できる参加者がそろっていません"), PeerMessage.lobbyID)
            return
        }
        let names = [PeerMessage.Hello(id: id, nickname: name, joinedSlot: nil, profile: profile, priorCompletions: [:])]
            + candidates.sorted { HostElection.isPreferred($0.id, over: $1.id) }
        let participants = names.map {
            // F9 のサンプル1項目はデモ台本の完成に使う。
            Participant(id: $0.id, nickname: $0.nickname,
                        profile: demo && occurrence == nil ? ["趣味": "音楽"] : $0.profile,
                        startingXP: $0.id == id ? xp : max(0, $0.startingXP))
        }
        do {
            let seconds = Int(ceil(max(0, occurrence?.startAt.timeIntervalSince(now) ?? 0)))
            let session = occurrence.map { QuestFlow.roundID(slot: QuestFlow.slotID($0.startAt), host: id) }
                ?? UUID().uuidString
            let service = try CoordinatorService(host: id, participants: participants, demo: demo && occurrence == nil,
                                                 sessionID: session, slot: occurrence?.slot,
                                                 startedAt: now.addingTimeInterval(TimeInterval(seconds)),
                                                 realtime: occurrence != nil) {
                [weak self] message, recipient in
                self?.send(message, to: recipient)
            }
            hostedRounds[session] = service
            for peer in candidates where link.connected[peer.id] == nil {
                service.connection(peer.id, connected: false, uptime: uptime)
            }
            service.start(secondsUntilStart: seconds, uptime: uptime)
        } catch GameEngine.SetupError.invalidDemoLineup(let problem) {
            onNotice?(.startFailed(problem.message), PeerMessage.lobbyID)
        } catch {
            log("開始できません（\(error.localizedDescription)）")
        }
    }

    func leave() {
        guard let host, let sessionID, isPlaying else { return }
        send(PeerMessage(sessionID: sessionID, body: .leave), to: host)
    }

    func pauseForProvisionalResult() { stopPlaying() }

    private func tick() {
        let uptime = ProcessInfo.processInfo.systemUptime
        link.retryConnections(at: uptime)
        finishAnnouncement(at: uptime)
        if let announcedAt, manualHost != nil, uptime - announcedAt >= Rules.startReceiptLimit {
            manualHost = nil
            cancelAnnouncement()
            onNotice?(.startFailed("開始の合図が届きませんでした"), PeerMessage.lobbyID)
        }
        settleEntry(at: Date())
        if isWaiting, sessionID != nil {
            waitingSeconds = Int(ceil(max(0, startsAt - uptime)))
            if uptime >= startsAt { beginPlaying() }
        }
        let now = Date()
        for service in hostedRounds.values where service.isRunning { service.tick(at: now, uptime: uptime) }
        if let reportAt, uptime - reportAt >= Rules.realtime.reportsTimeout,
           let report = pendingReport { cancelReport(to: report.partner) }
        if isPlaying {
            let remaining = Int(ceil(max(0, endsAt - uptime)))
            if remaining != secondsLeft { secondsLeft = remaining }
            if !backgrounded {
                ranging.tick(at: uptime, canReport: roundReady && !awaitingState && canReport() &&
                             (host == id || host.map { peers[$0] != nil } == true))
            }
        }
        onTick?()
    }

    private func connection(_ peer: PlayerID, connected: Bool) {
        if connected {
            sendHello(to: peer)
            for service in hostedRounds.values {
                service.connection(peer, connected: true, uptime: uptime, resend: false)
            }
        } else {
            if let hello = peers.removeValue(forKey: peer) {
                log("\(hello.nickname) が切断")
            }
            peerSessions[peer] = nil
            if host == peer {
                hostMissingSince = hostMissingSince ?? uptime
                awaitingState = true
            }
            for service in hostedRounds.values { service.connection(peer, connected: false, uptime: uptime) }
            ranging.disconnect(peer)
        }
    }

    private func sendHello(to peer: PlayerID) {
        let hello = PeerMessage.Hello(id: id, nickname: name, joinedSlot: joined.map { QuestFlow.slotID($0.startAt) }, profile: profile, priorCompletions: [:], startingXP: xp)
        send(PeerMessage(sessionID: sessionID ?? PeerMessage.lobbyID, body: .hello(hello)), to: peer)
    }

    private func sendToMember(_ body: PeerMessage.Body, to peer: PlayerID) {
        guard let sessionID, activeMembers.contains(peer), peers[peer] != nil, isPlaying else { return }
        send(PeerMessage(sessionID: sessionID, body: body), to: peer)
    }

    private func send(_ message: PeerMessage, to peer: PlayerID) {
        if peer == id {
            receive(message, from: id)
        } else {
            link.send(message, to: peer)
        }
    }

    private func reportTouch(to peer: PlayerID) {
        guard let host, let sessionID, isPlaying, roundReady, !backgrounded, !awaitingState, canReport(), pendingReport == nil, activeMembers.contains(peer),
              host == id || peers[host] != nil else { return }
        log("触れ合いを親機へ報告")
        isJudging = true
        let report = PeerMessage.Report(id: UUID(), player: id, partner: peer)
        pendingReport = report
        reportAt = uptime
        onNotice?(.touchReport(report), sessionID)
        send(PeerMessage(sessionID: sessionID, body: .touchReport(report)), to: host)
    }

    private func cancelReport(to peer: PlayerID) {
        // 相手と一度離れたら、その相手への未処理の報告を取り消す。再び近づいたら新しい報告になる。
        guard let report = pendingReport, report.partner == peer, let host, let sessionID else { return }
        pendingReport = nil
        isJudging = false
        reportAt = nil
        onNotice?(.touchRejected(judgmentID: report.id.uuidString, reason: .oneSided), sessionID)
        log("相手と離れたため報告を取り消し")
        send(PeerMessage(sessionID: sessionID, body: .touchReportCancel(reportID: report.id)), to: host)
    }

    private func receive(_ message: PeerMessage, from sender: PlayerID) {
        guard message.rulesVersion == Rules.rulesVersion else { return }
        if case let .hello(hello) = message.body {
            guard hello.id == sender, sender != id else { return }
            let isNew = peers[sender] == nil
            peerSessions[sender] = message.sessionID
            peers[sender] = hello
            if let joined, message.sessionID == PeerMessage.lobbyID,
               hello.joinedSlot != QuestFlow.slotID(joined.startAt) {
                lineupAcks.remove(sender)
            }
            if isNew {
                log("\(hello.nickname.isEmpty ? "名前未設定の端末" : hello.nickname) が接続")
                if sender == host {
                    if QuestFlow.expired(since: hostMissingSince, now: uptime) { onTick?() }
                    hostMissingSince = nil
                    if !backgrounded {
                        sendHost(.back)
                        sendHost(.stateQuery)
                    }
                }
                for service in hostedRounds.values {
                    service.connection(sender, connected: true, uptime: uptime)
                }
                for (session, previousHost) in formerHosts where previousHost == sender && session != sessionID {
                    send(.init(sessionID: session, body: .stateQuery), to: sender)
                }
                if activeMembers.contains(sender), isPlaying, !awaitingState, !backgrounded {
                    ranging.connect(sender)
                }
            }
            return
        }
        guard sender == id || peers[sender] != nil else { return }
        switch message.body {
        case let .startAnnounce(candidate):
            guard candidate == sender, message.sessionID == PeerMessage.lobbyID,
                  sessionID == nil, joined == nil else { return }
            if isAnnouncingStart || manualHost != nil {
                let preferred = manualHost ?? id
                if HostElection.isPreferred(sender, over: preferred) {
                    let since = announcedAt ?? uptime
                    cancelAnnouncement()
                    manualHost = sender
                    announcedAt = since
                }
            }
            return
        case let .lineup(lineup):
            receiveLineup(lineup, session: message.sessionID, from: sender)
            return
        case .lineupAck:
            if let joined, lineupHost == id, lineupSent,
               message.sessionID == QuestFlow.roundID(slot: QuestFlow.slotID(joined.startAt), host: id),
               QuestFlow.acceptsAck(now: Date(), deadline: joined.deadlineAt),
               lineupCandidates.contains(where: { $0.id == sender }) { lineupAcks.insert(sender) }
            return
        case let .lineupCancelled(preferred):
            if let joined, lineupHost == sender, HostElection.isPreferred(preferred, over: sender),
               message.sessionID == QuestFlow.roundID(slot: QuestFlow.slotID(joined.startAt), host: sender) {
                lineupHost = preferred
            }
            return
        case .lineupExcluded:
            if let joined, lineupHost == sender, sessionID == nil,
               message.sessionID == QuestFlow.roundID(slot: QuestFlow.slotID(joined.startAt), host: sender) {
                cancelRound(QuestFlow.slotID(joined.startAt))
            }
            return
        case let .start(start):
            receiveStart(start, session: message.sessionID, from: sender)
            return
        case .stateQuery where message.sessionID != sessionID:
            hostedRounds[message.sessionID]?.receive(message, from: sender, at: Date(), uptime: uptime)
            return
        case .resultReceipt:
            hostedRounds[message.sessionID]?.receive(message, from: sender, at: Date(), uptime: uptime)
            return
        case .playerResult where message.sessionID != sessionID:
            if formerHosts[message.sessionID] == sender {
                onNotice?(message.body, message.sessionID)
                send(.init(sessionID: message.sessionID, body: .resultReceipt(sessionResults: false)), to: sender)
            }
            return
        case let .sessionResults(results):
            if formerHosts[message.sessionID] == sender {
                sessionResults[message.sessionID] = results
                send(.init(sessionID: message.sessionID, body: .resultReceipt(sessionResults: true)), to: sender)
            }
            return
        default: break
        }
        guard message.sessionID == sessionID, members.contains(sender) else { return }
        switch message.body {
        case .touchReport, .touchReportCancel, .leave, .away, .back, .stateQuery:
            hostedRounds[message.sessionID]?.receive(message, from: sender, at: Date(),
                                 uptime: ProcessInfo.processInfo.systemUptime)
        case let .niToken(token):
            if isPlaying, !backgrounded, sender != id, activeMembers.contains(sender) { ranging.receiveToken(token, from: sender) }
        default:
            if sender == host { receiveHostNotice(message.body) }
        }
    }

    private func receiveStart(_ start: PeerMessage.Start, session: String, from sender: PlayerID) {
        guard sessionID == nil, session != PeerMessage.lobbyID, formerHosts[session] == nil else { return }
        if let joined {
            let slot = QuestFlow.slotID(joined.startAt)
            guard (sender == id ? lineupHost == id : acknowledgedHost == sender && lineupHost == sender),
                  session == QuestFlow.roundID(slot: slot, host: sender),
                  !QuestFlow.cancelled(now: Date(), deadline: joined.deadlineAt, committed: false) else { return }
            if !start.participants.contains(where: { $0.id == id }) { cancelRound(slot); return }
        } else {
            guard canAcceptManual(), UUID(uuidString: session) != nil, start.secondsUntilStart == 0,
                  QuestFlow.acceptsManualStart(from: sender, yieldedTo: manualHost,
                                               announcingAs: isAnnouncingStart ? id : nil,
                                               committed: false) else { return }
        }
        let ids = Set(start.participants.map(\.id))
        guard ids.count == start.participants.count,
              (Rules.minimumPlayers...Rules.maximumPlayers).contains(ids.count),
              ids.contains(id), ids.contains(sender), start.secondsUntilStart >= 0,
              start.secondsUntilStart <= Int(Rules.entryLeadTime),
              start.duration == Rules.realtime.duration, Rules.floors.contains(start.floor) else { return }
        manualHost = nil
        cancelAnnouncement()
        sessionID = session
        host = sender
        formerHosts[session] = sender
        timeBonus = start.hasTimeBonus
        roundIsDemo = start.isDemo
        resetEntry()
        members = ids
        activeMembers = ids
        startingXP = start.startingXP
        lives = start.lives
        isQuestion = start.isQuestion
        floor = start.floor
        remainingPlayers = ids.count
        points = 0
        result = nil
        startsAt = uptime + TimeInterval(start.secondsUntilStart)
        endsAt = startsAt + start.duration
        waitingSeconds = start.secondsUntilStart
        waitingCount = ids.count
        isWaiting = start.secondsUntilStart > 0
        roundReady = false
        secondsLeft = Int(start.duration)
        if !isWaiting { beginPlaying() }
        publishNickname()
        onNotice?(.start(start), session)
    }

    private func beginPlaying() {
        isWaiting = false
        isPlaying = true
        savedIdleTimer = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        log("開始（\(floor ?? 0)階、\(members.count)人）")
        if !backgrounded {
            for peer in activeMembers where peers[peer] != nil { ranging.connect(peer) }
        }
    }

    private func receiveHostNotice(_ body: PeerMessage.Body) {
        guard let session = sessionID else { return }
        switch body {
        case let .stateReply(points, lives, result):
            self.points = points
            self.lives = lives
            if result != nil { stopPlaying() }
        case let .touchResolved(value):
            if value.reportID == pendingReport?.id {
                isJudging = false
                pendingReport = nil
                reportAt = nil
            }
            lives = value.lives
            points = value.points
            log("touchResolved #\(value.judgmentID) \(describe(value.outcome))（+\(value.pointsAdded)点）")
            if case .completed = value.outcome { stopPlaying() }
        case let .touchRejected(id, reason):
            // 遅れて届く棄却で、新しい報告の待ちを解除しない。
            guard pendingReport?.id.uuidString == id else { return }
            reportAt = nil
            pendingReport = nil
            isJudging = false
            let detail: String
            switch reason {
            case .oneSided: detail = "相互の報告がそろいませんでした"
            case .deadline: detail = "制限時間を過ぎました"
            case .inactive: detail = "判定できる参加者がそろいませんでした"
            }
            log("touchRejected #\(id) \(detail)")
        case let .playerEnded(reason, added, total):
            points = total
            stopPlaying()
            log("playerEnded \(reason.rawValue)（+\(added)点）")
        case .timeUp:
            secondsLeft = 0
            endsAt = 0
            log("timeUp 時間切れ")
        case let .playerResult(value):
            result = value
            points = value.total
            log("playerResult \(value.total)点")
        case let .activePlayers(ids):
            roundReady = true
            let active = Set(ids)
            for peer in activeMembers.subtracting(active) where peer != id {
                ranging.exclude(peer)
                cancelReport(to: peer)
            }
            activeMembers = active.intersection(members)
            if awaitingState, hostMissingSince == nil, !backgrounded {
                awaitingState = false
                if isPlaying {
                    for peer in activeMembers where peers[peer] != nil { ranging.connect(peer) }
                }
            }
        case let .remainingPlayers(count):
            remainingPlayers = count
            log("残り \(count)人")

        default:
            break
        }
        onNotice?(body, session)
        if case .playerResult = body { sendHost(.resultReceipt(sessionResults: false)) }
    }

    private func stopPlaying() {
        isWaiting = false
        isPlaying = false
        isJudging = false
        ranging.stop()
        if let savedIdleTimer {
            UIApplication.shared.isIdleTimerDisabled = savedIdleTimer
            self.savedIdleTimer = nil
        }
    }

    private func resetRound() {
        stopPlaying()
        sessionID = nil
        isQuestion = false
        host = nil
        members.removeAll()
        activeMembers.removeAll()
        pendingReport = nil
        reportAt = nil
        hostMissingSince = nil
        awaitingState = false
        roundReady = false
    }

    private func log(_ text: String) { logs.append(LogEntry(text: text)) }

    private func describe(_ outcome: TouchOutcome) -> String {
        switch outcome {
        case .completed: return "完成"
        case .sameMark: return "失敗"
        case .touchedQuestion: return "？に触れた"
        case .gainedAsQuestion: return "？の得点"
        case .alreadyTouched: return "触れたことがある"
        }
    }
}
