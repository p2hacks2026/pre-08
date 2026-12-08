import SwiftUI

/// S11 相手のプロフィール（サンプル。F6、F9）
struct PartnerProfileView: View {
    let partner: PartnerDisplay

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ProfileHeaderCard(name: partner.nickname, level: nil, profile: partner.profile)

                if !partner.commonItems.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("あなたとの共通点", systemImage: "sparkles")
                            .font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                        FlowTags(tags: partner.commonItems, highlighted: true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .kitCard()
                    .padding(.top, 16)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("ひとこと").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    Text(partner.profile.bio).font(.system(size: 15)).foregroundColor(Theme.ink).lineSpacing(4)
                    Text("好きなこと・タグ").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink).padding(.top, 8)
                    FlowTags(tags: partner.profile.tags, highlighted: false)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitCard()
                .padding(.top, 16)

                Text("プロフィールはサンプルです（仮実装）")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
                    .padding(.top, 16)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 8)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(partner.nickname)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// プロフィールの頭（紫のカード）
struct ProfileHeaderCard: View {
    var name: String
    var level: Int?
    var profile: SampleProfile

    var body: some View {
        HStack(spacing: 16) {
            AvatarView(name: name, size: 64, inverse: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 22, weight: .bold))
                Text("\(profile.faculty) \(profile.grade)").font(.system(size: 14)).foregroundColor(.white.opacity(0.85))
                if let level {
                    Text("Lv.\(level)").font(.num(14, weight: .semibold)).foregroundColor(.white.opacity(0.85))
                }
            }
            Spacer()
        }
        .foregroundColor(.white)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.accentGradient))
        .kitShadow()
    }
}

/// タグを折り返して並べる
struct FlowTags: View {
    var tags: [String]
    var highlighted: Bool

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(tags, id: \.self) { t in
                Text(t)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(highlighted ? .white : Theme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(
                        Capsule().fill(highlighted ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.soft))
                    )
            }
        }
    }
}

/// 折り返しのレイアウト（iOS 16 の Layout）
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}
