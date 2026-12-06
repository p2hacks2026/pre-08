import Combine
import Foundation
import MultipeerConnectivity
import NearbyInteraction
import UIKit

// タッチ判定の検証ロジック本体。
// 流れ:
//  1. Multipeer Connectivity（MPC）で近くのiPhoneと接続する
//  2. 相手ごとに NISession を作り、自分の NIDiscoveryToken を相手へ送る
//  3. 相手のトークンを受け取ったら NINearbyPeerConfiguration で計測を始める
//  4. しきい値以下の値が続き、保持時間に達したら「保持達成」
//     （しきい値を超えた値や計測の途切れは「猶予」以内なら続いているとみなす）
//  5. 保持達成の相手が出たら「判定の待ち時間」だけ他の候補を待ち、選び方のルールで1台に決める
//  6. 判定した相手がしきい値＋10cm以上離れるまで、次の判定はしない
//
// 時間の計算には端末の起動からの秒数（systemUptime）を使い、時計の変更の影響を受けないようにしている。
// 画面に関わる状態はすべてメインスレッド（@MainActor）で扱う。

enum PickRule: String, CaseIterable, Identifiable {
    case nearest = "いちばん近い"
    case earliest = "先に近づいた"
    var id: String { rawValue }
}

struct PeerInfo: Identifiable {
    let id: String                    // 相手のキー（名前#乱数。起動ごとに変わるので同名でも混ざらない）
    var mcState = "未接続"             // MPCの状態
    var niState = "待機"               // Nearby Interactionの状態
    var distance: Float?              // 最新の距離（m）。nilは計測できていない
    var lastValid: TimeInterval?      // 最後に距離の値が取れた時刻
    var gapHadNil = false             // 今の途切れの間にnilの通知が来たか
    var nilLogged = false
    var nearSince: TimeInterval?      // 近い状態が始まった時刻（nilなら近くない）
    var lastNear: TimeInterval?       // 最後にしきい値以下の値が取れた時刻
    var lastNearDistance: Float?      // 最後のしきい値以下の値
    var heldAt: TimeInterval?         // 保持時間に達した時刻
    var farLogged = false
    var needsApart = false            // 判定ロック解除のあと、一度離れるまで保持を始めない
}

struct LogEntry: Identifiable {
    let id = UUID()
    let device: String                // 記録した時点の自分のキー
    let time: Date
    let elapsed: Double
    let label: String
    let event: String
    let peer: String
    let distance: Float?
    let detail: String
}

@MainActor
final class TouchTester: NSObject, ObservableObject {

    // MARK: 設定（画面のスライダーなどから変更）
    @Published var threshold: Double = 0.20      // 距離のしきい値（m）
    @Published var holdSeconds: Double = 1.0     // 近い状態を続ける時間（秒）
    @Published var graceSeconds: Double = 0.5    // 途切れ・しきい値超えを許す時間（秒）
    @Published var windowSeconds: Double = 0.5   // 最初の候補が出てから他の候補を待つ時間（秒）
    @Published var pickRule: PickRule = .nearest
    @Published var recordDistance = true         // 距離を0.2秒ごとにログへ記録する
    @Published var trialLabel = ""               // 試行ラベル（例: T1-1）
    @Published var myName: String

    // MARK: 状態（画面に表示）
    @Published private(set) var peers: [String: PeerInfo] = [:]
    @Published private(set) var entries: [LogEntry] = []
    @Published private(set) var lastJudgement = "まだ判定なし"
    @Published private(set) var isRunning = false
    @Published private(set) var myKey = ""
    @Published private(set) var lockedPartner: String?

    // 端末がUWBの精密な距離計測に対応しているか
    let isSupported: Bool = NISession.deviceCapabilities.supportsPreciseDistanceMeasurement

    // 判定した相手がこの距離（しきい値＋10cm）より離れたら、次の判定を受け付ける
    private let releaseMargin = 0.10
    // 相互一致とみなす、両端末の判定の時間差（秒）
    private let mutualWindow: TimeInterval = 5

    // MARK: 内部
    // Bonjourのサービス名。15文字以内・英小文字/数字/ハイフン。
    // Info.plist の NSBonjourServices に _nitouchtest._tcp と _nitouchtest._udp を入れる。
    private let serviceType = "nitouchtest"
    private var mcSession: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var mcPeers: [String: MCPeerID] = [:]          // 接続中の相手
    private var foundPeers: [String: MCPeerID] = [:]       // 見つけている相手
    private var inviting: Set<String> = []                 // 招待中の相手
    private var niSessions: [String: NISession] = [:]      // 相手ごとのNISession
    private var peerTokens: [String: NIDiscoveryToken] = [:]
    private var invalidateCount: [String: Int] = [:]       // 値が取れたら0に戻す
    private var noRetry: Set<String> = []                  // 権限拒否・非対応で作り直さない相手
    private var lastDistanceLog: [String: TimeInterval] = [:]
    private var windowStart: TimeInterval?
    private var pendingLogged = false
    private var myLastJudge: (target: String, time: TimeInterval)?
    private var remoteJudges: [String: (target: String, time: TimeInterval)] = [:]
    private var tickTask: Task<Void, Never>?
    private var startUptime: TimeInterval = 0

    private enum MsgType: UInt8 {
        case token = 1          // 自分のトークン
        case judge = 2          // 自分の判定（相手のキー）
        case tokenRequest = 3   // トークンを送り直してほしい
    }

    override init() {
        if let saved = UserDefaults.standard.string(forKey: "myName"), !saved.isEmpty {
            myName = saved
        } else {
            myName = "iPhone"
        }
        super.init()
    }

    private func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: 開始・停止

    func start() {
        guard !isRunning else { return }
        var name = myName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = "iPhone" }
        // MCPeerIDの名前はUTF-8で63バイトまで。乱数を付けるので30バイトに収める
        while name.utf8.count > 30 { name.removeLast() }
        myName = name
        UserDefaults.standard.set(name, forKey: "myName")

        let key = name + "#" + String(format: "%04X", Int.random(in: 0...0xFFFF))
        myKey = key
        startUptime = now()

        let pid = MCPeerID(displayName: key)
        let session = MCSession(peer: pid, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        mcSession = session

        let adv = MCNearbyServiceAdvertiser(peer: pid, discoveryInfo: nil, serviceType: serviceType)
        adv.delegate = self
        adv.startAdvertisingPeer()
        advertiser = adv

        let br = MCNearbyServiceBrowser(peer: pid, serviceType: serviceType)
        br.delegate = self
        br.startBrowsingForPeers()
        browser = br

        // 0.1秒ごとに tick() を呼ぶ（メインスレッドで動く）
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 100_000_000)
                } catch {
                    return   // 停止でキャンセルされたら、すぐ終わる
                }
                guard let self = self, self.isRunning else { return }
                self.tick()
            }
        }
        isRunning = true
        UIApplication.shared.isIdleTimerDisabled = true   // 画面が消えると計測が止まるため
        addLog("開始", detail: "自分=\(key) UWB対応=\(isSupported ? "はい" : "いいえ") \(settingsText())")
    }

    func stop() {
        guard isRunning else { return }
        tickTask?.cancel()
        tickTask = nil
        let sessions = Array(niSessions.values)
        niSessions.removeAll()               // 先に外すので、停止後に届いた通知は無視される
        for s in sessions { s.invalidate() }
        peerTokens.removeAll()
        invalidateCount.removeAll()
        noRetry.removeAll()
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        mcSession?.disconnect()
        advertiser = nil
        browser = nil
        mcSession = nil
        mcPeers.removeAll()
        foundPeers.removeAll()
        inviting.removeAll()
        peers.removeAll()
        lastDistanceLog.removeAll()
        lockedPartner = nil
        windowStart = nil
        myLastJudge = nil
        remoteJudges.removeAll()
        isRunning = false
        UIApplication.shared.isIdleTimerDisabled = false
        addLog("停止")
    }

    // 試行の区切りをログに残す（設定値も一緒に記録）。前の判定表示も消す
    func markTrial() {
        lastJudgement = "まだ判定なし（\(trialLabel)）"
        addLog("試行マーク", detail: settingsText())
    }

    // スライダーを離したときに呼ぶ
    func settingsChanged() {
        addLog("設定変更", detail: settingsText())
    }

    // 判定のロックを手動で外す（相手が見えなくなってロックが外れないとき用）
    func resetJudgement() {
        releaseLock(reason: "手動")
    }

    func clearLog() {
        entries.removeAll()
        lastJudgement = "まだ判定なし"
    }

    // MARK: Nearby Interaction

    private func niSession(for key: String) -> NISession {
        if let s = niSessions[key] { return s }
        let s = NISession()
        s.delegate = self
        s.delegateQueue = DispatchQueue.main
        niSessions[key] = s
        return s
    }

    private func key(of session: NISession) -> String? {
        niSessions.first(where: { $0.value === session })?.key
    }

    @discardableResult
    private func sendMyToken(to key: String, retry: Bool = true) -> Bool {
        guard let peer = mcPeers[key] else {
            addLog("トークン送信保留", peer: key, detail: "MPC未接続。再接続したら送る")
            return false
        }
        guard let token = niSession(for: key).discoveryToken else {
            addLog("エラー", peer: key, detail: "自分のトークンが作れない（UWB非対応の可能性）")
            return false
        }
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) else {
            addLog("エラー", peer: key, detail: "トークンの変換に失敗")
            return false
        }
        if send(.token, data, to: [peer]) {
            addLog("トークン送信", peer: key)
            return true
        }
        // 失敗したら1秒後に1回だけ送り直す
        if retry {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self = self, self.isRunning else { return }
                self.sendMyToken(to: key, retry: false)
            }
        }
        return false
    }

    private func requestToken(from key: String) {
        guard let peer = mcPeers[key] else { return }
        if send(.tokenRequest, Data(), to: [peer]) {
            addLog("トークン要求", peer: key)
        }
    }

    private func runNI(for key: String) {
        guard !noRetry.contains(key) else { return }
        guard let token = peerTokens[key] else {
            addLog("計測待ち", peer: key, detail: "相手のトークンがまだない")
            return
        }
        let config = NINearbyPeerConfiguration(peerToken: token)
        niSession(for: key).run(config)
        updatePeer(key) { $0.niState = "計測中" }
        addLog("計測開始", peer: key)
    }

    // 距離の値を受け取ったときの処理（判定の中心）
    private func handleSample(_ key: String, _ distance: Float?) {
        let t = now()
        var p = peers[key] ?? PeerInfo(id: key)
        p.distance = distance

        guard let d = distance else {
            p.gapHadNil = true
            if !p.nilLogged {
                p.nilLogged = true
                addLog("距離nil", peer: key)
            }
            peers[key] = p
            return
        }

        // 途切れからの復帰（0.3秒以上値が取れなかった場合）
        if let lv = p.lastValid, t - lv > 0.3 {
            addLog("途切れ復帰", peer: key, distance: d,
                   detail: "有効な値なし\(f2(t - lv))秒（nil通知\(p.gapHadNil ? "あり" : "なし")）")
        }
        p.lastValid = t
        p.gapHadNil = false
        p.nilLogged = false
        invalidateCount[key] = 0

        var shouldRelease = false
        if Double(d) <= threshold && p.needsApart {
            // 判定ロック解除のあと、まだ一度も離れていない相手は保持を始めない
        } else if Double(d) <= threshold {
            // タイマーより先に次の値が届いた場合も、猶予を超えていたら保持をやり直す
            if p.nearSince != nil, let ln = p.lastNear, t - ln > graceSeconds {
                addLog("保持やり直し", peer: key, distance: d,
                       detail: "しきい値以下の値が\(f2(t - ln))秒なかった 猶予=\(f2(graceSeconds))秒")
                p.nearSince = nil
                p.heldAt = nil
            }
            if p.nearSince == nil {
                p.nearSince = t
                addLog("近い開始", peer: key, distance: d)
            }
            p.lastNear = t
            p.lastNearDistance = d
            p.farLogged = false
            // 保持達成は、しきい値以下の値が実際に届いた時点でだけ決める（途切れ中は判定しない）
            if p.heldAt == nil, let s = p.nearSince, t - s >= holdSeconds {
                p.heldAt = t
                addLog("保持達成", peer: key, distance: d, detail: "近い状態\(f2(t - s))秒")
            }
        } else {
            if p.needsApart {
                p.needsApart = false
                addLog("離れた確認", peer: key, distance: d, detail: "次から保持を数えられる")
            }
            if p.nearSince != nil && !p.farLogged {
                p.farLogged = true
                addLog("しきい値超え", peer: key, distance: d, detail: "猶予内に戻れば保持を続ける")
            }
            if key == lockedPartner && Double(d) > threshold + releaseMargin {
                shouldRelease = true
            }
        }

        if recordDistance {
            let last = lastDistanceLog[key] ?? -1
            if t - last >= 0.2 {
                lastDistanceLog[key] = t
                addLog("距離", peer: key, distance: d)
            }
        }
        peers[key] = p

        if shouldRelease {
            releaseLock(reason: "\(key)が\(dText(d))m離れた")
        }
    }

    // 0.1秒ごとに呼ばれる。猶予切れの解除と判定を行う。
    private func tick() {
        let t = now()

        // 1) しきい値以下の値が猶予を超えて来ない相手は「近い状態」を解除
        for (key, p) in peers {
            guard p.nearSince != nil, let ln = p.lastNear, t - ln > graceSeconds else { continue }
            var q = p
            q.nearSince = nil
            q.lastNear = nil
            q.heldAt = nil
            peers[key] = q
            let farValuesCame = (p.lastValid ?? 0) > ln
            let why = farValuesCame ? "離れた（しきい値を超えた値が続いた）" : "途切れ（有効な値が来ない）"
            addLog("近い解除", peer: key, distance: p.distance,
                   detail: "\(why) \(f2(t - ln))秒 猶予=\(f2(graceSeconds))秒")
        }

        // 2) 判定済みなら、相手が離れるまで次の判定をしない
        guard lockedPartner == nil else { return }

        // 3) 保持達成していて、まだ近い状態の相手が候補
        let held = peers.values.filter { $0.heldAt != nil && $0.nearSince != nil }
        guard !held.isEmpty else {
            windowStart = nil
            pendingLogged = false
            return
        }
        // 待ち時間は、最初の相手が保持達成した時刻から数える
        if windowStart == nil {
            windowStart = held.compactMap { $0.heldAt }.min() ?? t
            if windowSeconds > 0 {
                addLog("待ち時間開始", detail: "最初の候補=\(held.map { $0.id }.joined(separator: ", ")) 待ち=\(f2(windowSeconds))秒")
            }
        }
        guard let ws = windowStart, t - ws >= windowSeconds else { return }

        // 4) 締切（最初の保持達成＋待ち時間）までに保持達成し、
        //    最新の値が「0.3秒以内に届いたしきい値以下の値」である相手だけで決める。
        //    途切れ中・しきい値超え中の相手は、値が戻るまで確定を保留する（猶予を超えたら tick の 1) で外れる）
        let deadline = ws + windowSeconds
        let ready = held.filter { p in
            guard let h = p.heldAt, h <= deadline,
                  let ln = p.lastNear, let lv = p.lastValid,
                  p.distance != nil else { return false }
            return lv <= ln && t - ln <= 0.3
        }
        guard !ready.isEmpty else {
            if !pendingLogged {
                pendingLogged = true
                addLog("確定保留", detail: "候補の最新の値が近くない、または途切れている")
            }
            return
        }
        pendingLogged = false
        decide(ready, at: t)
    }

    private func decide(_ candidates: [PeerInfo], at t: TimeInterval) {
        let big = Double(Float.greatestFiniteMagnitude)
        let sorted = candidates.sorted { a, b in
            let da = a.lastNearDistance.map { Double($0) } ?? big
            let db = b.lastNearDistance.map { Double($0) } ?? big
            let sa = a.nearSince ?? big
            let sb = b.nearSince ?? big
            switch pickRule {
            case .nearest:
                if da != db { return da < db }
                if sa != sb { return sa < sb }
            case .earliest:
                if sa != sb { return sa < sb }
                if da != db { return da < db }
            }
            return a.id < b.id
        }
        let chosen = sorted[0]

        let candText = sorted.map {
            "\($0.id)(\(dText($0.lastNearDistance))m,近い\(f2(t - ($0.nearSince ?? t)))秒)"
        }.joined(separator: " / ")
        let waiting = peers.values.filter { $0.nearSince != nil && $0.heldAt == nil }
        let waitText = waiting.isEmpty ? "なし" : waiting.map { "\($0.id)(\(dText($0.lastNearDistance))m)" }.joined(separator: " / ")

        lockedPartner = chosen.id
        windowStart = nil
        addLog("判定", peer: chosen.id, distance: chosen.lastNearDistance,
               detail: "候補\(sorted.count)台: \(candText) | 保持未達: \(waitText) | \(settingsText())")

        if sorted.count >= 2, let d0 = sorted[0].lastNearDistance, let d1 = sorted[1].lastNearDistance, abs(d1 - d0) < 0.05 {
            addLog("注意", peer: chosen.id, detail: "1位と2位の距離差が5cm未満（取り違えの可能性）")
        }

        lastJudgement = "！ 相手: \(chosen.id)（\(dText(chosen.lastNearDistance))m、候補\(sorted.count)台）"
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        // 他の端末にも判定を知らせる（相互に選び合えたかをログで確かめるため）
        myLastJudge = (chosen.id, t)
        if let data = chosen.id.data(using: .utf8) {
            send(.judge, data, to: Array(mcPeers.values))
        }
        if let r = remoteJudges[chosen.id], t - r.time < mutualWindow {
            checkMutual(remote: chosen.id, target: r.target, at: t)
        }
    }

    // 相手の判定と自分の判定を比べる
    private func checkMutual(remote key: String, target: String, at t: TimeInterval) {
        guard let mine = myLastJudge, t - mine.time < mutualWindow else { return }
        if mine.target == key && target == myKey {
            addLog("相互一致", peer: key, detail: "自分→\(key)、\(key)→自分")
        } else if mine.target == key || target == myKey {
            addLog("食い違い", peer: key, detail: "自分→\(mine.target)、\(key)→\(target)")
        }
    }

    private func releaseLock(reason: String) {
        guard lockedPartner != nil else { return }
        lockedPartner = nil
        windowStart = nil
        // 次の判定は、全員が一度離れて近づき直してからにする
        // （今しきい値より遠いと分かっている相手以外は、離れた値が届くまで保持を始めない）
        for key in Array(peers.keys) {
            peers[key]?.nearSince = nil
            peers[key]?.lastNear = nil
            peers[key]?.heldAt = nil
            let isFar = peers[key]?.distance.map { Double($0) > threshold } ?? false
            peers[key]?.needsApart = !isFar
        }
        addLog("判定ロック解除", detail: reason)
    }

    // MARK: 受信したデータの処理

    private func handleMessage(_ data: Data, from key: String) {
        guard let first = data.first else { return }
        let payload = Data(data.dropFirst())
        switch MsgType(rawValue: first) {
        case .token:
            do {
                guard let token = try NSKeyedUnarchiver.unarchivedObject(ofClass: NIDiscoveryToken.self, from: payload) else {
                    addLog("エラー", peer: key, detail: "相手のトークンが空")
                    return
                }
                peerTokens[key] = token
                addLog("トークン受信", peer: key)
                runNI(for: key)
            } catch {
                addLog("エラー", peer: key, detail: "トークンの読み込みに失敗: \(error.localizedDescription)")
            }
        case .tokenRequest:
            addLog("トークン要求受信", peer: key)
            sendMyToken(to: key)
        case .judge:
            let target = String(data: payload, encoding: .utf8) ?? "?"
            let t = now()
            remoteJudges[key] = (target, t)
            addLog("相手の判定", peer: key, detail: "\(key)→\(target)")
            checkMutual(remote: key, target: target, at: t)
        case .none:
            addLog("不明なデータ", peer: key)
        }
    }

    // MARK: 接続の管理

    private func tryInvite(_ key: String) {
        guard isRunning, let session = mcSession, let browser = browser,
              let peer = foundPeers[key], mcPeers[key] == nil, !inviting.contains(key) else { return }
        // 両方から招待し合わないよう、キーが辞書順で小さい方だけが招待する
        guard myKey < key else { return }
        inviting.insert(key)
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 10)
        addLog("招待送信", peer: key)
    }

    private func handleStateChange(_ key: String, _ peerID: MCPeerID, _ state: MCSessionState) {
        switch state {
        case .connected:
            inviting.remove(key)
            mcPeers[key] = peerID
            updatePeer(key) { $0.mcState = "接続" }
            addLog("MPC接続", peer: key)
            sendMyToken(to: key)
        case .connecting:
            updatePeer(key) { $0.mcState = "接続中" }
            addLog("MPC接続中", peer: key)
        case .notConnected:
            inviting.remove(key)
            mcPeers[key] = nil
            updatePeer(key) { $0.mcState = "切断" }
            addLog("MPC切断", peer: key, detail: "距離の計測は続く場合がある。2秒後に再招待を試す")
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self?.tryInvite(key)
            }
        @unknown default:
            break
        }
    }

    // MARK: NIのイベント処理

    private func onNIUpdate(_ session: NISession, _ items: [(NIDiscoveryToken, Float?)]) {
        guard let key = key(of: session), let token = peerTokens[key] else { return }
        // 今の相手トークンに一致する値だけを使う
        guard let item = items.first(where: { $0.0 == token }) else { return }
        handleSample(key, item.1)
    }

    private func onNIRemove(_ session: NISession, _ tokens: [NIDiscoveryToken], _ reason: NINearbyObject.RemovalReason) {
        guard let key = key(of: session), let token = peerTokens[key], tokens.contains(token) else { return }
        handleSample(key, nil)
        switch reason {
        case .peerEnded:
            // 相手のセッションが終わったので、そのトークンはもう使えない。新しいトークンを待つ
            peerTokens[key] = nil
            updatePeer(key) { $0.niState = "相手が終了" }
            addLog("NI相手終了", peer: key, detail: "相手の新しいトークンを待つ")
            requestToken(from: key)
        case .timeout:
            // Apple公式サンプルと同じく、同じ設定で計測をやり直す。相手が作り直していた場合に備えてトークンも求める
            updatePeer(key) { $0.niState = "見失い" }
            addLog("NIタイムアウト", peer: key, detail: "同じ設定でやり直し、トークンも要求")
            runNI(for: key)
            requestToken(from: key)
        @unknown default:
            addLog("NI相手消失", peer: key, detail: "不明な理由")
        }
    }

    private func onNISuspended(_ session: NISession) {
        guard let key = key(of: session) else { return }
        updatePeer(key) { $0.niState = "一時停止" }
        addLog("NI一時停止", peer: key, detail: "アプリが裏に回った等")
    }

    private func onNISuspensionEnded(_ session: NISession) {
        guard let key = key(of: session) else { return }
        addLog("NI一時停止終了", peer: key)
        runNI(for: key)
    }

    private func onNIInvalidated(_ session: NISession, _ error: Error) {
        guard let key = key(of: session) else { return }
        niSessions[key] = nil
        updatePeer(key) {
            $0.niState = "無効"
            $0.distance = nil
        }
        addLog("NI無効", peer: key, detail: error.localizedDescription)

        // 権限の拒否や非対応の端末では作り直さない
        if let niError = error as? NIError,
           niError.code == .userDidNotAllow || niError.code == .unsupportedPlatform {
            noRetry.insert(key)
            updatePeer(key) { $0.niState = "許可なし/非対応" }
            addLog("NI停止", peer: key, detail: "許可がない、または非対応のため作り直さない")
            return
        }

        // 値が取れないまま無効が続く場合は3回で諦める（値が取れたら回数は0に戻る）
        let count = (invalidateCount[key] ?? 0) + 1
        invalidateCount[key] = count
        guard count <= 3 else {
            addLog("NI停止", peer: key, detail: "作り直しが3回続いたので止める。停止→開始でやり直す")
            return
        }
        addLog("NI作り直し", peer: key, detail: "\(count)回目")
        sendMyToken(to: key)    // 新しいセッションのトークンを相手へ送る
        requestToken(from: key) // 相手の今のトークンも送ってもらう
        runNI(for: key)         // 手元の相手トークンで先に始める（新しいものが届いたら入れ替わる）
    }

    // MARK: 送信・ログ

    @discardableResult
    private func send(_ type: MsgType, _ payload: Data, to targets: [MCPeerID]) -> Bool {
        guard let session = mcSession, !targets.isEmpty else { return false }
        var data = Data([type.rawValue])
        data.append(payload)
        do {
            try session.send(data, toPeers: targets, with: .reliable)
            return true
        } catch {
            addLog("送信エラー", detail: error.localizedDescription)
            return false
        }
    }

    private func updatePeer(_ key: String, _ change: (inout PeerInfo) -> Void) {
        var p = peers[key] ?? PeerInfo(id: key)
        change(&p)
        peers[key] = p
    }

    func addLog(_ event: String, peer: String = "", distance: Float? = nil, detail: String = "") {
        entries.append(LogEntry(device: myKey.isEmpty ? myName : myKey,
                                time: Date(),
                                elapsed: now() - startUptime,
                                label: trialLabel,
                                event: event,
                                peer: peer,
                                distance: distance,
                                detail: detail))
    }

    private func settingsText() -> String {
        "しきい値=\(f2(threshold))m 保持=\(f2(holdSeconds))秒 猶予=\(f2(graceSeconds))秒 待ち=\(f2(windowSeconds))秒 ルール=\(pickRule.rawValue)"
    }

    func dText(_ d: Float?) -> String {
        guard let d = d else { return "-" }
        return String(format: "%.2f", d)
    }

    func f2(_ v: Double) -> String {
        String(format: "%.2f", v)
    }

    // CSVの文字列を作る（Excel/スプレッドシートで開ける）
    func csvText() -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        var lines = ["device,time,elapsed_s,label,event,peer,distance_m,detail"]
        for e in entries {
            let cols = [e.device,
                        df.string(from: e.time),
                        String(format: "%.3f", e.elapsed),
                        e.label,
                        e.event,
                        e.peer,
                        e.distance.map { String(format: "%.3f", $0) } ?? "",
                        e.detail]
            lines.append(cols.map(csvEscape).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    private func csvEscape(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // CSVを一時ファイルに書き出してURLを返す（共有シートで送る）
    func writeCSVFile() -> URL? {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd-HHmmss"
        let safeName = myName.replacingOccurrences(of: "/", with: "_")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("touchtest-\(safeName)-\(df.string(from: Date())).csv")
        do {
            // 先頭にBOMを付けて、Excelで開いても日本語が文字化けしないようにする
            try ("\u{FEFF}" + csvText()).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            addLog("書き出しエラー", detail: error.localizedDescription)
            return nil
        }
    }
}

// MARK: - デリゲート
// MPCとNIの通知は nonisolated で受け取り、Task { @MainActor in } でメインスレッドに戻してから処理する。
// 停止後や作り直し前の古いセッションからの通知は、各処理の最初のチェックで無視される。

extension TouchTester: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            guard session === self.mcSession else { return }
            self.handleStateChange(peerID.displayName, peerID, state)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in
            guard session === self.mcSession else { return }
            self.handleMessage(data, from: peerID.displayName)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}

    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension TouchTester: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in
            guard browser === self.browser else { return }
            let key = peerID.displayName
            self.foundPeers[key] = peerID
            self.addLog("発見", peer: key)
            self.tryInvite(key)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in
            guard browser === self.browser else { return }
            self.foundPeers[peerID.displayName] = nil
            self.addLog("見失った", peer: peerID.displayName)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        let text = error.localizedDescription
        Task { @MainActor in
            self.addLog("エラー", detail: "相手を探せない: \(text)")
        }
    }
}

extension TouchTester: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        Task { @MainActor in
            guard advertiser === self.advertiser, let session = self.mcSession else {
                invitationHandler(false, nil)
                return
            }
            let key = peerID.displayName
            if self.mcPeers[key] != nil {
                self.addLog("招待を断った", peer: key, detail: "すでに接続中")
                invitationHandler(false, nil)
                return
            }
            self.addLog("招待受信", peer: key)
            invitationHandler(true, session)
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        let text = error.localizedDescription
        Task { @MainActor in
            self.addLog("エラー", detail: "自分を知らせられない: \(text)")
        }
    }
}

extension TouchTester: NISessionDelegate {
    nonisolated func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        let items = nearbyObjects.map { ($0.discoveryToken, $0.distance) }
        Task { @MainActor in
            self.onNIUpdate(session, items)
        }
    }

    nonisolated func session(_ session: NISession, didRemove nearbyObjects: [NINearbyObject], reason: NINearbyObject.RemovalReason) {
        let tokens = nearbyObjects.map { $0.discoveryToken }
        Task { @MainActor in
            self.onNIRemove(session, tokens, reason)
        }
    }

    nonisolated func sessionWasSuspended(_ session: NISession) {
        Task { @MainActor in
            self.onNISuspended(session)
        }
    }

    nonisolated func sessionSuspensionEnded(_ session: NISession) {
        Task { @MainActor in
            self.onNISuspensionEnded(session)
        }
    }

    nonisolated func session(_ session: NISession, didInvalidateWith error: Error) {
        Task { @MainActor in
            self.onNIInvalidated(session, error)
        }
    }
}
