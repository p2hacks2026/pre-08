import SwiftUI

/// プロフィールのタブ。自分のプロフィール、レベル、各画面への入口。
struct ProfileView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                let profile = services.profileFields
                ProfileHeaderCard(name: services.displayNickname, level: levelInfo?.level ?? 1, profile: profile)

                // いまのプロフィールをかんたんに出す（押すとプロフィール設定）
                NavigationLink(value: Route.profileSettings) {
                    ProfileSummaryCard(profile: profile,
                                       expertise: (try? services.questionBoard.expertiseTags()) ?? [])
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
/// ニックネーム、所属、ひとこと、共通点（選択式）、得意分野（学業系から選択）。
struct ProfileSettingsView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome

    @State private var nickname = ""
    @State private var fields = ProfileFields()
    @State private var tags: [String] = []
    @State private var expertise: [String] = []
    @State private var showOnRanking = true
    @State private var loaded = false
    @State private var error: String?

    /// 選択肢にない以前の自由記述のタグ。外すまで残す
    private var legacyTags: [String] { tags.filter { InterestCatalog.genre(of: $0) == nil } }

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
                    Text("共通点（最大\(Rules.maximumProfileTags)つ）").font(.subheadline)
                    Text("ジャンルを選んでから、あてはまるものをタップ。同じものを選んだ人と共通点になります。")
                        .font(.footnote).foregroundColor(Theme.sub)
                    InterestPicker(genres: InterestCatalog.all, selection: $tags, limit: Rules.maximumProfileTags)
                    if !legacyTags.isEmpty {
                        Text("以前に書いたタグ：\(legacyTags.joined(separator: "、"))（上の×で外せます）")
                            .font(.footnote).foregroundColor(Theme.sub)
                    }
                }
                .padding(16)
                .kitCard()

                VStack(alignment: .leading, spacing: 8) {
                    Text("得意分野（最大\(Self.maximumExpertise)つ）").font(.subheadline)
                    Text("質問箱で、得意分野に合う質問を見つけやすくします。近くの人には送りません。")
                        .font(.footnote).foregroundColor(Theme.sub)
                    InterestPicker(genres: InterestCatalog.academic, selection: $expertise, limit: Self.maximumExpertise)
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
            guard !loaded else { return }
            do {
                nickname = services.displayNickname
                fields = try services.loadProfile()
                tags = fields.tags
                expertise = (try? services.questionBoard.expertiseTags()) ?? []
                loaded = true
                error = nil
            } catch {
                self.error = "プロフィールを読み込めませんでした。"
            }
        }
    }

    /// 質問箱の得意分野の上限（QuestionBoardService のタグの上限と同じ）
    static let maximumExpertise = 8

    private func save() {
        do {
            try services.saveNickname(nickname)
            var draft = fields
            draft.tags = tags
            fields = try services.saveProfile(draft)
            tags = fields.tags
            try services.prepareBoardPlayer()
            try services.questionBoard.setExpertiseTags(expertise)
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
