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
    private var coordinator: CoordinatorService?
    private var timer: Timer?
    private var host: PlayerID?
    private var members: Set<PlayerID> = []
    // 親機が配るプレイ中の一覧。ない相手は近さの表示と触れ合いの候補から外す。
    private var activeMembers: Set<PlayerID> = []
    // まだ判定されていない自分の報告（相手と離れたら取り消す）。
    private var pendingReport: PeerMessage.Report?
    // この回で親機から判定（touchResolved）や終わりを受けたか。乗り換えてよいかの判断に使う。
    private var hasHostNotice = false
    // 手動開始の予告の状態。
    private var announcedAt: TimeInterval?
    private var rivalCandidates: [PlayerID] = []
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
        sessionID == nil && !isAnnouncingStart && !name.isEmpty &&
            (Rules.minimumPlayers...Rules.maximumPlayers).contains(eligiblePeers.count + 1)
    }

    init() {
        // 仕様外: 保存を伴わない試験のため、アプリを開き直すと端末 ID を作り直す。
        let id = UUID()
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
        coordinator = nil
        resetRound()
    }

    func publishNickname() {
        for peer in link.connected.keys { sendHello(to: peer) }
    }

    func startManually() {
        guard canStart else { return }
        // 同時押しの調停: まず開始の予告を送り、Rules.startAnnouncementWait だけ待つ（§5.1 と同じくIDの小さい端末を親機にする）。
        isAnnouncingStart = true
        announcedAt = ProcessInfo.processInfo.systemUptime
        rivalCandidates = []
        for peer in eligiblePeers {
            send(PeerMessage(sessionID: PeerMessage.lobbyID, body: .startAnnounce(candidate: id)), to: peer.id)
        }
        log("開始の予告を送信")
    }

    private func finishAnnouncement(at uptime: TimeInterval) {
        guard isAnnouncingStart, let announcedAt, uptime - announcedAt >= Rules.startAnnouncementWait else { return }
        let rivals = rivalCandidates
        cancelAnnouncement()
        guard sessionID == nil else { return }
        if HostElection.shouldYield(id, to: rivals) {
            log("IDが小さい端末の開始に加わります")
            return
        }
        beginAsHost()
    }

    private func cancelAnnouncement() {
        isAnnouncingStart = false
        announcedAt = nil
        rivalCandidates = []
    }

    private func beginAsHost() {
        guard sessionID == nil, !name.isEmpty,
              (Rules.minimumPlayers...Rules.maximumPlayers).contains(eligiblePeers.count + 1) else {
            log("開始できる参加者がそろっていません")
            return
        }
        let names = [PeerMessage.Hello(id: id, nickname: name, joinedSlot: nil, profile: [:], priorCompletions: [:])]
            + eligiblePeers.sorted { $0.id.uuidString < $1.id.uuidString }
        let participants = names.map {
            // F9 のサンプル1項目はデモ台本の完成に使う。
            Participant(id: $0.id, nickname: $0.nickname,
                        profile: demo ? ["趣味": "音楽"] : $0.profile)
        }
        do {
            let service = try CoordinatorService(host: id, participants: participants, demo: demo) {
                [weak self] message, recipient in
                self?.send(message, to: recipient)
            }
            coordinator = service
            service.start()
        } catch GameEngine.SetupError.invalidDemoLineup(let problem) {
            log(problem.message)
        } catch {
            log("開始できません（\(error.localizedDescription)）")
        }
    }

    func leave() {
        guard let host, let sessionID, isPlaying else { return }
        send(PeerMessage(sessionID: sessionID, body: .leave), to: host)
    }

    private func tick() {
        let uptime = ProcessInfo.processInfo.systemUptime
        link.retryConnections(at: uptime)
        finishAnnouncement(at: uptime)
        coordinator?.tick(at: Date(), uptime: uptime)
        if isPlaying {
            let remaining = Int(ceil(max(0, endsAt - uptime)))
            if remaining != secondsLeft { secondsLeft = remaining }
            ranging.tick(at: uptime, canReport: host == id || host.map { peers[$0] != nil } == true)
        }
    }

    private func connection(_ peer: PlayerID, connected: Bool) {
        if connected {
            sendHello(to: peer)
        } else {
            if let hello = peers.removeValue(forKey: peer) {
                log("\(hello.nickname) が切断")
            }
            peerSessions[peer] = nil
            ranging.disconnect(peer)
        }
    }

    private func sendHello(to peer: PlayerID) {
        let hello = PeerMessage.Hello(id: id, nickname: name, joinedSlot: nil, profile: [:], priorCompletions: [:])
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
        guard let host, let sessionID, isPlaying, activeMembers.contains(peer),
              host == id || peers[host] != nil else { return }
        log("触れ合いを親機へ報告")
        isJudging = true
        let report = PeerMessage.Report(id: UUID(), player: id, partner: peer)
        pendingReport = report
        send(PeerMessage(sessionID: sessionID, body: .touchReport(report)), to: host)
    }

    private func cancelReport(to peer: PlayerID) {
        // 相手と一度離れたら、その相手への未処理の報告を取り消す。再び近づいたら新しい報告になる。
        guard let report = pendingReport, report.partner == peer, let host, let sessionID else { return }
        pendingReport = nil
        isJudging = false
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
            if isNew {
                log("\(hello.nickname.isEmpty ? "名前未設定の端末" : hello.nickname) が接続")
                if activeMembers.contains(sender), isPlaying { ranging.connect(sender) }
            }
            return
        }
        guard sender == id || peers[sender] != nil else { return }
        if case let .startAnnounce(candidate) = message.body {
            guard candidate == sender, message.sessionID == PeerMessage.lobbyID else { return }
            if isAnnouncingStart {
                rivalCandidates.append(sender)
                if HostElection.isPreferred(sender, over: id) {
                    cancelAnnouncement()
                    log("IDが小さい端末が開始を予告したため、そちらに加わります")
                }
            }
            return
        }
        if case let .start(start) = message.body {
            receiveStart(start, session: message.sessionID, from: sender)
            return
        }
        guard message.sessionID == sessionID, members.contains(sender) else { return }
        switch message.body {
        case .touchReport, .touchReportCancel, .leave:
            coordinator?.receive(message, from: sender, at: Date(),
                                 uptime: ProcessInfo.processInfo.systemUptime)
        case let .niToken(token):
            if isPlaying, sender != id, activeMembers.contains(sender) { ranging.receiveToken(token, from: sender) }
        default:
            if sender == host { receiveHostNotice(message.body) }
        }
    }

    private func receiveStart(_ start: PeerMessage.Start, session: String, from sender: PlayerID) {
        let ids = Set(start.participants.map(\.id))
        guard session != PeerMessage.lobbyID, ids.count == start.participants.count,
              (Rules.minimumPlayers...Rules.maximumPlayers).contains(ids.count),
              ids.contains(id), ids.contains(sender), start.secondsUntilStart == 0,
              start.duration == Rules.realtime.duration, Rules.floors.contains(start.floor) else { return }
        if isAnnouncingStart {
            // 予告の待ち時間に start が届いた。自分よりIDが小さい親機ならそちらに加わる。
            rivalCandidates.append(sender)
            guard HostElection.isPreferred(sender, over: id) else { return }
            cancelAnnouncement()
        }
        if let current = sessionID {
            guard current != session else { return }
            // 仕様外: まだ誰も判定を受けていない回なら、IDが小さい親機の start に乗り換える（§5.1 の3と同じ考え方）。
            // 自分が親機だった回はやめる。取り消しは送らず、ほかの参加者も小さい親機の start で乗り換える。
            guard let host, HostElection.isPreferred(sender, over: host), !hasHostNotice else {
                log("プレイ中のため別の回の開始を受け付けません")
                return
            }
            log("IDが小さい親機の回に乗り換えます")
            coordinator = nil
            resetRound()
        }
        sessionID = session
        host = sender
        members = ids
        activeMembers = ids
        startingXP = start.startingXP
        lives = start.lives
        isQuestion = start.isQuestion
        floor = start.floor
        remainingPlayers = ids.count
        points = 0
        result = nil
        endsAt = ProcessInfo.processInfo.systemUptime + start.duration
        secondsLeft = Int(start.duration)
        isPlaying = true
        savedIdleTimer = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        log("開始（\(start.floor)階、\(ids.count)人）")
        publishNickname()
        for peer in ids where peers[peer] != nil { ranging.connect(peer) }
    }

    private func receiveHostNotice(_ body: PeerMessage.Body) {
        switch body {
        case let .touchResolved(value):
            hasHostNotice = true
            isJudging = false
            pendingReport = nil
            lives = value.lives
            points = value.points
            log("touchResolved #\(value.judgmentID) \(describe(value.outcome))（+\(value.pointsAdded)点）")
            if value.isFinished { stopPlaying() }
        case let .touchRejected(id, reason):
            // 片側だけの棄却は報告ID、GameEngine の棄却は判定IDが入る。どちらでも自分の報告は終わる。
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
            hasHostNotice = true
            points = total
            stopPlaying()
            log("playerEnded \(reason.rawValue)（+\(added)点）")
        case .timeUp:
            secondsLeft = 0
            log("timeUp 時間切れ")
        case let .playerResult(value):
            result = value
            points = value.total
            stopPlaying()
            log("playerResult \(value.total)点")
        case let .activePlayers(ids):
            let active = Set(ids)
            for peer in activeMembers.subtracting(active) where peer != id {
                ranging.exclude(peer)
                if pendingReport?.partner == peer { pendingReport = nil }
            }
            activeMembers = active.intersection(members)
        case let .remainingPlayers(count):
            remainingPlayers = count
            log("残り \(count)人")
            if count == 0 {
                resetRound()
                publishNickname()
            }
        default:
            break
        }
    }

    private func stopPlaying() {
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
        hasHostNotice = false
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
