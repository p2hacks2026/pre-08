import SwiftUI

/// タブのある画面のまとめ役。Web版デモの App.tsx / Shell.tsx に当たる。
struct MainTabView: View {
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                ZStack {
                    ForEach(AppTab.allCases) { t in
                        TabStack(tab: t)
                            .opacity(chrome.tab == t ? 1 : 0)
                            .allowsHitTesting(chrome.tab == t)
                            .accessibilityHidden(chrome.tab != t)
                    }
                }
                BottomBar()
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)

            if let text = chrome.toastText {
                ToastView(text: text)
                    .padding(.bottom, 96)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(2)
            }

            DrawerView()
                .zIndex(3)
        }
        .background(Theme.bg.ignoresSafeArea())
        .animation(.easeOut(duration: 0.2), value: chrome.tab)
    }
}

/// タブごとの画面の積み重ね
private struct TabStack: View {
    let tab: AppTab
    @EnvironmentObject private var chrome: AppChrome
    @EnvironmentObject private var services: AppServices

    var body: some View {
        NavigationStack(path: chrome.path(for: tab)) {
            root
                .navigationTitle(tab.navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button { chrome.drawerOpen = true } label: {
                            Image(systemName: "line.3.horizontal").foregroundColor(Theme.ink)
                        }
                        .accessibilityLabel("メニュー")
                    }
                    if tab == .home {
                        // ホームのタイトルはスクロールで引っ込む（メニューとベルはそのまま）
                        ToolbarItem(placement: .principal) {
                            CollapsingTitle(text: tab.navigationTitle, hidden: chrome.homeTitleHidden)
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        BellButton(unread: services.questionBoard.unreadCount) { chrome.push(.inbox) }
                    }
                }
                .navigationDestination(for: Route.self) { route in
                    RouteView(route: route)
                }
                .kitNavigationBar()
        }
        .tint(Theme.accent)
    }

    @ViewBuilder private var root: some View {
        switch tab {
        case .home: HomeView()
        case .host: HostBoardView()
        case .chiebukuro: ChiebukuroView()
        case .ranking: RankingView()
        case .profile: ProfileView()
        }
    }
}

/// 行き先ごとの画面
struct RouteView: View {
    let route: Route

    var body: some View {
        Group {
            switch route {
            case .history: HistoryView()
            case .hostCreate: HostCreateView()
            case .hostDetail(let id): HostDetailView(id: id)
            case .partner(let p): PartnerProfileView(partner: p)
            case .profileSettings: ProfileSettingsView()
            case .commonInterests: CommonInterestsView()
            case .achievements: AchievementsView()
            case .notifications: NotificationsView()
            case .demoSettings: DemoSettingsView()
            case .inbox: InboxView()
            case .question(let id): QuestionDetailView(questionID: id)
            case .askQuestion: AskQuestionView()
            case .answerHistory: AnswerHistoryView()
            case .timetable: TimetableSettingsView().navigationTitle("課題・時間割設定")
            }
        }
        .kitNavigationBar()
    }
}

extension View {
    /// ナビゲーションバーを背景色にそろえる
    func kitNavigationBar() -> some View {
        self
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

/// 下のタブバー（白、上の角丸、選択中は紫と点）
private struct BottomBar: View {
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { t in
                let active = chrome.tab == t
                Button {
                    if chrome.tab == t { chrome.switchTab(t) } else { chrome.tab = t }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: t.icon)
                            .font(.system(size: 20))
                        Text(t.title)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Circle()
                            .fill(active ? Theme.accent : .clear)
                            .frame(width: 4, height: 4)
                    }
                    .foregroundColor(active ? Theme.accent : Theme.faint)
                    .frame(maxWidth: .infinity)
                    .frame(height: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tap)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(.top, 4)
        .background(
            UnevenTopRoundedRectangle(radius: 28)
                .fill(Color.white)
                .shadow(color: Color(hex: 0x4C3CA0, opacity: 0.15), radius: 12, x: 0, y: -6)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

/// 上の2つの角だけ丸い四角（iOS 16 でも使えるように自前で書く）
struct UnevenTopRoundedRectangle: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.height / 2, rect.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.maxY))
        p.addLine(to: CGPoint(x: 0, y: r))
        p.addArc(center: CGPoint(x: r, y: r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX - r, y: 0))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: r), radius: r, startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
