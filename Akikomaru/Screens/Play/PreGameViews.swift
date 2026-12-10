import SwiftUI

/// S02 待機。締切で2人以上のとき。開始までの残り秒数と参加人数。
struct WaitingView: View {
    let secondsLeft: Int
    let participantCount: Int

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            PlayHeadline(eyebrow: "締め切りました", title: "まもなく開始", message: "アプリを開いたまま待っていてね")

            ZStack {
                Circle().stroke(Color.white.opacity(0.2), lineWidth: 10)
                VStack(spacing: 4) {
                    Text("\(secondsLeft)")
                        .font(.num(72, weight: .bold))
                    Text("秒後に開始").font(.system(size: 14)).foregroundColor(.white.opacity(0.8))
                }
                .foregroundColor(.white)
            }
            .frame(width: 200, height: 200)
            .padding(.top, 40)
            .animation(.easeOut(duration: 0.3), value: secondsLeft)

            HStack(spacing: 8) {
                Image(systemName: "person.2")
                Text("参加 \(participantCount)人").font(.num(16, weight: .semibold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 20).frame(height: 44)
            .background(Capsule().fill(Color.white.opacity(0.18)))
            .padding(.top, 40)

            Spacer()
            Text("役と集まる階は開始のときに出ます")
                .font(.system(size: 13)).foregroundColor(.white.opacity(0.7))
                .padding(.bottom, 24)
        }
        .padding(.horizontal, Theme.padding)
        .accessibilityElement(children: .combine)
    }
}

/// S03 中止。締切で2人未満のとき。参加賞を出す。閉じるとホーム。
struct CancelledView: View {
    @EnvironmentObject private var services: AppServices
    let award: Int

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "moon.zzz")
                .font(.system(size: 44))
                .foregroundColor(.white)
                .frame(width: 96, height: 96)
                .background(Circle().fill(Tile.sky.gradient))
                .tileShadow()
                .popIn()
            Text("今回は中止")
                .font(.system(size: 28, weight: .bold)).foregroundColor(Theme.ink)
                .padding(.top, 24)
            Text("締切のときに参加者が2人に満たなかったため、\nこの回は開催しませんでした。")
                .font(.system(size: 15)).foregroundColor(Theme.sub)
                .multilineTextAlignment(.center).lineSpacing(3)
                .padding(.top, 8)

            VStack(spacing: 4) {
                Text("参加賞").font(.system(size: 13)).foregroundColor(Theme.sub)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("+\(award)").font(.num(40, weight: .bold)).foregroundColor(Theme.ink)
                    Text("pt").font(.system(size: 16, weight: .medium)).foregroundColor(Theme.sub)
                }
                Text("履歴とXPに入ります").font(.system(size: 12)).foregroundColor(Theme.sub)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .kitCard()
            .padding(.top, 32)

            Spacer()
            PrimaryButton(title: "ホームへ") { services.quest.dismissResult() }
                .padding(.bottom, 16)
        }
        .padding(.horizontal, Theme.padding)
    }
}

/// 参加や開始に失敗したとき（例: 手動開始で1人しかいない）。閉じるとホーム。
struct JoinFailedView: View {
    @EnvironmentObject private var services: AppServices
    let message: String

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "antenna.radiowaves.left.and.right.slash")
                .font(.system(size: 40))
                .foregroundColor(.white)
                .frame(width: 96, height: 96)
                .background(Circle().fill(Tile.sun.gradient))
                .tileShadow()
                .popIn()
            Text("始められませんでした")
                .font(.system(size: 26, weight: .bold)).foregroundColor(Theme.ink)
                .padding(.top, 24)
            Text(message)
                .font(.system(size: 15)).foregroundColor(Theme.sub)
                .multilineTextAlignment(.center).lineSpacing(3)
                .padding(.top, 8)
            Spacer()
            PrimaryButton(title: "ホームへ") { services.quest.dismissResult() }
                .padding(.bottom, 16)
        }
        .padding(.horizontal, Theme.padding)
    }
}

/// S04 開始。スタートと集まる階。「？」の人にだけ「？」と出す。棒と丸の人には役を出さない。
struct StartedView: View {
    let floor: Int
    let isQuestion: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Text("スタート！")
                .font(.system(size: 36, weight: .heavy))
                .foregroundColor(.white)
                .popIn()

            VStack(spacing: 4) {
                Text("集まる階").font(.system(size: 14)).foregroundColor(Theme.sub)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(floor)").font(.num(88, weight: .bold))
                    Text("階").font(.system(size: 28, weight: .bold))
                }
                .foregroundColor(Theme.accent)
                Text("全員同じ階に集まろう").font(.system(size: 13)).foregroundColor(Theme.sub)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Color.white))
            .shadow(color: Theme.ink.opacity(0.25), radius: 16, x: 0, y: 12)
            .padding(.top, 32)
            .popIn(delay: 0.15)

            if isQuestion {
                VStack(spacing: 8) {
                    Text("？")
                        .font(.system(size: 96, weight: .heavy))
                        .foregroundColor(.white)
                        .popIn(delay: 0.5)
                    Text("あなたは「？」の人")
                        .font(.system(size: 20, weight: .bold)).foregroundColor(.white)
                    Text("触れた相手ごとに点が入ります。ライフはありません。\nほかの人には「？」だと言わないでね。")
                        .font(.system(size: 14)).foregroundColor(.white.opacity(0.8))
                        .multilineTextAlignment(.center).lineSpacing(3)
                }
                .padding(.top, 32)
            } else {
                Text("あなたの役はひみつ。\niPhoneを近づけて、相手と「！」を完成させよう。")
                    .font(.system(size: 15))
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center).lineSpacing(4)
                    .padding(.top, 32)
            }
            Spacer()
            Text("制限時間10分（移動時間も含む）")
                .font(.system(size: 13)).foregroundColor(.white.opacity(0.7))
                .padding(.bottom, 24)
        }
        .padding(.horizontal, Theme.padding)
        .onAppear { Haptics.notify(.success) }
    }
}
