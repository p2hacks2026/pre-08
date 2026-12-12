import SwiftUI

/// S10 リザルト。自分の役、ポイントの内訳、合計、レベルアップ（上がったときだけ）、触れ合った人の一覧。
/// 閉じるとホーム。
struct ResultView: View {
    @EnvironmentObject private var services: AppServices
    let result: ResultInfo

    private var partners: [PartnerDisplay] {
        let profile = result.myProfile ?? services.profileFields.sharedProfile
        return result.partners.map { PartnerDisplay(partner: $0, myProfile: profile) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    roleCard
                    if result.levelAfter > result.levelBefore {
                        levelUpCard.padding(.top, 16)
                    }
                    breakdownCard.padding(.top, 24)
                    partnersSection.padding(.top, 32)
                    PrimaryButton(title: "ホームへ") { services.quest.dismissResult() }
                        .padding(.top, 32)
                }
                .padding(.horizontal, Theme.padding)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("リザルト")
            .navigationBarTitleDisplayMode(.inline)
            .kitNavigationBar()
            .navigationDestination(for: PartnerDisplay.self) { p in
                PartnerProfileView(partner: p).kitNavigationBar()
            }
        }
        .tint(Theme.accent)
        .onAppear { Haptics.notify(.success) }
    }

    // MARK: - 役と合計

    private var roleCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text(result.reason.label)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.2)))
                if result.isProvisional {
                    Text("仮の結果")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.accent)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(Capsule().fill(Color.white))
                }
                Spacer()
            }

            HStack(spacing: 20) {
                Group {
                    if let role = result.role {
                        RoleMark(role: role, size: 88, color: Theme.accent)
                    } else {
                        Image(systemName: "questionmark").frame(width: 88, height: 88)
                            .foregroundColor(Theme.accent)
                    }
                }
                    .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white))
                    .popIn()
                VStack(alignment: .leading, spacing: 4) {
                    Text("あなたの役は").font(.system(size: 14)).foregroundColor(.white.opacity(0.8))
                    Text(roleName).font(.system(size: 28, weight: .bold))
                }
                Spacer()
            }
            .padding(.top, 20)

            Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1).padding(.vertical, 20)

            HStack(alignment: .firstTextBaseline) {
                Text("今回の合計").font(.system(size: 14)).foregroundColor(.white.opacity(0.8))
                Spacer()
                Text("+\(result.total)").font(.num(44, weight: .bold))
                Text("pt").font(.system(size: 16, weight: .medium)).foregroundColor(.white.opacity(0.8))
            }
            if result.isProvisional {
                Text("親機から確定した結果を受け取れなかったため、手元の点で出しています。あとでつながったときに直ります。")
                    .font(.system(size: 12)).foregroundColor(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
            }
        }
        .foregroundColor(.white)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.accentGradient))
        .kitShadow()
    }

    private var roleName: String {
        switch result.role {
        case .some(.bar): return "棒"
        case .some(.dot): return "丸"
        case .some(.question): return "「？」"
        case nil: return "未確定"
        }
    }

    // MARK: - レベルアップ

    private var levelUpCard: some View {
        HStack(spacing: 16) {
            Image(systemName: "arrow.up.circle")
                .font(.system(size: 28))
                .foregroundColor(.white)
                .frame(width: 56, height: 56)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Tile.mint.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text("レベルアップ！").font(.system(size: 17, weight: .bold)).foregroundColor(Theme.ink)
                Text("Lv.\(result.levelBefore) → Lv.\(result.levelAfter)").font(.num(15, weight: .semibold)).foregroundColor(Theme.mint2)
            }
            Spacer()
        }
        .padding(16)
        .kitCard()
        .popIn(delay: 0.4)
    }

    // MARK: - 内訳

    private var breakdownCard: some View {
        let b = result.breakdown
        let rows: [(String, String, Int)] = [
            ("基本", "完成・終了の点", b.base),
            ("「？」", "「？」に触れた／「？」として触れた", b.question),
            ("共通点", "プロフィールの一致", b.commonBonus),
            ("再会", "同じ相手と2回目以降の完成", b.reunionBonus),
            ("時間帯", "9:10と18:00の回は1.5倍", b.timeBonus),
            ("参加賞", "中止時の得点", b.participation),
        ]
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "ポイントの内訳")
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.0).font(.system(size: 15)).foregroundColor(Theme.ink)
                            Text(r.1).font(.system(size: 12)).foregroundColor(Theme.sub)
                        }
                        Spacer()
                        Text(r.2 > 0 ? "+\(r.2)" : "0")
                            .font(.num(18, weight: .bold))
                            .foregroundColor(r.2 > 0 ? Theme.ink : Theme.faint)
                    }
                    .padding(.vertical, 12)
                    if i < rows.count - 1 { Divider().overlay(Theme.line) }
                }
                Divider().overlay(Theme.ink.opacity(0.2))
                HStack {
                    Text("合計").font(.system(size: 16, weight: .bold)).foregroundColor(Theme.ink)
                    Spacer()
                    Text("\(result.total) pt").font(.num(20, weight: .bold)).foregroundColor(Theme.accent)
                }
                .padding(.vertical, 14)
            }
            .padding(.horizontal, 16)
            .kitCard()
        }
    }

    // MARK: - 触れ合った人

    private var partnersSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "触れ合った人")
            if result.partners.isEmpty {
                Text("今回はだれとも触れ合いませんでした")
                    .font(.system(size: 14)).foregroundColor(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .kitCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(partners.enumerated()), id: \.element.id) { i, p in
                        NavigationLink(value: p) {
                            HStack(spacing: 12) {
                                AvatarView(name: p.nickname, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.nickname).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                                    Text(p.commonItems.isEmpty ? "プロフィールを見る" : "共通点: \(p.commonItems.joined(separator: "、"))")
                                        .font(.system(size: 12)).foregroundColor(p.commonItems.isEmpty ? Theme.sub : Theme.accent)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.faint)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.tap)
                        if i < result.partners.count - 1 { Divider().overlay(Theme.line) }
                    }
                }
                .padding(.horizontal, 16)
                .kitCard()
            }
        }
    }
}
