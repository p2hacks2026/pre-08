import Foundation

public struct GameEngine: Sendable {
    public enum SetupError: Error, Equatable {
        case insufficientPlayers, duplicatePlayer, invalidFloor
        case invalidDemoLineup(DemoLineupProblem)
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

    private(set) var contacts: [PlayerID: [Contact]] = [:]
    private let sessionID: String
    private let lineup: [Participant]
    private let priorCompletions: Set<PlayerPair>
    private let reunionEnabled: Bool
    private var timeExpired = false
    private var judgmentID = 0

    public var endsAt: Date { startedAt.addingTimeInterval(rules.duration) }
    public var remainingPlayers: Int { players.values.filter { $0.finishReason == nil }.count }

    // 通信用の本人の加点。終了の点と倍率は確定リザルトで別に扱う。
    func touchPoints(for outcome: TouchOutcome) -> Int {
        switch outcome {
        case let .completed(base, common, reunion): return base + common + reunion
        case .touchedQuestion: return rules.touchingQuestionGain
        case let .gainedAsQuestion(added, _, _): return added
        case .sameMark, .alreadyTouched: return 0
        }
    }

    func endingPoints(for reason: EndReason) -> Int {
        reason == .left ? rules.leave : rules.ending
    }

    func touchTotal(for player: PlayerState) -> Int {
        if case let .ended(reason)? = player.finishReason {
            return player.points.beforeMultiplier - endingPoints(for: reason)
        }
        return player.points.beforeMultiplier
    }

    public init<R: RandomNumberGenerator>(
        participants: [Participant], kind: SessionKind, startedAt: Date,
        slot: Rules.Slot? = nil, isDemo: Bool = false, scriptedDemo: Bool = true, fixedFloor: Int? = nil,
        startingDepartures: Set<PlayerID> = [], priorCompletions: Set<PlayerPair> = [],
        reunionEnabled: Bool = true, sessionID: String = "", rules: Rules? = nil, rng: inout R
    ) throws {
        guard participants.count >= Rules.minimumPlayers else { throw SetupError.insufficientPlayers }
        guard Set(participants.map(\.id)).count == participants.count else { throw SetupError.duplicatePlayer }
        if let fixedFloor, !Rules.floors.contains(fixedFloor) { throw SetupError.invalidFloor }

        let assignments: [(Participant, Role)]
        if isDemo && scriptedDemo {
            if let problem = DemoCasting.problem(in: participants.map(\.nickname)) {
                throw SetupError.invalidDemoLineup(problem)
            }
            let bars = participants.filter { $0.nickname == Rules.demoBarName }
            let dots = participants.filter { $0.nickname == Rules.demoDotName }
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
        self.sessionID = sessionID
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

    // start で配役した後、最初の入力より前にまとめて適用する（§5.4の10）。
    mutating func applyStartingDepartures(_ ids: Set<PlayerID>) -> GameUpdate {
        var notices: [PlayerNotice] = []
        for participant in lineup where ids.contains(participant.id) {
            if let notice = end(participant.id, reason: .left) { notices.append(notice) }
        }
        closeUnplayable(notices: &notices)
        return GameUpdate(notices: notices, remainingPlayers: remainingPlayers)
    }

    // 親機は列に入った順に1件ずつ渡す。どの入力にも親機の時計での時刻を付ける（§5.4）。
    @discardableResult
    public mutating func process(_ input: GameInput) -> GameUpdate {
        var notices: [PlayerNotice] = []
        // 制限時間以上の時刻の件は、時間切れがまだなら先に時間切れを処理する（ちょうども時間切れが先、§5.4の1）。
        // タイマーが遅れて、制限時間後に確定した「抜けた」や組が時間切れより先に届いても、終わり方が変わらない。
        if input.occurredAt >= endsAt { expire(notices: &notices) }
        switch input {
        case let .touch(first, second, matchedAt):
            resolve(first, second, matchedAt: matchedAt, notices: &notices)
        case let .leave(id, _):
            if let notice = end(id, reason: .left) {
                notices.append(notice)
                closeUnplayable(notices: &notices)
            }
        case .timeUp:
            // 時間切れは上の制限時間以上の判定だけで確定する。時刻が制限時間より前の時間切れは無視する。
            break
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
            recordContact(for: first, with: second, outcome: .alreadyTouched, lives: a.lives, at: matchedAt)
            recordContact(for: second, with: first, outcome: .alreadyTouched, lives: b.lives, at: matchedAt)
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
        recordContact(for: first, with: second, outcome: outcomes.0, lives: a.lives, at: matchedAt)
        recordContact(for: second, with: first, outcome: outcomes.1, lives: b.lives, at: matchedAt)
        players[first] = a
        players[second] = b
        notices.append(.touchResolved(player: first, judgmentID: judgmentID, outcome: outcomes.0))
        notices.append(.touchResolved(player: second, judgmentID: judgmentID, outcome: outcomes.1))
        for id in [first, second] where players[id]?.lives == 0 {
            if let notice = end(id, reason: .livesOut) { notices.append(notice) }
        }
        closeUnplayable(notices: &notices)
    }

    private mutating func recordContact(for player: PlayerID, with partner: PlayerID,
                                        outcome: TouchOutcome, lives: Int?, at date: Date) {
        let lifeChange = (lives ?? 0) - (players[player]?.lives ?? 0)
        let contact = Contact(judgmentID: judgmentID, sessionID: sessionID, partnerID: partner,
                              outcome: outcome, points: touchPoints(for: outcome),
                              lifeChange: lifeChange, occurredAt: date)
        contacts[player, default: []].append(contact)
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
        player.points.base += endingPoints(for: reason)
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

/// デモで台本どおりに配役できない理由。画面の joinFailed(message:) にそのまま使える。
public enum DemoLineupProblem: Error, Equatable, Sendable {
    /// 台本の名前（みのり・しんのすけ）の人がいない
    case missing(name: String)
    /// 台本の名前の人が2人以上いる
    case duplicated(name: String)
    /// デモの人数を超えている
    case tooManyPlayers(max: Int)
    /// 自分のニックネームが台本の名前と合わない
    case unscriptedNickname(String)

    public var message: String {
        switch self {
        case let .missing(name):
            return "デモには「\(name)」の人が必要です。ニックネームを確かめてください"
        case let .duplicated(name):
            return "「\(name)」の人が2人以上います。デモではどちらか1人にしてください"
        case let .tooManyPlayers(limit):
            return "デモは\(limit)人までです"
        case let .unscriptedNickname(nickname):
            return "ニックネーム「\(nickname)」はデモの台本にありません。"
                + "「\(Rules.demoBarName)」か「\(Rules.demoDotName)」にしてください"
        }
    }
}

public enum DemoCasting {
    /// 台本で決まっている役。台本の名前でなければ nil。
    public static func scriptedRole(for nickname: String) -> Role? {
        switch nickname {
        case Rules.demoBarName: return .bar
        case Rules.demoDotName: return .dot
        default: return nil
        }
    }

    /// 参加者のニックネームで台本どおりに配役できなければ、その理由を返す。
    // 仕様外: デモは指定名が各1人、任意の3人目が最大1人の配役だけを受け付ける。
    public static func problem(in nicknames: [String]) -> DemoLineupProblem? {
        if nicknames.count > Rules.demoMaxPlayers { return .tooManyPlayers(max: Rules.demoMaxPlayers) }
        for name in [Rules.demoBarName, Rules.demoDotName] {
            let count = nicknames.filter { $0 == name }.count
            if count == 0 { return .missing(name: name) }
            if count > 1 { return .duplicated(name: name) }
        }
        return nil
    }
}
