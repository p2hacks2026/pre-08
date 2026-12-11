import Combine
import Foundation

@MainActor
final class InMemoryResultSink: ResultSink {
    struct Entry {
        let result: QuestResultRecord
        let provisional: Bool
    }

    private(set) var entries: [String: Entry] = [:]

    func record(result: QuestResultRecord, provisional: Bool) -> HistoryEntry? {
        if entries[result.session.id]?.provisional != false {
            entries[result.session.id] = Entry(result: result, provisional: provisional)
        }
        return nil
    }
}

@MainActor
final class QuestController: ObservableObject, QuestControlling {
    @Published private(set) var state: QuestScreenState = .onboarding
    @Published private(set) var completionRole: Role?
    let service: ParticipantService
    private let sink: ResultSink
    private let store: StoreResultSink?
    private var contacts: [Int: Contact] = [:]
    @Published private(set) var storageError: String?
    private var records: [String: InMemoryResultSink.Entry] = [:]
    private var pendingCancellation: (session: String, value: PeerMessage.Result)?
    private var activeSession: String?
    private var ending: FinishReason?
    // ending が親機と60秒つながらずに決めた仮の時間切れなら true。S07 を閉じる前なら親機の確定で置き換える。
    private var endingIsProvisional = false
    private var noticeUntil: TimeInterval?
    private var resultRequested = false
    private var didAnnounceStart = false
    private var debugSchedule = false
    private var baseXP: Int
    private var demoXP = Rules.demoStartXP
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(playerID: PlayerID = UUID(), startingXP: Int = 0, resultSink: ResultSink? = nil,
         store: StoreResultSink? = nil) {
        self.store = store
        let savedPlayer = try? store?.players.player()
        service = ParticipantService(id: savedPlayer?.id ?? playerID) {
            (try? store?.players.player())?.profileFields.sharedProfile ?? [:]
        }
        if let resultSink { sink = resultSink }
        else if let store { sink = store }
        else { sink = InMemoryResultSink() }
        baseXP = savedPlayer?.totalXP ?? max(0, startingXP)
        service.xp = baseXP
        if let store {
            service.ledgerEntries = { try store.ranking.exchangeEntries() }
            service.importLedger = { try store.ranking.importEntries($0) }
            service.persistSessionResults = { [weak self] results, session in
                guard let self, let metadata = self.service.sessions[session] else { return false }
                guard self.save({ try store.importResults(results, session: metadata) }) else { return false }
                // 全員の終了を確かめたので、この回の完成回数を hello に含めてよい。
                if self.save({ try self.refreshHistory() }) { self.service.publishNickname() }
                return true
            }
            service.prepareDemo = { [weak self] session in
                self?.save { try store.demo.start(sessionID: session) } ?? false
            }
            if let savedPlayer { service.nickname = savedPlayer.nickname }
            save {
                let demo = try store.demo.load()
                service.demo = demo.isEnabled
                demoXP = demo.totalXP
                try refreshHistory()
            }
            if savedPlayer != nil { showHome() }
        }
        service.persistResult = { [weak self] value, session in
            self?.record(value, session: session, provisional: false) ?? false
        }
        service.onNotice = { [weak self] body, session in self?.receive(body, session: session) }
        service.onTick = { [weak self] in self?.tick() }
        service.canReport = { [weak self] in
            guard let self, case .searching = self.state else { return false }
            return true
        }
        service.canAcceptManual = { [weak self] in
            guard let self, case .home = self.state else { return false }
            return true
        }
    }

    func open() {
        if !service.nickname.isEmpty { service.open() }
    }

    @discardableResult
    private func save(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            storageError = nil
            return true
        } catch {
            storageError = "端末のデータを読み書きできませんでした"
            return false
        }
    }

    private func refreshHistory() throws {
        guard let store else { return }
        service.reunionEnabled = try store.flags.load().reunionEnabled
        let history = service.reunionEnabled ? try store.history.announcedPartnerHistory() : []
        service.priorCompletions = Dictionary(uniqueKeysWithValues: history.map {
            ($0.partnerID, $0.completionCount)
        })
    }

    func close() { service.close() }

    func setNickname(_ nickname: String) {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !service.isBusy, service.joined == nil else { return }
        if let store {
            guard case .onboarding = state else { return }
            guard save({ _ = try store.players.create(id: service.playerID, nickname: name) }) else { return }
        }
        service.nickname = name
        service.open()
        service.publishNickname()
        showHome()
    }

    /// ホームにいるあいだだけニックネームを変える。回に参加中は変えない（相手の画面の名前がずれないように）。
    @discardableResult
    func rename(_ nickname: String) -> Bool {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let store, case .home = state, !service.isBusy, service.joined == nil else { return false }
        guard save({ _ = try store.players.updateNickname(name) }) else { return false }
        service.nickname = name
        service.publishNickname()
        showHome()
        return true
    }

    func setDemoMode(_ enabled: Bool) {
        guard case .home = state, !service.isBusy, service.joined == nil else { return }
        guard save({ try store?.demo.setEnabled(enabled) }) else { return }
        service.demo = enabled
        showHome()
    }

    func applyDemoStart() {
        guard case .home = state, !service.isBusy, service.joined == nil else { return }
        guard save({ try store?.demo.reset() }) else { return }
        demoXP = Rules.demoStartXP
        showHome()
    }

    func useDebugSchedule(_ enabled: Bool) {
        guard case .home = state, service.joined == nil, !service.isBusy else { return }
        debugSchedule = enabled
        showHome()
    }

    func join() {
        guard case .home = state, !service.isBusy else { return }
        guard save({ try refreshHistory() }) else { return }
        service.enter(nextOccurrence(at: Date()))
        showHome()
    }

    func cancelJoin() {
        guard case .home = state else { return }
        service.cancelEntry()
        tick()
    }

    func startManually() { startManually(practice: false) }

    func startPracticeDemo() { startManually(practice: true) }

    private func startManually(practice: Bool) {
        guard case .home = state, !service.isBusy, service.joined == nil else { return }
        guard service.canStartManually(practice: practice) else {
            state = .joinFailed(message: "開始できる参加者がそろっていません")
            return
        }
        service.startManually(practice: practice)
    }

    func requestLeave() {
        guard case .searching = state else { return }
        state = .confirmingLeave(searchInfo())
    }

    func confirmLeave() {
        guard case var .confirmingLeave(info) = state, !info.isConfirmingLeave else { return }
        info.isConfirmingLeave = true
        state = .confirmingLeave(info)
        service.leave()
    }

    func cancelLeave() {
        guard case let .confirmingLeave(info) = state, !info.isConfirmingLeave else { return }
        state = .searching(searchInfo())
    }

    func acknowledgeOutcome() {
        switch state {
        case .outcome:
            if ending != nil { advanceEnding() }
            else { state = service.isJudging ? .judging : .searching(searchInfo()) }
        case .ended: showResult()
        default: break
        }
    }

    func dismissResult() {
        switch state {
        case .result, .cancelled, .joinFailed:
            service.abandonRound()
            activeSession = nil
            ending = nil
            endingIsProvisional = false
            noticeUntil = nil
            resultRequested = false
            didAnnounceStart = false
            showHome()
        default: break
        }
    }

    func appDidEnterBackground() { service.background() }
    func appWillEnterForeground() {
        if !service.nickname.isEmpty { service.foreground() }
    }

    func refreshAttendanceXP() {
        guard let store else { return }
        if save({
            if service.demo {
                demoXP = try store.demo.load().totalXP
            } else {
                service.xp = try store.players.player()?.totalXP ?? baseXP
            }
        }), case .home = state {
            showHome()
        }
    }

    private func nextOccurrence(at date: Date) -> Schedule.Occurrence {
        guard debugSchedule else { return Schedule.next(from: date) }
        let interval = Rules.debugSlotInterval
        let boundary = ceil(date.timeIntervalSince1970 / interval) * interval
        let start = Date(timeIntervalSince1970: boundary + interval)
        return .init(slot: .init(hour: 0, minute: 0), startAt: start,
                     deadlineAt: start.addingTimeInterval(-Rules.entryLeadTime))
    }

    private func showHome() {
        let next = service.joined ?? nextOccurrence(at: Date())
        let xp = service.demo ? demoXP : service.xp
        let home = QuestScreenState.home(.init(nextStartAt: next.startAt, isJoined: service.joined != nil,
                                              deadlineAt: next.deadlineAt, level: Scoring.level(for: xp),
                                              xp: xp, xpToNext: Scoring.xpToNextLevel(from: xp)))
        if state != home { state = home }
    }

    private func searchInfo(confirming: Bool = false) -> SearchInfo {
        .init(remainingSeconds: service.secondsLeft, proximity: service.proximity, lives: service.lives,
              questionPoints: service.isQuestion ? .init(gained: service.points, cap: Rules.realtime.questionCap) : nil,
              isConfirmingLeave: confirming)
    }

    private func tick() {
        if let pending = pendingCancellation, record(pending.value, session: pending.session, provisional: false) {
            pendingCancellation = nil
            if case .joinFailed = state { update(.cancelled(award: pending.value.total)) }
        }
        if let session = activeSession, records[session] == nil,
           QuestFlow.expired(since: service.hostMissingSince, now: uptime) {
            provisionalResult(session: session)
        }
        switch state {
        case .home where service.joined == nil || service.waitingCount == 0:
            showHome()
        case .home:
            update(.waiting(secondsLeft: service.waitingSeconds, participantCount: service.waitingCount))
        case .waiting where activeSession == nil:
            update(.waiting(secondsLeft: service.waitingSeconds, participantCount: service.waitingCount))
        case .waiting:
            if service.isPlaying { announceStart() }
            else if ending == nil { update(.waiting(secondsLeft: service.waitingSeconds, participantCount: service.waitingCount)) }
        case .started:
            if let noticeUntil, uptime >= noticeUntil { state = .searching(searchInfo()) }
        case .searching:
            update(.searching(searchInfo()))
        case let .confirmingLeave(info):
            update(.confirmingLeave(searchInfo(confirming: info.isConfirmingLeave)))
        case .ended:
            if let noticeUntil, uptime >= noticeUntil { showResult() }
        default: break
        }
    }

    private func update(_ newState: QuestScreenState) {
        if state != newState { state = newState }
    }

    private func announceStart() {
        guard !didAnnounceStart, ending == nil, let floor = service.floor else { return }
        didAnnounceStart = true
        noticeUntil = uptime + Rules.questNoticeDuration
        state = .started(floor: floor, isQuestion: service.isQuestion)
    }

    private func receive(_ body: PeerMessage.Body, session: String) {
        switch body {
        case .start:
            if activeSession != session { completionRole = nil }
            activeSession = session
            contacts.removeAll()
            if service.isWaiting {
                state = .waiting(secondsLeft: service.waitingSeconds, participantCount: service.waitingCount)
            } else { announceStart() }
        case let .startFailed(message):
            state = .joinFailed(message: message)
        case let .playerResult(value):
            if value.reason == .cancelled {
                if record(value, session: session, provisional: false) {
                    state = .cancelled(award: value.total)
                } else {
                    pendingCancellation = (session, value)
                    update(.joinFailed(message: "参加賞を保存できませんでした"))
                }
            }
            else if activeSession == session {
                rememberCompletionRole(from: value)
                // 仮の時間切れのまま S07 を出していれば、親機が確定した終わり方に置き換える（§6.2）。
                if endingIsProvisional { acceptEnding(value.reason) }
                if resultRequested { showResult() }
            }
        default:
            guard activeSession == session else { return }
            switch body {
            case .touchReport:
                if case .searching = state { state = .judging }
            case .touchRejected:
                if case .judging = state { state = .searching(searchInfo()) }
            case let .touchResolved(value):
                if let contact = value.contact { contacts[contact.judgmentID] = contact }
                guard ending == nil else { return }
                if case .completed = value.outcome { acceptEnding(.completed, outcome: value.outcome) }
                else if case let .confirmingLeave(info) = state, info.isConfirmingLeave { return }
                else if !service.isJudging { state = .outcome(value.outcome) }
            case let .playerEnded(reason, _, _):
                acceptEnding(.ended(reason))
            case let .stateReply(_, _, result):
                if let result {
                    rememberCompletionRole(from: result)
                    let outcome: TouchOutcome? = result.reason == .completed
                        ? .completed(base: result.breakdown.base, commonBonus: result.breakdown.commonBonus,
                                     reunionBonus: result.breakdown.reunionBonus) : nil
                    acceptEnding(result.reason, outcome: outcome)
                }
                else if case let .confirmingLeave(info) = state, info.isConfirmingLeave { service.leave() }
            default: break
            }
        }
    }

    private func rememberCompletionRole(from result: PeerMessage.Result) {
        guard result.reason == .completed, let role = result.role,
              role == .bar || role == .dot, completionRole != role else { return }
        completionRole = role
    }

    private func acceptEnding(_ reason: FinishReason, outcome: TouchOutcome? = nil) {
        let showingOutcome: Bool
        if case .outcome = state { showingOutcome = true } else { showingOutcome = false }
        let action = QuestFlow.ending(reason, current: ending, currentIsProvisional: endingIsProvisional,
                                      showingOutcome: showingOutcome)
        if case .ignore = action { return }
        ending = reason
        endingIsProvisional = false
        switch action {
        case .completion:
            if let outcome { state = .outcome(outcome) }
            else { showResult() }
        case .ended: advanceEnding()
        case .result: showResult()
        case .ignore, .deferUntilAcknowledged: break
        }
    }

    private func advanceEnding() {
        if case let .ended(reason)? = ending, reason != .left {
            state = .ended(reason)
            noticeUntil = uptime + Rules.questNoticeDuration
        } else { showResult() }
    }

    private func showResult() {
        resultRequested = true
        guard let session = activeSession, let entry = records[session] else { return }
        let value = entry.result.value
        state = .result(.init(role: value.role, reason: value.reason, breakdown: value.breakdown,
                              total: value.total, levelBefore: value.levelBefore, levelAfter: value.levelAfter,
                              partners: value.partners, isProvisional: entry.provisional,
                              myProfile: entry.result.session.participants.first { $0.id == service.playerID }?.profile))
        service.didShowLocalResult(for: session)
    }

    @discardableResult
    private func record(_ value: PeerMessage.Result, session: String, provisional: Bool) -> Bool {
        if records[session]?.provisional == false { return true }
        guard let metadata = service.sessions[session] else { return false }
        let snapshot = Session(id: session, kind: metadata.kind, slot: metadata.slot,
                               startedAt: metadata.startedAt, floor: metadata.floor,
                               participants: metadata.participants, role: value.role, isDemo: metadata.isDemo)
        var shown = value
        guard save({
            let record = QuestResultRecord(value: value, session: snapshot)
            if let entry = try sink.record(result: record, provisional: provisional) {
                shown.levelBefore = entry.result.levelBefore
                shown.levelAfter = entry.result.levelAfter
            }
        }) else {
            if metadata.isDemo, let demo = try? store?.demo.load(), demo.sessionID != session {
                storageError = nil
                return true
            }
            return false
        }
        let result = QuestResultRecord(value: shown, session: snapshot)
        records[session] = .init(result: result, provisional: provisional)
        if metadata.isDemo { demoXP = value.xpAfter }
        if let store {
            let announced = service.priorCompletions
            save {
                service.xp = try store.players.player()?.totalXP ?? baseXP
                if metadata.isDemo { demoXP = try store.demo.load().totalXP }
                try refreshHistory()
            }
            // 完成回数は sessionResults を受け取ってから知らせる。sessionResults が先に届き、自分の保存が
            // あとで成功したときだけ、知らせる回数が増えるので hello を送り直す。
            if service.priorCompletions != announced { service.publishNickname() }
        } else {
            service.xp = records.values.filter { !$0.result.session.isDemo }.reduce(baseXP) {
                Scoring.xp(after: $1.result.value.breakdown, startingXP: $0)
            }
        }
        return true
    }

    private func provisionalResult(session: String) {
        let reason = ending ?? .ended(.timeUp)
        // 仮の内訳は、受け取った touchResolved と playerEnded の点を種類ごとに足したもの。未知の役は空欄にする。
        let breakdown = QuestFlow.provisionalBreakdown(received: service.receivedBreakdown, ended: ending != nil,
                                                       timeBonus: service.timeBonus)
        let before = service.startingXP
        let after = Scoring.xp(after: breakdown, startingXP: before)
        let touches = contacts.values.sorted { $0.judgmentID < $1.judgmentID }
        var seen: Set<PlayerID> = []
        let partners = touches.compactMap { contact -> PartnerSummary? in
            guard seen.insert(contact.partnerID).inserted,
                  let player = service.sessions[session]?.participants.first(where: { $0.id == contact.partnerID })
            else { return nil }
            return PartnerSummary(id: player.id, nickname: player.nickname, profile: player.profile)
        }
        guard record(.init(role: service.isQuestion ? .question : nil, reason: reason,
                     breakdown: breakdown, total: breakdown.total, partners: partners,
                     xpBefore: before, xpAfter: after,
                     levelBefore: Scoring.level(for: before), levelAfter: Scoring.level(for: after), contacts: touches),
               session: session, provisional: true) else { return }
        service.pauseForProvisionalResult()
        if ending == nil {
            acceptEnding(reason)
            endingIsProvisional = true
        } else if resultRequested { showResult() }
    }
}
