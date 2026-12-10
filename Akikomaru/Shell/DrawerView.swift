import SwiftUI

/// 左から出るメニュー（Web版デモの Drawer）
struct DrawerView: View {
    @EnvironmentObject private var chrome: AppChrome
    @EnvironmentObject private var services: AppServices

    var body: some View {
        ZStack(alignment: .leading) {
            if chrome.drawerOpen {
                Theme.ink.opacity(0.4)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                    .transition(.opacity)
                    .accessibilityLabel("メニューを閉じる")
                    .accessibilityAddTraits(.isButton)

                panel
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.easeOut(duration: 0.28), value: chrome.drawerOpen)
    }

    private var panel: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 20)).foregroundColor(Theme.ink)
                            .frame(width: 48, height: 48)
                    }
                    .accessibilityLabel("閉じる")
                }
                .padding(.horizontal, 8)

                Button {
                    go(.profile, nil)
                } label: {
                    HStack(spacing: 16) {
                        AvatarView(name: services.displayNickname.isEmpty ? "？" : services.displayNickname, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(services.displayNickname).font(.system(size: 16, weight: .bold)).foregroundColor(Theme.ink)
                            Text(levelText).font(.num(14, weight: .regular)).foregroundColor(Theme.sub)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.faint)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                }
                .buttonStyle(.tap)

                if case .home(let info) = services.quest.state {
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressBar(value: info.levelProgress)
                        Text("次のレベルまで \(info.xpToNext) XP").font(.num(12, weight: .regular)).foregroundColor(Theme.sub)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }

                Divider().overlay(Theme.line)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        group("記録") {
                            item("clock.arrow.circlepath", "履歴とポイントの内訳") { go(.home, .history) }
                            item("rosette", "実績と報酬") { go(.profile, .achievements) }
                        }
                        group("みんなで") {
                            item("questionmark.bubble", "未来大知恵袋") { go(.chiebukuro, nil) }
                            item("bell", "お知らせ") { go(.home, .inbox) }
                        }
                        group("設定") {
                            item("bell", "通知と参加予約") { go(.home, .notifications) }
                            item("person.text.rectangle", "プロフィール設定") { go(.profile, .profileSettings) }
                            item("play.rectangle", "デモ設定", note: services.displayDemoMode ? "オン" : nil) { go(.home, .demoSettings) }
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
            .padding(.top, geo.safeAreaInsets.top > 0 ? 0 : 16)
            .frame(width: geo.size.width * 0.8, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(
                Color.white
                    .clipShape(RoundedCornerRight(radius: 32))
                    .ignoresSafeArea()
            )
        }
    }

    private var levelText: String {
        if case .home(let info) = services.quest.state { return "Lv.\(info.level)・累計 \(info.xp) XP" }
        return ""
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 12)).foregroundColor(Theme.sub).padding(.horizontal, 24).padding(.bottom, 8)
            content()
        }
        .padding(.top, 24)
    }

    private func item(_ icon: String, _ title: String, note: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MenuRow(icon: icon, title: title, note: note).padding(.horizontal, 24)
        }
        .buttonStyle(.tap)
    }

    private func close() { chrome.drawerOpen = false }

    private func go(_ tab: AppTab, _ route: Route?) {
        close()
        if let route { chrome.open(route, in: tab) } else { chrome.switchTab(tab) }
    }
}

/// 右側の角だけ丸い四角
private struct RoundedCornerRight: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = radius
        var p = Path()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: rect.maxX - r, y: 0))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: r), radius: r, startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: 0, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
