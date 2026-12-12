import SwiftUI

/// 下のタブ（Web版デモの4つに、質問箱を足した5つ）
enum AppTab: String, CaseIterable, Identifiable {
    case home, chiebukuro, host, ranking, profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "ホーム"
        case .host: return "募集"
        case .chiebukuro: return "質問箱！"
        case .ranking: return "ランキング"
        case .profile: return "プロフィール"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .host: return "megaphone"
        case .chiebukuro: return "exclamationmark.square"
        case .ranking: return "trophy"
        case .profile: return "person"
        }
    }

    var navigationTitle: String {
        switch self {
        case .home: return "あきこまーる！"
        case .host: return "ホストの掲示板"
        case .chiebukuro: return "質問箱！"
        case .ranking: return "ランキング"
        case .profile: return "プロフィール"
        }
    }
}

/// 画面の行き先（ゲームの画面以外）
enum Route: Hashable {
    case history               // S13
    case hostCreate            // S15
    case hostDetail(String)    // S16
    case partner(PartnerDisplay) // S11
    case profileSettings       // S17
    case commonInterests
    case achievements          // S18
    case notifications         // S19
    case demoSettings          // S20
    case inbox                 // お知らせ（右上のベル）
    case question(UUID)        // 知恵袋の質問の詳細
    case askQuestion           // 質問箱に質問する
    case answerHistory         // 質問箱で自分が回答した履歴（メニューからだけ開く）
    case timetable             // 課題・時間割設定（仮）
}

/// タブ、画面の積み重ね、メニュー、トーストをまとめて持つ（見た目の状態だけ。ゲームの状態は持たない）
@MainActor
final class AppChrome: ObservableObject {
    @Published var tab: AppTab = .home
    @Published var paths: [AppTab: [Route]] = [:]
    @Published var drawerOpen = false
    /// ホームを下にスクロールしたら上の「あきこまーる！」を引っ込める（上にスクロールで戻す）
    @Published var homeTitleHidden = false
    @Published var toastText: String?

    private var toastTask: Task<Void, Never>?

    func path(for tab: AppTab) -> Binding<[Route]> {
        Binding(
            get: { self.paths[tab] ?? [] },
            set: { self.paths[tab] = $0 }
        )
    }

    func switchTab(_ t: AppTab) {
        tab = t
        paths[t] = []
    }

    /// タブを切り替えて画面を開く
    func open(_ route: Route, in t: AppTab) {
        tab = t
        paths[t] = [route]
    }

    func push(_ route: Route) {
        paths[tab, default: []].append(route)
    }

    /// いちばん上の画面を別の画面に置き換える（投稿したあと、その詳細を出すときなど）
    func replaceTop(with route: Route) {
        var path = paths[tab] ?? []
        if !path.isEmpty { path.removeLast() }
        path.append(route)
        paths[tab] = path
    }

    func toast(_ text: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.25)) { toastText = text }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard let self, !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { self.toastText = nil }
        }
    }
}
