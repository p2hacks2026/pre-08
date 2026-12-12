import Foundation

enum QuestScreenState: Codable, Equatable, Sendable {
    case onboarding
    case home(HomeInfo)
    case joinFailed(message: String)
    case waiting(secondsLeft: Int, participantCount: Int)
    case cancelled(award: Int)
    case started(floor: Int, isQuestion: Bool)
    case searching(SearchInfo)
    case judging
    case outcome(OutcomeInfo)
    case confirmingLeave(SearchInfo)
    case ended(EndReason)
    case result(ResultInfo)
}

struct HomeInfo: Codable, Equatable, Sendable {
    let nextStartAt: Date
    let isJoined: Bool
    let deadlineAt: Date
    let level: Int
    let xp: Int
    let xpToNext: Int
}

enum Proximity: String, Codable, Sendable { case none, near, veryNear }

struct QuestionPoints: Codable, Equatable, Sendable {
    let gained: Int
    let cap: Int
}

struct SearchInfo: Codable, Equatable, Sendable {
    let remainingSeconds: Int
    let proximity: Proximity
    let lives: Int?
    let questionPoints: QuestionPoints?
    // 仕様外: S09 の「確認中」を同じ画面状態で表す。§6への追記は文書の回で行う。
    var isConfirmingLeave = false
}

typealias OutcomeInfo = TouchOutcome

struct ResultInfo: Codable, Equatable, Sendable {
    // 仮の結果では、開始時に隠されていた役は未確定のまま表示する。
    let role: Role?
    let reason: FinishReason
    let breakdown: PointBreakdown
    let total: Int
    let levelBefore: Int
    let levelAfter: Int
    let partners: [PartnerSummary]
    // 仮の結果（§5.8）かどうか。§6への追記は文書の回で行う。
    let isProvisional: Bool
    var myProfile: [String: String]? = nil
}

@MainActor
protocol QuestControlling: AnyObject {
    var state: QuestScreenState { get }
    func setNickname(_ nickname: String)
    func setDemoMode(_ enabled: Bool)
    func applyDemoStart()
    func join()
    func cancelJoin()
    func startManually()
    func requestLeave()
    func confirmLeave()
    func cancelLeave()
    func acknowledgeOutcome()
    func dismissResult()
}
