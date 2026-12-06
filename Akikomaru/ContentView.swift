import SwiftUI

/// いちばん外側の画面。
/// 初回起動（S00）か、タブのある画面か。ゲーム中（S02〜S10）は全画面で重ねる。
struct ContentView: View {
    @EnvironmentObject private var quest: QuestController
    @StateObject private var chrome = AppChrome()

    var body: some View {
        ZStack {
            if case .onboarding = quest.state {
                OnboardingView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: quest.state == .onboarding)
        .environmentObject(chrome)
        .fullScreenCover(isPresented: playing) {
            PlayFlowView()
                .environmentObject(quest)
                .environmentObject(chrome)
        }
        .preferredColorScheme(.light)
    }

    /// ゲームの画面を出すかどうかは状態だけで決まる（画面からは閉じない）
    private var playing: Binding<Bool> {
        Binding(get: { quest.state.isPlaying }, set: { _ in })
    }
}
