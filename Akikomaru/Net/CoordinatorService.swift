import Foundation

@MainActor
final class CoordinatorService {
    private struct Pending {
        let report: PeerMessage.Report
        let receivedAt: TimeInterval
    }

    let sessionID = UUID().uuidString
    private let host: PlayerID
    private let participants: [Participant]
    private var engine: GameEngine
    private var pending: [PlayerID: Pending] = [:]
    private var seenReports: Set<UUID> = []
    private let send: (PeerMessage, PlayerID) -> Void

    var isRunning: Bool { engine.remainingPlayers > 0 }

    init(host: PlayerID, participants: [Participant], demo: Bool,
         send: @escaping (PeerMessage, PlayerID) -> Void) throws {
        self.host = host
        self.participants = participants
        self.send = send
        var rng = SystemRandomNumberGenerator()
        engine = try GameEngine(participants: participants, kind: .manual, startedAt: Date(),
                                isDemo: demo, reunionEnabled: false, rng: &rng)
    }

    func start() {
        // 自分宛ても参加者の受信経路を通す。
        let ordered = participants.filter { $0.id != host } + participants.filter { $0.id == host }
        let members = participants.map { PeerMessage.Member(id: $0.id, nickname: $0.nickname) }
        for participant in ordered {
            guard let player = engine.players[participant.id] else { continue }
            // 宛先ごとに組み立てる。開始XPと「？」かどうかは本人の分だけ。
            deliver(.start(.init(
                participants: members, startingXP: player.startingXP,
                secondsUntilStart: 0, duration: engine.rules.duration,
                floor: engine.floor, hasTimeBonus: false, isQuestion: player.role == .question,
                lives: player.role == .question ? nil : engine.rules.startingLives
            )), to: participant.id)
        }
        publish(engine.initialUpdate, previousRemaining: participants.count)
    }

    func receive(_ message: PeerMessage, from sender: PlayerID, at now: Date, uptime: TimeInterval) {
        guard message.sessionID == sessionID, message.rulesVersion == Rules.rulesVersion,
              engine.players[sender] != nil else { return }
        switch message.body {
        case let .touchReport(report):
            guard sender == report.player, sender != report.partner, engine.players[report.partner] != nil,
                  seenReports.insert(report.id).inserted else { return }
            tick(at: now, uptime: uptime)
            guard now < engine.endsAt else {
                reject(report, reason: .deadline)
                return
            }
            guard isActive(sender), isActive(report.partner) else {
                reject(report, reason: .inactive)
                return
            }
            // 仕様外: 1人から同時に預かる報告は1件とし、待ち時間を延長しない。
            guard pending[sender] == nil else {
                reject(report, reason: .oneSided)
                return
            }
            // 両側の報告を待つ時間を過ぎた片側の報告は tick で捨てる（touchRejected を返す）。ここでも念のため確かめる。
            if let reciprocal = pending[report.partner], reciprocal.report.partner == sender,
               uptime - reciprocal.receivedAt <= engine.rules.reportsTimeout {
                pending[report.partner] = nil
                process(.touch(reciprocal.report.player, sender, matchedAt: now))
                rejectInactivePending()
            } else {
                pending[sender] = Pending(report: report, receivedAt: uptime)
            }
        case let .touchReportCancel(reportID):
            // 相手と離れた端末からの取り消し。まだ組になっていない報告だけを捨てる。
            if pending[sender]?.report.id == reportID { pending[sender] = nil }
        case .leave:
            tick(at: now, uptime: uptime)
            process(.leave(sender, at: now))
            rejectInactivePending()
        default:
            break
        }
    }

    func tick(at now: Date, uptime: TimeInterval) {
        if now >= engine.endsAt, isRunning {
            for participant in participants where isActive(participant.id) {
                deliver(.timeUp, to: participant.id)
            }
            process(.timeUp(at: now))
            let unmatched = pending
            pending.removeAll()
            for entry in unmatched.values { reject(entry.report, reason: .deadline) }
        }
        for (id, entry) in pending where uptime - entry.receivedAt > engine.rules.reportsTimeout {
            pending[id] = nil
            reject(entry.report, reason: .oneSided)
        }
    }

    private func rejectInactivePending() {
        for (id, entry) in pending where !isActive(id) || !isActive(entry.report.partner) {
            pending[id] = nil
            reject(entry.report, reason: .inactive)
        }
    }

    private func isActive(_ id: PlayerID) -> Bool {
        guard let player = engine.players[id] else { return false }
        return player.finishReason == nil
    }

    private func reject(_ report: PeerMessage.Report, reason: PeerMessage.RejectionReason) {
        // 仕様外: 組が成立しなかった場合は判定 ID の代わりに報告 ID を返す。
        deliver(.touchRejected(judgmentID: report.id.uuidString, reason: reason), to: report.player)
    }

    private func process(_ input: GameInput) {
        // メインアクターの同期処理なので、確定した入力を1件ずつ順番に反映する。
        let previousRemaining = engine.remainingPlayers
        let update = engine.process(input)
        publish(update, previousRemaining: previousRemaining)
    }

    private func publish(_ update: GameUpdate, previousRemaining: Int) {
        for item in DeliveryBuilder.build(sessionID: sessionID, update: update, engine: engine,
                                          previousRemaining: previousRemaining) {
            send(item.message, item.recipient)
        }
    }

    private func deliver(_ body: PeerMessage.Body, to player: PlayerID) {
        send(PeerMessage(sessionID: sessionID, body: body), player)
    }
}
