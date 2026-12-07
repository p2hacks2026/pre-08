import Foundation

enum QuestFlow {
    static func candidate(_ incoming: PlayerID, replaces current: PlayerID?, committed: Bool) -> Bool {
        !committed && (current.map { incoming == $0 || HostElection.isPreferred(incoming, over: $0) } ?? true)
    }

    static func acceptsManualStart(from sender: PlayerID, yieldedTo: PlayerID?,
                                   announcingAs own: PlayerID?, committed: Bool) -> Bool {
        guard !committed else { return false }
        if let yieldedTo { return sender == yieldedTo }
        if let own { return HostElection.isPreferred(sender, over: own) }
        return true
    }

    static func cancelled(now: Date, deadline: Date, committed: Bool) -> Bool {
        !committed && now.timeIntervalSince(deadline) >= Rules.startReceiptLimit
    }

    static func acceptsAck(now: Date, deadline: Date) -> Bool {
        now.timeIntervalSince(deadline) < Rules.lineupAckWindow
    }

    static func confirmedParticipants(host: PlayerID, candidates: [PlayerID], acknowledgements: Set<PlayerID>) -> Set<PlayerID>? {
        let confirmed = Set(candidates).intersection(acknowledgements).union([host])
        return (Rules.minimumPlayers...Rules.maximumPlayers).contains(confirmed.count) ? confirmed : nil
    }

    static func expired(since: TimeInterval?, now: TimeInterval) -> Bool {
        since.map { now - $0 >= Rules.disconnectGrace } ?? false
    }

    static func roundID(slot: String, host: PlayerID) -> String {
        "\(slot)/\(host.uuidString)"
    }

    static func slotID(_ start: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Schedule.jstCalendar
        format.timeZone = Schedule.jstCalendar.timeZone
        format.dateFormat = "yyyyMMdd-HHmmss"
        return format.string(from: start)
    }

    enum Ending: Equatable {
        case ignore, deferUntilAcknowledged, completion, ended(EndReason), result
    }

    static func ending(_ incoming: FinishReason, current: FinishReason?, showingOutcome: Bool) -> Ending {
        guard current == nil else { return .ignore }
        switch incoming {
        case .completed: return .completion
        case .ended where showingOutcome: return .deferUntilAcknowledged
        case .ended(.left), .cancelled: return .result
        case let .ended(reason): return .ended(reason)
        }
    }
}
