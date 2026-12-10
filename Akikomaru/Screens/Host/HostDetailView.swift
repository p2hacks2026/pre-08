import SwiftUI

/// S16 募集の詳細（F11、仮実装）。「参加」はサンプルの表示だけ。
struct HostDetailView: View {
    @EnvironmentObject private var chrome: AppChrome
    @EnvironmentObject private var services: AppServices
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var interested = false
    @State private var joined = false
    @State private var pendingDeletion: UUID?

    private var ownID: UUID? {
        guard id.hasPrefix("mine-") else { return nil }
        return UUID(uuidString: String(id.dropFirst("mine-".count)))
    }

    var body: some View {
        let saved = ownID == nil ? nil : (try? services.hostRecruits.load())
        let loadFailed = ownID != nil && saved == nil
        let stored = ownID.flatMap { ownID in saved?.first { $0.id == ownID } }
        let recruit = stored.flatMap { services.hostRecruitCard($0) }
            ?? FrontendSamples.recruits.first { $0.id == id }
        Group {
            if let recruit {
                content(recruit, isOwn: stored != nil)
            } else {
                Text(loadFailed ? "募集を読み込めませんでした。アプリを開き直してください。" : "募集が見つかりません")
                    .font(.system(size: 14)).foregroundColor(Theme.sub)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("募集の詳細")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let stored {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("募集を削除", role: .destructive) { pendingDeletion = stored.id }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("募集の操作")
                }
            }
        }
        .confirmHostRecruitDeletion($pendingDeletion) { id in
            chrome.deleteHostRecruit(id, services: services) { dismiss() }
        }
    }

    private func content(_ r: FrontendSamples.Recruit, isOwn: Bool) -> some View {
        let activity: [DetailList.Row] = isOwn ? [] : [.init(label: "やること", value: r.activity)]
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Chip(text: r.category.rawValue)
                    Text(r.postedAgo).font(.system(size: 12)).foregroundColor(Theme.sub)
                }
                Text(r.title).font(.system(size: 24, weight: .bold)).foregroundColor(Theme.ink).padding(.top, 8)

                HStack(spacing: 12) {
                    AvatarView(name: r.host, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ホスト").font(.system(size: 12)).foregroundColor(Theme.sub)
                        Text("\(r.host)・Lv.\(r.hostLevel)").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    }
                    Spacer()
                    if !isOwn {
                        Button {
                            interested.toggle()
                            chrome.toast(interested ? "「気になる」に追加しました（サンプル）" : "「気になる」を外しました（サンプル）")
                        } label: {
                            Image(systemName: interested ? "heart.fill" : "heart")
                                .font(.system(size: 18))
                                .foregroundColor(interested ? Theme.rose2 : Theme.ink)
                                .frame(width: 44, height: 44)
                                .kitCard(radius: 22)
                        }
                        .accessibilityLabel("気になる")
                        Button { chrome.toast("共有はプロトタイプでは使えません") } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 18))
                                .foregroundColor(Theme.ink)
                                .frame(width: 44, height: 44)
                                .kitCard(radius: 22)
                        }
                        .accessibilityLabel("共有")
                    }
                }
                .buttonStyle(.tap)
                .padding(.top, 20)

                DetailList(rows: activity + [
                    .init(label: "日時", value: isOwn ? r.start : "今日 \(r.start)–\(r.end)"),
                    .init(label: "場所", value: r.location),
                    .init(label: "募集人数", value: "\(r.current)/\(r.capacity)人"),
                    .init(label: "学年", value: r.grades),
                ])
                .padding(.top, 24)

                VStack(alignment: .leading, spacing: 8) {
                    Text("本文").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    Text(r.body).font(.system(size: 15)).foregroundColor(Theme.ink).lineSpacing(4)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitCard()
                .padding(.top, 16)

                VStack(alignment: .leading, spacing: 12) {
                    Text("参加者").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    HStack(spacing: 12) {
                        AvatarStack(names: r.members + (joined ? ["あなた"] : []), size: 32)
                        Text("\(r.current + (joined ? 1 : 0))人が参加").font(.system(size: 14)).foregroundColor(Theme.sub)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitCard()
                .padding(.top, 16)

                if !isOwn {
                    PrimaryButton(title: joined ? "参加しました（サンプル）" : "参加する") {
                        joined = true
                        chrome.toast("サンプルのため、ホストには届きません")
                    }
                    .disabled(joined)
                    .padding(.top, 24)
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
    }
}
