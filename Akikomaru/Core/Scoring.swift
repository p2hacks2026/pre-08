import Foundation

public enum Scoring {
    public static func completion(
        matchingItems: Int, previouslyCompleted: Bool, kind: SessionKind,
        reunionEnabled: Bool, rules: Rules
    ) -> PointBreakdown {
        PointBreakdown(
            base: rules.completion,
            commonBonus: kind == .host ? 0 : matchingItems * rules.commonPerItem,
            reunionBonus: kind == .realtime && reunionEnabled && previouslyCompleted ? rules.reunion : 0
        )
    }

    public static func finalized(
        _ points: PointBreakdown, kind: SessionKind, slot: Rules.Slot?, isDemo: Bool = false
    ) -> PointBreakdown {
        var result = points
        let eligible = kind == .realtime && !isDemo && slot?.hasTimeBonus == true
        let eligiblePoints = points.beforeMultiplier - points.participation
        let bonusNumerator = Rules.bonusNumerator - Rules.bonusDenominator
        let quotient = eligiblePoints / Rules.bonusDenominator
        let remainder = eligiblePoints % Rules.bonusDenominator
        // Divide first to avoid overflowing the original total when calculating the bonus.
        result.timeBonus = eligible
            ? quotient * bonusNumerator + remainder * bonusNumerator / Rules.bonusDenominator : 0
        return result
    }

    public static func participationAward(rules: Rules = .realtime) -> PointBreakdown {
        PointBreakdown(participation: rules.participationAward)
    }

    public static func xp(after points: PointBreakdown, startingXP: Int) -> Int {
        startingXP + points.total * Rules.xpPerPoint
    }

    public static func requiredXP(for level: Int) -> Int {
        Rules.requiredXP(for: level)
    }

    public static func level(for xp: Int) -> Int {
        var lower = Rules.firstLevel
        var upper = Int.max
        while upper - lower > 1 {
            let middle = lower + (upper - lower) / 2
            let threshold = requiredXP(for: middle)
            if threshold < Int.max && threshold <= xp {
                lower = middle
            } else {
                upper = middle
            }
        }
        return lower
    }

    public static func xpToNextLevel(from xp: Int) -> Int {
        requiredXP(for: level(for: xp) + 1) - max(0, xp)
    }
}
