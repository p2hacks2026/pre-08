import Foundation
import NearbyInteraction

@MainActor
final class QuestRanging: NSObject {
    private final class Peer {
        let session = NISession()
        var token: NIDiscoveryToken?
        var distance: Double?
        var sampledAt: TimeInterval?
        var nearSince: TimeInterval?
        var lastNear: TimeInterval?
        var heldAt: TimeInterval?

        func clearHold() {
            nearSince = nil
            lastNear = nil
            heldAt = nil
        }
    }

    private var peers: [PlayerID: Peer] = [:]
    private var lockedPartner: PlayerID?
    private var needsApart: Set<PlayerID> = []
    private var disabled: Set<PlayerID> = []
    // 親機の activePlayers に載っていない（終わった）相手。計測も触れ合いの候補も作り直さない。
    private var excluded: Set<PlayerID> = []
    private var restartAttempts: [PlayerID: Int] = [:]
    private var windowStart: TimeInterval?
    private let rules: Rules

    var onToken: ((Data, PlayerID) -> Void)?
    var onReport: ((PlayerID) -> Void)?
    // 報告した相手と一度離れたとき（または計測が切れたとき）に呼ぶ。未処理の報告の取り消しに使う。
    var onApart: ((PlayerID) -> Void)?
    var onStatus: ((Proximity, Double?) -> Void)?
    var onWarning: ((String) -> Void)?

    init(rules: Rules = .realtime) {
        self.rules = rules
    }

    func connect(_ id: PlayerID) {
        guard let peer = peer(for: id) else { return }
        sendToken(peer, to: id)
    }

    func disconnect(_ id: PlayerID) {
        let peer = peers.removeValue(forKey: id)
        peer?.session.invalidate()
        if lockedPartner == id { releaseLock(apartFrom: id) }
    }

    /// 終わった相手を、近さの表示・触れ合いの候補・つなぎ直したときの計測から外す。
    func exclude(_ id: PlayerID) {
        excluded.insert(id)
        needsApart.remove(id)
        disconnect(id)
    }

    func stop() {
        let oldPeers = peers
        peers.removeAll()
        oldPeers.values.forEach { $0.session.invalidate() }
        lockedPartner = nil
        needsApart.removeAll()
        disabled.removeAll()
        excluded.removeAll()
        restartAttempts.removeAll()
        windowStart = nil
        onStatus?(.none, nil)
    }

    func receiveToken(_ data: Data, from id: PlayerID) {
        guard let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NIDiscoveryToken.self, from: data),
              let peer = peer(for: id), peer.token != token else { return }
        peer.token = token
        peer.distance = nil
        peer.clearHold()
        run(peer)
        // 先に回を開始した端末の初回トークンが届いていない場合も交換が成立する。
        sendToken(peer, to: id)
    }

    func tick(at now: TimeInterval, canReport: Bool) {
        if let partner = lockedPartner, let peer = peers[partner],
           peer.sampledAt.map({ now - $0 > rules.touchGrace }) ?? true {
            peer.clearHold()
            releaseLock(apartFrom: partner)
            needsApart.remove(partner)
        }
        var nearest: Double?
        for peer in peers.values {
            if let distance = peer.distance, let sampledAt = peer.sampledAt, now - sampledAt <= rules.touchGrace {
                nearest = min(nearest ?? distance, distance)
            }
            if let last = peer.lastNear, now - last > rules.touchGrace { peer.clearHold() }
        }

        let stage: Proximity
        if let nearest, nearest <= rules.veryNearDistance {
            stage = .veryNear
        } else if let nearest, nearest <= rules.nearDistance {
            stage = .near
        } else {
            stage = .none
        }
        onStatus?(stage, nearest)

        guard canReport, lockedPartner == nil else { return }
        let held = peers.filter { $0.value.heldAt != nil }
        guard let firstHeld = held.values.compactMap(\.heldAt).min() else {
            windowStart = nil
            return
        }
        let start = windowStart.flatMap { firstHeld <= $0 + rules.judgmentDelay ? $0 : nil } ?? firstHeld
        windowStart = start
        let deadline = start + rules.judgmentDelay
        guard now >= deadline else { return }

        let candidates = held.filter { _, peer in
            guard let heldAt = peer.heldAt, heldAt <= deadline, let distance = peer.distance,
                  distance <= rules.touchDistance, let sampled = peer.sampledAt else { return false }
            return now - sampled <= Rules.freshDistance
        }
        switch rules.partnerSelection {
        case .nearest:
            guard let chosen = candidates.min(by: { left, right in
                let a = left.value
                let b = right.value
                if a.distance != b.distance { return (a.distance ?? .infinity) < (b.distance ?? .infinity) }
                if a.nearSince != b.nearSince { return (a.nearSince ?? .infinity) < (b.nearSince ?? .infinity) }
                return left.key.uuidString < right.key.uuidString
            }) else { return }
            lockedPartner = chosen.key
            needsApart.insert(chosen.key)
            windowStart = nil
            onReport?(chosen.key)
        }
    }

    private func peer(for id: PlayerID) -> Peer? {
        guard !disabled.contains(id), !excluded.contains(id) else { return nil }
        if let peer = peers[id] { return peer }
        guard NISession.deviceCapabilities.supportsPreciseDistanceMeasurement else {
            if disabled.insert(id).inserted { onWarning?("この端末は距離計測に対応していません") }
            return nil
        }
        let peer = Peer()
        peer.session.delegate = self
        peer.session.delegateQueue = .main
        peers[id] = peer
        return peer
    }

    private func sendToken(_ peer: Peer, to id: PlayerID) {
        guard let token = peer.session.discoveryToken,
              let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) else {
            onWarning?("距離計測のトークンを作れません")
            return
        }
        onToken?(data, id)
    }

    private func run(_ peer: Peer) {
        guard let token = peer.token else { return }
        peer.session.run(NINearbyPeerConfiguration(peerToken: token))
    }

    private func id(for session: NISession) -> PlayerID? {
        peers.first { $0.value.session === session }?.key
    }

    private func releaseLock(apartFrom partner: PlayerID? = nil) {
        if let partner { onApart?(partner) }
        lockedPartner = nil
        windowStart = nil
        for (id, peer) in peers {
            peer.clearHold()
            if (peer.distance ?? 0) <= rules.touchDistance { needsApart.insert(id) }
        }
    }

    private func sample(_ distance: Double?, from id: PlayerID, peer: Peer) {
        let now = ProcessInfo.processInfo.systemUptime
        if lockedPartner == id, let previous = peer.sampledAt, now - previous > rules.touchGrace {
            releaseLock(apartFrom: id)
            needsApart.remove(id)
        }
        peer.distance = distance
        guard let distance, distance.isFinite, distance >= 0 else {
            peer.distance = nil
            return
        }
        peer.sampledAt = now
        restartAttempts[id] = nil
        if distance > rules.touchDistance {
            if lockedPartner == id {
                guard distance > rules.touchDistance + Rules.touchReleaseMargin else { return }
                releaseLock(apartFrom: id)
            }
            needsApart.remove(id)
            return
        }
        guard !needsApart.contains(id) else { return }
        if let last = peer.lastNear, now - last > rules.touchGrace { peer.clearHold() }
        if peer.nearSince == nil { peer.nearSince = now }
        peer.lastNear = now
        if peer.heldAt == nil, let start = peer.nearSince, now - start >= rules.touchHold {
            peer.heldAt = now
        }
    }
}

extension QuestRanging: NISessionDelegate {
    nonisolated func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        let samples = nearbyObjects.map { ($0.discoveryToken, $0.distance) }
        DispatchQueue.main.async { [weak self] in
            guard let self, let id = self.id(for: session), let peer = self.peers[id],
                  let sample = samples.first(where: { $0.0 == peer.token }) else { return }
            self.sample(sample.1.map { Double($0) }, from: id, peer: peer)
        }
    }

    nonisolated func session(_ session: NISession, didRemove nearbyObjects: [NINearbyObject],
                             reason: NINearbyObject.RemovalReason) {
        let tokens = nearbyObjects.map(\.discoveryToken)
        DispatchQueue.main.async { [weak self] in
            guard let self, let id = self.id(for: session), let peer = self.peers[id],
                  let token = peer.token, tokens.contains(token) else { return }
            peer.distance = nil
            peer.clearHold()
            switch reason {
            case .peerEnded:
                peer.token = nil
                if self.lockedPartner == id { self.releaseLock(apartFrom: id) }
            case .timeout:
                peer.sampledAt = nil
                if self.lockedPartner == id { self.releaseLock(apartFrom: id) }
                self.needsApart.remove(id)
                self.run(peer)
            @unknown default:
                break
            }
        }
    }

    nonisolated func sessionWasSuspended(_ session: NISession) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let id = self.id(for: session), let peer = self.peers[id] else { return }
            peer.distance = nil
            peer.clearHold()
        }
    }

    nonisolated func sessionSuspensionEnded(_ session: NISession) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let id = self.id(for: session), let peer = self.peers[id] else { return }
            self.run(peer)
        }
    }

    nonisolated func session(_ session: NISession, didInvalidateWith error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let id = self.id(for: session), let peer = self.peers[id] else { return }
            self.disconnect(id)
            let code = (error as? NIError)?.code
            let attempts = self.restartAttempts[id, default: 0] + 1
            self.restartAttempts[id] = attempts
            guard code != .userDidNotAllow, code != .unsupportedPlatform, attempts <= Rules.rangingRetries else {
                self.disabled.insert(id)
                self.onWarning?("距離計測を停止しました（\(error.localizedDescription)）")
                return
            }
            if let replacement = self.peer(for: id) {
                replacement.token = peer.token
                self.run(replacement)
                self.sendToken(replacement, to: id)
            }
        }
    }
}
