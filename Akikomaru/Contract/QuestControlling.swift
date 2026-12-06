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
    // 仕様外: S09 の「確認中」を同じ画面状態で表す。
    var isConfirmingLeave = false
}

typealias OutcomeInfo = TouchOutcome

struct ResultInfo: Codable, Equatable, Sendable {
    let role: Role
    let reason: FinishReason
    let breakdown: PointBreakdown
    let total: Int
    let levelBefore: Int
    let levelAfter: Int
    let partners: [PartnerSummary]
    let isProvisional: Bool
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
