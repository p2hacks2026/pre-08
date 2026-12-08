import SwiftUI
import UIKit

/// ゲームの画面（S02〜S10）。QuestController の状態だけを見て切り替える。
/// 画面の移り方: S02/S03 → S04 → S05 ⇄ S06 → S07 → S05/S08/S10、S05 → S09 → S10、S08 → S10 → S01
/// 切り替えはフェードだけ（急な画面の切り替えをしない）。
struct PlayFlowView: View {
    @EnvironmentObject private var services: AppServices

    var body: some View {
        ZStack {
            background.ignoresSafeArea()

            screen
                .id(services.quest.state.screenKey)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.4), value: services.quest.state.screenKey)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }   // プレイ中は自動ロックを止める
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .safeAreaInset(edge: .top) {
            if let message = services.storageError {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .padding(8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.horizontal, 16)
            }
        }
        .interactiveDismissDisabled()
    }

    @ViewBuilder private var background: some View {
        switch services.quest.state {
        case .result, .cancelled, .joinFailed:
            Theme.bg
        default:
            Theme.accentGradient
        }
    }

    @ViewBuilder private var screen: some View {
        switch services.quest.state {
        case .waiting(let secondsLeft, let count):
            WaitingView(secondsLeft: secondsLeft, participantCount: count)
        case .cancelled(let award):
            CancelledView(award: award)
        case .joinFailed(let message):
            JoinFailedView(message: message)
        case .started(let floor, let isQuestion):
            StartedView(floor: floor, isQuestion: isQuestion)
        case .searching(let info):
            SearchingView(info: info, confirming: false)
        case .confirmingLeave(let info):
            SearchingView(info: info, confirming: true)
        case .judging:
            JudgingView()
        case .outcome(let outcome):
            OutcomeView(outcome: outcome)
        case .ended(let reason):
            EndedView(reason: reason)
        case .result(let result):
            ResultView(result: result)
        case .onboarding, .home:
            Color.clear
        }
    }
}

// MARK: - 共通

/// 紫の画面の中央に置く、白い文字の見出しのまとまり
struct PlayHeadline: View {
    var eyebrow: String? = nil
    var title: String
    var message: String? = nil

    var body: some View {
        VStack(spacing: 8) {
            if let eyebrow {
                Text(eyebrow)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.2)))
            }
            Text(title)
                .font(.system(size: 28, weight: .bold))
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(.system(size: 15))
                    .foregroundColor(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }
        }
        .foregroundColor(.white)
    }
}

/// 1回だけ拡大しながら現れる（「！」「？」の演出。繰り返さない）
struct PopIn: ViewModifier {
    var delay: Double = 0
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown ? 1 : 0.6)
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.7).delay(delay)) { shown = true }
            }
    }
}

extension View {
    func popIn(delay: Double = 0) -> some View { modifier(PopIn(delay: delay)) }
}

enum Haptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}
