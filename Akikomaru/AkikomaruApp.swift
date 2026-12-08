import SwiftUI

@main
@MainActor
struct AkikomaruApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var services: AppServices?
    @State private var startupFailed = false

    var body: some Scene {
        WindowGroup {
            Group {
                if let services {
                    ContentView()
                        .environmentObject(services)
                        .onAppear { services.open() }
                } else if startupFailed {
                    VStack(spacing: 16) {
                        Text("アプリを起動できませんでした")
                        Button("再試行", action: start)
                    }
                } else {
                    ProgressView()
                }
            }
            .task {
                if services == nil && !startupFailed { start() }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .background { services?.appDidEnterBackground() }
                if phase == .active { services?.appWillEnterForeground() }
            }
        }
    }

    private func start() {
        #if DEBUG
        let backend: AppServices.Backend = ProcessInfo.processInfo.arguments.contains("--mock") ? .mock : .device
        #else
        let backend: AppServices.Backend = .device
        #endif
        services = try? AppServices(backend: backend)
        startupFailed = services == nil
    }
}
