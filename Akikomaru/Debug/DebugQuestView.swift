#if DEBUG
import SwiftUI

@MainActor
struct DebugQuestView: View {
    @Environment(\.scenePhase) private var phase
    // 保存・同期・再起動後の初回起動（F0）を実機で確かめるため、画面と同じ AppServices(.device) を使う。
    @StateObject private var services: AppServices = (try? AppServices(backend: .device))
        ?? AppServices(backend: .device, directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("Akikomaru", isDirectory: true))
    private var controller: QuestController { services.deviceController! }
    @State private var nickname = ""
    @State private var demo = false
    @State private var fastSchedule = false

    var body: some View {
        NavigationStack {
            List {
                Section("参加") {
                    TextField("ニックネーム", text: $nickname)
                    Button("名前を設定") { controller.setNickname(nickname) }
                    switch controller.state {
                    case let .home(info):
                        LabeledContent("開催（JST）", value: Self.clock.string(from: info.nextStartAt))
                        LabeledContent("締切（JST）", value: Self.clock.string(from: info.deadlineAt))
                        LabeledContent("XP", value: "\(info.xp)")
                        Button(info.isJoined ? "参加を取り消す" : "参加") {
                            if info.isJoined { controller.cancelJoin() } else { controller.join() }
                        }
                        .disabled(Date() >= info.deadlineAt || controller.service.isBusy)
                        Toggle("試験用の開催枠", isOn: $fastSchedule)
                            .onChange(of: fastSchedule) { controller.useDebugSchedule($0) }
                            .disabled(info.isJoined || controller.service.isBusy)
                        Toggle("台本の配役で手動開始", isOn: $demo)
                            .onChange(of: demo) { controller.setDemoMode($0) }
                            .disabled(info.isJoined || controller.service.isBusy)
                        Button("手動開始") { controller.startManually() }
                            .disabled(info.isJoined || controller.service.isBusy)
                    default: roundState
                    }
                }
                Section("保存と同期") {
                    Button("デモ開始（開始XP 25）") { controller.applyDemoStart() }
                    Button("ランキングを開いたことにする（同期）") { services.rankingDidOpen() }
                    LabeledContent("最終同期", value: services.lastRankingSync.map { Self.clock.string(from: $0) } ?? "—")
                    LabeledContent("同期できた端末", value: "\(services.syncedDeviceCount)台")
                    ForEach(Array(((try? services.ranking.thisWeek()) ?? []).enumerated()), id: \.offset) { item in
                        Text("\(item.element.nickname) \(item.element.points)点")
                    }
                    if let error = services.storageError { Text(error).foregroundStyle(.red) }
                }
                LinkStatus(service: controller.service)
            }
            .navigationTitle("実機試験")
        }
        .preferredColorScheme(.dark)
        .onAppear {
            // 再起動後も、保存されているデモ設定でトグルを表示する。
            demo = controller.service.demo
            controller.open()
        }
        .onDisappear { controller.close() }
        .onChange(of: phase) { phase in
            if phase == .background { controller.appDidEnterBackground() }
            if phase == .active { controller.appWillEnterForeground() }
        }
    }

    @ViewBuilder
    private var roundState: some View {
        switch controller.state {
        case .onboarding, .home: EmptyView()
        case let .joinFailed(message):
            Text(message)
            Button("閉じる") { controller.dismissResult() }
        case let .waiting(seconds, count):
            Text("開始まで \(seconds)秒（\(count)人）")
        case let .cancelled(award):
            Text("中止 · 参加賞 \(award)点")
            Button("閉じる") { controller.dismissResult() }
        case let .started(floor, isQuestion):
            Text("開始 · \(floor)階")
            if isQuestion { Text("あなたは「？」です") }
        case let .searching(info):
            search(info)
            Button("抜ける") { controller.requestLeave() }
        case .judging: Text("判定中")
        case let .outcome(outcome):
            Text(outcomeLabel(outcome))
            Button("閉じる") { controller.acknowledgeOutcome() }
        case let .confirmingLeave(info):
            search(info)
            if info.isConfirmingLeave {
                Text("確認中")
            } else {
                Button("抜ける", role: .destructive) { controller.confirmLeave() }
                Button("取り消す") { controller.cancelLeave() }
            }
        case let .ended(reason):
            Text(finishLabel(.ended(reason)))
            Button("結果を見る") { controller.acknowledgeOutcome() }
        case let .result(result):
            if result.isProvisional { Text("仮の結果") }
            LabeledContent("役", value: roleLabel(result.role))
            LabeledContent("結果", value: finishLabel(result.reason))
            LabeledContent("合計", value: "\(result.total)点")
            LabeledContent("レベル", value: "Lv\(result.levelBefore) → Lv\(result.levelAfter)")
            Button("閉じる") { controller.dismissResult() }
        }
    }

    @ViewBuilder
    private func search(_ info: SearchInfo) -> some View {
        LabeledContent("残り時間", value: "\(info.remainingSeconds)秒")
        LabeledContent("近さ", value: info.proximity.rawValue)
        if let lives = info.lives { LabeledContent("ライフ", value: String(lives)) }
        if let points = info.questionPoints { LabeledContent("？の点", value: "\(points.gained) / \(points.cap)") }
    }

    private func outcomeLabel(_ outcome: TouchOutcome) -> String {
        switch outcome {
        case .completed: return "完成"
        case .sameMark: return "失敗"
        case .touchedQuestion: return "？に触れた"
        case let .gainedAsQuestion(added, _, _): return "？の得点 +\(added)点"
        case .alreadyTouched: return "触れたことがある"
        }
    }

    private func roleLabel(_ role: Role?) -> String {
        switch role {
        case .bar?: return "棒"
        case .dot?: return "丸"
        case .question?: return "？"
        case nil: return "未確定"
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

    fileprivate static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: Rules.timeZoneIdentifier)
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}

@MainActor
private struct LinkStatus: View {
    @ObservedObject var service: ParticipantService

    var body: some View {
        Section("通信") {
            LabeledContent("自端末", value: service.playerID.uuidString)
            if let session = service.sessionID { LabeledContent("回のID", value: session) }
            ForEach(service.peers.values.sorted { HostElection.isPreferred($0.id, over: $1.id) }, id: \.id) { peer in
                Text(peer.nickname.isEmpty ? "名前未設定の端末" : peer.nickname)
            }
            if service.isAnnouncingStart { Text("開始の予告中") }
            LabeledContent("残り人数", value: String(service.remainingPlayers))
            LabeledContent("点", value: String(service.points))
            if let distance = service.distance {
                LabeledContent("距離", value: String(format: "%.2f m", distance))
            }
            ForEach(service.logs.reversed()) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    Text(DebugQuestView.clock.string(from: entry.time)).font(.caption.monospacedDigit())
                    Text(entry.text)
                }
            }
        }
    }
}
#endif
