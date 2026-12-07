import Foundation
import SwiftUI

/// 通信と計測なしで、§6の状態を台本どおりに流す偽の窓口（要件定義書 §3 Mock）。
/// フロントが実機なしで画面を作るためのもの。点の計算はせず、台本に書いた値をそのまま出す。
/// 本物の QuestController ができたら AkikomaruApp で差し替える。
@MainActor
final class MockQuestController: QuestController {

    /// 台本の種類（S20 デモ設定の「画面の確認（Mock）」で選ぶ）
    enum Scenario: String, CaseIterable, Identifiable {
        case shinnosuke = "デモ: しんのすけ（丸）"
        case minori = "デモ: みのり（棒）"
        case question = "デモ: 3人目（「？」）"
        case sameDot = "デモ: 同じ記号で失敗 → 完成（丸の人）"
        case sameBar = "デモ: 同じ記号で失敗 → 完成（棒の人）"
        case livesOut = "ライフ0で終わる"
        case timeUp = "時間切れ"
        case cancelled = "締切で中止"
        case joinFailed = "参加の失敗"

        var id: String { rawValue }
    }

    @Published var scenario: Scenario = .shinnosuke

    private enum Keys {
        static let nickname = "mock.nickname"
    }

    // 自分の数値（Mockの表示用）
    private var level = 1
    private var xp = 0
    private var xpToNext = 30
    private var levelProgress = 0.0
    private var isJoined = false
    private var nextStartAt = Date()

    // プレイ中の値
    private var remaining = 600
    private var proximity: Proximity = .none
    private var lives: Int? = 3
    private var questionPoints: QuestionPoints?
    private var pendingEnd: EndReason?
    /// 「？」に触れて得た点（抜けたときのリザルト用）
    private var touchedQuestionPoints = 0
    private var pendingResult: ResultInfo?
    private var steps: [Step] = []

    private var scriptTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?

    /// 探す画面で起きること
    private enum Step {
        case wait(Double)
        case proximity(Proximity)
        /// 判定。outcome のあとの値を一緒に持つ
        case touch(OutcomeInfo, lives: Int?, questionPoints: QuestionPoints?, end: EndReason?)
        case end(EndReason)
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: Keys.nickname) ?? ""
        super.init(state: .onboarding, nickname: saved)
        nextStartAt = Schedule.nextStart(after: Date())
        if !saved.isEmpty { goHome() }
    }

    // MARK: - 操作

    override func setNickname(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        nickname = trimmed
        UserDefaults.standard.set(trimmed, forKey: Keys.nickname)
        goHome()
    }

    override func setDemoMode(_ on: Bool) {
        isDemoMode = on
        if on { applyDemoStart() } else { setXP(level: 1, xp: 0, toNext: 30, progress: 0) }
        refreshHome()
    }

    override func applyDemoStart() {
        // 開始XP 25（Lv1、次のレベルまで5）
        setXP(level: 1, xp: 25, toNext: 5, progress: 25.0 / 30.0)
        refreshHome()
    }

    override func join() {
        guard case .home = state else { return }
        nextStartAt = Schedule.nextStart(after: Date())
        isJoined = true
        refreshHome()
        // Mockでは数秒後に締切が来たことにする
        run {
            try await self.sleep(4)
            await self.afterDeadline()
        }
    }

    override func cancelJoin() {
        scriptTask?.cancel()
        isJoined = false
        refreshHome()
    }

    override func startManually() {
        if scenario == .joinFailed {
            state = .joinFailed(message: "近くに参加者が見つかりません。手動開始には2人以上が必要です。")
            return
        }
        if scenario == .cancelled {
            state = .cancelled(award: 1)
            return
        }
        run { await self.playStart(countdown: 0) }
    }

    override func requestLeave() {
        guard case .searching(let info) = state else { return }
        state = .confirmingLeave(info)
    }

    override func cancelLeave() {
        guard case .confirmingLeave = state else { return }
        publishSearching()
    }

    override func confirmLeave() {
        guard case .confirmingLeave = state else { return }
        scriptTask?.cancel()
        tickTask?.cancel()
        // 抜けた: 終了の点は0、それまでの点は残る
        let gained = (questionPoints?.gained ?? 0) + touchedQuestionPoints
        state = .result(ResultInfo(
            role: role,
            reason: .left,
            breakdown: PointBreakdown(base: 0, question: gained, common: 0, reunion: 0, timeBonus: 0),
            total: gained,
            levelBefore: level,
            levelAfter: level,
            partners: [],
            isProvisional: false
        ))
    }

    override func acknowledgeOutcome() {
        guard case .outcome = state else { return }
        if let result = pendingResult, pendingEnd == nil {
            // 完成 → リザルト
            finish(with: result)
            return
        }
        if let end = pendingEnd {
            showEnded(end)
            return
        }
        publishSearching()
        run { await self.continueSteps() }
    }

    override func dismissResult() {
        scriptTask?.cancel()
        tickTask?.cancel()
        isJoined = false
        if case .result(let r) = state {
            applyResultXP(r)
        } else if case .cancelled(let award) = state {
            addXP(award)
        }
        nextStartAt = Schedule.nextStart(after: Date())
        goHome()
    }

    // MARK: - 台本

    private var role: Role {
        switch scenario {
        case .minori, .livesOut, .timeUp, .cancelled, .joinFailed, .sameBar: return .bar
        case .shinnosuke, .sameDot: return .dot
        case .question: return .question
        }
    }

    private func afterDeadline() async {
        switch scenario {
        case .cancelled:
            state = .cancelled(award: 1)
        case .joinFailed:
            state = .joinFailed(message: "ほかの参加者とつながれませんでした。アプリを開いたまま、近くで参加してください。")
        default:
            await playStart(countdown: 5)
        }
    }

    private func playStart(countdown: Int) async {
        let count = scenario == .livesOut ? 4 : 3
        var left = countdown
        while left > 0 {
            state = .waiting(secondsLeft: left, participantCount: count)
            guard (try? await sleep(1)) != nil else { return }
            left -= 1
        }
        state = .started(floor: 3, isQuestion: role == .question)
        guard (try? await sleep(4)) != nil else { return }

        remaining = scenario == .timeUp ? 25 : 600
        proximity = .none
        pendingEnd = nil
        pendingResult = nil
        touchedQuestionPoints = 0
        if role == .question {
            lives = nil
            questionPoints = QuestionPoints(gained: 0, cap: 50)
        } else if scenario == .sameDot || scenario == .sameBar {
            // デモ: 失敗しても何回でも探せる（ライフを使わない）
            lives = nil
            questionPoints = nil
        } else {
            lives = 3
            questionPoints = nil
        }
        steps = makeSteps()
        publishSearching()
        startTicking()
        await continueSteps()
    }

    private func makeSteps() -> [Step] {
        switch scenario {
        case .shinnosuke:
            return [
                .wait(3), .proximity(.near), .wait(3), .proximity(.veryNear), .wait(2),
                .touch(.touchedQuestion(livesLeft: 2), lives: 2, questionPoints: nil, end: nil),
                .wait(2), .proximity(.none), .wait(3), .proximity(.near), .wait(3), .proximity(.veryNear), .wait(2),
                .touch(.completed(role: .dot, base: 10, commonBonus: 5, reunionBonus: 0), lives: 2, questionPoints: nil, end: nil),
            ]
        case .minori:
            return [
                .wait(3), .proximity(.near), .wait(4), .proximity(.veryNear), .wait(2),
                .touch(.completed(role: .bar, base: 10, commonBonus: 5, reunionBonus: 0), lives: 3, questionPoints: nil, end: nil),
            ]
        case .question:
            return [
                .wait(3), .proximity(.near), .wait(3), .proximity(.veryNear), .wait(2),
                .touch(.gainedAsQuestion(added: 5, total: 5, cap: 50), lives: nil,
                       questionPoints: QuestionPoints(gained: 5, cap: 50), end: nil),
                .wait(2), .proximity(.near), .wait(6), .proximity(.none), .wait(2),
                .end(.lastOne),
            ]
        case .livesOut:
            return [
                .wait(3), .proximity(.near), .wait(2), .proximity(.veryNear), .wait(2),
                .touch(.sameMark(livesLeft: 2), lives: 2, questionPoints: nil, end: nil),
                .wait(3), .proximity(.veryNear), .wait(2),
                .touch(.alreadyTouched, lives: 2, questionPoints: nil, end: nil),
                .wait(3), .proximity(.near), .wait(2), .proximity(.veryNear), .wait(2),
                .touch(.sameMark(livesLeft: 1), lives: 1, questionPoints: nil, end: nil),
                .wait(3), .proximity(.veryNear), .wait(2),
                .touch(.touchedQuestion(livesLeft: 0), lives: 0, questionPoints: nil, end: .livesOut),
            ]
        case .sameDot, .sameBar:
            let mark: Role = scenario == .sameDot ? .dot : .bar
            let fail = Step.touch(.sameMark(livesLeft: nil), lives: nil, questionPoints: nil, end: nil)
            return [
                .wait(3), .proximity(.near), .wait(2), .proximity(.veryNear), .wait(2), fail,
                .wait(2), .proximity(.none), .wait(3), .proximity(.near), .wait(2), .proximity(.veryNear), .wait(2), fail,
                .wait(2), .proximity(.none), .wait(3), .proximity(.near), .wait(3), .proximity(.veryNear), .wait(2),
                .touch(.completed(role: mark, base: 10, commonBonus: 0, reunionBonus: 0), lives: nil, questionPoints: nil, end: nil),
            ]
        case .timeUp:
            return [.wait(4), .proximity(.near), .wait(6), .proximity(.none)]
        case .cancelled, .joinFailed:
            return []
        }
    }

    private func continueSteps() async {
        while !steps.isEmpty {
            let step = steps.removeFirst()
            switch step {
            case .wait(let s):
                guard (try? await sleep(s)) != nil else { return }
            case .proximity(let p):
                proximity = p
                if case .searching = state { publishSearching() }
            case let .touch(outcome, newLives, newPoints, end):
                state = .judging
                guard (try? await sleep(1.2)) != nil else { return }
                lives = newLives
                questionPoints = newPoints
                proximity = .none
                pendingEnd = end
                if case .touchedQuestion = outcome { touchedQuestionPoints += 1 }
                if case .completed = outcome { pendingResult = resultForScenario(reason: .completed) }
                else if let end { pendingResult = resultForScenario(reason: finishReason(end)) }
                state = .outcome(outcome)
                return // acknowledgeOutcome() で続きへ
            case .end(let reason):
                pendingResult = resultForScenario(reason: finishReason(reason))
                showEnded(reason)
                return
            }
        }
    }

    private func finishReason(_ end: EndReason) -> FinishReason {
        switch end {
        case .livesOut: return .livesOut
        case .timeUp: return .timeUp
        case .lastOne: return .lastOne
        case .left: return .left
        }
    }

    /// §11.2 デモの台本どおりの値（Mockなので計算せず書いておく）
    private func resultForScenario(reason: FinishReason) -> ResultInfo {
        let before = level
        switch scenario {
        case .shinnosuke:
            return ResultInfo(role: .dot, reason: reason,
                              breakdown: PointBreakdown(base: 10, question: 1, common: 5, reunion: 0, timeBonus: 0),
                              total: 16, levelBefore: before, levelAfter: levelFor(xp + 16),
                              partners: [SampleData.third, SampleData.minori], isProvisional: false)
        case .minori:
            return ResultInfo(role: .bar, reason: reason,
                              breakdown: PointBreakdown(base: 10, question: 0, common: 5, reunion: 0, timeBonus: 0),
                              total: 15, levelBefore: before, levelAfter: levelFor(xp + 15),
                              partners: [SampleData.shinnosuke], isProvisional: false)
        case .question:
            return ResultInfo(role: .question, reason: reason,
                              breakdown: PointBreakdown(base: 5, question: 5, common: 0, reunion: 0, timeBonus: 0),
                              total: 10, levelBefore: before, levelAfter: levelFor(xp + 10),
                              partners: [SampleData.shinnosuke], isProvisional: false)
        case .livesOut:
            return ResultInfo(role: .bar, reason: reason,
                              breakdown: PointBreakdown(base: 5, question: 1, common: 0, reunion: 0, timeBonus: 0),
                              total: 6, levelBefore: before, levelAfter: levelFor(xp + 6),
                              partners: [SampleData.minori, SampleData.third], isProvisional: false)
        case .sameDot, .sameBar:
            return ResultInfo(role: role, reason: reason,
                              breakdown: PointBreakdown(base: 10, question: 0, common: 0, reunion: 0, timeBonus: 0),
                              total: 10, levelBefore: before, levelAfter: levelFor(xp + 10),
                              partners: [scenario == .sameDot ? SampleData.minori : SampleData.shinnosuke], isProvisional: false)
        case .timeUp, .cancelled, .joinFailed:
            return ResultInfo(role: .bar, reason: reason,
                              breakdown: PointBreakdown(base: 5, question: 0, common: 0, reunion: 0, timeBonus: 0),
                              total: 5, levelBefore: before, levelAfter: levelFor(xp + 5),
                              partners: [], isProvisional: true)
        }
    }

    private func showEnded(_ reason: EndReason) {
        tickTask?.cancel()
        state = .ended(reason)
        let result = pendingResult ?? resultForScenario(reason: finishReason(reason))
        run {
            try await self.sleep(3)
            self.finish(with: result)
        }
    }

    private func finish(with result: ResultInfo) {
        tickTask?.cancel()
        state = .result(result)
    }

    // MARK: - 残り時間

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        remaining = max(0, remaining - 1)
        switch state {
        case .searching, .confirmingLeave:
            if remaining == 0 {
                scriptTask?.cancel()
                steps = []
                pendingResult = resultForScenario(reason: .timeUp)
                showEnded(.timeUp)
            } else {
                publishSearching(keepConfirming: true)
            }
        default:
            break
        }
    }

    private func publishSearching(keepConfirming: Bool = false) {
        let info = SearchInfo(remainingSeconds: remaining, proximity: proximity, lives: lives,
                              maxLives: 3, questionPoints: questionPoints)
        if keepConfirming, case .confirmingLeave = state {
            state = .confirmingLeave(info)
        } else {
            state = .searching(info)
        }
    }

    // MARK: - ホームとXP（Mockの表示用。本物ではGameEngineとRulesが計算する）

    private func goHome() {
        refreshHome()
    }

    private func refreshHome() {
        let info = HomeInfo(
            nextStartAt: nextStartAt,
            isJoined: isJoined,
            deadlineAt: nextStartAt.addingTimeInterval(-60),
            level: level,
            xp: xp,
            xpToNext: xpToNext,
            levelProgress: levelProgress
        )
        state = .home(info)
    }

    private func setXP(level: Int, xp: Int, toNext: Int, progress: Double) {
        self.level = level
        self.xp = xp
        self.xpToNext = toNext
        self.levelProgress = progress
    }

    private func applyResultXP(_ r: ResultInfo) { addXP(r.total) }

    private func addXP(_ points: Int) {
        let newXP = xp + points
        let lv = levelFor(newXP)
        let floor = cumulative(lv)
        let next = cumulative(lv + 1)
        setXP(level: lv, xp: newXP, toNext: next - newXP, progress: Double(newXP - floor) / Double(next - floor))
    }

    /// Mockの表示用（§5.6 の式。本物はRules）
    private func cumulative(_ level: Int) -> Int { 5 * (level - 1) * (level + 4) }
    private func levelFor(_ xp: Int) -> Int {
        var lv = 1
        while cumulative(lv + 1) <= xp { lv += 1 }
        return lv
    }

    // MARK: - 補助

    private func run(_ body: @escaping @MainActor () async throws -> Void) {
        scriptTask?.cancel()
        scriptTask = Task { @MainActor in
            try? await body()
        }
    }

    private func sleep(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
