import Foundation

enum BoardSyncMessage: Codable, Equatable {
    // 版 2: 削除の記録。版 3: 質問の投稿者による回答の削除（版 2 の端末は受け取っても反映しないため分ける）。
    static let version = 3

    case batch(id: UUID, records: [BoardRecord], isLast: Bool)
    case acknowledgement(UUID)
}

enum BoardSyncStatus: Equatable {
    case offline
    case pending
    case syncing
    case synced
    case failed
}

@MainActor
protocol QuestionBoardTransport: AnyObject {
    func sendQuestionBoard(_ message: BoardSyncMessage, to peer: PlayerID)
}

@MainActor
final class QuestionBoardSync {
    private struct Transfer {
        let id: UUID
        let records: [BoardRecord]
        let isLast: Bool
        var sentAt: TimeInterval
    }

    private struct Peer {
        var known: Set<UUID> = []
        var received = false
        var acknowledged = false
        var outstanding: Transfer?
        var failed = false
    }

    // 仕様外: 既存のゲーム通信と共有するため、小分けに送り、未確認分だけを再送する。
    private static let batchSize = 12
    private static let retryDelay: TimeInterval = 5

    private let store: QuestionBoardStore
    private var peers: [PlayerID: Peer] = [:]
    private var needsPump = false
    private var storageFailed = false
    private var nextPumpAt: TimeInterval = 0
    weak var transport: (any QuestionBoardTransport)?
    var onChange: (() -> Void)?
    private(set) var status = BoardSyncStatus.offline
    private(set) var rejectedRecordIDs: [UUID] = []

    init(store: QuestionBoardStore) {
        self.store = store
        updateStatus()
    }

    func connection(_ peerID: PlayerID, connected: Bool) {
        if connected {
            guard peers[peerID] == nil else { return }
            peers[peerID] = Peer()
            needsPump = true
        } else {
            peers[peerID] = nil
        }
        updateStatus()
    }

    func disconnectAll() {
        peers.removeAll()
        needsPump = false
        nextPumpAt = 0
        storageFailed = false
        updateStatus()
    }

    func recordsChanged() {
        needsPump = true
        storageFailed = false
        updateStatus()
    }

    func receive(_ message: BoardSyncMessage, from peerID: PlayerID) {
        rejectedRecordIDs = []
        guard peers[peerID] != nil else { return }
        do {
            switch message {
            case let .batch(id, records, isLast):
                guard records.count <= Self.batchSize else { return }
                var validRecords: [BoardRecord] = []
                for record in records {
                    if Self.isValid(record) {
                        validRecords.append(record)
                    } else {
                        rejectedRecordIDs.append(record.id)
                    }
                }
                let imported = try store.importRecords(validRecords)
                rejectedRecordIDs.append(contentsOf: imported.rejectedIDs)
                storageFailed = false
                peers[peerID]?.known.formUnion(records.map(\.id))
                peers[peerID]?.received = isLast
                transport?.sendQuestionBoard(.acknowledgement(id), to: peerID)
                if imported.changed { onChange?() }
            case .acknowledgement(let id):
                guard let transfer = peers[peerID]?.outstanding, transfer.id == id else { return }
                let delivered = Set(transfer.records.map(\.id))
                if !delivered.isEmpty {
                    try store.update { $0.awaitingDelivery.subtract(delivered) }
                }
                storageFailed = false
                peers[peerID]?.known.formUnion(delivered)
                peers[peerID]?.outstanding = nil
                peers[peerID]?.acknowledged = true
                peers[peerID]?.failed = false
            }
            needsPump = true
        } catch {
            storageFailed = true
            needsPump = true
        }
        updateStatus()
    }

    func tick(uptime: TimeInterval, sendingPaused: Bool = false) {
        guard !sendingPaused, let transport, !peers.isEmpty else { return }
        let retry = peers.compactMap { id, peer -> (PlayerID, Transfer)? in
            guard var transfer = peer.outstanding, uptime - transfer.sentAt >= Self.retryDelay else { return nil }
            transfer.sentAt = uptime
            return (id, transfer)
        }
        for (id, transfer) in retry {
            peers[id]?.failed = true
            peers[id]?.outstanding = transfer
            transport.sendQuestionBoard(.batch(id: transfer.id, records: transfer.records, isLast: transfer.isLast), to: id)
        }
        if needsPump, uptime >= nextPumpAt { sendOutstanding(using: transport, uptime: uptime) }
        else if !retry.isEmpty { updateStatus() }
    }

    private func sendOutstanding(using transport: any QuestionBoardTransport, uptime: TimeInterval) {
        needsPump = false
        nextPumpAt = 0
        do {
            let data = try store.load()
            storageFailed = false
            let records = data.records.values.sorted { $0.id.uuidString < $1.id.uuidString }
            for id in Array(peers.keys) {
                guard let peer = peers[id], peer.outstanding == nil else { continue }
                let pending = records.lazy.filter { !peer.known.contains($0.id) }.prefix(Self.batchSize + 1)
                let batch = Array(pending.prefix(Self.batchSize))
                guard !batch.isEmpty || !peer.acknowledged else { continue }
                let transfer = Transfer(id: UUID(), records: batch, isLast: pending.count <= Self.batchSize,
                                        sentAt: uptime)
                peers[id]?.outstanding = transfer
                transport.sendQuestionBoard(.batch(id: transfer.id, records: batch, isLast: transfer.isLast), to: id)
            }
        } catch {
            storageFailed = true
            needsPump = true
            nextPumpAt = uptime + Self.retryDelay
        }
        updateStatus()
    }

    private func updateStatus() {
        let next: BoardSyncStatus
        do {
            let pending = try !store.load().awaitingDelivery.isEmpty
            if storageFailed || peers.values.contains(where: \.failed) { next = .failed }
            else if peers.isEmpty { next = pending ? .pending : .offline }
            else if peers.values.contains(where: { $0.outstanding != nil || !$0.received || !$0.acknowledged }) {
                next = .syncing
            } else { next = pending || needsPump ? .pending : .synced }
        } catch {
            next = .failed
        }
        guard status != next else { return }
        status = next
        onChange?()
    }

    private static func isValid(_ record: BoardRecord) -> Bool {
        switch record {
        case .question(let question):
            return BoardInput.validText(question.title, maxBytes: 480)
                && BoardInput.validText(question.body, maxBytes: 12_000)
                && BoardInput.validTags(question.tags)
        case .answer(let answer):
            return BoardInput.validText(answer.body, maxBytes: 12_000)
        case .resolution:
            return true
        case .deletion(let deletion):
            // UUID decoding validates the format of both IDs.
            return deletion.id != deletion.targetID && deletion.createdAt.timeIntervalSinceReferenceDate.isFinite
        }
    }
}
