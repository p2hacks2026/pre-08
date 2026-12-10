import SwiftUI

/// S11 相手のプロフィール（F6、F9）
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
                    Text("共通点タグ").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    FlowTags(tags: partner.profile.tags, highlighted: false)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitCard()
                .padding(.top, 16)

                Text("ひとことは本人の端末にだけ保存されます。")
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
    var profile: ProfileFields
    var showsLocalDetails = false
    /// true なら後ろのカードを置かず、背景の上にそのまま出す（自分のプロフィールのタブ）
    var plain = false

    var body: some View {
        let subColor = plain ? Theme.sub : Color.white.opacity(0.85)
        let content = HStack(spacing: 16) {
            AvatarView(name: name, size: 64, inverse: !plain)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 22, weight: .bold))
                let affiliation = [profile.faculty, profile.course, profile.grade].filter { !$0.isEmpty }.joined(separator: " ")
                if !affiliation.isEmpty {
                    Text(affiliation).font(.system(size: 14)).foregroundColor(subColor)
                }
                if showsLocalDetails {
                    if !profile.bio.isEmpty { Text(profile.bio).font(.system(size: 14)) }
                    if !profile.tags.isEmpty { FlowTags(tags: profile.tags, highlighted: false) }
                }
                if let level {
                    Text("Lv.\(level)").font(.num(14, weight: .semibold)).foregroundColor(subColor)
                }
            }
            Spacer()
        }
        if plain {
            content
                .foregroundColor(Theme.ink)
                .padding(.vertical, 8)
        } else {
            content
                .foregroundColor(.white)
                .padding(24)
                .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.accentGradient))
                .kitShadow()
        }
    }
}

/// タグを折り返して並べる
struct FlowTags: View {
    var tags: [String]
    var highlighted: Bool

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                Text(tag)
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
