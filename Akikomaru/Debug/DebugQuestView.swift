#if DEBUG
import SwiftUI

@MainActor
struct DebugQuestView: View {
    @StateObject private var service = ParticipantService()
    @State private var confirmingLeave = false

    var body: some View {
        NavigationStack {
            List {
                Section("接続") {
                    TextField("ニックネーム", text: $service.nickname)
                        .disabled(service.sessionID != nil)
                        .onChange(of: service.nickname) { _ in service.publishNickname() }
                    ForEach(service.peers.values.sorted { $0.id.uuidString < $1.id.uuidString }, id: \.id) { peer in
                        Text(peer.nickname.isEmpty ? "名前未設定の端末" : peer.nickname)
                    }
                    if service.peers.isEmpty { Text("接続を待っています").foregroundStyle(.secondary) }
                    if service.isAnnouncingStart { Text("開始の予告中…").foregroundStyle(.secondary) }
                    Toggle("台本の配役で開始", isOn: $service.demo)
                        .disabled(service.sessionID != nil)
                    Button("手動開始") { service.startManually() }
                        .disabled(!service.canStart)
                }
                Section("プレイ状況") {
                    // 「？」の人にだけ開始時から「？」と出す。棒と丸の人には役を出さない（§5.3）。
                    if service.isQuestion, service.sessionID != nil {
                        Text("あなたは「？」です").font(.title2.bold())
                    }
                    LabeledContent("階", value: service.floor.map { "\($0)階" } ?? "—")
                    LabeledContent("近さ", value: proximityLabel)
                    LabeledContent("距離", value: service.distance.map { String(format: "%.2f m", $0) } ?? "—")
                    LabeledContent("ライフ", value: service.lives.map { String($0) } ?? "—")
                    LabeledContent("点", value: "\(service.points)")
                    LabeledContent("残り人数", value: "\(service.remainingPlayers)")
                    LabeledContent("残り時間", value: "\(service.secondsLeft)秒")
                    if service.isJudging { Text("判定中") }
                    if service.isPlaying {
                        Button("抜ける") { confirmingLeave = true }
                    }
                }
                if let result = service.result {
                    Section("リザルト") {
                        LabeledContent("役", value: roleLabel(result.role))
                        LabeledContent("結果", value: finishLabel(result.reason))
                        LabeledContent("合計", value: "\(result.total)点")
                        LabeledContent("XP", value: "\(result.xpBefore) → \(result.xpAfter)")
                        LabeledContent("レベル", value: "Lv\(result.levelBefore) → Lv\(result.levelAfter)")
                    }
                }
                Section("通信記録（JST）") {
                    ForEach(service.logs.reversed()) { entry in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(Self.timestamp.string(from: entry.time))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text(entry.text)
                        }
                    }
                }
            }
            .navigationTitle("実機試験")
        }
        .preferredColorScheme(.dark)
        .alert("この回から抜けますか？", isPresented: $confirmingLeave) {
            Button("抜ける", role: .destructive) { service.leave() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("終了の点は0点です。それまでに得た点は残ります。")
        }
        .onAppear { service.open() }
        .onDisappear { service.close() }
    }

    private var proximityLabel: String {
        switch service.proximity {
        case .none: return "—"
        case .near: return "近くにいます"
        case .veryNear: return "すぐ近くにいます"
        }
    }

    private func roleLabel(_ role: Role) -> String {
        switch role {
        case .bar: return "棒"
        case .dot: return "丸"
        case .question: return "？"
        }
    }

    private func finishLabel(_ reason: FinishReason) -> String {
        switch reason {
        case .completed: return "完成"
        case .cancelled: return "中止"
        case .ended(.livesOut): return "ライフ0"
        case .ended(.timeUp): return "時間切れ"
        case .ended(.lastOne): return "最後の1人"
        case .ended(.noPair): return "完成できる相手がいなくなった"
        case .ended(.left): return "抜けた"
        }
    }

    private static let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: Rules.timeZoneIdentifier)
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()
}
#endif
