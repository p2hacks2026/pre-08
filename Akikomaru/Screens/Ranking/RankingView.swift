import SwiftUI

/// S12 ランキング（F7）。今週（月曜0:00 JSTから）のポイントで順位。同点は同順位（1、1、3）。
/// いまはサンプル。本物は RankingStore から受け取る。
struct RankingView: View {
    @EnvironmentObject private var quest: QuestController
    @EnvironmentObject private var chrome: AppChrome
    @State private var lastSync = Date()
    @State private var syncedDevices = 3

    var body: some View {
        let ranked = SampleData.ranks(of: SampleData.weeklyRanking(myName: quest.nickname))
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                periodHeader
                if ranked.count >= 3 {
                    podium(ranked).padding(.top, 24)
                }
                list(ranked).padding(.top, 16)
                syncCard.padding(.top, 16)
                rewardsLink.padding(.top, 16)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { sync() }
    }

    private var weekRange: String {
        let cal = JST.calendar
        let now = Date()
        guard let start = cal.dateInterval(of: .weekOfYear, for: now)?.start,
              let end = cal.date(byAdding: .day, value: 6, to: start) else { return "" }
        return "\(JST.shortDay(start))–\(JST.shortDay(end))"
    }

    private var periodHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                Text("今週")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accentGradient))
                    .kitShadow()
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
            Text("\(weekRange)・ポイント順（月曜0:00にリセット）")
                .font(.num(13, weight: .regular)).foregroundColor(Theme.sub)
        }
    }

    // MARK: - 表彰台

    private func podium(_ ranked: [(rank: Int, entry: SampleData.RankEntry)]) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            podiumColumn(ranked[1], avatar: 48, height: 64, tile: .sky)
            podiumColumn(ranked[0], avatar: 64, height: 96, tile: nil)
            podiumColumn(ranked[2], avatar: 48, height: 48, tile: .sun)
        }
    }

    private func podiumColumn(_ item: (rank: Int, entry: SampleData.RankEntry), avatar: CGFloat, height: CGFloat, tile: Tile?) -> some View {
        VStack(spacing: 4) {
            AvatarView(name: item.entry.nickname, size: avatar)
            Text(item.entry.nickname + (item.entry.isMe ? "（あなた）" : ""))
                .font(.system(size: 14, weight: .bold)).foregroundColor(Theme.ink).lineLimit(1)
            Text("Lv.\(item.entry.level)").font(.num(12, weight: .regular)).foregroundColor(Theme.sub)
            Text("\(item.entry.points) pt").font(.num(16, weight: .bold)).foregroundColor(Theme.ink).padding(.top, 4)
            Text("\(item.rank)")
                .font(.num(24, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(
                    TopRounded(radius: 16)
                        .fill(tile.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(Theme.accentGradient))
                )
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 一覧

    private func list(_ ranked: [(rank: Int, entry: SampleData.RankEntry)]) -> some View {
        let rest = Array(ranked.dropFirst(3))
        return VStack(spacing: 0) {
            ForEach(Array(rest.enumerated()), id: \.offset) { i, item in
                HStack(spacing: 16) {
                    Text("\(item.rank)").font(.num(16, weight: .bold)).foregroundColor(Theme.ink).frame(width: 32, alignment: .leading)
                    AvatarView(name: item.entry.nickname, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(item.entry.nickname).font(.system(size: 16)).foregroundColor(Theme.ink)
                            if item.entry.isMe { Text("あなた").font(.system(size: 13, weight: .bold)).foregroundColor(Theme.accent) }
                        }
                        Text("Lv.\(item.entry.level)").font(.num(13, weight: .regular)).foregroundColor(Theme.sub)
                    }
                    Spacer()
                    Text("\(item.entry.points)").font(.num(16, weight: .bold)).foregroundColor(Theme.ink)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(item.entry.isMe ? Theme.soft : Color.clear)
                if i < rest.count - 1 { Divider().overlay(Theme.line).padding(.horizontal, 16) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .kitCard()
    }

    // MARK: - 同期

    private var syncCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .foregroundColor(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("最終同期 \(JST.time(lastSync))・\(syncedDevices)台と同期")
                    .font(.num(13, weight: .medium)).foregroundColor(Theme.ink)
                Text("近くの端末と得点の記録を交換すると順位がそろいます")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
            }
            Spacer()
            Button("同期", action: sync)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.accent)
                .buttonStyle(.tap)
        }
        .padding(16)
        .kitCard()
    }

    private func sync() {
        // サンプル: 時刻だけ更新する（本物は ledgerSync を交換する）
        lastSync = Date()
        chrome.toast("近くの端末と同期しました（サンプル）")
    }

    private var rewardsLink: some View {
        Button { chrome.push(.achievements) } label: {
            MenuRow(icon: "rosette", title: "ランキングの報酬（称号）")
                .padding(.horizontal, 16)
                .kitCard()
        }
        .buttonStyle(.tap)
    }
}

/// 上の角だけ丸い四角（表彰台）
private struct TopRounded: Shape {
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        UnevenTopRoundedRectangle(radius: radius).path(in: rect)
    }
}
