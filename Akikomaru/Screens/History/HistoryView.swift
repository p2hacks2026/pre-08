import SwiftUI

/// S13 履歴（F8）。参加したすべての回（完成、失敗、途中終了、中止）。日時、結果、相手、内訳。完成した相手ごとの回数。
struct HistoryView: View {
    @EnvironmentObject private var services: AppServices
    @State private var expanded: Set<String> = []

    var body: some View {
        let history = Result {
            if services.displayDemoMode {
                let demo = try services.demo.load()
                return (demo.history.sorted { $0.session.startedAt > $1.session.startedAt }, demo.partnerHistory)
            }
            return (try services.history.displayEntries(), try services.history.displayPartnerHistory())
        }
        let (items, completedPartners) = (try? history.get()) ?? ([], [])
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                summary(items)
                SectionHeader(title: "参加した回").padding(.top, 32)
                VStack(spacing: 12) {
                    if case .failure = history {
                        Text("履歴を読み込めませんでした").foregroundColor(Theme.sub)
                    } else if items.isEmpty {
                        Text("参加した回はまだありません").foregroundColor(Theme.sub)
                    }
                    ForEach(items, id: \.session.id) { item in row(item) }
                }
                SectionHeader(title: "完成した相手").padding(.top, 32)
                partners(completedPartners)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("履歴")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func summary(_ items: [HistoryEntry]) -> some View {
        let total = items.reduce(0) { $0 + $1.result.total }
        let completed = items.filter { $0.result.finishReason == .completed }.count
        return Figures(items: [
            .init(label: "参加", value: "\(items.count)", unit: "回"),
            .init(label: "完成", value: "\(completed)", unit: "回"),
            .init(label: "獲得", value: "\(total)", unit: "pt"),
        ])
        .padding(20)
        .kitCard()
    }

    private func tile(for outcome: FinishReason) -> Tile {
        switch outcome {
        case .completed: return .mint
        case .ended(.left): return .sky
        case .ended: return .sun
        case .cancelled: return .rose
        }
    }

    private func row(_ item: HistoryEntry) -> some View {
        let id = item.session.id
        let result = item.result
        let namesByID = Dictionary(item.session.participants.map { ($0.id, $0.nickname) }, uniquingKeysWith: { first, _ in first })
        let partnerNames = item.contacts.compactMap { namesByID[$0.partnerID] }
        let isOpen = expanded.contains(id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.25)) {
                    if isOpen { expanded.remove(id) } else { expanded.insert(id) }
                }
            } label: {
                HStack(spacing: 12) {
                    Text(result.finishReason.label)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 64, height: 28)
                        .background(Capsule().fill(tile(for: result.finishReason).gradient))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(JST.dayTime(item.session.startedAt)).font(.num(15, weight: .semibold)).foregroundColor(Theme.ink)
                            if result.isProvisional {
                                Text("仮").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.accent)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(Theme.soft))
                            }
                        }
                        Text(partnerNames.joined(separator: "、"))
                            .font(.system(size: 12)).foregroundColor(Theme.sub).lineLimit(1)
                    }
                    Spacer()
                    Text("+\(result.total)").font(.num(16, weight: .bold)).foregroundColor(Theme.ink)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.faint)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.tap)

            if isOpen {
                VStack(spacing: 8) {
                    Divider().overlay(Theme.line)
                    breakdownLine("基本", result.points.base)
                    breakdownLine("「？」", result.points.question)
                    breakdownLine("共通点", result.points.commonBonus)
                    breakdownLine("再会", result.points.reunionBonus)
                    breakdownLine("時間帯（1.5倍）", result.points.timeBonus)
                    if result.points.participation > 0 { breakdownLine("参加賞", result.points.participation) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .transition(.opacity)
            }
        }
        .kitCard()
    }

    private func breakdownLine(_ label: String, _ value: Int) -> some View {
        HStack {
            Text(label).font(.system(size: 13)).foregroundColor(Theme.sub)
            Spacer()
            Text(value > 0 ? "+\(value)" : "0").font(.num(14, weight: .semibold)).foregroundColor(value > 0 ? Theme.ink : Theme.faint)
        }
    }

    private func partners(_ completedPartners: [PartnerHistory]) -> some View {
        VStack(spacing: 0) {
            if completedPartners.isEmpty {
                Text("完成した相手はまだいません").foregroundColor(Theme.sub).padding(.vertical, 12)
            }
            ForEach(Array(completedPartners.enumerated()), id: \.element.partnerID) { i, p in
                HStack(spacing: 12) {
                    AvatarView(name: p.nickname, size: 36)
                    Text(p.nickname).font(.system(size: 15)).foregroundColor(Theme.ink)
                    Spacer()
                    Text("\(p.completionCount)回").font(.num(15, weight: .semibold)).foregroundColor(Theme.ink)
                    if p.completionCount >= 2 { Chip(text: "再会", tint: Theme.mint2) }
                }
                .padding(.vertical, 12)
                if i < completedPartners.count - 1 { Divider().overlay(Theme.line) }
            }
        }
        .padding(.horizontal, 16)
        .kitCard()
    }
}
