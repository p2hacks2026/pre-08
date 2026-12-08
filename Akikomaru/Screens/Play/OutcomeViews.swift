import SwiftUI

/// S06 判定中。触れ合って約1秒たったとき、結果が届くまでの短い表示。
struct JudgingView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            ZStack {
                Circle().fill(Color.white.opacity(0.15)).frame(width: 160, height: 160)
                Image(systemName: "iphone.radiowaves.left.and.right")
                    .font(.system(size: 56, weight: .light))
                    .foregroundColor(.white)
            }
            .popIn()
            PlayHeadline(title: "判定中…", message: "iPhoneをそのまま少し待ってね")
            ProgressView().tint(.white).scaleEffect(1.3)
            Spacer()
        }
        .padding(.horizontal, Theme.padding)
        .onAppear { Haptics.impact(.medium) }
        .accessibilityElement(children: .combine)
    }
}

/// S07 判定結果。
struct OutcomeView: View {
    @EnvironmentObject private var services: AppServices
    let outcome: OutcomeInfo

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            content
            Spacer()
            PrimaryButton(title: buttonTitle, variant: .inverse) { services.quest.acknowledgeOutcome() }
                .padding(.bottom, 16)
        }
        .padding(.horizontal, Theme.padding)
        .onAppear {
            switch outcome {
            case .completed, .gainedAsQuestion: Haptics.notify(.success)
            case .sameMark, .touchedQuestion: Haptics.notify(.warning)
            case .alreadyTouched: Haptics.impact(.light)
            }
        }
    }

    private var buttonTitle: String {
        switch outcome {
        case .completed: return "リザルトへ"
        case .sameMark(let l): return l == 0 ? "つぎへ" : "探すのにもどる"
        case .touchedQuestion(let l): return l == 0 ? "つぎへ" : "探すのにもどる"
        default: return "探すのにもどる"
        }
    }

    private var completionRole: Role? {
        let role = services.deviceController?.completionRole
            ?? (services.quest as? MockQuestController)?.completionRole
        switch role {
        case .some(.bar), .some(.dot): return role
        default: return nil
        }
    }

    @ViewBuilder private var content: some View {
        switch outcome {
        case let .completed(base, common, reunion):
            let role = completionRole
            let delay = role.map { CompletionCelebration.duration(for: $0) } ?? 0.3
            VStack(spacing: 0) {
                Group {
                    if let role {
                        CompletionCelebration(role: role, size: 160)
                    } else {
                        symbol("exclamationmark", tile: .mint)
                    }
                }
                .frame(width: 160, height: 160)
                PlayHeadline(title: "「！」完成！", message: "棒と丸がそろいました")
                    .padding(.top, 16)
                    .popIn(delay: delay - 0.1)
                VStack(spacing: 0) {
                    pointRow("完成", base)
                    if common > 0 {
                        Divider().overlay(Theme.line)
                        pointRow("共通点ボーナス", common)
                    }
                    if reunion > 0 {
                        Divider().overlay(Theme.line)
                        pointRow("再会ボーナス", reunion)
                    }
                }
                .padding(.horizontal, 20)
                .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white))
                .padding(.top, 32)
                .popIn(delay: delay + 0.2)
            }

        case .sameMark(let livesLeft):
            // 本人の記号は出さない（何回でも探し直せるので、ここで分かると意味がなくなる）
            VStack(spacing: 0) {
                MismatchBump(size: 160)
                PlayHeadline(title: "同じ記号同士でした",
                             message: "「！」にはなりませんでした。\n2人ともライフが1減りました")
                    .padding(.top, 16)
                    .popIn(delay: MismatchBump.duration - 0.2)
                livesBox(livesLeft).padding(.top, 32)
            }

        case .touchedQuestion(let livesLeft):
            VStack(spacing: 0) {
                Text("？").font(.system(size: 120, weight: .heavy)).foregroundColor(.white).popIn()
                PlayHeadline(title: "「？」の人でした", message: "+1点・ライフ−1")
                    .padding(.top, 8)
                HStack(spacing: 12) {
                    deltaBox(label: "ポイント", value: "+1", unit: "pt")
                    livesBox(livesLeft)
                }
                .padding(.top, 32)
            }

        case let .gainedAsQuestion(added, total, cap):
            VStack(spacing: 0) {
                Text("？").font(.system(size: 120, weight: .heavy)).foregroundColor(.white).popIn()
                PlayHeadline(title: added > 0 ? "+\(added)点！" : "+0点",
                             message: added > 0 ? "触れた相手の数だけ点が貯まります" : "上限に届いているため、点は増えません")
                    .padding(.top, 8)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("「？」の累計").font(.system(size: 13)).foregroundColor(Theme.sub)
                        Spacer()
                        Text("\(total)").font(.num(28, weight: .bold)).foregroundColor(Theme.ink)
                        Text("/ \(cap) pt").font(.num(14, weight: .regular)).foregroundColor(Theme.sub)
                    }
                    ProgressBar(value: cap > 0 ? Double(total) / Double(cap) : 0)
                }
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white))
                .padding(.top, 32)
            }

        case .alreadyTouched:
            VStack(spacing: 0) {
                symbol("arrow.triangle.2.circlepath", tile: .sky)
                PlayHeadline(title: "触れたことがある相手です", message: "同じ回で同じ相手とは一度だけ。\n点もライフも変わりません。ほかの人を探そう")
                    .padding(.top, 24)
            }
        }
    }

    private func symbol(_ name: String, tile: Tile) -> some View {
        Image(systemName: name)
            .font(.system(size: 48, weight: .regular))
            .foregroundColor(.white)
            .frame(width: 120, height: 120)
            .background(Circle().fill(tile.gradient))
            .shadow(color: Theme.ink.opacity(0.25), radius: 14, x: 0, y: 10)
            .popIn()
    }

    private func pointRow(_ label: String, _ value: Int) -> some View {
        HStack {
            Text(label).font(.system(size: 15)).foregroundColor(Theme.ink)
            Spacer()
            Text("+\(value)").font(.num(20, weight: .bold)).foregroundColor(Theme.accent)
            Text("pt").font(.system(size: 13)).foregroundColor(Theme.sub)
        }
        .frame(height: 52)
    }

    private func livesBox(_ lives: Int) -> some View {
        VStack(spacing: 8) {
            Text("残りのライフ").font(.system(size: 12)).foregroundColor(Theme.sub)
            HStack(spacing: 4) {
                ForEach(0..<max(lives, 1), id: \.self) { _ in
                    Image(systemName: lives > 0 ? "heart.fill" : "heart")
                        .foregroundColor(lives > 0 ? Theme.accent : Theme.faint)
                }
            }
            Text("\(lives)").font(.num(24, weight: .bold)).foregroundColor(Theme.ink)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("残りのライフ \(lives)")
    }

    private func deltaBox(label: String, value: String, unit: String) -> some View {
        VStack(spacing: 8) {
            Text(label).font(.system(size: 12)).foregroundColor(Theme.sub)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.num(32, weight: .bold)).foregroundColor(Theme.accent)
                Text(unit).font(.system(size: 13)).foregroundColor(Theme.sub)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(maxHeight: .infinity)
        .padding(.vertical, 20)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white))
    }
}

/// S08 終わり。ライフ0、タイムオーバー、最後の1人、抜けた。終了の点を足してリザルトへ（処理側が進める）。
struct EndedView: View {
    let reason: EndReason

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 48, weight: .regular))
                .foregroundColor(.white)
                .frame(width: 120, height: 120)
                .background(Circle().fill(tile.gradient))
                .shadow(color: Theme.ink.opacity(0.25), radius: 14, x: 0, y: 10)
                .popIn()
            PlayHeadline(eyebrow: "クエスト終了", title: title, message: message)
            Spacer()
            HStack(spacing: 8) {
                ProgressView().tint(.white)
                Text("リザルトを準備しています").font(.system(size: 14)).foregroundColor(.white.opacity(0.85))
            }
            .padding(.bottom, 32)
        }
        .padding(.horizontal, Theme.padding)
        .onAppear { Haptics.notify(.warning) }
    }

    private var title: String {
        switch reason {
        case .livesOut: return "ライフがなくなりました"
        case .timeUp: return "タイムアップ"
        case .lastOne: return "最後の1人になりました"
        case .noPair: return "完成できる相手がいなくなりました"
        case .left: return "クエストを抜けました"
        }
    }

    private var message: String {
        switch reason {
        case .livesOut, .timeUp, .lastOne, .noPair: return "おつかれさま！終了の点が加わります"
        case .left: return "終了の点は0。それまでに得た点は残ります"
        }
    }

    private var icon: String {
        switch reason {
        case .livesOut: return "heart.slash"
        case .timeUp: return "timer"
        case .lastOne, .noPair: return "person.crop.circle.badge.checkmark"
        case .left: return "rectangle.portrait.and.arrow.right"
        }
    }

    private var tile: Tile {
        switch reason {
        case .livesOut: return .sun
        case .timeUp: return .sky
        case .lastOne, .noPair: return .mint
        case .left: return .sky
        }
    }
}
