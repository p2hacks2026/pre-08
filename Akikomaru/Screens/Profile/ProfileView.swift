import SwiftUI

/// プロフィールのタブ。自分のプロフィール、レベル、各画面への入口。
struct ProfileView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ProfileHeaderCard(name: services.displayNickname, level: levelInfo?.level ?? 1, profile: services.profileFields, showsLocalDetails: true)

                PrimaryButton(title: "プロフィールを編集する", systemImage: "pencil", variant: .secondary) {
                    chrome.push(.profileSettings)
                }
                .padding(.top, 16)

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

/// S17 プロフィール設定（F12）。
struct ProfileSettingsView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome
    @State private var fields = ProfileFields()
    @State private var tags: [String] = []
    @State private var showOnRanking = true
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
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

                DetailList(rows: [.init(label: "ニックネーム", value: services.displayNickname)])

                VStack(alignment: .leading, spacing: 8) {
                    Text("学部").font(.subheadline)
                    TextField("例: システム情報科学部", text: $fields.faculty)
                        .textFieldStyle(.roundedBorder)
                    Text("コース").font(.subheadline)
                    TextField("例: 情報デザインコース", text: $fields.course)
                        .textFieldStyle(.roundedBorder)
                    Text("学年").font(.subheadline)
                    TextField("例: 2年", text: $fields.grade)
                        .textFieldStyle(.roundedBorder)
                    Text("ひとこと（最大\(Rules.maximumProfileBioLength)文字）").font(.subheadline)
                    TextField("ひとこと", text: $fields.bio, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("共通点（\(tags.count)/\(Rules.maximumProfileTags)）").font(.subheadline)
                    if !tags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(tags.indices, id: \.self) { index in
                                    Chip(text: tags[index])
                                }
                            }
                        }
                    }
                    Button {
                        chrome.push(.commonInterests)
                    } label: {
                        Label("共通点を選ぶ", systemImage: "chevron.right")
                    }
                    .buttonStyle(.tap)
                }

                Toggle(isOn: $showOnRanking) {
                    Text("ランキングに名前を出す").font(.system(size: 15)).foregroundColor(Theme.ink)
                }
                .tint(Theme.accent)
                .padding(16)
                .kitCard()

                Text("学部・コース・学年・タグを近くの参加者に送ります。一致した項目ごとに2人に+5点が入ります。ひとことはこの端末にだけ保存します。")
                    .font(.footnote).foregroundColor(Theme.sub)

                if let error { Text(error).font(.footnote).foregroundColor(.red) }

                PrimaryButton(title: "保存", action: save)
                    .disabled(!loaded)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("プロフィール設定")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            do {
                let profile = try services.loadProfile()
                if !loaded { fields = profile }
                tags = profile.tags
                loaded = true
                error = nil
            } catch {
                self.error = "プロフィールを読み込めませんでした。"
            }
        }
    }

    private func save() {
        do {
            var draft = fields
            draft.tags = try services.loadProfile().tags
            fields = try services.saveProfile(draft)
            tags = fields.tags
            error = nil
            chrome.toast("プロフィールを保存しました")
        } catch ProfileFields.ValidationError.tooManyTags {
            error = "タグは最大\(Rules.maximumProfileTags)つです。"
        } catch ProfileFields.ValidationError.tagTooLong {
            error = "タグは1つ\(Rules.maximumProfileTagLength)文字以内で入力してください。"
        } catch ProfileFields.ValidationError.bioTooLong {
            error = "ひとことは\(Rules.maximumProfileBioLength)文字以内で入力してください。"
        } catch {
            self.error = "プロフィールを保存できませんでした。"
        }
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
