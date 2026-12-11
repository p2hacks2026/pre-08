import SwiftUI

/// S05 探す（S09 抜けるの確認を重ねて出す）。
/// 画面を掲げて参加者の目印にする。役は出さない。
/// 2段階の近さの知らせ、残り時間、「抜ける」ボタン。棒と丸はライフ、「？」の人は貯まった点と上限。
struct SearchingView: View {
    @EnvironmentObject private var services: AppServices
    let info: SearchInfo
    let confirming: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 16)
                marker
                Spacer(minLength: 16)
                proximityCard
                statusCard.padding(.top, 12)
                GhostButton(title: "抜ける", systemImage: "rectangle.portrait.and.arrow.right") {
                    services.quest.requestLeave()
                }
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            .padding(.horizontal, Theme.padding)
            .accessibilityHidden(confirming)

            if confirming {
                // if-else は文なので、まとめて Group に入れてから transition をかける。
                Group {
                    if info.isConfirmingLeave {
                        ProgressView("確認中").padding(24).kitCard()
                    } else {
                        LeaveConfirmDialog()
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: confirming)
        .onChange(of: info.proximity) { p in
            // 近さが変わったら振動で知らせる（点滅はしない）
            switch p {
            case .none: break
            case .near: Haptics.impact(.light)
            case .veryNear: Haptics.impact(.heavy)
            }
        }
    }

    // MARK: - 残り時間

    private var topBar: some View {
        HStack {
            Text("クエスト中")
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.2)))
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("残り").font(.system(size: 13)).foregroundColor(.white.opacity(0.7))
                Text(JST.countdown(info.remainingSeconds)).font(.num(24, weight: .bold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("残り時間 \(JST.duration(info.remainingSeconds))")
        }
        .foregroundColor(.white)
        .padding(.top, 8)
    }

    // MARK: - 目印（掲げる）

    private var marker: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.white)
                    .shadow(color: Theme.ink.opacity(0.25), radius: 20, x: 0, y: 14)
                Circle()
                    .stroke(Theme.accent.opacity(0.15), lineWidth: 14)
                    .padding(18)
                VStack(spacing: 6) {
                    BangMark(size: 84, color: Theme.accent)
                    Text("あきこまーる！")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.accent)
                }
            }
            .frame(width: 220, height: 220)

            Text("画面を掲げて参加者を探そう")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("参加者の目印。画面を掲げて参加者を探そう")
    }

    // MARK: - 近さ

    private var proximityCard: some View {
        let title: String
        let detail: String
        let icon: String
        let level: Int
        switch info.proximity {
        case .none:
            title = "近くに参加者はいません"
            detail = "階を歩いて探してみよう"
            icon = "dot.radiowaves.right"
            level = 0
        case .near:
            title = "近くに参加者がいます"
            detail = "まわりを見てみよう"
            icon = "wave.3.right"
            level = 1
        case .veryNear:
            title = "すぐそばにいます！"
            detail = "iPhoneをくっつけて約1秒"
            icon = "iphone.radiowaves.left.and.right"
            level = 2
        }

        return HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .regular))
                .foregroundColor(level == 0 ? Theme.sub : .white)
                .frame(width: 52, height: 52)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(level == 0 ? AnyShapeStyle(Theme.soft) : AnyShapeStyle(level == 1 ? Tile.sky.gradient : Tile.mint.gradient))
                )
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 17, weight: .bold)).foregroundColor(Theme.ink)
                Text(detail).font(.system(size: 13)).foregroundColor(Theme.sub)
            }
            Spacer()
            // 3本のバーで近さを出す（形と数で分かるように。色だけに頼らない）
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<3) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i <= level ? Theme.accent : Theme.line)
                        .frame(width: 6, height: CGFloat(10 + i * 7))
                }
            }
            .accessibilityHidden(true)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white))
        .scaleEffect(level == 2 ? 1.03 : 1)
        .animation(.easeOut(duration: 0.3), value: level)
        .accessibilityElement(children: .combine)
    }

    // MARK: - ライフ / 「？」の点

    @ViewBuilder private var statusCard: some View {
        if let qp = info.questionPoints {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("「？」で貯まった点").font(.system(size: 13)).foregroundColor(.white.opacity(0.8))
                    Spacer()
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(qp.gained)").font(.num(22, weight: .bold))
                        Text("/ \(qp.cap) pt").font(.num(13, weight: .regular)).foregroundColor(.white.opacity(0.8))
                    }
                }
                ProgressBar(value: qp.cap > 0 ? Double(qp.gained) / Double(qp.cap) : 0, inverse: true)
                if qp.gained >= qp.cap {
                    Text("上限に届きました。これ以上は点が増えません").font(.system(size: 12)).foregroundColor(.white.opacity(0.8))
                }
            }
            .foregroundColor(.white)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.15)))
            .accessibilityElement(children: .combine)
        } else if let lives = info.lives {
            HStack {
                Text("ライフ").font(.system(size: 13)).foregroundColor(.white.opacity(0.8))
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0..<max(Rules.realtime.startingLives, lives), id: \.self) { i in
                        Image(systemName: i < lives ? "heart.fill" : "heart")
                            .font(.system(size: 20))
                            .foregroundColor(i < lives ? .white : .white.opacity(0.4))
                    }
                }
                Text("\(lives)").font(.num(20, weight: .bold)).frame(minWidth: 24, alignment: .trailing)
            }
            .foregroundColor(.white)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.15)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("ライフ 残り\(lives)")
        }
    }
}

/// S09 抜けるの確認。
struct LeaveConfirmDialog: View {
    @EnvironmentObject private var services: AppServices

    var body: some View {
        ZStack {
            Theme.ink.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { services.quest.cancelLeave() }

            VStack(alignment: .leading, spacing: 0) {
                Text("クエストを抜けますか？")
                    .font(.system(size: 20, weight: .bold)).foregroundColor(Theme.ink)
                Text("抜けると終了の点は0になりますが、それまでに得た点は残ります。抜けたあとは、この回に戻れません。")
                    .font(.system(size: 15)).foregroundColor(Theme.sub).lineSpacing(3)
                    .padding(.top, 8)
                PrimaryButton(title: "抜けてリザルトへ") { services.quest.confirmLeave() }
                    .padding(.top, 24)
                PrimaryButton(title: "続ける", variant: .secondary) { services.quest.cancelLeave() }
                    .padding(.top, 8)
            }
            .padding(24)
            .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Color.white))
            .padding(.horizontal, Theme.padding)
            .popIn()
        }
    }
}
