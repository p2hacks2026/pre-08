import SwiftUI

/// S14 ホストの掲示板（F11、仮実装）。
/// 端末に保存した募集とサンプルを表示し、カテゴリで絞り込む。
struct HostBoardView: View {
    @EnvironmentObject private var chrome: AppChrome
    @EnvironmentObject private var services: AppServices
    @State private var filter: FrontendSamples.Category?
    @State private var keyword = ""
    @FocusState private var keywordFocused: Bool
    @State private var pendingDeletion: UUID?

    /// 読み込めないときは nil（自分の募集が黙って消えたように見せないため、画面に知らせる）
    private var ownRecruits: [HostRecruit]? {
        try? services.hostRecruits.load()
    }

    private var list: [FrontendSamples.Recruit] {
        guard let filter else { return FrontendSamples.recruits }
        return FrontendSamples.recruits.filter { $0.category == filter }
    }

    var body: some View {
        let loaded = ownRecruits
        let mine = (loaded ?? []).filter { filter == nil || $0.category == filter?.rawValue }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PrimaryButton(title: "募集をつくる", systemImage: "plus") { chrome.push(.hostCreate) }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
                    TextField("キーワード・場所で探す", text: $keyword)
                        .font(.system(size: 16))
                        .submitLabel(.search)
                        .onSubmit { chrome.toast("検索はプロトタイプでは使えません") }
                        .focused($keywordFocused)
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                // 文字の行だけでなく、枠の中のどこを押しても入力できるようにする
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onTapGesture { keywordFocused = true }
                .padding(.top, 24)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        FilterPill(title: "すべて", active: filter == nil) { filter = nil }
                        ForEach(FrontendSamples.Category.allCases) { c in
                            FilterPill(title: c.rawValue, active: filter == c) { filter = c }
                        }
                    }
                    .padding(.horizontal, Theme.padding)
                }
                .padding(.horizontal, -Theme.padding)
                .padding(.top, 16)

                if loaded == nil {
                    Text("あなたの募集を読み込めませんでした。アプリを開き直してください。")
                        .font(.footnote).foregroundColor(.red)
                        .padding(.top, 24)
                }
                if !mine.isEmpty {
                    SectionHeader(title: "あなたの募集")
                        .padding(.top, 24)
                    VStack(spacing: 16) {
                        ForEach(mine) { stored in
                            if let recruit = services.hostRecruitCard(stored) {
                                NavigationLink(value: Route.hostDetail(recruit.id)) {
                                    RecruitCard(recruit: recruit)
                                }
                                .buttonStyle(.tap)
                                .contextMenu {
                                    Button("募集を削除", role: .destructive) { pendingDeletion = stored.id }
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                }

                Text("\(list.count)件・開始が近い順")
                    .font(.num(14, weight: .regular)).foregroundColor(Theme.sub)
                    .padding(.top, 24)

                VStack(spacing: 16) {
                    ForEach(list) { r in
                        NavigationLink(value: Route.hostDetail(r.id)) {
                            RecruitCard(recruit: r)
                        }
                        .buttonStyle(.tap)
                    }
                }
                .padding(.top, 8)
                .animation(.easeOut(duration: 0.2), value: filter)

                Text("ほかの人の募集はサンプルです。投稿はほかの端末に届きません（仮実装）")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
                    .padding(.top, 16)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .confirmHostRecruitDeletion($pendingDeletion) { id in
            chrome.deleteHostRecruit(id, services: services)
        }
    }
}

/// 募集のカード
struct RecruitCard: View {
    let recruit: FrontendSamples.Recruit

    var body: some View {
        let left = recruit.capacity - recruit.current
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Chip(text: recruit.category.rawValue)
                Text(recruit.postedAgo).font(.system(size: 12)).foregroundColor(Theme.sub)
            }
            Text(recruit.title)
                .font(.system(size: 16, weight: .bold)).foregroundColor(Theme.ink)
                .multilineTextAlignment(.leading)
                .padding(.top, 8)
            if !recruit.activity.isEmpty {
                Text(recruit.activity).font(.system(size: 14)).foregroundColor(Theme.sub).padding(.top, 8)
            }

            VStack(alignment: .leading, spacing: 8) {
                Label(recruit.end.isEmpty ? recruit.start : "\(recruit.start)–\(recruit.end)", systemImage: "clock")
                Label(recruit.location, systemImage: "mappin.and.ellipse")
            }
            .font(.num(14, weight: .regular))
            .foregroundColor(Theme.ink)
            .labelStyle(AccentIconLabelStyle())
            .padding(.top, 16)

            Divider().overlay(Theme.line).padding(.vertical, 16)

            HStack {
                AvatarView(name: recruit.host, size: 24)
                Text(recruit.host).font(.system(size: 14)).foregroundColor(Theme.ink)
                Text("Lv.\(recruit.hostLevel)").font(.num(14, weight: .regular)).foregroundColor(Theme.sub)
                Spacer()
                Text("\(recruit.current)/\(recruit.capacity)人").font(.num(14, weight: .bold)).foregroundColor(Theme.ink)
                if left > 0 {
                    Text("あと\(left)人").font(.system(size: 14)).foregroundColor(Theme.accent)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .kitCard()
    }
}

extension AppServices {
    func hostRecruitCard(_ recruit: HostRecruit) -> FrontendSamples.Recruit? {
        guard let category = FrontendSamples.Category(rawValue: recruit.category) else { return nil }
        let level: Int
        if case .home(let info) = quest.state { level = info.level } else { level = 1 }
        let grades = recruit.grades.map { "\($0)年" }.joined(separator: "・")
        return FrontendSamples.Recruit(
            id: "mine-\(recruit.id.uuidString)", title: recruit.title, host: displayNickname, hostLevel: level,
            category: category, activity: "", location: recruit.place, start: JST.dayTime(recruit.startsAt),
            end: "", current: 1, capacity: recruit.capacity, body: recruit.body, members: [displayNickname],
            grades: grades.isEmpty ? "指定なし" : grades, postedAgo: JST.dayTime(recruit.createdAt)
        )
    }
}

extension View {
    func confirmHostRecruitDeletion(_ pending: Binding<UUID?>, delete: @escaping (UUID) -> Void) -> some View {
        alert("削除しますか？", isPresented: Binding(
            get: { pending.wrappedValue != nil },
            set: { if !$0 { pending.wrappedValue = nil } }
        ), presenting: pending.wrappedValue) { id in
            Button("削除", role: .destructive) { delete(id) }
            Button("キャンセル", role: .cancel) {}
        } message: { _ in
            Text("元に戻せません。")
        }
    }
}

extension AppChrome {
    func deleteHostRecruit(_ id: UUID, services: AppServices, onSuccess: () -> Void = {}) {
        do {
            try services.hostRecruits.delete(id: id)
            services.objectWillChange.send()
            onSuccess()
            toast("募集を削除しました")
        } catch {
            toast("募集を削除できませんでした")
        }
    }
}

/// アイコンをメイン色にしたラベル
struct AccentIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.foregroundColor(Theme.accent).frame(width: 18)
            configuration.title
        }
    }
}
