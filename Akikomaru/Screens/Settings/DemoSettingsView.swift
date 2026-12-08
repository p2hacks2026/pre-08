import SwiftUI

/// S20 デモ設定（F10）。
/// デモのオン・オフ、名前と役の対応の確認、デモ用データの初期化（開始XP・再会履歴）、手動開始。
struct DemoSettingsView: View {
    @EnvironmentObject private var services: AppServices

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Toggle(isOn: Binding(get: { services.displayDemoMode }, set: { services.quest.setDemoMode($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("デモモード").font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                        Text("デモの点は通常プレイと分けて記録します。参加端末すべてでオンにしてください。")
                            .font(.system(size: 12)).foregroundColor(Theme.sub)
                    }
                }
                .disabled(!canChangeDemo)
                .tint(Theme.accent)
                .padding(16)
                .kitCard()

                SectionHeader(title: "名前と役の対応").padding(.top, 32)
                VStack(spacing: 0) {
                    roleRow("みのり", .bar)
                    Divider().overlay(Theme.line)
                    roleRow("しんのすけ", .dot)
                    Divider().overlay(Theme.line)
                    roleRow("3人目", .question)
                }
                .padding(.horizontal, 16)
                .kitCard()
                Text("あなた: \(services.displayNickname)・採点は通常の回（1.5倍なし）")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
                    .padding(.top, 8)

                SectionHeader(title: "デモ用データ").padding(.top, 32)
                PrimaryButton(title: "開始XP 25を適用・再会履歴を空にする", systemImage: "arrow.counterclockwise", variant: .secondary) {
                    services.quest.applyDemoStart()
                }
                .disabled(!services.displayDemoMode || !canChangeDemo)

                SectionHeader(title: "手動開始").padding(.top, 32)
                Text("時刻を待たずに、いまつながっている参加者で始めます。2人以上が必要です（1分前の締切は使いません）。")
                    .font(.system(size: 13)).foregroundColor(Theme.sub).lineSpacing(3)
                PrimaryButton(title: services.displayDemoMode ? "台本デモを開始" : "通常プレイを手動で開始", systemImage: "play") {
                    services.quest.startManually()
                }
                .disabled(!canChangeDemo)
                .padding(.top, 12)

                if services.displayDemoMode, let controller = services.deviceController {
                    Text("任意の名前で参加でき、役は自動で決まります。2〜8台で、1台だけが開始してください。")
                        .font(.system(size: 13)).foregroundColor(Theme.sub)
                        .padding(.top, 16)
                    PrimaryButton(title: "一般プレイのデモを開始", systemImage: "play", variant: .secondary) {
                        controller.startPracticeDemo()
                    }
                    .disabled(!canChangeDemo)
                    .padding(.top, 8)
                }

                SectionHeader(title: "台本デモの順番").padding(.top, 32)
                VStack(alignment: .leading, spacing: 12) {
                    step(1, "「？」の人がしんのすけに触れる")
                    step(2, "みのりとしんのすけが「！」を完成")
                    step(3, "3人目が最後の1人で終わる")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitCard()

                if let mock = services.quest as? MockQuestController {
                    MockScenarioPicker(mock: mock).padding(.top, 32)
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("デモ設定")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var canChangeDemo: Bool {
        guard case let .home(info) = services.quest.state else { return false }
        return !info.isJoined && services.deviceController?.service.isBusy != true
    }

    private func roleRow(_ name: String, _ role: Role) -> some View {
        HStack(spacing: 12) {
            AvatarView(name: name, size: 36)
            Text(name).font(.system(size: 15)).foregroundColor(Theme.ink)
            Spacer()
            RoleMark(role: role, size: 32)
            Text(role.label).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink).frame(width: 24)
        }
        .padding(.vertical, 10)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(n)").font(.num(14, weight: .bold)).foregroundColor(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Theme.accentGradient))
            Text(text).font(.system(size: 14)).foregroundColor(Theme.ink)
        }
    }
}

/// Mockの台本を選ぶ（本物の QuestController では出ない）
private struct MockScenarioPicker: View {
    @ObservedObject var mock: MockQuestController

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "画面の確認（Mock）")
            Text("通信なしで画面の流れを確かめるための台本です。選んでから「手動で開始する」かホームの「参加する」を押してください。")
                .font(.system(size: 13)).foregroundColor(Theme.sub).lineSpacing(3)
                .padding(.bottom, 12)
            VStack(spacing: 0) {
                ForEach(Array(MockQuestController.Script.allCases.enumerated()), id: \.element) { i, s in
                    Button { mock.selectScript(s) } label: {
                        HStack {
                            Text(s.label).font(.system(size: 15)).foregroundColor(Theme.ink)
                            Spacer()
                            if mock.script == s {
                                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundColor(Theme.accent)
                            }
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.tap)
                    if i < MockQuestController.Script.allCases.count - 1 { Divider().overlay(Theme.line) }
                }
            }
            .padding(.horizontal, 16)
            .kitCard()
        }
    }
}
