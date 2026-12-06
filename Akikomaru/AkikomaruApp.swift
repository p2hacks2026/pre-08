import SwiftUI

@main
struct AkikomaruApp: App {
    /// 画面とゲームをつなぐ窓口。
    /// いまは台本どおりに状態を流す MockQuestController。本物ができたらここだけ差し替える。
    @StateObject private var quest: QuestController = MockQuestController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(quest)
        }
    }
}
