import Foundation

public struct GameEngine: Sendable {
    public enum SetupError: Error, Equatable {
        case insufficientPlayers, duplicatePlayer, invalidDemoLineup, invalidFloor
    }

    public let rules: Rules
    public let kind: SessionKind
    public let slot: Rules.Slot?
    public let isDemo: Bool
    public let startedAt: Date
    public let floor: Int
    public let initialUpdate: GameUpdate
    public private(set) var players: [PlayerID: PlayerState]
    public private(set) var touchedPairs: Set<PlayerPair> = []

    private let lineup: [Participant]
    private let priorCompletions: Set<PlayerPair>
    private let reunionEnabled: Bool
    private var timeExpired = false
    private var judgmentID = 0

    public var endsAt: Date { startedAt.addingTimeInterval(rules.duration) }
    public var remainingPlayers: Int { players.values.filter { $0.finishReason == nil }.count }

    public init<R: RandomNumberGenerator>(
        participants: [Participant], kind: SessionKind, startedAt: Date,
        slot: Rules.Slot? = nil, isDemo: Bool = false, fixedFloor: Int? = nil,
        startingDepartures: Set<PlayerID> = [], priorCompletions: Set<PlayerPair> = [],
        reunionEnabled: Bool = true, rules: Rules? = nil, rng: inout R
    ) throws {
        guard participants.count >= Rules.minimumPlayers else { throw SetupError.insufficientPlayers }
        guard Set(participants.map(\.id)).count == participants.count else { throw SetupError.duplicatePlayer }
        if let fixedFloor, !Rules.floors.contains(fixedFloor) { throw SetupError.invalidFloor }

        let assignments: [(Participant, Role)]
        if isDemo {
            let bars = participants.filter { $0.nickname == Rules.demoBarName }
            let dots = participants.filter { $0.nickname == Rules.demoDotName }
            // 仕様外: デモは指定名が各1人、任意の3人目が最大1人の配役だけを受け付ける。
            guard bars.count == 1, dots.count == 1, participants.count <= Rules.minimumPlayers + 1 else {
                throw SetupError.invalidDemoLineup
            }
            assignments = participants.map { player in
                if player.id == bars[0].id { return (player, .bar) }
                if player.id == dots[0].id { return (player, .dot) }
                return (player, .question)
            }
        } else {
            let pairs = participants.count / 2
            var roles = Array(repeating: Role.bar, count: pairs) + Array(repeating: Role.dot, count: pairs)
            if roles.count < participants.count { roles.append(.question) }
            assignments = Array(zip(participants, roles.shuffled(using: &rng)))
        }

        let activeRules = rules ?? Rules.standard(for: kind)
        self.rules = activeRules
        self.lineup = participants
        self.kind = kind
        self.slot = slot
        self.isDemo = isDemo
        self.startedAt = startedAt
        self.floor = fixedFloor ?? Rules.floors.randomElement(using: &rng)!
        self.priorCompletions = priorCompletions
        self.reunionEnabled = reunionEnabled

        // Apply the first queue item as a batch before accepting any other input.
        var initial = Dictionary(uniqueKeysWithValues: assignments.map { player, role in
            (player.id, PlayerState(role: role, startingXP: isDemo ? Rules.demoStartXP : player.startingXP,
                                    lives: role == .question ? nil : activeRules.startingLives))
        })
        var endings = participants.filter { startingDepartures.contains($0.id) }
            .map { ($0.id, EndReason.left) }
        let survivors = participants.map(\.id).filter { !startingDepartures.contains($0) }
        if let reason = Self.unplayableReason(roles: survivors.compactMap { initial[$0]?.role }) {
            endings.append(contentsOf: survivors.map { ($0, reason) })
        }
        for (id, reason) in endings {
            var player = initial[id]!
            player.finishReason = .ended(reason)
            player.points.base += reason == .left ? activeRules.leave : activeRules.ending
            player.points = Scoring.finalized(player.points, kind: kind, slot: slot, isDemo: isDemo)
            initial[id] = player
        }
        self.players = initial
        self.initialUpdate = GameUpdate(
            notices: endings.map { .playerEnded(player: $0.0, reason: $0.1) },
            remainingPlayers: initial.values.filter { $0.finishReason == nil }.count
        )
    }

    // The caller delivers the host's events serially in queue order.
    @discardableResult
    public mutating func process(_ input: GameInput) -> GameUpdate {
        var notices: [PlayerNotice] = []
        switch input {
        case let .touch(first, second, matchedAt):
            // 制限時間ちょうどでは時間切れを先に確定する。
            // 仕様外: 同時刻の時間切れはここで補い、次の明示的な時間切れ入力は無視する。
            if matchedAt == endsAt { expire(notices: &notices) }
            resolve(first, second, matchedAt: matchedAt, notices: &notices)
        case let .leave(id):
            if let notice = end(id, reason: .left) {
                notices.append(notice)
                closeUnplayable(notices: &notices)
            }
        case .timeUp:
            expire(notices: &notices)
        }
        return GameUpdate(notices: notices, remainingPlayers: remainingPlayers)
    }

    private var activeIDs: [PlayerID] {
        lineup.map(\.id).filter { players[$0]!.finishReason == nil }
    }

    private mutating func resolve(
        _ first: PlayerID, _ second: PlayerID, matchedAt: Date, notices: inout [PlayerNotice]
    ) {
        judgmentID += 1
        // 仕様外: 開始前、自己タッチ、未知IDの入力も棄却する。
        guard !timeExpired, matchedAt >= startedAt, matchedAt < endsAt, first != second,
              var a = players[first], var b = players[second],
              a.finishReason == nil, b.finishReason == nil else {
            let recipients = first == second ? [first] : [first, second]
            for id in recipients where players[id] != nil {
                notices.append(.touchRejected(player: id, judgmentID: judgmentID))
            }
            return
        }

        let pair = PlayerPair(first, second)
        guard touchedPairs.insert(pair).inserted else {
            notices.append(.touchResolved(player: first, judgmentID: judgmentID, outcome: .alreadyTouched))
            notices.append(.touchResolved(player: second, judgmentID: judgmentID, outcome: .alreadyTouched))
            return
        }

        let firstParticipant = lineup.first { $0.id == first }!
        let secondParticipant = lineup.first { $0.id == second }!
        a.partners.append(Self.summary(secondParticipant))
        b.partners.append(Self.summary(firstParticipant))

        let outcomes: (TouchOutcome, TouchOutcome)
        if a.role == .question {
            outcomes = (gainAsQuestion(&a), touchQuestion(&b))
        } else if b.role == .question {
            outcomes = (touchQuestion(&a), gainAsQuestion(&b))
        } else if a.role == b.role {
            outcomes = (.sameMark(livesLeft: loseLife(&a)), .sameMark(livesLeft: loseLife(&b)))
        } else {
            // 仕様外: プロフィールの共通点は非空文字列の完全一致とする。
            let matching = firstParticipant.profile.filter { key, value in
                !value.isEmpty && secondParticipant.profile[key] == value
            }.count
            // 仕様外: 手動開始は共通点を加算する。再会はリアルタイムの回だけで、デモでは常に無効。
            let points = Scoring.completion(
                matchingItems: matching, previouslyCompleted: priorCompletions.contains(pair),
                kind: kind, reunionEnabled: reunionEnabled && !isDemo, rules: rules
            )
            complete(&a, with: points)
            complete(&b, with: points)
            let outcome = TouchOutcome.completed(
                base: points.base, commonBonus: points.commonBonus, reunionBonus: points.reunionBonus
            )
            outcomes = (outcome, outcome)
        }
        players[first] = a
        players[second] = b
        notices.append(.touchResolved(player: first, judgmentID: judgmentID, outcome: outcomes.0))
        notices.append(.touchResolved(player: second, judgmentID: judgmentID, outcome: outcomes.1))
        for id in [first, second] where players[id]?.lives == 0 {
            if let notice = end(id, reason: .livesOut) { notices.append(notice) }
        }
        closeUnplayable(notices: &notices)
    }

    private static func summary(_ participant: Participant) -> PartnerSummary {
        PartnerSummary(id: participant.id, nickname: participant.nickname, profile: participant.profile)
    }

    private func complete(_ player: inout PlayerState, with points: PointBreakdown) {
        player.finishReason = .completed
        player.points.base += points.base
        player.points.commonBonus += points.commonBonus
        player.points.reunionBonus += points.reunionBonus
        player.points = Scoring.finalized(player.points, kind: kind, slot: slot, isDemo: isDemo)
    }

    private func loseLife(_ player: inout PlayerState) -> Int {
        let remaining = max(0, (player.lives ?? 0) - rules.lifeLoss)
        player.lives = remaining
        return remaining
    }

    private func touchQuestion(_ player: inout PlayerState) -> TouchOutcome {
        player.points.question += rules.touchingQuestionGain
        return .touchedQuestion(livesLeft: loseLife(&player))
    }

    private func gainAsQuestion(_ player: inout PlayerState) -> TouchOutcome {
        let added = min(rules.questionGain, rules.questionCap - player.points.question)
        player.points.question += added
        return .gainedAsQuestion(added: added, total: player.points.question, cap: rules.questionCap)
    }

    private mutating func end(_ id: PlayerID, reason: EndReason) -> PlayerNotice? {
        guard var player = players[id], player.finishReason == nil else { return nil }
        player.finishReason = .ended(reason)
        player.points.base += reason == .left ? rules.leave : rules.ending
        player.points = Scoring.finalized(player.points, kind: kind, slot: slot, isDemo: isDemo)
        players[id] = player
        return .playerEnded(player: id, reason: reason)
    }

    private mutating func expire(notices: inout [PlayerNotice]) {
        guard !timeExpired else { return }
        timeExpired = true
        for id in activeIDs {
            if let notice = end(id, reason: .timeUp) { notices.append(notice) }
        }
    }

    private static func unplayableReason(roles: [Role]) -> EndReason? {
        if roles.count == 1 { return .lastOne }
        if roles.count >= Rules.minimumPlayers && !(roles.contains(.bar) && roles.contains(.dot)) {
            return .noPair
        }
        return nil
    }

    private mutating func closeUnplayable(notices: inout [PlayerNotice]) {
        let active = activeIDs
        guard let reason = Self.unplayableReason(roles: active.map { players[$0]!.role }) else { return }
        for id in active {
            if let notice = end(id, reason: reason) { notices.append(notice) }
        }
    }
}
