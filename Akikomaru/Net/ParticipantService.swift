import Combine
import Foundation
import UIKit

@MainActor
final class ParticipantService: ObservableObject {
    struct LogEntry: Identifiable {
        let id = UUID()
        let time = Date()
        let text: String
    }

    weak var questionBoard: QuestionBoardService?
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
    private let loadProfile: () -> [String: String]
    private var sentProfile: [String: String]?
    private var receivedProfiles: [PlayerID: [String: String]] = [:]
    private let link: PeerLink
    private let ranging = QuestRanging()
    private var hostedRounds: [String: CoordinatorService] = [:]
    private var formerHosts: [String: PlayerID] = [:]
    @Published private(set) var sessionResults: [String: [PeerMessage.SessionResult]] = [:]
    var onNotice: ((PeerMessage.Body, String) -> Void)?
    var onTick: (() -> Void)?
    var canReport: () -> Bool = { true }
    var canAcceptManual: () -> Bool = { true }
    var priorCompletions: [PlayerID: Int] = [:]
    var reunionEnabled = true
    var prepareDemo: ((String) -> Bool)?
    private(set) var sessions: [String: Session] = [:]
    var persistResult: ((PeerMessage.Result, String) -> Bool)?
    var persistSessionResults: (([PeerMessage.SessionResult], String) -> Bool)?
    var ledgerEntries: (() throws -> [ScoreEntry])?
    var importLedger: (([ScoreEntry]) throws -> Void)?
    @Published private(set) var lastLedgerSync: Date?
    @Published private(set) var syncedPeers: Set<PlayerID> = []
    // 本人の結果を保存できなかった回と、その親機。保存できるまで親機に問い合わせて playerResult を受け取り直す。
    private var unsavedResults: [String: PlayerID] = [:]
    private var lastResultRetry: TimeInterval = 0
    private var pendingLedger: [PlayerID: UUID] = [:]
    // 自分の開始XP。lineupAck で親機にだけ送る（hello には入れない）。
    var xp = 0
    private(set) var joined: Schedule.Occurrence?
    private(set) var waitingCount = 0
    private(set) var waitingSeconds = 0
    private(set) var isWaiting = false
    private(set) var timeBonus = false
    private(set) var roundIsDemo = false
    private(set) var hostMissingSince: TimeInterval?
    // 親機から受け取った本人の点を種類ごとに足したもの（仮の結果の内訳に使う、§5.8）。
    private(set) var receivedBreakdown = PointBreakdown()
    private var backgrounded = false
    private var awaitingState = false
    private var roundReady = false
    private var reportAt: TimeInterval?
    // どの親機の候補に加わるか（リアルタイムと手動開始で共通）。
    private var choice: LineupChoice
    // 自分が親機の候補として送った lineup と、受け取った lineupAck。
    private var hosting: HostLineup?
    private var hostingCandidates: [PeerMessage.Hello] = []
    private var hostingOccurrence: Schedule.Occurrence?
    private var hostingPractice = false
    private var hostingSentAt: TimeInterval = 0
    // 自分が親機として start を送った回（自分宛ての start を受け取るまで）。
    private var ownSession: String?
    private var realtimeSettled = false
    private var manualWaitingSince: TimeInterval?
    private var announcedCandidates: [PeerMessage.Hello] = []
    private var announcedPractice = false
    // 受け取った lineup の人数（締切の処理まで預かった lineup の待機画面に使う）。
    private var lineupSizes: [String: Int] = [:]
    private var startsAt: TimeInterval = 0

    var playerID: PlayerID { id }
    var isBusy: Bool {
        sessionID != nil || isAnnouncingStart || hosting != nil || ownSession != nil ||
            (joined == nil && choice.waitingFor != nil)
    }
    private var hasShownLocalResult = false
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func enter(_ occurrence: Schedule.Occurrence) {
        guard !isBusy, joined == nil, Date() < occurrence.deadlineAt else { return }
        joined = occurrence
        choice.awaitDeadline()
        publishNickname()
    }

    func cancelEntry() {
        guard let joined, Date() < joined.deadlineAt else { return }
        resetEntry()
    }

    private func resetEntry() {
        joined = nil
        choice.reset()
        hosting = nil
        hostingCandidates = []
        hostingOccurrence = nil
        ownSession = nil
        realtimeSettled = false
        manualWaitingSince = nil
        lineupSizes = [:]
        waitingCount = 0
        if sessionID == nil { sentProfile = nil }
        publishNickname()
    }

    private func settleEntry(at now: Date) {
        guard let joined, sessionID == nil, ownSession == nil, now >= joined.deadlineAt else { return }
        let slot = QuestFlow.slotID(joined.startAt)
        if QuestFlow.cancelled(now: now, deadline: joined.deadlineAt, committed: false) {
            cancelRound(slot)
            return
        }
        if !realtimeSettled {
            realtimeSettled = true
            let visible = eligiblePeers.filter { $0.joinedSlot == slot }
            if visible.count + 1 < Rules.minimumPlayers { cancelRound(slot); return }
            // 締切で見える同じ開催枠の参加者のうち、いちばん小さいIDを親機の候補とみなす（§5.1の2）。
            // それまで預かっていた lineup には、この候補が決まってから答える。
            let wasOwn = choice.isOwnCandidate
            perform(choice.settle(smallestVisible: HostElection.host(among: visible.map(\.id) + [id])))
            afterChoiceChange(wasOwn: wasOwn)
            if let ack = choice.acknowledged, let size = lineupSizes[ack.session] { waitingCount = size }
            if choice.isOwnCandidate {
                openHosting(session: QuestFlow.roundID(slot: slot, host: id), candidates: visible, occurrence: joined)
            }
        }
        waitingSeconds = Int(ceil(max(0, joined.startAt.timeIntervalSince(now))))
        guard hosting != nil, hostingOccurrence != nil,
              now.timeIntervalSince(joined.deadlineAt) >= Rules.lineupAckWindow else { return }
        finishHosting(now: now)
    }

    private func openHosting(session: String, candidates: [PeerMessage.Hello],
                             occurrence: Schedule.Occurrence?, practice: Bool = false) {
        hosting = HostLineup(session: session, candidates: candidates.map(\.id))
        hostingCandidates = candidates
        hostingOccurrence = occurrence
        hostingPractice = practice
        hostingSentAt = uptime
        waitingCount = candidates.count + 1
        let members = [PeerMessage.Member(id: id, nickname: name)]
            + candidates.map { PeerMessage.Member(id: $0.id, nickname: $0.nickname) }
        let lineup = PeerMessage.Lineup(kind: occurrence == nil ? .manual : .realtime, host: id, candidates: members)
        for peer in candidates { send(.init(sessionID: session, body: .lineup(lineup)), to: peer.id) }
        log("lineup を送信（\(candidates.count + 1)人）")
    }

    // lineupAck を待ち終えたら、返した端末だけで start を送る。親機のほかに1台もいなければ中止。
    private func finishHosting(now: Date) {
        guard let hosting else { return }
        let occurrence = hostingOccurrence
        self.hosting = nil
        let practice = hostingPractice
        let maximum = practice ? Rules.maximumPracticePlayers : Rules.maximumPlayers
        guard let confirmed = hosting.confirmed(host: id, maximumPlayers: maximum) else {
            if let occurrence { cancelRound(QuestFlow.slotID(occurrence.startAt)) }
            else { failManual("開始できる参加者がそろっていません") }
            return
        }
        for peer in hosting.candidates where !confirmed.contains(peer) {
            send(.init(sessionID: hosting.session, body: .lineupExcluded), to: peer)
        }
        ownSession = hosting.session
        choice.commitAsHost(session: hosting.session)
        beginAsHost(with: hostingCandidates.filter { confirmed.contains($0.id) }, startingXP: hosting.acks,
                    session: hosting.session, occurrence: occurrence, practice: practice, now: now)
    }

    // 候補を知ったとき（開始の予告、締切で見えたいちばん小さいID）。
    private func hear(_ candidate: PlayerID) {
        let wasOwn = choice.isOwnCandidate
        perform(choice.hear(candidate))
        afterChoiceChange(wasOwn: wasOwn)
    }

    private func perform(_ actions: [LineupChoice.Action]) {
        for action in actions {
            switch action {
            case let .acknowledge(ack):
                // MPC の同じ相手への信頼送信は順序が保たれ、親機には hello が lineupAck より先に届く。
                send(helloMessage(), to: ack.host)
                send(.init(sessionID: ack.session, body: .lineupAck(startingXP: xp)), to: ack.host)
            case let .withdraw(ack):
                send(.init(sessionID: ack.session, body: .lineupWithdraw), to: ack.host)
            }
        }
    }

    // 自分より小さいIDの候補を知ったら、自分の予告と lineup をやめ、lineup を送った端末に譲った先を知らせる。
    private func afterChoiceChange(wasOwn: Bool) {
        if wasOwn, !choice.isOwnCandidate, let preferred = choice.waitingFor {
            if let hosting {
                for peer in hosting.candidates {
                    send(.init(sessionID: hosting.session, body: .lineupCancelled(preferred: preferred)), to: peer)
                }
                self.hosting = nil
                log("より小さいIDの親機の候補に譲りました")
            }
            cancelAnnouncement()
        }
        if joined == nil, sessionID == nil, choice.waitingFor != nil, !choice.isOwnCandidate {
            manualWaitingSince = manualWaitingSince ?? uptime
        }
    }

    private func receiveLineup(_ lineup: PeerMessage.Lineup, session: String, from sender: PlayerID) {
        let maximum = lineup.kind == .manual && demo ? Rules.maximumPracticePlayers : Rules.maximumPlayers
        guard sessionID == nil, ownSession == nil, lineup.host == sender,
              lineup.candidates.contains(where: { $0.id == id }),
              lineup.candidates.contains(where: { $0.id == sender }),
              (Rules.minimumPlayers...maximum).contains(lineup.candidates.count),
              Set(lineup.candidates.map(\.id)).count == lineup.candidates.count else { return }
        switch lineup.kind {
        case .realtime:
            guard let joined, session == QuestFlow.roundID(slot: QuestFlow.slotID(joined.startAt), host: sender),
                  !QuestFlow.cancelled(now: Date(), deadline: joined.deadlineAt, committed: false) else { return }
        case .manual:
            guard joined == nil, UUID(uuidString: session) != nil, canAcceptManual() else { return }
        case .host:
            return
        }
        lineupSizes[session] = lineup.candidates.count
        let wasOwn = choice.isOwnCandidate
        perform(choice.receiveLineup(host: sender, session: session))
        afterChoiceChange(wasOwn: wasOwn)
        guard choice.acknowledged == .init(host: sender, session: session) else { return }
        waitingCount = lineup.candidates.count
        if let joined { waitingSeconds = Int(ceil(max(0, joined.startAt.timeIntervalSinceNow))) }
    }

    private func cancelRound(_ slot: String) {
        let session = QuestFlow.roundID(slot: slot, host: id)
        // start が届かず中止にしたときは、lineupAck を返した親機に取り消しを送る（親機が開始時に外せるように）。
        if let ack = choice.acknowledged { perform([.withdraw(ack)]) }
        let occurrence = joined
        sessions[session] = Session(id: session, kind: .realtime, slot: occurrence?.slot,
                                    startedAt: occurrence?.startAt ?? Date(), participants: [
                                        Participant(id: id, nickname: name, profile: loadProfile())
                                    ])
        resetEntry()
        let points = PointBreakdown(participation: Rules.realtime.participationAward)
        let after = Scoring.xp(after: points, startingXP: xp)
        onNotice?(.playerResult(.init(role: nil, reason: .cancelled, breakdown: points,
                                     total: points.total, partners: [], xpBefore: xp, xpAfter: after,
                                     levelBefore: Scoring.level(for: xp), levelAfter: Scoring.level(for: after))), session)
    }

    private func failManual(_ message: String) {
        if let ack = choice.acknowledged { perform([.withdraw(ack)]) }
        resetEntry()
        cancelAnnouncement()
        onNotice?(.startFailed(message), PeerMessage.lobbyID)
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
        resetEntry()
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

    func canStartManually(practice: Bool) -> Bool {
        let maximum = practice ? Rules.maximumPracticePlayers : Rules.maximumPlayers
        return (!practice || demo) && !isBusy && joined == nil && !name.isEmpty &&
            (Rules.minimumPlayers...maximum).contains(manualPeers.count + 1)
    }

    private var manualPeers: [PeerMessage.Hello] { eligiblePeers.filter { $0.joinedSlot == nil } }

    init(id: PlayerID = UUID(), loadProfile: @escaping () -> [String: String] = { [:] }) {
        self.loadProfile = loadProfile
        // 仕様外: 保存を伴わない試験のため、アプリを開き直すと端末 ID を作り直す。
        self.id = id
        choice = LineupChoice(own: id)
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
        questionBoard?.sync.disconnectAll()
        peers.removeAll()
        receivedProfiles.removeAll()
        syncedPeers.removeAll()
        pendingLedger.removeAll()
        peerSessions.removeAll()
        hostedRounds.removeAll()
        formerHosts.removeAll()
        resetRound()
        resetEntry()
        cancelAnnouncement()
    }

    func publishNickname() {
        let connected = link.connected.keys
        guard !connected.isEmpty else { return }
        let message = helloMessage()
        for peer in connected { send(message, to: peer) }
    }

    func startManually(practice: Bool = false) {
        guard canStartManually(practice: practice) else { return }
        // 同時押しの調停: まず開始の予告を送り、Rules.startAnnouncementWait だけ待つ（§5.1 と同じくIDの小さい端末を親機にする）。
        // 押した時点の参加者を保持し、待つ間につながった端末は入れない。
        perform(choice.hear(id))
        guard choice.isOwnCandidate else { return }
        isAnnouncingStart = true
        announcedAt = uptime
        announcedPractice = practice
        announcedCandidates = manualPeers
        for peer in announcedCandidates {
            send(PeerMessage(sessionID: PeerMessage.lobbyID, body: .startAnnounce(candidate: id)), to: peer.id)
        }
        log("開始の予告を送信")
    }

    // 予告の待ちが終わっても自分が候補なら lineup を送り、Rules.manualAckWindow だけ lineupAck を待つ。
    private func finishAnnouncement(at uptime: TimeInterval) {
        guard isAnnouncingStart, let announcedAt, uptime - announcedAt >= Rules.startAnnouncementWait else { return }
        let candidates = announcedCandidates
        let practice = announcedPractice
        cancelAnnouncement()
        guard sessionID == nil, choice.isOwnCandidate else { return }
        openHosting(session: UUID().uuidString, candidates: candidates, occurrence: nil, practice: practice)
    }

    private func cancelAnnouncement() {
        isAnnouncingStart = false
        announcedAt = nil
        announcedCandidates = []
        announcedPractice = false
    }

    private func beginAsHost(with candidates: [PeerMessage.Hello], startingXP: [PlayerID: Int], session: String,
                             occurrence: Schedule.Occurrence?, practice: Bool, now: Date) {
        let maximum = practice ? Rules.maximumPracticePlayers : Rules.maximumPlayers
        guard sessionID == nil, !name.isEmpty,
              (Rules.minimumPlayers...maximum).contains(candidates.count + 1) else {
            failHosting("開始できる参加者がそろっていません", occurrence: occurrence)
            return
        }
        let isDemo = demo && occurrence == nil
        let ownProfile = sentProfile ?? loadProfile()
        let names = [PeerMessage.Hello(id: id, nickname: name, joinedSlot: nil,
                                      profile: ownProfile, priorCompletions: priorCompletions)]
            + candidates.sorted { HostElection.isPreferred($0.id, over: $1.id) }
        let participants = names.map {
            let profile = isDemo ? SampleData.profile(for: $0.nickname) : (receivedProfiles[$0.id] ?? $0.profile)
            return Participant(id: $0.id, nickname: $0.nickname, profile: profile,
                               startingXP: $0.id == id ? xp : startingXP[$0.id] ?? 0)
        }
        do {
            let seconds = Int(ceil(max(0, occurrence?.startAt.timeIntervalSince(now) ?? 0)))
            let service = try CoordinatorService(host: id, participants: participants, demo: isDemo,
                                                 scriptedDemo: !practice,
                                                 sessionID: session, slot: occurrence?.slot,
                                                 startedAt: occurrence?.startAt ?? now,
                                                 realtime: occurrence != nil, priorCompletions: reunionPairs(in: names),
                                                 reunionEnabled: reunionEnabled) {
                [weak self] message, recipient in
                self?.send(message, to: recipient)
            }
            if isDemo, prepareDemo?(session) == false {
                failManual("デモの保存を初期化できませんでした")
                return
            }
            hostedRounds[session] = service
            for peer in candidates where link.connected[peer.id] == nil {
                service.connection(peer.id, connected: false, uptime: uptime)
            }
            service.start(secondsUntilStart: seconds, uptime: uptime)
        } catch GameEngine.SetupError.invalidDemoLineup(let problem) {
            failHosting(problem.message, occurrence: occurrence)
        } catch {
            log("開始できません（\(error.localizedDescription)）")
            failHosting("開始できません", occurrence: occurrence)
        }
    }

    private func failHosting(_ message: String, occurrence: Schedule.Occurrence?) {
        if let occurrence { cancelRound(QuestFlow.slotID(occurrence.startAt)) } else { failManual(message) }
    }

    func leave() {
        guard let host, let sessionID, isPlaying else { return }
        send(PeerMessage(sessionID: sessionID, body: .leave), to: host)
    }

    func pauseForProvisionalResult() { stopPlaying() }

    func didShowLocalResult(for session: String) {
        guard sessionID == session else { return }
        hasShownLocalResult = true
    }

    private func tick() {
        let uptime = ProcessInfo.processInfo.systemUptime
        link.retryConnections(at: uptime)
        questionBoard?.tick(uptime: uptime, sendingPaused: isBoardSendingPaused(
            isParticipating: joined != nil || isBusy, hasShownResult: hasShownLocalResult
        ))
        finishAnnouncement(at: uptime)
        if hosting != nil, hostingOccurrence == nil, uptime - hostingSentAt >= Rules.manualAckWindow {
            finishHosting(now: Date())
        }
        if joined == nil, sessionID == nil, ownSession == nil, let since = manualWaitingSince,
           uptime - since >= Rules.startReceiptLimit {
            failManual("開始の合図が届きませんでした")
        }
        settleEntry(at: Date())
        if isWaiting, sessionID != nil {
            waitingSeconds = Int(ceil(max(0, startsAt - uptime)))
            if uptime >= startsAt { beginPlaying() }
        }
        if !unsavedResults.isEmpty, uptime - lastResultRetry >= Rules.resultRetryInterval {
            lastResultRetry = uptime
            for (session, host) in unsavedResults where peers[host] != nil || host == id {
                send(.init(sessionID: session, body: .stateQuery), to: host)
            }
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
            send(helloMessage(), to: peer)
            for service in hostedRounds.values {
                service.connection(peer, connected: true, uptime: uptime, resend: false)
            }
        } else {
            questionBoard?.sync.connection(peer, connected: false)
            syncedPeers.remove(peer)
            pendingLedger[peer] = nil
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

    private func reunionPairs(in players: [PeerMessage.Hello]) -> Set<PlayerPair> {
        var pairs: Set<PlayerPair> = []
        for player in players {
            for partner in players where HostElection.isPreferred(player.id, over: partner.id) {
                let count = min(player.priorCompletions[partner.id] ?? 0,
                                partner.priorCompletions[player.id] ?? 0)
                if count > 0 { pairs.insert(PlayerPair(player.id, partner.id)) }
            }
        }
        return pairs
    }

    func refreshRanking() {
        syncedPeers.removeAll()
        for peer in peers.keys { requestLedger(from: peer) }
    }

    private func requestLedger(from peer: PlayerID) {
        let request = UUID()
        pendingLedger[peer] = request
        sendLedger(to: peer, exchange: .request(request))
    }

    private func sendLedger(to peer: PlayerID, exchange: PeerMessage.LedgerExchange) {
        guard let scores = try? ledgerEntries?() else { return }
        send(.init(sessionID: PeerMessage.lobbyID, body: .ledgerSync(scores), ledgerExchange: exchange), to: peer)
    }

    private func receiveLedger(_ entries: [ScoreEntry]) -> Bool {
        guard let importLedger else { return false }
        do {
            try importLedger(entries)
            return true
        } catch {
            log("ランキングを保存できませんでした")
            return false
        }
    }

    private func markSynced(_ peer: PlayerID) {
        syncedPeers.insert(peer)
        lastLedgerSync = Date()
    }

    private func helloMessage() -> PeerMessage {
        let inRound = joined != nil || choice.waitingFor != nil || choice.acknowledged != nil || sessionID != nil
        let profile = sessionID != nil && roundIsDemo
            ? SampleData.profile(for: name)
            : QuestFlow.profileForHello(sentProfile: sentProfile, inRound: inRound, loadProfile: loadProfile)
        sentProfile = profile
        let hello = PeerMessage.Hello(id: id, nickname: name, joinedSlot: joined.map { QuestFlow.slotID($0.startAt) },
                                      profile: profile, priorCompletions: priorCompletions,
                                      questionBoardVersion: questionBoard == nil ? nil : BoardSyncMessage.version)
        return PeerMessage(sessionID: sessionID ?? PeerMessage.lobbyID, body: .hello(hello))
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
            receivedProfiles[sender] = hello.profile
            questionBoard?.sync.connection(sender, connected: hello.questionBoardVersion == BoardSyncMessage.version
                                           && !hello.nickname.isEmpty)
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
                requestLedger(from: sender)
            }
            return
        }
        guard sender == id || peers[sender] != nil else { return }
        switch message.body {
        case let .questionBoard(payload):
            guard message.sessionID == PeerMessage.lobbyID,
                  peers[sender]?.questionBoardVersion == BoardSyncMessage.version else { return }
            if let sync = questionBoard?.sync {
                sync.receive(payload, from: sender)
                let rejected = sync.rejectedRecordIDs
                if !rejected.isEmpty {
                    let ids = rejected.map(\.uuidString).joined(separator: ", ")
                    log("掲示板の受信で除外した記録（\(rejected.count)件） \(ids)")
                }
            }
            return
        case let .startAnnounce(candidate):
            // 予告を聞いた端末は、自分が知るいちばん小さいIDの候補だけを待つ。
            guard candidate == sender, message.sessionID == PeerMessage.lobbyID,
                  sessionID == nil, ownSession == nil, joined == nil else { return }
            hear(sender)
            return
        case let .lineup(lineup):
            receiveLineup(lineup, session: message.sessionID, from: sender)
            return
        case let .lineupAck(startingXP):
            guard var hosting, hosting.session == message.sessionID else { return }
            if let occurrence = hostingOccurrence,
               !QuestFlow.acceptsAck(now: Date(), deadline: occurrence.deadlineAt) { return }
            hosting.acknowledge(sender, startingXP: startingXP)
            self.hosting = hosting
            return
        case .lineupWithdraw:
            if var hosting, hosting.session == message.sessionID {
                hosting.withdraw(sender)
                self.hosting = hosting
            } else {
                hostedRounds[message.sessionID]?.withdraw(sender, at: Date(), uptime: uptime)
            }
            return
        case let .lineupCancelled(preferred):
            guard sessionID == nil, ownSession == nil else { return }
            let wasOwn = choice.isOwnCandidate
            perform(choice.receiveCancel(from: sender, preferred: preferred))
            afterChoiceChange(wasOwn: wasOwn)
            return
        case .lineupExcluded:
            guard sessionID == nil, ownSession == nil,
                  choice.acknowledged == .init(host: sender, session: message.sessionID) || choice.waitingFor == sender
            else { return }
            if let joined { cancelRound(QuestFlow.slotID(joined.startAt)) }
            else { failManual("開始の一覧に入れませんでした") }
            return
        case let .ledgerSync(entries):
            guard message.sessionID == PeerMessage.lobbyID, sender != id, receiveLedger(entries) else { return }
            switch message.ledgerExchange {
            case let .request(request):
                sendLedger(to: sender, exchange: .reply(request))
            case let .reply(request):
                if request == pendingLedger[sender] {
                    pendingLedger[sender] = nil
                    markSynced(sender)
                }
            case nil:
                break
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
        case let .playerResult(value) where message.sessionID != sessionID:
            guard formerHosts[message.sessionID] == sender else { return }
            guard persistResult?(value, message.sessionID) != false else {
                unsavedResults[message.sessionID] = sender
                return
            }
            unsavedResults[message.sessionID] = nil
            onNotice?(message.body, message.sessionID)
            send(.init(sessionID: message.sessionID, body: .resultReceipt(sessionResults: false)), to: sender)
            return
        case let .sessionResults(results):
            if formerHosts[message.sessionID] == sender,
               persistSessionResults?(results, message.sessionID) != false {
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
        guard session != PeerMessage.lobbyID, session != sessionID, formerHosts[session] == nil else { return }
        let ids = Set(start.participants.map(\.id))
        guard ids.contains(id) else {
            // 待っていた親機の一覧に自分が載っていない。
            guard sessionID == nil, ownSession == nil,
                  choice.acknowledged == .init(host: sender, session: session) || choice.waitingFor == sender else { return }
            if let joined { cancelRound(QuestFlow.slotID(joined.startAt)) }
            else { failManual("開始の一覧に入れませんでした") }
            return
        }
        let maximum = start.isDemo && demo && joined == nil ? Rules.maximumPracticePlayers : Rules.maximumPlayers
        guard ids.count == start.participants.count,
              (Rules.minimumPlayers...maximum).contains(ids.count),
              ids.contains(sender), start.secondsUntilStart >= 0,
              start.secondsUntilStart <= Int(Rules.entryLeadTime),
              start.elapsed >= 0, start.elapsed < start.duration,
              start.duration == Rules.realtime.duration, Rules.floors.contains(start.floor) else { return }
        if sender == id {
            guard sessionID == nil, session == ownSession else { return }
        } else {
            // lineupAck を返した親機からの start だけを受け取る。受け取れない start に自分が載っていれば取り消しを返す。
            var acceptable = sessionID == nil && ownSession == nil
            if let joined {
                acceptable = acceptable && session == QuestFlow.roundID(slot: QuestFlow.slotID(joined.startAt), host: sender)
                    && !QuestFlow.cancelled(now: Date(), deadline: joined.deadlineAt, committed: false)
            } else {
                acceptable = acceptable && canAcceptManual() && UUID(uuidString: session) != nil
            }
            let decision = acceptable ? choice.receiveStart(host: sender, session: session)
                : (accepted: false, actions: [LineupChoice.Action.withdraw(.init(host: sender, session: session))])
            perform(decision.actions)
            guard decision.accepted else { return }
        }
        if sender != id, start.isDemo, prepareDemo?(session) == false {
            send(.init(sessionID: session, body: .lineupWithdraw), to: sender)
            failManual("デモの保存を初期化できませんでした")
            return
        }
        let participants = start.participants.map {
            let profile: [String: String]
            if start.isDemo {
                profile = SampleData.profile(for: $0.nickname)
            } else if $0.id == id {
                profile = sentProfile ?? loadProfile()
            } else {
                profile = receivedProfiles[$0.id] ?? [:]
            }
            return Participant(id: $0.id, nickname: $0.nickname, profile: profile)
        }
        let estimatedStart = Date().addingTimeInterval(TimeInterval(start.secondsUntilStart) - start.elapsed)
        sessions[session] = Session(id: session, kind: joined == nil ? .manual : .realtime,
                                    slot: joined?.slot, startedAt: start.startedAt ?? estimatedStart,
                                    floor: start.floor, participants: participants, isDemo: start.isDemo)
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
        receivedBreakdown = PointBreakdown()
        result = nil
        // 送り直しの start は、親機の時計での経過秒数を引いて合わせる。
        startsAt = uptime + TimeInterval(start.secondsUntilStart) - start.elapsed
        endsAt = startsAt + start.duration
        waitingSeconds = start.secondsUntilStart
        waitingCount = ids.count
        isWaiting = startsAt > uptime
        roundReady = false
        secondsLeft = Int(ceil(max(0, endsAt - uptime)))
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
            QuestFlow.accumulate(&receivedBreakdown, outcome: value.outcome, pointsAdded: value.pointsAdded)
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
            receivedBreakdown.base += added
            stopPlaying()
            log("playerEnded \(reason.rawValue)（+\(added)点）")
        case .timeUp:
            secondsLeft = 0
            endsAt = 0
            log("timeUp 時間切れ")
        case let .playerResult(value):
            guard persistResult?(value, session) != false else {
                // 受け取りを返さず、保存できるまで親機に問い合わせる（親機は playerResult を送り直す）。
                if let host { unsavedResults[session] = host }
                return
            }
            unsavedResults[session] = nil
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
        case let .clock(untilStart, untilEnd):
            // 親機の残り秒数に表示を合わせる（配送の遅れで端末ごとにずれないように）。
            startsAt = uptime + untilStart
            if endsAt > 0 { endsAt = uptime + untilEnd }
            if isWaiting { waitingSeconds = Int(ceil(untilStart)) }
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
        hasShownLocalResult = false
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

extension ParticipantService: QuestionBoardTransport {
    func sendQuestionBoard(_ message: BoardSyncMessage, to peer: PlayerID) {
        send(.init(sessionID: PeerMessage.lobbyID, body: .questionBoard(message)), to: peer)
    }
}
