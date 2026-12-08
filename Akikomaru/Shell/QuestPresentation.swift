import Foundation

extension AppServices {
    var displayNickname: String {
        deviceController?.service.nickname ?? (quest as? MockQuestController)?.nickname ?? ""
    }

    var displayDemoMode: Bool {
        deviceController?.service.demo ?? (quest as? MockQuestController)?.isDemoMode ?? false
    }
}

extension QuestScreenState {
    var isPlaying: Bool {
        switch self {
        case .onboarding, .home: return false
        default: return true
        }
    }

    var screenKey: String {
        switch self {
        case .onboarding: return "onboarding"
        case .home: return "home"
        case .joinFailed: return "joinFailed"
        case .waiting: return "waiting"
        case .cancelled: return "cancelled"
        case .started: return "started"
        case .searching, .confirmingLeave: return "searching"
        case .judging: return "judging"
        case .outcome: return "outcome"
        case .ended: return "ended"
        case .result: return "result"
        }
    }
}

extension HomeInfo {
    var levelProgress: Double {
        let lower = Scoring.requiredXP(for: level)
        let upper = Scoring.requiredXP(for: level + 1)
        return min(1, max(0, Double(xp - lower) / Double(max(1, upper - lower))))
    }
}

extension Schedule {
    static func displayDates(on day: Date) -> [Date] {
        Rules.slots.compactMap {
            jstCalendar.date(bySettingHour: $0.hour, minute: $0.minute, second: 0, of: day)
        }
    }

    static func isDisplayBonusSlot(hour: Int, minute: Int) -> Bool {
        Rules.slots.contains { $0.hour == hour && $0.minute == minute && $0.hasTimeBonus }
    }
}

extension Role {
    var label: String {
        switch self {
        case .bar: return "棒"
        case .dot: return "丸"
        case .question: return "？"
        }
    }
}

extension FinishReason {
    var label: String {
        switch self {
        case .completed: return "「！」完成"
        case .cancelled: return "中止"
        case .ended(.livesOut): return "ライフ0"
        case .ended(.timeUp): return "時間切れ"
        case .ended(.lastOne): return "最後の1人"
        case .ended(.noPair): return "完成できる相手がいなくなった"
        case .ended(.left): return "途中で抜けた"
        }
    }
}

extension MockQuestController.Script {
    var label: String {
        switch self {
        case .completed: return "完成"
        case .sameMark: return "同じ記号"
        case .touchedQuestion: return "「？」に触れた"
        case .asQuestion: return "「？」として得点"
        case .cancelled: return "中止"
        case .left: return "途中で抜けた"
        case .livesOut: return "ライフ0"
        case .noPair: return "完成できる相手がいない"
        }
    }
}

struct SampleProfile: Hashable {
    var faculty: String
    var grade: String
    var bio: String
    var tags: [String]
}

struct PartnerDisplay: Hashable, Identifiable {
    let id: PlayerID
    let nickname: String
    let profile: SampleProfile
    let commonItems: [String]

    init(partner: PartnerSummary, myProfile: [String: String]) {
        id = partner.id
        nickname = partner.nickname
        let sharedInterest = partner.profile["共通点"] ?? ""
        profile = SampleProfile(
            faculty: partner.profile["学部"] ?? "",
            grade: partner.profile["学年"] ?? "",
            bio: partner.profile["自己紹介"] ?? "自己紹介は未設定です",
            tags: sharedInterest.isEmpty ? [] : [sharedInterest]
        )
        commonItems = !sharedInterest.isEmpty && myProfile["共通点"] == sharedInterest ? [sharedInterest] : []
    }
}
