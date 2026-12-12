import Combine
import Foundation

@MainActor
final class MockQuestController: ObservableObject, QuestControlling {
    enum Script: CaseIterable {
        case completed, sameMark, touchedQuestion, asQuestion, cancelled, left, livesOut, noPair
    }

    @Published private(set) var state: QuestScreenState = .onboarding
    @Published private(set) var isDemoMode = false

    // 仕様外: プレビューでは締切と画面遷移を短縮する。ゲームの制限時間と採点は Rules に従う。
    private nonisolated static let screenSeconds = 2
    private static let tickNanoseconds: UInt64 = 1_000_000_000

    private(set) var nickname = ""
    private var normalXP = 0
    private var demoXP = 0
    private var joined = false
    private var joinedSlot: Rules.Slot?
    @Published private(set) var script: Script = .completed
    private var stage: Task<Void, Never>?
    private var engine: GameEngine?
    private var playerID: PlayerID?
    private var roundProfile: [String: String]?
    private var nextSteps: [Step] = []

    private enum Step {
        case touch(PlayerID, PlayerID)
        case depart(PlayerID)
        case leave
    }

    init(nickname: String = "") {
        self.nickname = nickname
        if !nickname.isEmpty { showHome() }
    }

    deinit { stage?.cancel() }

    var completionRole: Role? {
        guard case .outcome(.completed) = state, let playerID else { return nil }
        return engine?.players[playerID]?.role
    }

    func selectScript(_ script: Script) {
        self.script = script
    }

    func setNickname(_ nickname: String) {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        self.nickname = name
        if case .onboarding = state { showHome() }
    }

    func setDemoMode(_ enabled: Bool) {
        guard case .home = state, !joined else { return }
        isDemoMode = enabled
        showHome()
    }

    func applyDemoStart() {
        guard case .home = state, !joined else { return }
        demoXP = Rules.demoStartXP
        showHome()
    }

    func join() {
        guard case .home = state, !joined else { return }
        joined = true
        joinedSlot = Schedule.next(from: Date()).slot
        showHome()
        later { controller in
            if controller.script == .cancelled {
                controller.joined = false
                controller.joinedSlot = nil
                let award = Scoring.participationAward()
                controller.addXP(award)
                controller.state = .cancelled(award: award.total)
                return
            }
            controller.prepare(manual: false)
        }
    }

    func cancelJoin() {
        guard case .home = state, joined else { return }
        stage?.cancel()
        joined = false
        joinedSlot = nil
        showHome()
    }

    func startManually() {
        guard case .home = state, !joined else { return }
        prepare(manual: true)
    }

    func requestLeave() {
        openLeaveConfirmation()
    }

    func confirmLeave() {
        guard case var .confirmingLeave(info) = state, !info.isConfirmingLeave else { return }
        info.isConfirmingLeave = true
        state = .confirmingLeave(info)
        tickLeaveConfirmation(after: Self.screenSeconds)
    }

    func cancelLeave() {
        guard case let .confirmingLeave(info) = state, !info.isConfirmingLeave else { return }
        showSearching()
    }

    func acknowledgeOutcome() {
        guard case .outcome = state else { return }
        stage?.cancel()
        advanceFromPlayerState()
    }

    func dismissResult() {
        switch state {
        case .result, .cancelled, .joinFailed:
            stage?.cancel()
            engine = nil
            playerID = nil
            nextSteps = []
            showHome()
        default:
            break
        }
    }

    private func showHome() {
        let occurrence = Schedule.next(from: Date())
        let xp = isDemoMode ? demoXP : normalXP
        state = .home(HomeInfo(
            nextStartAt: occurrence.startAt, isJoined: joined, deadlineAt: occurrence.deadlineAt,
            level: Scoring.level(for: xp), xp: xp, xpToNext: Scoring.xpToNextLevel(from: xp)
        ))
    }

    private func prepare(manual: Bool) {
        // 仕様外: デモの手動開始は F10 の3人台本。画面確認用の各台本は通常の配役を使う。
        let demoRun = manual && isDemoMode
        if manual && script == .cancelled && !demoRun {
            state = .joinFailed(message: "手動開始には\(Rules.minimumPlayers)人以上必要です")
            return
        }
        let count: Int
        if demoRun {
            count = Rules.demoMaxPlayers
        } else {
            switch script {
            case .sameMark: count = 4
            case .touchedQuestion, .asQuestion: count = 3
            case .livesOut: count = 7
            case .noPair: count = 5
            default: count = Rules.minimumPlayers
            }
        }
        if manual {
            begin(count: count, manual: true, demoRun: demoRun)
        } else {
            waiting(seconds: Self.screenSeconds, count: count)
        }
    }

    private func waiting(seconds: Int, count: Int) {
        guard seconds > 0 else {
            begin(count: count, manual: false, demoRun: false)
            return
        }
        state = .waiting(secondsLeft: seconds, participantCount: count)
        later(seconds: 1) {
            $0.waiting(seconds: seconds - 1, count: count)
        }
    }

    private func begin(count: Int, manual: Bool, demoRun: Bool) {
        let xp = isDemoMode ? demoXP : normalXP
        // 仕様外: デモのほかの2台はMockが演じる。自分がみのり・しんのすけでなければ自分が3人目（「？」）になり、
        // 3人目の名前はなんでもよい。台本の名前がそろわなければ GameEngine が配役できない理由を返す。
        let names: [String]
        if demoRun {
            let scripted = [Rules.demoBarName, Rules.demoDotName]
            names = scripted.contains(nickname) ? scripted + ["3人目"] : scripted + [nickname]
        } else {
            names = (1...count).map { "参加者 \($0)" }
        }
        let lineup = names.map {
            Participant(nickname: $0, profile: SampleData.profile(for: $0), startingXP: xp)
        }
        var rng = SystemRandomNumberGenerator()
        let game: GameEngine
        do {
            game = try GameEngine(
                participants: lineup, kind: manual ? .manual : .realtime, startedAt: Date(),
                slot: manual || isDemoMode ? nil : joinedSlot, isDemo: demoRun, rng: &rng
            )
        } catch GameEngine.SetupError.invalidDemoLineup(let problem) {
            joined = false
            joinedSlot = nil
            state = .joinFailed(message: problem.message)
            return
        } catch {
            joined = false
            joinedSlot = nil
            state = .joinFailed(message: "参加者の配役を決められませんでした")
            return
        }
        joined = false
        joinedSlot = nil
        engine = game
        roundProfile = demoRun ? SampleData.profile(for: nickname) : nil
        let bars = lineup.map(\.id).filter { game.players[$0]?.role == .bar }
        let dots = lineup.map(\.id).filter { game.players[$0]?.role == .dot }
        let question = lineup.first { game.players[$0.id]?.role == .question }?.id

        if demoRun, let question, let me = lineup.first(where: { $0.nickname == nickname }) {
            demoXP = Rules.demoStartXP
            playerID = me.id
            nextSteps = [.touch(question, dots[0]), .touch(bars[0], dots[0])]
        } else {
            // 仕様外: 画面確認では台本に必要な役の端末を表示対象にする。
            playerID = bars[0]
            switch script {
            case .completed: nextSteps = [.touch(bars[0], dots[0])]
            case .sameMark: nextSteps = [.touch(bars[0], bars[1])]
            // 台本の人数（3・5・7人）では「？」の人が必ずいる。いなければ台本を進めない。
            case .touchedQuestion: nextSteps = question.map { [Step.touch(bars[0], $0)] } ?? []
            case .asQuestion:
                playerID = question ?? bars[0]
                nextSteps = question.map { [Step.touch($0, dots[0])] } ?? []
            case .left: nextSteps = [.leave]
            case .livesOut:
                nextSteps = bars.dropFirst().map { .touch(bars[0], $0) } + (question.map { [Step.touch(bars[0], $0)] } ?? [])
            case .noPair:
                playerID = bars[1]
                nextSteps = [.depart(dots[1]), .touch(bars[0], dots[0])]
            case .cancelled: nextSteps = []
            }
        }

        state = .started(floor: game.floor, isQuestion: playerID == question)
        later { $0.showSearching() }
    }

    private func showSearching(ticksUntilStep: Int = MockQuestController.screenSeconds) {
        guard let game = engine, let id = playerID, let player = game.players[id] else { return }
        let remaining = max(0, Int(ceil(game.endsAt.timeIntervalSinceNow)))
        let proximity: Proximity
        // 仕様外: 台本のタッチ前に、段階的な近さを表示する。
        if let step = nextSteps.first, case .touch = step {
            proximity = ticksUntilStep == 0 ? .veryNear : .near
        } else {
            proximity = .none
        }
        state = .searching(SearchInfo(
            remainingSeconds: remaining, proximity: proximity, lives: player.lives,
            questionPoints: player.role == .question
                ? QuestionPoints(gained: player.points.question, cap: game.rules.questionCap) : nil
        ))
        if remaining == 0 {
            handle(process(.timeUp(at: Date())))
            return
        }
        later(seconds: 1) {
            if ticksUntilStep > 0 || $0.nextSteps.isEmpty {
                $0.showSearching(ticksUntilStep: max(0, ticksUntilStep - 1))
            } else {
                $0.performNextStep()
            }
        }
    }

    private func performNextStep() {
        guard !nextSteps.isEmpty else { return }
        switch nextSteps.removeFirst() {
        case let .touch(first, second):
            if first == playerID || second == playerID { state = .judging }
            later { controller in
                // 制限時間以上の時刻なら、GameEngine が先に時間切れを処理する。
                controller.handle(controller.process(.touch(first, second, matchedAt: Date())))
            }
        case let .depart(id):
            handle(process(.leave(id, at: Date())))
        case .leave:
            openLeaveConfirmation(autoConfirmAfter: Self.screenSeconds)
        }
    }

    private func openLeaveConfirmation(autoConfirmAfter: Int? = nil) {
        guard case let .searching(info) = state else { return }
        state = .confirmingLeave(info)
        tickLeaveConfirmation(after: autoConfirmAfter)
    }

    private func tickLeaveConfirmation(after ticks: Int?) {
        guard case let .confirmingLeave(info) = state, let game = engine, let id = playerID else { return }
        let remaining = max(0, Int(ceil(game.endsAt.timeIntervalSinceNow)))
        if remaining == 0 {
            handle(process(.timeUp(at: Date())))
            return
        }
        if ticks == 0 {
            if info.isConfirmingLeave {
                handle(process(.leave(id, at: Date())))
            } else {
                confirmLeave()
            }
            return
        }
        state = .confirmingLeave(SearchInfo(
            remainingSeconds: remaining, proximity: info.proximity, lives: info.lives,
            questionPoints: info.questionPoints, isConfirmingLeave: info.isConfirmingLeave
        ))
        later(seconds: 1) { $0.tickLeaveConfirmation(after: ticks.map { $0 - 1 }) }
    }

    private func process(_ input: GameInput) -> GameUpdate? {
        engine?.process(input)
    }

    private func handle(_ update: GameUpdate?) {
        if let notices = update?.notices, let id = playerID {
            for notice in notices {
                if case let .touchResolved(player, _, outcome) = notice, player == id {
                    state = .outcome(outcome)
                    later { $0.acknowledgeOutcome() }
                    return
                }
            }
        }
        advanceFromPlayerState()
    }

    private func advanceFromPlayerState() {
        guard let id = playerID, let player = engine?.players[id] else { return }
        switch player.finishReason {
        case nil: showSearching()
        case .completed?, .ended(.left)?: showResult(player)
        case let .ended(reason)?:
            state = .ended(reason)
            later { $0.showResult(player) }
        case .cancelled?: break
        }
    }

    private func showResult(_ player: PlayerState) {
        guard let reason = player.finishReason else { return }
        let finalXP = Scoring.xp(after: player.points, startingXP: player.startingXP)
        if isDemoMode { demoXP = finalXP } else { normalXP = finalXP }
        state = .result(ResultInfo(
            role: player.role, reason: reason, breakdown: player.points, total: player.points.total,
            levelBefore: Scoring.level(for: player.startingXP), levelAfter: Scoring.level(for: finalXP),
            partners: player.partners, isProvisional: false, myProfile: roundProfile
        ))
    }

    private func addXP(_ points: PointBreakdown) {
        if isDemoMode {
            demoXP = Scoring.xp(after: points, startingXP: demoXP)
        } else {
            normalXP = Scoring.xp(after: points, startingXP: normalXP)
        }
    }

    private func later(
        seconds: Int = MockQuestController.screenSeconds,
        _ action: @escaping @MainActor (MockQuestController) -> Void
    ) {
        stage?.cancel()
        stage = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(seconds) * Self.tickNanoseconds)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            action(self)
        }
    }
}
