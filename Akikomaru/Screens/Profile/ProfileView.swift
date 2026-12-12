import SwiftUI

/// プロフィールのタブ。自分のプロフィール、レベル、各画面への入口。
struct ProfileView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                let profile = services.profileFields
                ProfileHeaderCard(name: services.displayNickname, level: levelInfo?.level ?? 1, profile: profile, plain: true)

                // いまのプロフィールをかんたんに出す（押すとプロフィール設定）
                NavigationLink(value: Route.profileSettings) {
                    ProfileSummaryCard(profile: profile,
                                       expertise: (try? services.questionBoard.expertiseGenres()) ?? [])
                }
                .buttonStyle(.tap)
                .accessibilityHint("プロフィール設定を開きます")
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
/// ニックネーム、所属、ひとこと、共通点（選ぶ画面は CommonInterestsView）。
struct ProfileSettingsView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome

    @State private var nickname = ""
    @State private var fields = ProfileFields()
    @State private var tags: [String] = []
    @State private var details: [String: String] = [:]
    @State private var showOnRanking = true
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        AvatarView(name: nickname.isEmpty ? services.displayNickname : nickname, size: 80)
                        Button("アイコンを変える") { chrome.toast("プロトタイプでは変えられません") }
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Theme.accent)
                    }
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("ニックネーム（最大\(Rules.maximumNicknameLength)文字）").font(.subheadline)
                    TextField("例: しんのすけ", text: $nickname)
                        .textFieldStyle(.roundedBorder)
                    Text("ほかの参加者の画面とランキングに出ます。回に参加しているあいだは変えられません。")
                        .font(.footnote).foregroundColor(Theme.sub)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("学部").font(.subheadline)
                    ChoiceField(selection: $fields.faculty, options: ProfileChoices.faculties)
                    Text("コース").font(.subheadline)
                    ChoiceField(selection: $fields.course, options: ProfileChoices.courses)
                    Text("学年").font(.subheadline)
                    ChoiceField(selection: $fields.grade, options: ProfileChoices.grades)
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
                                    Chip(text: details[tags[index]].map { "\(tags[index])・\($0)" } ?? tags[index])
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
                .padding(16)
                .kitCard()

                Toggle(isOn: $showOnRanking) {
                    Text("ランキングに名前を出す").font(.system(size: 15)).foregroundColor(Theme.ink)
                }
                .tint(Theme.accent)
                .padding(16)
                .kitCard()

                Text("学部・コース・学年・共通点を近くの参加者に送ります。一致した項目ごとに2人に+5点が入ります。ひとことはこの端末にだけ保存します。回の途中で保存した内容は、次の回から使われます。")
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
                if !loaded {
                    fields = profile
                    nickname = services.displayNickname
                }
                tags = profile.tags
                details = profile.details
                loaded = true
                error = nil
            } catch {
                self.error = "プロフィールを読み込めませんでした。"
            }
        }
    }

    private func save() {
        do {
            try services.saveNickname(nickname)
            var draft = fields
            // 共通点は「共通点を選ぶ」画面で保存した最新の内容を使う
            let latest = try services.loadProfile()
            draft.tags = latest.tags
            draft.details = latest.details
            fields = try services.saveProfile(draft)
            tags = fields.tags
            details = fields.details
            error = nil
            chrome.toast("プロフィールを保存しました")
        } catch PlayerStore.NicknameError.empty {
            error = "ニックネームを入れてください。"
        } catch PlayerStore.NicknameError.tooLong {
            error = "ニックネームは\(Rules.maximumNicknameLength)文字以内で入力してください。"
        } catch AppServices.RenameError.busy {
            error = "回に参加しているあいだは、ニックネームを変えられません。"
        } catch ProfileFields.ValidationError.tooManyTags {
            error = "共通点は最大\(Rules.maximumProfileTags)つです。"
        } catch ProfileFields.ValidationError.tagTooLong {
            error = "共通点は1つ\(Rules.maximumProfileTagLength)文字以内です。"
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

/// プルダウンで1つ選ぶ欄（未選択も選べる）
struct ChoiceField: View {
    @Binding var selection: String
    let options: [String]

    var body: some View {
        Menu {
            Picker("", selection: $selection) {
                Text("未選択").tag("")
                ForEach(ProfileChoices.options(options, keeping: selection), id: \.self) { Text($0).tag($0) }
            }
        } label: {
            HStack {
                Text(selection.isEmpty ? "未選択" : selection)
                    .foregroundColor(selection.isEmpty ? Theme.faint : Theme.ink)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.sub)
            }
            .font(.system(size: 16))
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.line))
        }
    }
}
