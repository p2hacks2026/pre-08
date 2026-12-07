import Foundation

enum DeliveryBuilder {
    struct Delivery: Equatable {
        let recipient: PlayerID
        let message: PeerMessage
    }

    static func build(
        sessionID: String, update: GameUpdate, engine: GameEngine, previousRemaining: Int,
        rejection: PeerMessage.RejectionReason = .inactive
    ) -> [Delivery] {
        var deliveries: [Delivery] = []
        var results: [Delivery] = []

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
                    isFinished: player.finishReason != nil
                ))))
                if player.finishReason == .completed, let result = result(for: player) {
                    results.append(delivery(id, .playerResult(result)))
                }
            case let .touchRejected(id, judgmentID):
                deliveries.append(delivery(id, .touchRejected(
                    judgmentID: String(judgmentID), reason: rejection
                )))
            case let .playerEnded(id, reason):
                guard let player = engine.players[id] else { continue }
                deliveries.append(delivery(id, .playerEnded(
                    reason: reason, pointsAdded: engine.endingPoints(for: reason), points: player.points.total
                )))
                if let result = result(for: player) {
                    results.append(delivery(id, .playerResult(result)))
                }
            }
        }
        deliveries.append(contentsOf: results)
        if update.remainingPlayers != previousRemaining {
            for id in engine.players.keys {
                deliveries.append(delivery(id, .remainingPlayers(update.remainingPlayers)))
            }
        }
        return deliveries
    }

    private static func result(for player: PlayerState) -> PeerMessage.Result? {
        guard let reason = player.finishReason else { return nil }
        return .init(role: player.role, reason: reason, breakdown: player.points,
                     total: player.points.total, partners: player.partners)
    }
}
