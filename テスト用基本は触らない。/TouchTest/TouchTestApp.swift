import SwiftUI

// アプリの入口。Xcodeが自動で作る「<プロジェクト名>App.swift」をこのファイルで置き換える。
@main
struct TouchTestApp: App {
    @StateObject private var tester = TouchTester()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(tester)
                .preferredColorScheme(.dark)
        }
    }
}
