import SwiftUI

/// いちばん外側の画面。
/// 初回起動（S00）か、タブのある画面か。ゲーム中（S02〜S10）は全画面で重ねる。
struct ContentView: View {
    @EnvironmentObject private var services: AppServices
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var chrome = AppChrome()
    @State private var storageAlertVisible = false

    var body: some View {
        ZStack {
            if case .onboarding = services.quest.state {
                OnboardingView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: services.quest.state == .onboarding)
        .environmentObject(chrome)
        .fullScreenCover(isPresented: playing) {
            PlayFlowView()
                .environmentObject(services)
                .environmentObject(chrome)
        }
        .preferredColorScheme(.light)
        .alert("保存エラー", isPresented: Binding(
            get: { !services.quest.state.isPlaying && services.storageError != nil && storageAlertVisible },
            set: { storageAlertVisible = $0 }
        )) {
            Button("閉じる", role: .cancel) { storageAlertVisible = false }
        } message: {
            Text(services.storageError ?? "")
        }
        .onAppear { storageAlertVisible = services.storageError != nil }
        .onChange(of: services.storageError) { storageAlertVisible = $0 != nil }
        .onChange(of: services.quest.state == .onboarding) { onboarding in
            if !onboarding && scenePhase == .active { services.checkAttendanceOnForeground() }
        }
    }

    /// ゲームの画面を出すかどうかは状態だけで決まる（画面からは閉じない）
    private var playing: Binding<Bool> {
        Binding(get: { services.quest.state.isPlaying }, set: { _ in })
    }
}
