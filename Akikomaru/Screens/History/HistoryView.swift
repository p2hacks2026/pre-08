import SwiftUI

/// S13 履歴（F8）。参加したすべての回（完成、失敗、途中終了、中止）。日時、結果、相手、内訳。完成した相手ごとの回数。
/// いまはサンプル。本物は HistoryStore から受け取る。
struct HistoryView: View {
    @State private var expanded: Set<String> = []

    var body: some View {
        let items = SampleData.history()
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                summary(items)
                SectionHeader(title: "参加した回").padding(.top, 32)
                VStack(spacing: 12) {
                    ForEach(items) { item in row(item) }
                }
                SectionHeader(title: "完成した相手").padding(.top, 32)
                partners
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("履歴")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func summary(_ items: [SampleData.HistoryItem]) -> some View {
        let total = items.reduce(0) { $0 + $1.total }
        let completed = items.filter { $0.outcome == .completed }.count
        return Figures(items: [
            .init(label: "参加", value: "\(items.count)", unit: "回"),
            .init(label: "完成", value: "\(completed)", unit: "回"),
            .init(label: "獲得", value: "\(total)", unit: "pt"),
        ])
        .padding(20)
        .kitCard()
    }

    private func tile(for outcome: SampleData.HistoryOutcome) -> Tile {
        switch outcome {
        case .completed: return .mint
        case .failed: return .sun
        case .left: return .sky
        case .cancelled: return .rose
        }
    }

    private func row(_ item: SampleData.HistoryItem) -> some View {
        let isOpen = expanded.contains(item.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.25)) {
                    if isOpen { expanded.remove(item.id) } else { expanded.insert(item.id) }
                }
            } label: {
                HStack(spacing: 12) {
                    Text(item.outcome.rawValue)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 64, height: 28)
                        .background(Capsule().fill(tile(for: item.outcome).gradient))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(JST.dayTime(item.startAt)).font(.num(15, weight: .semibold)).foregroundColor(Theme.ink)
                            if item.isProvisional {
                                Text("仮").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.accent)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(Theme.soft))
                            }
                        }
                        Text(item.partners.isEmpty ? item.detail : "\(item.detail)・\(item.partners.joined(separator: "、"))")
                            .font(.system(size: 12)).foregroundColor(Theme.sub).lineLimit(1)
                    }
                    Spacer()
                    Text("+\(item.total)").font(.num(16, weight: .bold)).foregroundColor(Theme.ink)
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
                    breakdownLine("基本", item.breakdown.base)
                    breakdownLine("「？」", item.breakdown.question)
                    breakdownLine("共通点", item.breakdown.common)
                    breakdownLine("再会", item.breakdown.reunion)
                    breakdownLine("時間帯（1.5倍）", item.breakdown.timeBonus)
                    if item.award > 0 { breakdownLine("参加賞", item.award) }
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

    private var partners: some View {
        VStack(spacing: 0) {
            ForEach(Array(SampleData.completedPartners.enumerated()), id: \.offset) { i, p in
                HStack(spacing: 12) {
                    AvatarView(name: p.name, size: 36)
                    Text(p.name).font(.system(size: 15)).foregroundColor(Theme.ink)
                    Spacer()
                    Text("\(p.count)回").font(.num(15, weight: .semibold)).foregroundColor(Theme.ink)
                    if p.count >= 2 { Chip(text: "再会", tint: Theme.mint2) }
                }
                .padding(.vertical, 12)
                if i < SampleData.completedPartners.count - 1 { Divider().overlay(Theme.line) }
            }
        }
        .padding(.horizontal, 16)
        .kitCard()
    }
}
