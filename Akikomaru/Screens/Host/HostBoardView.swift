import SwiftUI

/// S14 ホストの掲示板（F11、仮実装）。
/// サンプルの募集一覧、カテゴリの絞り込み（サンプルで動く）、検索欄・「気になる」・共有は置くだけ。
struct HostBoardView: View {
    @EnvironmentObject private var chrome: AppChrome
    @State private var filter: FrontendSamples.Category?
    @State private var keyword = ""

    private var list: [FrontendSamples.Recruit] {
        guard let filter else { return FrontendSamples.recruits }
        return FrontendSamples.recruits.filter { $0.category == filter }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PrimaryButton(title: "募集をつくる", systemImage: "plus") { chrome.push(.hostCreate) }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
                    TextField("キーワード・場所で探す", text: $keyword)
                        .font(.system(size: 16))
                        .submitLabel(.search)
                        .onSubmit { chrome.toast("検索はプロトタイプでは使えません") }
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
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

                Text("募集はサンプルです。投稿はほかの端末に届きません（仮実装）")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
                    .padding(.top, 16)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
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
            Text(recruit.activity).font(.system(size: 14)).foregroundColor(Theme.sub).padding(.top, 8)

            VStack(alignment: .leading, spacing: 8) {
                Label("\(recruit.start)–\(recruit.end)", systemImage: "clock")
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

/// アイコンをメイン色にしたラベル
struct AccentIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.foregroundColor(Theme.accent).frame(width: 18)
            configuration.title
        }
    }
}
