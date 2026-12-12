import SwiftUI

/// S12 ランキング（F7）。今週（月曜0:00 JSTから）のポイントで順位。同点は同順位（1、1、3）。
struct RankingView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        let scores = Result {
            if services.displayDemoMode {
                return Ranking.thisWeek(try services.demo.load().scoreEntries, now: Date())
            }
            return try services.ranking.thisWeek()
        }
        let ranked = (try? scores.get()) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                periodHeader
                if case .failure = scores {
                    Text("ランキングを読み込めませんでした").foregroundColor(Theme.sub).padding(.top, 16)
                } else if ranked.isEmpty {
                    Text("今週の得点はまだありません").foregroundColor(Theme.sub).padding(.top, 16)
                } else {
                    podium(ranked).padding(.top, 24)
                    if ranked.count > 3 {
                        list(ranked).padding(.top, 16)
                    }
                }
                syncCard.padding(.top, 16)
                rewardsLink.padding(.top, 16)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { sync() }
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

    /// 上位3人を表彰台に並べる（左から2位・1位・3位）。段の数字は順位なので、同点なら同じ数字になる。
    /// 3人に満たないときは空いた段を残す。
    private func podium(_ ranked: [Ranking.Row]) -> some View {
        let at: (Int) -> Ranking.Row? = { i in i < ranked.count ? ranked[i] : nil }
        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 6) {
                podiumColumn(at(1), place: 2)
                podiumColumn(at(0), place: 1)
                podiumColumn(at(2), place: 3)
            }
            // 表彰台の床
            Capsule().fill(Theme.line).frame(height: 6).padding(.horizontal, -4)
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .kitCard()
    }

    private func podiumColumn(_ item: Ranking.Row?, place: Int) -> some View {
        let medal = Medal(place: place)
        let avatar: CGFloat = place == 1 ? 64 : 52
        return VStack(spacing: 0) {
            if let item {
                if place == 1 {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(medal.gradient)
                        .padding(.bottom, 4)
                }
                AvatarView(name: item.nickname, size: avatar)
                    .padding(3)
                    .background(Circle().fill(medal.gradient))
                Text(item.nickname + (isMe(item) ? "（あなた）" : ""))
                    .font(.system(size: 13, weight: .bold)).foregroundColor(Theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.top, 8)
                Text("\(item.points) pt").font(.num(15, weight: .bold)).foregroundColor(medal.deep)
                    .padding(.top, 2)
            } else {
                Circle().fill(Theme.soft).frame(width: avatar, height: avatar)
                Text("—").font(.system(size: 13)).foregroundColor(Theme.faint).padding(.top, 8)
            }
            // 段。上の面を明るくして立体に見せる
            VStack(spacing: 0) {
                TopRounded(radius: 10)
                    .fill(medal.top)
                    .frame(height: 10)
                Text("\(item?.rank ?? place)")
                    .font(.num(place == 1 ? 40 : 32, weight: .heavy))
                    .foregroundColor(.white)
                    .shadow(color: medal.deep.opacity(0.4), radius: 0, x: 0, y: 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Rectangle().fill(medal.gradient))
            }
            .frame(height: medal.height)
            .opacity(item.map { _ in 1 } ?? 0.45)
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 一覧

    private func list(_ ranked: [Ranking.Row]) -> some View {
        let rest = ranked.count >= 3 ? Array(ranked.dropFirst(3)) : ranked
        return VStack(spacing: 0) {
            ForEach(Array(rest.enumerated()), id: \.element.playerID) { i, item in
                HStack(spacing: 16) {
                    Text("\(item.rank)").font(.num(16, weight: .bold)).foregroundColor(Theme.ink).frame(width: 32, alignment: .leading)
                    AvatarView(name: item.nickname, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(item.nickname).font(.system(size: 16)).foregroundColor(Theme.ink)
                            if isMe(item) { Text("あなた").font(.system(size: 13, weight: .bold)).foregroundColor(Theme.accent) }
                        }
                    }
                    Spacer()
                    Text("\(item.points)").font(.num(16, weight: .bold)).foregroundColor(Theme.ink)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(isMe(item) ? Theme.soft : Color.clear)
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
                Text(syncStatus)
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

    private var syncStatus: String {
        guard let lastSync = services.lastRankingSync else { return "同期の記録はまだありません" }
        return "最終同期 \(JST.time(lastSync))・\(services.syncedDeviceCount)台と同期"
    }

    private func isMe(_ row: Ranking.Row) -> Bool {
        row.playerID == services.deviceController?.service.playerID
    }

    private func sync() {
        services.rankingDidOpen()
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

/// 表彰台の金・銀・銅
private struct Medal {
    var top: Color
    var light: Color
    var base: Color
    var deep: Color
    var height: CGFloat

    init(place: Int) {
        switch place {
        case 1: self.init(0xFFE9A8, 0xFFD45C, 0xF5AE1E, 0xC98500, 132)
        case 2: self.init(0xF1F3F8, 0xD5DAE5, 0xA9B2C6, 0x7C869C, 100)
        default: self.init(0xFAD8BF, 0xEBAA7C, 0xCC7A45, 0x9E5427, 76)
        }
    }

    private init(_ top: UInt32, _ light: UInt32, _ base: UInt32, _ deep: UInt32, _ height: CGFloat) {
        self.top = Color(hex: top)
        self.light = Color(hex: light)
        self.base = Color(hex: base)
        self.deep = Color(hex: deep)
        self.height = height
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [light, base], startPoint: .top, endPoint: .bottom)
    }
}

/// 上の角だけ丸い四角（表彰台）
private struct TopRounded: Shape {
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        UnevenTopRoundedRectangle(radius: radius).path(in: rect)
    }
}
