import SwiftUI

// 未来大知恵袋（学内の質問掲示板）と、右上のベルから開くお知らせ。
// 保存と端末どうしの同期は QuestionBoardService（PR 24）が持つ。画面は読むのと、操作を渡すだけ。
// スマホの通知としては届かない。アプリの中のお知らせだけ。

// MARK: - 右上のベル

/// 右上のベル。未読があれば数を赤い丸で出す。
struct BellButton: View {
    var unread: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "bell")
                    .font(.system(size: 18))
                    .foregroundColor(Theme.ink)
                    .frame(width: 32, height: 32)
                if unread > 0 {
                    Text(unread > 9 ? "9+" : "\(unread)")
                        .font(.num(10, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Capsule().fill(Theme.rose2))
                        .offset(x: 6, y: -2)
                }
            }
        }
        .accessibilityLabel(unread > 0 ? "お知らせ、未読\(unread)件" : "お知らせ")
    }
}

// MARK: - お知らせ

/// お知らせの一覧（いまは知恵袋で自分の質問に付いた回答）。
struct InboxView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        let items = (try? services.questionBoard.notifications()) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if items.isEmpty {
                    EmptyNote(icon: "bell.slash", title: "お知らせはまだありません",
                              message: "知恵袋で自分の質問に回答が付くと、ここに出ます")
                        .padding(.top, 48)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                            Button { open(item) } label: { row(item) }
                                .buttonStyle(.tap)
                            if i < items.count - 1 { Divider().overlay(Theme.line) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .kitCard()
                }
                Text("スマホの通知としては届きません。アプリを開いたときにここで確認できます。")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
                    .padding(.top, 16)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("お知らせ")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ item: BoardNotification) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(item.isRead ? Color.clear : Theme.accent)
                .frame(width: 8, height: 8)
                .padding(.top, 8)
            Image(systemName: "text.bubble")
                .font(.system(size: 16))
                .foregroundColor(.white)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tile.mint.gradient))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(item.answerAuthorName)さんが回答しました")
                    .font(.system(size: 15, weight: item.isRead ? .regular : .semibold))
                    .foregroundColor(Theme.ink)
                Text(item.questionTitle).font(.system(size: 13)).foregroundColor(Theme.sub).lineLimit(2)
                Text(JST.dayTime(item.createdAt)).font(.num(12, weight: .regular)).foregroundColor(Theme.faint)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func open(_ item: BoardNotification) {
        try? services.questionBoard.markRead(notificationID: item.id)
        chrome.push(.question(item.questionID))
    }
}

// MARK: - 一覧

/// 未来大知恵袋の一覧。検索と、受付中・解決済みの絞り込み。
struct ChiebukuroView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome
    @State private var query = ""
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all = "すべて", open = "受付中", unanswered = "回答なし", resolved = "解決済み", mine = "自分の質問"
        var id: String { rawValue }
    }

    var body: some View {
        let all = (try? services.questionBoard.questions(matching: query)) ?? []
        let expertise = (try? services.questionBoard.expertiseGenres()) ?? []
        let me = services.questionBoard.currentPlayerID
        let shown = all.filter { d in
            switch filter {
            case .all: return true
            case .open: return d.canReply
            case .unanswered: return d.canReply && d.answers.isEmpty
            case .resolved: return d.status == .resolved
            case .mine: return me != nil && d.question.authorID == me
            }
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header

                if !expertise.isEmpty {
                    Text("あなたの得意分野: \(expertise.joined(separator: "・"))")
                        .font(.footnote).foregroundColor(Theme.sub)
                        .lineLimit(1)
                        .padding(.top, 8)
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundColor(Theme.faint)
                    TextField("授業名・場所・キーワードで探す", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .kitCard(radius: 16)
                .padding(.top, 16)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Filter.allCases) { f in
                            FilterPill(title: f.rawValue, active: filter == f) { filter = f }
                        }
                    }
                    .padding(.horizontal, Theme.padding)
                    .padding(.vertical, 12)
                }
                .padding(.horizontal, -Theme.padding)

                if shown.isEmpty {
                    EmptyNote(icon: "questionmark.bubble",
                              title: query.isEmpty ? "まだ質問がありません" : "見つかりませんでした",
                              message: query.isEmpty ? "最初の質問をしてみよう" : "ことばを変えて探してみてね")
                        .padding(.top, 32)
                } else {
                    VStack(spacing: 12) {
                        ForEach(shown) { d in
                            Button { chrome.push(.question(d.id)) } label: { QuestionCard(detail: d, isMine: d.question.authorID == me) }
                                .buttonStyle(.tap)
                        }
                    }
                }

                Text(syncNote)
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
                    .padding(.top, 16)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("未来大知恵袋")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("未来大知恵袋", systemImage: "questionmark.bubble")
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.2)))
            Text("授業や学内のこと、\n近くの未来大生に聞いてみよう")
                .font(.system(size: 20, weight: .semibold))
                .padding(.top, 12)
            Text("回答の受付は投稿から7日間。近くにいる人の端末と自動でやりとりします")
                .font(.system(size: 13)).foregroundColor(.white.opacity(0.85))
                .padding(.top, 4)
            Button { chrome.push(.askQuestion) } label: {
                Label("質問する", systemImage: "square.and.pencil")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.accent)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
            }
            .buttonStyle(.tap)
            .padding(.top, 20)
        }
        .foregroundColor(.white)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.accentGradient))
        .kitShadow()
    }

    private var syncNote: String {
        switch services.questionBoard.syncStatus {
        case .offline: return "近くに端末がないため、いまは共有できません。保存はされています"
        case .pending: return "共有待ちの投稿があります。近くに端末が来ると送ります"
        case .syncing: return "近くの端末とやりとりしています"
        case .synced: return "近くの端末と共有済みです"
        case .failed: return "共有に失敗しました。あとでもう一度送ります"
        }
    }
}

/// 一覧の1件
private struct QuestionCard: View {
    let detail: BoardQuestionDetail
    let isMine: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                StatusChip(status: detail.status)
                if isMine { Chip(text: "自分の質問", tint: Theme.sun2) }
                Spacer()
                Text(JST.dayTime(detail.question.createdAt)).font(.num(12, weight: .regular)).foregroundColor(Theme.faint)
            }
            Text(detail.question.title)
                .font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                .multilineTextAlignment(.leading).lineLimit(2)
            Text(detail.question.body)
                .font(.system(size: 13)).foregroundColor(Theme.sub)
                .multilineTextAlignment(.leading).lineLimit(2)
            HStack(spacing: 6) {
                ForEach(detail.question.tags.prefix(3), id: \.self) { Chip(text: "#\($0)") }
                Spacer()
                Label("\(detail.answers.count)", systemImage: "text.bubble")
                    .font(.num(13, weight: .medium)).foregroundColor(Theme.sub)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
    }
}

/// 受付中・解決済み・受付終了の札
private struct StatusChip: View {
    let status: BoardQuestionStatus

    var body: some View {
        switch status {
        case .acceptingAnswers: Chip(text: "受付中", tint: Theme.accent)
        case .resolved: Chip(text: "解決済み", tint: Theme.mint2)
        case .expiredUnresolved: Chip(text: "受付終了", tint: Theme.sub)
        }
    }
}

// MARK: - 詳細

/// 質問の詳細。回答を読む・書く。投稿者は解決済みにできる。
struct QuestionDetailView: View {
    let questionID: UUID
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome
    @State private var reply = ""
    @State private var error: String?

    var body: some View {
        let detail = try? services.questionBoard.detail(questionID: questionID)
        ScrollView {
            if let detail {
                content(detail)
            } else {
                EmptyNote(icon: "questionmark.bubble", title: "質問が見つかりません",
                          message: "まだこの端末に届いていない可能性があります")
                    .padding(.top, 48)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("質問")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ d: BoardQuestionDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    StatusChip(status: d.status)
                    Spacer()
                    Text(deadlineText(d)).font(.num(12, weight: .regular)).foregroundColor(Theme.sub)
                }
                Text(d.question.title).font(.system(size: 20, weight: .bold)).foregroundColor(Theme.ink)
                Text(d.question.body).font(.system(size: 15)).foregroundColor(Theme.ink).lineSpacing(4)
                if !d.question.tags.isEmpty {
                    HStack(spacing: 6) { ForEach(d.question.tags, id: \.self) { Chip(text: "#\($0)") } }
                }
                Divider().overlay(Theme.line)
                HStack(spacing: 8) {
                    AvatarView(name: d.question.authorName, size: 28)
                    Text(d.question.authorName).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.ink)
                    Spacer()
                    Text(JST.dayTime(d.question.createdAt)).font(.num(12, weight: .regular)).foregroundColor(Theme.faint)
                }
            }
            .padding(20)
            .kitCard()

            if d.canResolve {
                PrimaryButton(title: "解決済みにする", systemImage: "checkmark.circle", variant: .secondary) {
                    run { try services.questionBoard.markResolved(questionID: d.id) }
                    if error == nil { chrome.toast("解決済みにしました") }
                }
                .padding(.top, 16)
            }

            SectionHeader(title: "回答 \(d.answers.count)件").padding(.top, 32)
            if d.answers.isEmpty {
                Text(d.canReply ? "まだ回答はありません。知っていることがあれば教えてあげよう" : "回答はありませんでした")
                    .font(.system(size: 14)).foregroundColor(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .kitCard()
            } else {
                VStack(spacing: 12) {
                    ForEach(d.answers) { answer in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                AvatarView(name: answer.authorName, size: 28)
                                Text(answer.authorName).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.ink)
                                Spacer()
                                Text(JST.dayTime(answer.createdAt)).font(.num(12, weight: .regular)).foregroundColor(Theme.faint)
                            }
                            Text(answer.body).font(.system(size: 15)).foregroundColor(Theme.ink).lineSpacing(4)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .kitCard()
                    }
                }
            }

            if d.canReply {
                VStack(alignment: .leading, spacing: 8) {
                    Text("回答する").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    TextField("知っていることを書いてね", text: $reply, axis: .vertical)
                        .lineLimit(3...8)
                        .textFieldStyle(.roundedBorder)
                    PrimaryButton(title: "回答を送る", systemImage: "paperplane") {
                        run { try services.questionBoard.postAnswer(questionID: d.id, body: reply) }
                        if error == nil {
                            reply = ""
                            chrome.toast("回答しました")
                        }
                    }
                    .disabled(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.top, 24)
            } else {
                Text(d.status == .resolved ? "この質問は解決済みです。回答は締め切りました" : "回答の受付は終了しました（投稿から7日）")
                    .font(.system(size: 13)).foregroundColor(Theme.sub)
                    .padding(.top, 16)
            }

            if let error { Text(error).font(.footnote).foregroundColor(.red).padding(.top, 8) }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.top, 8)
        .padding(.bottom, 32)
    }

    private func deadlineText(_ d: BoardQuestionDetail) -> String {
        switch d.status {
        case .acceptingAnswers: return "受付は \(JST.dayTime(d.expiresAt)) まで"
        case .resolved: return "解決済み"
        case .expiredUnresolved: return "\(JST.dayTime(d.expiresAt)) に受付終了"
        }
    }

    private func run(_ action: () throws -> Void) {
        do {
            try services.prepareBoardPlayer()
            try action()
            error = nil
        } catch QuestionBoardError.repliesClosed {
            error = "回答の受付が終わっています。"
        } catch QuestionBoardError.invalidInput {
            error = "内容が空か、長すぎます。"
        } catch QuestionBoardError.playerUnavailable {
            error = "先にニックネームを登録してください。"
        } catch {
            self.error = "保存できませんでした。"
        }
    }
}

// MARK: - 質問する

/// 知恵袋に質問する。題名・本文・ジャンル（1〜3つ）。
struct AskQuestionView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome
    @State private var draft = QuestionDraft()
    @State private var error: String?

    private let maximumGenres = 3

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("題名").font(.subheadline)
                    TextField("例: 情報表現基礎の課題の提出先はどこ？", text: $draft.title)
                        .textFieldStyle(.roundedBorder)
                    Text("くわしく").font(.subheadline)
                    TextField("困っていること、知りたいことを書いてね", text: $draft.body, axis: .vertical)
                        .lineLimit(5...10)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("ジャンル（1〜3つ）").font(.subheadline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Interests.questionGenres, id: \.self) { genre in
                                let selected = draft.tags.contains(genre)
                                FilterPill(title: genre, active: selected) { toggle(genre) }
                                    .disabled(!selected && draft.tags.count >= maximumGenres)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Text("近くにいる参加者の端末に届きます。回答の受付は7日間です。個人情報やパスワードは書かないでね。")
                    .font(.footnote).foregroundColor(Theme.sub)

                if let error { Text(error).font(.footnote).foregroundColor(.red) }

                PrimaryButton(title: "質問を投稿する", systemImage: "paperplane", action: post)
                    .disabled(draft.tags.isEmpty || BoardInput.text(draft.title).isEmpty
                              || BoardInput.text(draft.body).isEmpty)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("質問する")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func toggle(_ genre: String) {
        if let index = draft.tags.firstIndex(of: genre) {
            draft.tags.remove(at: index)
        } else if draft.tags.count < maximumGenres {
            draft.tags.append(genre)
        }
    }

    private func post() {
        do {
            try services.prepareBoardPlayer()
            let id = try services.questionBoard.postQuestion(draft: &draft)
            error = nil
            chrome.toast("質問を投稿しました")
            // 「質問する」の画面を、投稿した質問の詳細に置き換える
            chrome.replaceTop(with: .question(id))
        } catch QuestionBoardError.invalidInput {
            error = "題名と本文を短くし、ジャンルを1〜3つ選んでください。"
        } catch QuestionBoardError.playerUnavailable {
            error = "先にニックネームを登録してください。"
        } catch {
            self.error = "投稿できませんでした。"
        }
    }
}

// MARK: - 共通

/// 中身がないときの案内
private struct EmptyNote: View {
    var icon: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 36, weight: .light)).foregroundColor(Theme.faint)
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
            Text(message).font(.system(size: 13)).foregroundColor(Theme.sub).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
