import Foundation
import MultipeerConnectivity

@MainActor
final class PeerLink: NSObject {
    static let service = "akikomaru"

    private let identity: MCPeerID
    private let session: MCSession
    private let browser: MCNearbyServiceBrowser
    private let advertiser: MCNearbyServiceAdvertiser
    private var discovered: [MCPeerID: TimeInterval] = [:]
    private(set) var connected: [PlayerID: MCPeerID] = [:]
    private var running = false
    private var earlyHello: [MCPeerID: PeerMessage] = [:]

    var onConnection: ((PlayerID, Bool) -> Void)?
    var onMessage: ((PeerMessage, PlayerID) -> Void)?
    var onWarning: ((String) -> Void)?

    init(id: PlayerID) {
        identity = MCPeerID(displayName: id.uuidString)
        session = MCSession(peer: identity, securityIdentity: nil, encryptionPreference: .required)
        browser = MCNearbyServiceBrowser(peer: identity, serviceType: Self.service)
        advertiser = MCNearbyServiceAdvertiser(
            peer: identity, discoveryInfo: ["rules": String(Rules.rulesVersion)], serviceType: Self.service
        )
        super.init()
        session.delegate = self
        browser.delegate = self
        advertiser.delegate = self
    }

    func start() {
        guard !running else { return }
        running = true
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
    }

    func stop() {
        running = false
        browser.stopBrowsingForPeers()
        advertiser.stopAdvertisingPeer()
        session.disconnect()
        connected.removeAll()
        discovered.removeAll()
        earlyHello.removeAll()
    }

    func send(_ message: PeerMessage, to id: PlayerID) {
        guard let peer = connected[id] else { return }
        do {
            try session.send(JSONEncoder().encode(message), toPeers: [peer], with: .reliable)
        } catch {
            onWarning?("送信エラー（\(error.localizedDescription)）")
        }
    }

    func retryConnections(at now: TimeInterval) {
        guard running else { return }
        for (peer, nextAttempt) in discovered where nextAttempt <= now {
            // TouchTest と同じく、ID の小さい側だけが招待する。
            guard identity.displayName < peer.displayName,
                  let id = UUID(uuidString: peer.displayName), connected[id] == nil else { continue }
            discovered[peer] = now + Rules.invitationTimeout
            browser.invitePeer(peer, to: session, withContext: Data(String(Rules.rulesVersion).utf8), timeout: Rules.invitationTimeout)
        }
    }
}

extension PeerLink: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, let id = UUID(uuidString: peerID.displayName) else { return }
            switch state {
            case .connected:
                self.connected[id] = peerID
                self.onConnection?(id, true)
                if let hello = self.earlyHello.removeValue(forKey: peerID) {
                    self.onMessage?(hello, id)
                }
            case .notConnected:
                self.earlyHello[peerID] = nil
                if self.connected[id] == peerID {
                    self.connected[id] = nil
                    self.onConnection?(id, false)
                }
                if self.discovered[peerID] != nil {
                    self.discovered[peerID] = ProcessInfo.processInfo.systemUptime + Rules.reconnectInterval
                }
            case .connecting:
                break
            @unknown default:
                break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, let id = UUID(uuidString: peerID.displayName) else { return }
            do {
                let message = try JSONDecoder().decode(PeerMessage.self, from: data)
                guard message.rulesVersion == Rules.rulesVersion else {
                    self.onWarning?("規則の版が違う端末からの通信を拒否しました")
                    return
                }
                if self.connected[id] == peerID {
                    self.onMessage?(message, id)
                } else if case let .hello(hello) = message.body, hello.id == id {
                    self.earlyHello[peerID] = message
                }
            } catch {
                self.onWarning?("受信データを読み取れません")
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream,
                             withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String,
                             fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String,
                             fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension PeerLink: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID,
                             withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running else { return }
            guard info?["rules"] == String(Rules.rulesVersion) else {
                self.onWarning?("規則の版が違う端末を検出しました")
                return
            }
            self.discovered[peerID] = ProcessInfo.processInfo.systemUptime
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async { [weak self] in
            self?.discovered[peerID] = nil
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.onWarning?("相手を探せません（\(error.localizedDescription)）")
        }
    }
}

extension PeerLink: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, let id = UUID(uuidString: peerID.displayName),
                  peerID.displayName < self.identity.displayName, self.connected[id] == nil else {
                invitationHandler(false, nil)
                return
            }
            guard context == Data(String(Rules.rulesVersion).utf8) else {
                self.onWarning?("規則の版が違う端末からの招待を拒否しました")
                invitationHandler(false, nil)
                return
            }
            invitationHandler(true, self.session)
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.onWarning?("端末を公開できません（\(error.localizedDescription)）")
        }
    }
}
