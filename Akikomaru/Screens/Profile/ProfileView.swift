import SwiftUI

/// プロフィールのタブ。自分のプロフィール（サンプル）、レベル、各画面への入口。
struct ProfileView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ProfileHeaderCard(name: services.displayNickname, level: levelInfo?.level ?? 1, profile: FrontendSamples.myProfile)

                if let info = levelInfo {
                    VStack(alignment: .leading, spacing: 12) {
                        Figures(items: [
                            .init(label: "レベル", value: "\(info.level)"),
                            .init(label: "累計", value: "\(info.xp)", unit: "XP"),
                            .init(label: "次まで", value: "\(info.xpToNext)", unit: "XP"),
                        ])
                        ProgressBar(value: info.levelProgress)
                    }
                    .padding(20)
                    .kitCard()
                    .padding(.top, 16)
                }

                VStack(spacing: 0) {
                    link("person.text.rectangle", "プロフィール設定", .profileSettings)
                    Divider().overlay(Theme.line)
                    link("rosette", "実績と報酬", .achievements)
                    Divider().overlay(Theme.line)
                    link("clock.arrow.circlepath", "履歴とポイントの内訳", .history)
                    Divider().overlay(Theme.line)
                    link("bell", "通知と参加予約", .notifications)
                    Divider().overlay(Theme.line)
                    link("play.rectangle", "デモ設定", .demoSettings, note: services.displayDemoMode ? "オン" : nil)
                }
                .padding(.horizontal, 16)
                .kitCard()
                .padding(.top, 24)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
    }

    private var levelInfo: HomeInfo? {
        if case .home(let info) = services.quest.state { return info }
        return nil
    }

    private func link(_ icon: String, _ title: String, _ route: Route, note: String? = nil) -> some View {
        NavigationLink(value: route) {
            MenuRow(icon: icon, title: title, note: note)
        }
        .buttonStyle(.tap)
    }
}

/// S17 プロフィール設定（F12、仮実装）。サンプルの内容を表示する。保存も共有もしない。
struct ProfileSettingsView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome
    @State private var showOnRanking = true

    var body: some View {
        let p = FrontendSamples.myProfile
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        AvatarView(name: services.displayNickname, size: 80)
                        Button("アイコンを変える") { chrome.toast("プロトタイプでは変えられません") }
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Theme.accent)
                    }
                    Spacer()
                }

                DetailList(rows: [
                    .init(label: "ニックネーム", value: services.displayNickname),
                    .init(label: "学部", value: p.faculty),
                    .init(label: "学年", value: p.grade),
                    .init(label: "ひとこと", value: p.bio),
                ])
                .padding(.top, 24)

                VStack(alignment: .leading, spacing: 12) {
                    Text("共通点に使う項目").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    FlowTags(tags: p.tags, highlighted: false)
                    Text("触れ合った相手と一致すると、2人とも共通点ボーナス+5")
                        .font(.system(size: 12)).foregroundColor(Theme.sub)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitCard()
                .padding(.top, 16)

                Toggle(isOn: $showOnRanking) {
                    Text("ランキングに名前を出す").font(.system(size: 15)).foregroundColor(Theme.ink)
                }
                .tint(Theme.accent)
                .padding(16)
                .kitCard()
                .padding(.top, 16)

                Text("プロフィールはサンプルです。保存も共有もしません（仮実装）")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
                    .padding(.top, 16)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("プロフィール設定")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// S18 実績と報酬（称号など）。F12、仮実装。
struct AchievementsView: View {
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let unlocked = FrontendSamples.achievements.filter(\.unlocked).count
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(unlocked)/\(FrontendSamples.achievements.count) 達成")
                    .font(.num(14, weight: .medium)).foregroundColor(Theme.sub)

                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Array(FrontendSamples.achievements.enumerated()), id: \.element.id) { i, a in
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: a.icon)
                                .font(.system(size: 20))
                                .foregroundColor(.white)
                                .frame(width: 44, height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(a.unlocked ? AnyShapeStyle(Tile.at(i).gradient) : AnyShapeStyle(Theme.faint))
                                )
                            Text(a.title).font(.system(size: 15, weight: .bold)).foregroundColor(Theme.ink)
                            Text(a.desc).font(.system(size: 12)).foregroundColor(Theme.sub).lineLimit(2)
                            Text(a.unlocked ? "達成" : (a.progress ?? "未達成"))
                                .font(.num(12, weight: .semibold))
                                .foregroundColor(a.unlocked ? Theme.mint2 : Theme.sub)
                        }
                        .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
                        .padding(16)
                        .kitCard()
                        .opacity(a.unlocked ? 1 : 0.75)
                    }
                }
                .padding(.top, 12)

                SectionHeader(title: "ランキングの報酬").padding(.top, 32)
                VStack(spacing: 0) {
                    ForEach(Array(FrontendSamples.rewards.enumerated()), id: \.element.id) { i, r in
                        HStack(spacing: 12) {
                            Image(systemName: "crown")
                                .foregroundColor(r.owned ? Theme.sun2 : Theme.faint)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                                Text(r.condition).font(.system(size: 12)).foregroundColor(Theme.sub)
                            }
                            Spacer()
                            if r.owned { Chip(text: "獲得済み", tint: Theme.mint2) }
                        }
                        .padding(.vertical, 12)
                        if i < FrontendSamples.rewards.count - 1 { Divider().overlay(Theme.line) }
                    }
                }
                .padding(.horizontal, 16)
                .kitCard()

                Text("実績と報酬はサンプルです（仮実装）")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
                    .padding(.top, 16)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("実績と報酬")
        .navigationBarTitleDisplayMode(.inline)
    }
}
