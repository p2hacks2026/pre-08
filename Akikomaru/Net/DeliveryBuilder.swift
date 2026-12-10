import Foundation

enum DeliveryBuilder {
    struct Delivery: Equatable {
        let recipient: PlayerID
        let message: PeerMessage
    }

    static func build(
        sessionID: String, update: GameUpdate, engine: GameEngine, previousRemaining: Int,
        rejection: PeerMessage.RejectionReason = .inactive, reportIDs: [PlayerID: UUID] = [:]
    ) -> [Delivery] {
        var deliveries: [Delivery] = []
        var results: [Delivery] = []

        func contacts(for player: PlayerID) -> [Contact]? {
            // 回 ID を持つ実際のクエストからだけ履歴を送る。
            guard let records = engine.contacts[player], records.first?.sessionID == sessionID else { return nil }
            return records
        }

        func delivery(_ player: PlayerID, _ body: PeerMessage.Body) -> Delivery {
            Delivery(recipient: player, message: PeerMessage(sessionID: sessionID, body: body))
        }

        for notice in update.notices {
            switch notice {
            case let .touchResolved(id, judgmentID, outcome):
                guard let player = engine.players[id] else { continue }
                deliveries.append(delivery(id, .touchResolved(.init(
                    judgmentID: judgmentID, outcome: outcome,
                    pointsAdded: engine.touchPoints(for: outcome), points: engine.touchTotal(for: player),
                    lives: player.lives,
                    isFinished: player.finishReason != nil, reportID: reportIDs[id],
                    contact: contacts(for: id)?.last.flatMap { $0.judgmentID == judgmentID ? $0 : nil }
                ))))
                if player.finishReason == .completed, let result = result(for: player, contacts: contacts(for: id)) {
                    results.append(delivery(id, .playerResult(result)))
                }
            case let .touchRejected(id, judgmentID):
                deliveries.append(delivery(id, .touchRejected(
                    judgmentID: reportIDs[id]?.uuidString ?? String(judgmentID), reason: rejection
                )))
            case let .playerEnded(id, reason):
                guard let player = engine.players[id] else { continue }
                deliveries.append(delivery(id, .playerEnded(
                    reason: reason, pointsAdded: engine.endingPoints(for: reason), points: player.points.total
                )))
                if let result = result(for: player, contacts: contacts(for: id)) {
                    results.append(delivery(id, .playerResult(result)))
                }
            }
        }
        deliveries.append(contentsOf: results)
        if update.remainingPlayers != previousRemaining {
            // 役なしのプレイ中の一覧。各端末は一覧にない相手を近さの表示と触れ合いの候補から外す。
            let active = engine.players.filter { $0.value.finishReason == nil }.map(\.key)
                .sorted { $0.uuidString < $1.uuidString }
            for id in engine.players.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
                deliveries.append(delivery(id, .remainingPlayers(update.remainingPlayers)))
                deliveries.append(delivery(id, .activePlayers(active)))
            }
        }
        return deliveries
    }

    static func result(for player: PlayerState, contacts: [Contact]? = nil) -> PeerMessage.Result? {
        guard let reason = player.finishReason else { return nil }
        let xpAfter = Scoring.xp(after: player.points, startingXP: player.startingXP)
        return .init(role: player.role, reason: reason, breakdown: player.points,
                     total: player.points.total, partners: player.partners,
                     xpBefore: player.startingXP, xpAfter: xpAfter,
                     levelBefore: Scoring.level(for: player.startingXP), levelAfter: Scoring.level(for: xpAfter),
                     contacts: contacts)
    }
}
