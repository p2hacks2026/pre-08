import Foundation
import XCTest
@testable import AkikomaruCore

final class GameEngineTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)

    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64 = 42
        mutating func next() -> UInt64 {
            state = state &* 2_862_933_555_777_941_757 &+ 3_037_000_493
            return state
        }
    }

    private struct Round {
        var engine: GameEngine
        let lineup: [Participant]

        func ids(_ role: Role) -> [PlayerID] {
            lineup.map(\.id).filter { engine.players[$0]?.role == role }
        }

        subscript(_ id: PlayerID) -> PlayerState { engine.players[id]! }

        @discardableResult
        mutating func touch(_ first: PlayerID, _ second: PlayerID, at time: Date? = nil) -> GameUpdate {
            engine.process(.touch(first, second, matchedAt: time ?? engine.startedAt))
        }

        @discardableResult
        mutating func leave(_ id: PlayerID, at time: Date? = nil) -> GameUpdate {
            engine.process(.leave(id, at: time ?? engine.startedAt))
        }

        @discardableResult
        mutating func timeUp(at time: Date? = nil) -> GameUpdate {
            engine.process(.timeUp(at: time ?? engine.endsAt))
        }
    }

    private func round(
        _ count: Int, kind: SessionKind = .realtime, slot: Rules.Slot? = nil,
        common: [String: String] = [:], reunionEnabled: Bool = true,
        priorCompletion: Bool = false, rules: Rules? = nil
    ) throws -> Round {
        let lineup = (0..<count).map { Participant(nickname: "Player \($0)", profile: common) }
        let history: Set<PlayerPair> = priorCompletion ? [PlayerPair(lineup[0].id, lineup[1].id)] : []
        var rng = SeededGenerator()
        let engine = try GameEngine(
            participants: lineup, kind: kind, startedAt: start, slot: slot,
            priorCompletions: history, reunionEnabled: reunionEnabled, rules: rules, rng: &rng
        )
        return Round(engine: engine, lineup: lineup)
    }

    private func assertEnded(
        _ round: Round, _ id: PlayerID, _ reason: EndReason, total: Int,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(round[id].finishReason, .ended(reason), file: file, line: line)
        XCTAssertEqual(round[id].points.total, total, file: file, line: line)
    }

    func testMatchingFacultyAndTagAwardTwoCommonItems() throws {
        let bar = Participant(nickname: "A", profile: ProfileFields(faculty: "情報", grade: "1年",
                                                                     bio: "同じひとこと", tags: ["ゲーム"]).sharedProfile)
        let dot = Participant(nickname: "B", profile: ProfileFields(faculty: "情報", grade: "2年",
                                                                     bio: "同じひとこと", tags: ["ゲーム"]).sharedProfile)
        var rng = SeededGenerator()
        let engine = try GameEngine(participants: [bar, dot], kind: .realtime, startedAt: start, rng: &rng)
        var game = Round(engine: engine, lineup: [bar, dot])
        game.touch(bar.id, dot.id)
        XCTAssertEqual(game[bar.id].points.commonBonus, 10)
        XCTAssertEqual(game[dot.id].points.commonBonus, 10)
    }

    func testU1_questionAndDot() throws {
        var game = try round(3)
        let question = game.ids(.question)[0]
        let dot = game.ids(.dot)[0]
        let update = game.touch(question, dot)
        XCTAssertEqual(update.notices, [
            .touchResolved(player: question, judgmentID: 1, outcome: .gainedAsQuestion(added: 5, total: 5, cap: 50)),
            .touchResolved(player: dot, judgmentID: 1, outcome: .touchedQuestion(livesLeft: 2))
        ])
        XCTAssertEqual(update.remainingPlayers, 3)
        XCTAssertEqual(game[question].points.question, 5)
        XCTAssertNil(game[question].lives)
        XCTAssertEqual(game[dot].points.question, 1)
        XCTAssertEqual(game[dot].lives, 2)
    }

    func testU2_completionAfterQuestionTouch() throws {
        var game = try round(3, common: ["趣味": "音楽"])
        let question = game.ids(.question)[0]
        let bar = game.ids(.bar)[0]
        let dot = game.ids(.dot)[0]
        game.touch(question, dot)
        let update = game.touch(bar, dot)
        XCTAssertEqual(update.notices, [
            .touchResolved(player: bar, judgmentID: 2, outcome: .completed(base: 10, commonBonus: 5, reunionBonus: 0)),
            .touchResolved(player: dot, judgmentID: 2, outcome: .completed(base: 10, commonBonus: 5, reunionBonus: 0)),
            .playerEnded(player: question, reason: .lastOne)
        ])
        XCTAssertEqual(update.remainingPlayers, 0)
        XCTAssertEqual(game[bar].finishReason, .completed)
        XCTAssertEqual(game[dot].finishReason, .completed)
        XCTAssertEqual(game[bar].points.total, 15)
        XCTAssertEqual(game[dot].points.total, 16)
        assertEnded(game, question, .lastOne, total: 10)
    }

    func testU3_sameMarkCostsBothOneLife() throws {
        var game = try round(4)
        let bars = game.ids(.bar)
        let update = game.touch(bars[0], bars[1])
        XCTAssertEqual(update.remainingPlayers, 4)
        for bar in bars {
            XCTAssertEqual(game[bar].lives, 2)
            XCTAssertEqual(game[bar].points.total, 0)
        }
    }

    func testU4_repeatTouchPreservesBothPlayers() throws {
        var game = try round(4)
        let bars = game.ids(.bar)
        game.touch(bars[0], bars[1])
        let before = game.engine.players
        let repeatUpdate = game.touch(bars[1], bars[0])
        XCTAssertEqual(repeatUpdate.notices, bars.reversed().map {
            .touchResolved(player: $0, judgmentID: 2, outcome: .alreadyTouched)
        })
        XCTAssertEqual(game.engine.players, before)
        XCTAssertEqual(game.engine.touchedPairs.count, 1)
    }

    func testU5a_questionReachesCap() throws {
        var game = try round(11)
        let question = game.ids(.question)[0]
        let others = game.ids(.bar) + game.ids(.dot)
        for other in others.prefix(9) { game.touch(question, other) }
        XCTAssertEqual(game[question].points.question, 45)
        let update = game.touch(question, others[9])
        XCTAssertEqual(update.notices.first, .touchResolved(
            player: question, judgmentID: 10, outcome: .gainedAsQuestion(added: 5, total: 50, cap: 50)
        ))
        XCTAssertEqual(game[question].points.question, 50)
    }

    func testU5b_questionAtCapStillCostsOtherPlayerALife() throws {
        var game = try round(13)
        let question = game.ids(.question)[0]
        let others = game.ids(.bar) + game.ids(.dot)
        for other in others.prefix(10) { game.touch(question, other) }
        let other = others[10]
        let update = game.touch(question, other)
        XCTAssertEqual(update.notices, [
            .touchResolved(player: question, judgmentID: 11, outcome: .gainedAsQuestion(added: 0, total: 50, cap: 50)),
            .touchResolved(player: other, judgmentID: 11, outcome: .touchedQuestion(livesLeft: 2))
        ])
        XCTAssertEqual(game[question].points.question, 50)
        XCTAssertEqual(game[other].points.question, 1)
        XCTAssertEqual(game[other].lives, 2)
    }

    func testU6_questionPointPrecedesLivesOut() throws {
        var game = try round(7)
        let bars = game.ids(.bar)
        let question = game.ids(.question)[0]
        game.touch(bars[0], bars[1])
        game.touch(bars[0], bars[2])
        let update = game.touch(bars[0], question)
        XCTAssertEqual(update.notices, [
            .touchResolved(player: bars[0], judgmentID: 3, outcome: .touchedQuestion(livesLeft: 0)),
            .touchResolved(player: question, judgmentID: 3, outcome: .gainedAsQuestion(added: 5, total: 5, cap: 50)),
            .playerEnded(player: bars[0], reason: .livesOut)
        ])
        assertEnded(game, bars[0], .livesOut, total: 6)
    }

    func testU7_matchAfterLimitIsRejectedAfterTimeUp() throws {
        var game = try round(2)
        let bar = game.ids(.bar)[0]
        let dot = game.ids(.dot)[0]
        let update = game.touch(bar, dot, at: game.engine.endsAt.addingTimeInterval(0.1))
        // 時間切れがまだなら先に処理し、組そのものは判定しない（点もライフも組の分は変えない）。
        XCTAssertEqual(update.notices.count, 4)
        for id in [bar, dot] {
            XCTAssertTrue(update.notices.prefix(2).contains(.playerEnded(player: id, reason: .timeUp)))
        }
        XCTAssertEqual(Array(update.notices.suffix(2)), [
            .touchRejected(player: bar, judgmentID: 1), .touchRejected(player: dot, judgmentID: 1)
        ])
        for id in [bar, dot] {
            assertEnded(game, id, .timeUp, total: 5)
            XCTAssertEqual(game[id].lives, 3)
            XCTAssertTrue(game[id].partners.isEmpty)
        }
        XCTAssertTrue(game.engine.touchedPairs.isEmpty)
    }

    func testTouchPointsAreAppliedBeforeNoPairEndsTheQuestionPlayer() throws {
        var game = try round(7)
        let bars = game.ids(.bar)
        let dots = game.ids(.dot)
        let question = game.ids(.question)[0]
        game.touch(bars[0], bars[1])
        game.touch(bars[0], bars[2])
        for id in bars.dropFirst() + dots.dropFirst() { game.leave(id) }
        let update = game.touch(bars[0], question)
        XCTAssertEqual(update.remainingPlayers, 0)
        XCTAssertEqual(update.notices[1], .touchResolved(
            player: question, judgmentID: 3, outcome: .gainedAsQuestion(added: 5, total: 5, cap: 50)
        ))
        XCTAssertTrue(update.notices.dropFirst(2).contains(.playerEnded(player: question, reason: .noPair)))
        assertEnded(game, question, .noPair, total: 10)
        assertEnded(game, bars[0], .livesOut, total: 6)
        assertEnded(game, dots[0], .noPair, total: 5)
    }

    func testU8_leaveWithTwoRemaining() throws {
        var game = try round(2)
        let bar = game.ids(.bar)[0]
        let dot = game.ids(.dot)[0]
        let update = game.leave(bar)
        XCTAssertEqual(update.notices, [
            .playerEnded(player: bar, reason: .left), .playerEnded(player: dot, reason: .lastOne)
        ])
        assertEnded(game, bar, .left, total: 0)
        assertEnded(game, dot, .lastOne, total: 5)
    }

    func testU9_F5_reunionAndTwoCommonItems() throws {
        let profile = ["趣味": "音楽", "学年": "1", "出身": ""]
        for (slot, total) in [(nil as Rules.Slot?, 22), (Rules.slots.first, 33)] {
            var game = try round(2, slot: slot, common: profile, priorCompletion: true)
            let bar = game.ids(.bar)[0]
            let dot = game.ids(.dot)[0]
            game.touch(bar, dot)
            for id in [bar, dot] {
                XCTAssertEqual(game[id].points.beforeMultiplier, 22)
                XCTAssertEqual(game[id].points.commonBonus, 10)
                XCTAssertEqual(game[id].points.reunionBonus, 2)
                XCTAssertEqual(game[id].points.total, total)
            }
        }
    }

    func testU10_F5_fractionRoundsDownAtBothBonusSlots() throws {
        for slot in [Rules.slots.first, Rules.slots.last] {
            var game = try round(2, slot: slot, common: ["趣味": "音楽"])
            let bar = game.ids(.bar)[0]
            game.touch(bar, game.ids(.dot)[0])
            XCTAssertEqual(game[bar].points.beforeMultiplier, 15)
            XCTAssertEqual(game[bar].points.total, 22)
        }
    }

    func testU11_cancellationAwardIsNotMultiplied() {
        let award = Scoring.participationAward()
        let final = Scoring.finalized(award, kind: .realtime, slot: Rules.slots.first)
        XCTAssertEqual(final.participation, 1)
        XCTAssertEqual(final.timeBonus, 0)
        XCTAssertEqual(final.total, 1)
    }

    func testU12_twoCompletionsInEitherQueueOrder() throws {
        for reverse in [false, true] {
            var game = try round(5)
            let bars = game.ids(.bar)
            let dots = game.ids(.dot)
            let question = game.ids(.question)[0]
            let first = reverse ? 1 : 0
            let second = 1 - first
            XCTAssertEqual(game.touch(bars[first], dots[first]).remainingPlayers, 3)
            XCTAssertNil(game[question].finishReason)
            let final = game.touch(bars[second], dots[second])
            XCTAssertEqual(final.remainingPlayers, 0)
            XCTAssertEqual(final.notices.last, .playerEnded(player: question, reason: .lastOne))
            assertEnded(game, question, .lastOne, total: 5)
            for id in bars + dots { XCTAssertEqual(game[id].points.total, 10) }
        }
    }

    func testU13_F5_levelThresholds() {
        for (xp, level) in [(0, 1), (29, 1), (30, 2), (69, 2), (70, 3), (120, 4), (180, 5)] {
            XCTAssertEqual(Scoring.level(for: xp), level)
        }
        XCTAssertEqual(Scoring.xpToNextLevel(from: 29), 1)
        XCTAssertEqual(Scoring.xpToNextLevel(from: 30), 40)
    }

    func testU14_weeklyRankingUsesJSTAndDeduplicatesBeforeRankingTies() {
        let monday = iso("2026-12-06T15:00:00Z")
        let nextMonday = iso("2026-12-13T15:00:00Z")
        let a = UUID(), b = UUID(), c = UUID()
        func entry(_ session: String, _ player: PlayerID, _ points: Int,
                   _ time: Date, provisional: Bool = false) -> ScoreEntry {
            ScoreEntry(sessionID: session, playerID: player, nickname: player.uuidString, points: points,
                       startedAt: time, isProvisional: provisional)
        }
        let duplicate = entry("one", a, 10, monday)
        let rows = Ranking.thisWeek([
            duplicate, duplicate, entry("one", a, 50, monday, provisional: true),
            entry("one", b, 8, monday), entry("two", b, 2, monday),
            entry("one", c, 5, monday), entry("old", c, 100, monday.addingTimeInterval(-1)),
            entry("future", c, 100, nextMonday)
        ], now: monday)
        XCTAssertEqual(rows.map(\.rank), [1, 1, 3])
        XCTAssertEqual(rows.map(\.points), [10, 10, 5])
        XCTAssertEqual(rows.last?.playerID, c)
    }

    func testU15_leavingApplies18hMultiplierExactlyOnce() throws {
        // The 12-point precondition is reached via configurable gains rather than a mutable player snapshot.
        var rules = Rules.realtime
        rules.questionGain = 4
        var game = try round(5, slot: Rules.slots.last, rules: rules)
        let question = game.ids(.question)[0]
        let others = game.ids(.bar) + game.ids(.dot)
        for other in others.prefix(3) { game.touch(question, other) }
        XCTAssertEqual(game[question].points.beforeMultiplier, 12)
        XCTAssertEqual(game[question].points.timeBonus, 0)
        game.leave(question)
        assertEnded(game, question, .left, total: 18)
        game.timeUp()
        game.leave(question)
        assertEnded(game, question, .left, total: 18)
    }

    func testU16_F5_reunionDisabled() throws {
        for (slot, total) in [(nil as Rules.Slot?, 20), (Rules.slots.first, 30)] {
            var game = try round(2, slot: slot, common: ["趣味": "音楽", "学年": "1"],
                                 reunionEnabled: false, priorCompletion: true)
            let bar = game.ids(.bar)[0]
            let dot = game.ids(.dot)[0]
            game.touch(bar, dot)
            for id in [bar, dot] {
                XCTAssertEqual(game[id].points.reunionBonus, 0)
                XCTAssertEqual(game[id].points.total, total)
            }
        }
    }

    func testU17_noPairIncludesTheQuestionPlayer() throws {
        var game = try round(5)
        let bars = game.ids(.bar)
        let dots = game.ids(.dot)
        let question = game.ids(.question)[0]
        game.leave(dots[0])
        let update = game.touch(bars[0], dots[1])
        XCTAssertEqual(update.remainingPlayers, 0)
        for id in [bars[0], dots[1]] { XCTAssertEqual(game[id].finishReason, .completed) }
        for id in [bars[1], question] { assertEnded(game, id, .noPair, total: 5) }
    }

    func testU18_noPairEndsTwoBarsAfterFinalDotCompletes() throws {
        var game = try round(6)
        let bars = game.ids(.bar)
        let dots = game.ids(.dot)
        game.leave(dots[0])
        game.leave(dots[1])
        game.touch(bars[0], dots[2])
        for id in bars.dropFirst() { assertEnded(game, id, .noPair, total: 5) }
    }

    func testU19_leaveKeepsGameRunningIfBothRolesRemain() throws {
        var game = try round(6)
        let dot = game.ids(.dot)[0]
        let update = game.leave(dot)
        XCTAssertEqual(update, GameUpdate(notices: [.playerEnded(player: dot, reason: .left)], remainingPlayers: 5))
        assertEnded(game, dot, .left, total: 0)
    }

    func testU20_completionAndLeaveRespectQueueOrder() throws {
        var game = try round(4)
        let bars = game.ids(.bar)
        let dots = game.ids(.dot)
        game.leave(dots[0])
        var leaveFirst = game

        game.touch(bars[0], dots[1])
        XCTAssertTrue(game.leave(dots[1]).notices.isEmpty)
        for id in [bars[0], dots[1]] { XCTAssertEqual(game[id].finishReason, .completed) }
        assertEnded(game, bars[1], .lastOne, total: 5)

        leaveFirst.leave(dots[1])
        assertEnded(leaveFirst, dots[1], .left, total: 0)
        for id in bars { assertEnded(leaveFirst, id, .noPair, total: 5) }
        XCTAssertEqual(leaveFirst.touch(bars[0], dots[1]).notices, [
            .touchRejected(player: bars[0], judgmentID: 1), .touchRejected(player: dots[1], judgmentID: 1)
        ])
    }

    func testF5_changedRulesDriveEngineAndHostScoring() throws {
        var rules = Rules.realtime
        rules.completion = 3
        rules.commonPerItem = 4
        rules.reunion = 6
        var game = try round(2, slot: Rules.slots.first, common: ["趣味": "音楽"],
                             priorCompletion: true, rules: rules)
        let bar = game.ids(.bar)[0]
        game.touch(bar, game.ids(.dot)[0])
        XCTAssertEqual(game[bar].points.beforeMultiplier, 13)
        XCTAssertEqual(game[bar].points.total, 19)

        var host = try round(3, kind: .host, slot: Rules.slots.first, common: ["趣味": "音楽"])
        let question = host.ids(.question)[0]
        let hostBar = host.ids(.bar)[0]
        let hostDot = host.ids(.dot)[0]
        host.touch(question, hostDot)
        XCTAssertEqual(host[question].points.question, 3)
        XCTAssertEqual(host[hostDot].lives, 2)
        host.touch(hostBar, hostDot)
        XCTAssertEqual(host[hostBar].points.total, 6)
        XCTAssertEqual(host[hostDot].points.total, 7)
        assertEnded(host, question, .lastOne, total: 6)
    }

    func testF10_demoThreePlayerScriptIsRepeatable() throws {
        let minori = Participant(nickname: "みのり", profile: ["趣味": "音楽"], startingXP: 999)
        let shinnosuke = Participant(nickname: "しんのすけ", profile: ["趣味": "音楽"])
        let third = Participant(nickname: "3人目")
        for lineup in [[minori, shinnosuke, third], [third, minori, shinnosuke]] {
            var rng = SeededGenerator()
            let engine = try GameEngine(
                participants: lineup, kind: .manual, startedAt: start, slot: Rules.slots.first,
                isDemo: true, priorCompletions: [PlayerPair(minori.id, shinnosuke.id)], rng: &rng
            )
            var game = Round(engine: engine, lineup: lineup)
            XCTAssertEqual(game[minori.id].role, .bar)
            XCTAssertEqual(game[shinnosuke.id].role, .dot)
            XCTAssertEqual(game[third.id].role, .question)
            game.touch(third.id, shinnosuke.id)
            game.touch(minori.id, shinnosuke.id)
            assertEnded(game, third.id, .lastOne, total: 10)
            for (person, points, xp) in [(minori, 15, 40), (shinnosuke, 16, 41), (third, 10, 35)] {
                let player = game[person.id]
                XCTAssertEqual(player.startingXP, 25)
                XCTAssertEqual(player.points.total, points)
                XCTAssertEqual(player.points.timeBonus, 0)
                XCTAssertEqual(player.points.reunionBonus, 0)
                let finalXP = Scoring.xp(after: player.points, startingXP: player.startingXP)
                XCTAssertEqual(finalXP, xp)
                XCTAssertEqual(Scoring.level(for: finalXP), 2)
            }
        }
    }

    func testStartBatchEndsOnlySurvivorsWithNoPair() throws {
        let original = try round(5)
        let dots = original.ids(.dot)
        var rng = SeededGenerator()
        let game = try GameEngine(
            participants: original.lineup, kind: .realtime, startedAt: start,
            startingDepartures: Set(dots), rng: &rng
        )
        let actual = Round(engine: game, lineup: original.lineup)
        XCTAssertEqual(game.initialUpdate.remainingPlayers, 0)
        XCTAssertEqual(game.initialUpdate.notices.count, 5)
        for id in dots { assertEnded(actual, id, .left, total: 0) }
        for id in actual.ids(.bar) + actual.ids(.question) {
            assertEnded(actual, id, .noPair, total: 5)
        }
    }

    func testTimeUpWinsAtSameInstantAndRejectsSubsequentQueuedTouches() throws {
        var game = try round(2)
        let bar = game.ids(.bar)[0]
        let dot = game.ids(.dot)[0]
        let deadline = game.engine.endsAt
        let exact = game.touch(bar, dot, at: deadline)
        XCTAssertEqual(exact.remainingPlayers, 0)
        XCTAssertEqual(Array(exact.notices.suffix(2)), [
            .touchRejected(player: bar, judgmentID: 1), .touchRejected(player: dot, judgmentID: 1)
        ])
        for id in [bar, dot] { assertEnded(game, id, .timeUp, total: 5) }
        XCTAssertTrue(game.timeUp().notices.isEmpty)
        XCTAssertEqual(game.touch(bar, dot).notices.count, 2)
    }

    func testScheduleUsesJSTDeadlineAndNextMorning() {
        let evening = iso("2026-12-07T09:00:00Z")
        let slot = Schedule.next(from: evening)
        XCTAssertEqual(slot.startAt, evening)
        XCTAssertEqual(slot.deadlineAt, iso("2026-12-07T08:59:00Z"))
        let tomorrow = Schedule.next(from: evening.addingTimeInterval(0.1))
        XCTAssertEqual(tomorrow.startAt, iso("2026-12-08T00:10:00Z"))
        XCTAssertEqual(tomorrow.deadlineAt, iso("2026-12-08T00:09:00Z"))
    }

    func testLeaveConfirmedAfterLimitArrivingBeforeTimeUpEndsEveryoneByTimeUp() throws {
        for offset in [0.0, 1.0] {
            var game = try round(2)
            let bar = game.ids(.bar)[0]
            let dot = game.ids(.dot)[0]
            // 最後の丸の「抜けた」が制限時間ちょうど以降に確定し、タイマーの時間切れより先に届く。
            let update = game.leave(dot, at: game.engine.endsAt.addingTimeInterval(offset))
            XCTAssertEqual(update.notices.count, 2)
            for id in [bar, dot] {
                XCTAssertTrue(update.notices.contains(.playerEnded(player: id, reason: .timeUp)))
            }
            XCTAssertEqual(update.remainingPlayers, 0)
            XCTAssertTrue(game.timeUp().notices.isEmpty)
            for id in [bar, dot] { assertEnded(game, id, .timeUp, total: 5) }
        }
    }

    func testTimeUpBeforeLimitIsIgnored() throws {
        var game = try round(2)
        let bar = game.ids(.bar)[0]
        let dot = game.ids(.dot)[0]
        let early = game.timeUp(at: game.engine.endsAt.addingTimeInterval(-1))
        XCTAssertTrue(early.notices.isEmpty)
        XCTAssertEqual(early.remainingPlayers, 2)
        // 制限時間内の触れ合いはそのあとも判定する。
        game.touch(bar, dot, at: game.engine.endsAt.addingTimeInterval(-0.5))
        for id in [bar, dot] { XCTAssertEqual(game[id].finishReason, .completed) }
    }

    func testTimeUpBeforeLimitDoesNotBlockTheRealTimeUp() throws {
        var game = try round(2)
        game.timeUp(at: game.engine.endsAt.addingTimeInterval(-1))
        XCTAssertEqual(game.timeUp().notices.count, 2)
        for id in game.lineup.map(\.id) { assertEnded(game, id, .timeUp, total: 5) }
    }

    func testLeaveBeforeLimitStillEndsAsLeftWhenTimeUpComesLater() throws {
        var game = try round(2)
        let bar = game.ids(.bar)[0]
        let dot = game.ids(.dot)[0]
        game.leave(dot, at: game.engine.endsAt.addingTimeInterval(-0.1))
        XCTAssertTrue(game.timeUp().notices.isEmpty)
        assertEnded(game, dot, .left, total: 0)
        assertEnded(game, bar, .lastOne, total: 5)
    }

    func testDisconnectedLastDotDuringGraceEndsByTimeUp() throws {
        // §5.4の9: 最後の丸が切れて「抜けた」が未確定のあいだはプレイ中として数え、猶予中の時間切れで終わる。
        var game = try round(4)
        let bars = game.ids(.bar)
        let dots = game.ids(.dot)
        // 最後に残る丸 dots[1] は制限時間の30秒前に切れる（「抜けた」は猶予の60秒が満ちるまで確定しない）。
        let disconnectedAt = game.engine.endsAt.addingTimeInterval(-30)
        // 猶予中（15秒前）にほかの組が完成する。切れた丸もプレイ中として数え、棒と丸がそろうので終わらない。
        let completion = game.touch(bars[0], dots[0], at: game.engine.endsAt.addingTimeInterval(-15))
        XCTAssertEqual(completion.remainingPlayers, 2)
        XCTAssertFalse(completion.notices.contains { notice in
            if case .playerEnded = notice { return true }
            return false
        })
        XCTAssertNil(game[bars[1]].finishReason)
        XCTAssertNil(game[dots[1]].finishReason)
        // 猶予が満ちる前に時間切れになる。
        XCTAssertLessThan(game.engine.endsAt, disconnectedAt.addingTimeInterval(Rules.disconnectGrace))
        let update = game.timeUp()
        XCTAssertEqual(update.notices.count, 2)
        XCTAssertTrue(update.notices.contains(.playerEnded(player: bars[1], reason: .timeUp)))
        XCTAssertTrue(update.notices.contains(.playerEnded(player: dots[1], reason: .timeUp)))
        // 猶予が満ちて届いた「抜けた」は、先に確定した時間切れを変えない。
        let graceEnd = disconnectedAt.addingTimeInterval(Rules.disconnectGrace)
        XCTAssertTrue(game.leave(dots[1], at: graceEnd).notices.isEmpty)
        for id in [bars[1], dots[1]] { assertEnded(game, id, .timeUp, total: 5) }
    }

    func testRankingConflictPrefersConfirmedThenTheRecordHeldFirst() {
        let monday = iso("2026-12-06T15:00:00Z")
        let a = UUID()
        func entry(_ points: Int, _ time: Date, provisional: Bool) -> ScoreEntry {
            ScoreEntry(sessionID: "one", playerID: a, nickname: "a", points: points,
                       startedAt: time, isProvisional: provisional)
        }
        let later = monday.addingTimeInterval(60)
        let cases: [([ScoreEntry], Int)] = [
            ([entry(50, later, provisional: true), entry(10, monday, provisional: false)], 10),
            ([entry(10, monday, provisional: false), entry(50, later, provisional: true)], 10),
            // 同じ扱いどうしは先に持っていた記録を残す。点の高さや時刻では選ばない。
            ([entry(10, monday, provisional: false), entry(30, later, provisional: false)], 10),
            ([entry(30, later, provisional: false), entry(10, monday, provisional: false)], 30),
            ([entry(7, monday, provisional: true), entry(9, later, provisional: true)], 7)
        ]
        for (entries, points) in cases {
            XCTAssertEqual(Ranking.thisWeek(entries, now: monday).map(\.points), [points])
        }
    }

    func testCancellationAwardOfTwoIsNotMultiplied() {
        var rules = Rules.realtime
        rules.participationAward = 2
        let final = Scoring.finalized(
            Scoring.participationAward(rules: rules), kind: .realtime, slot: Rules.Slot(hour: 9, minute: 10)
        )
        XCTAssertEqual(final.participation, 2)
        XCTAssertEqual(final.timeBonus, 0)
        XCTAssertEqual(final.total, 2)
    }

    func testTimeBonusOnlyAtFixedJSTSlots() throws {
        // 2026-12-07（JST）の11回。9:10と18:00だけ1.5倍。
        let times = ["00:10", "00:40", "01:50", "02:20", "04:20", "04:50",
                     "06:00", "06:30", "07:40", "08:10", "09:00"]
        for utc in times {
            let startAt = iso("2026-12-07T\(utc):00Z")
            let occurrence = Schedule.next(from: startAt)
            XCTAssertEqual(occurrence.startAt, startAt)
            let slot = occurrence.slot
            let hasBonus = (slot.hour, slot.minute) == (9, 10) || (slot.hour, slot.minute) == (18, 0)
            var game = try round(2, slot: slot)
            let bar = game.ids(.bar)[0]
            game.touch(bar, game.ids(.dot)[0])
            XCTAssertEqual(game[bar].points.total, hasBonus ? 15 : 10, "\(slot.hour):\(slot.minute)")
        }
        XCTAssertTrue(Rules.Slot(hour: 9, minute: 10).hasTimeBonus)
        XCTAssertTrue(Rules.Slot(hour: 18, minute: 0).hasTimeBonus)
        XCTAssertFalse(Rules.Slot(hour: 9, minute: 40).hasTimeBonus)
    }

    func testPracticeDemoCastsEightPlayersWithoutScriptedNames() throws {
        var rng = SeededGenerator()
        let lineup = (1...Rules.maximumPracticePlayers).map { Participant(nickname: "player-\($0)") }
        let game = try GameEngine(participants: lineup, kind: .manual, startedAt: start,
                                  isDemo: true, scriptedDemo: false, rng: &rng)
        XCTAssertTrue(game.isDemo)
        XCTAssertEqual(game.players.values.filter { $0.role == .bar }.count, 4)
        XCTAssertEqual(game.players.values.filter { $0.role == .dot }.count, 4)
        XCTAssertTrue(game.players.values.allSatisfy { $0.startingXP == Rules.demoStartXP })
        let host = try XCTUnwrap(lineup.first?.id)
        let peers = lineup.dropFirst().map(\.id)
        XCTAssertNil(QuestFlow.confirmedParticipants(host: host, candidates: peers, acknowledgements: Set(peers)))
        XCTAssertEqual(QuestFlow.confirmedParticipants(host: host, candidates: peers, acknowledgements: Set(peers),
                                                       maximumPlayers: Rules.maximumPracticePlayers)?.count, 8)
    }

    func testDemoLineupProblemsAreReportedInsteadOfCastingAsQuestion() {
        XCTAssertEqual(DemoCasting.problem(in: ["みのり", "しんのすけ", "たろう"]), nil)
        XCTAssertEqual(DemoCasting.problem(in: ["みのり", "しんのすけ"]), nil)
        XCTAssertEqual(DemoCasting.problem(in: ["みのリ", "しんのすけ", "たろう"]), .missing(name: "みのり"))
        XCTAssertEqual(DemoCasting.problem(in: ["みのり", "みのり", "しんのすけ"]), .duplicated(name: "みのり"))
        XCTAssertEqual(DemoCasting.problem(in: ["みのり", "しんのすけ", "a", "b"]), .tooManyPlayers(max: 3))
        XCTAssertEqual(DemoCasting.scriptedRole(for: "みのり"), .bar)
        XCTAssertEqual(DemoCasting.scriptedRole(for: "しんのすけ"), .dot)
        XCTAssertNil(DemoCasting.scriptedRole(for: "みのリ"))
        XCTAssertFalse(DemoLineupProblem.unscriptedNickname("みのリ").message.isEmpty)

        var rng = SeededGenerator()
        let lineup = ["みのリ", "しんのすけ", "3人目"].map { Participant(nickname: $0) }
        XCTAssertThrowsError(try GameEngine(
            participants: lineup, kind: .manual, startedAt: start, isDemo: true, rng: &rng
        )) { error in
            XCTAssertEqual(error as? GameEngine.SetupError, .invalidDemoLineup(.missing(name: "みのり")))
        }
    }

    private func iso(_ timestamp: String) -> Date {
        ISO8601DateFormatter().date(from: timestamp)!
    }
}
