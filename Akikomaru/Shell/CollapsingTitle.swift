import SwiftUI

/// スクロールの向きで、上のタイトルを引っ込めたり出したりする。
/// 下へスクロール（内容を上へ送る）で隠し、上へスクロールで出す。いちばん上の近くでは必ず出す。
struct ScrollDirectionReader: ViewModifier {
    let space: String
    @Binding var hidden: Bool
    @State private var lastOffset: CGFloat = 0

    /// 指の小さなぶれでちらつかないように、これより小さい動きは無視する
    private let threshold: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: space)
            .onPreferenceChange(ScrollOffsetKey.self) { minY in
                let offset = -minY
                if offset <= threshold {
                    if hidden { hidden = false }
                    lastOffset = offset
                    return
                }
                let delta = offset - lastOffset
                if delta > threshold {
                    if !hidden { hidden = true }
                    lastOffset = offset
                } else if delta < -threshold {
                    if hidden { hidden = false }
                    lastOffset = offset
                }
            }
    }
}

struct ScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// ScrollView の中身のいちばん上に置いて、スクロール量を知らせる（高さ0）
struct ScrollOffsetProbe: View {
    let space: String

    var body: some View {
        GeometryReader { proxy in
            Color.clear.preference(key: ScrollOffsetKey.self, value: proxy.frame(in: .named(space)).minY)
        }
        .frame(height: 0)
    }
}

/// 引っ込むタイトル（ナビゲーションバーの真ん中）。左のメニューと右のベルはそのまま残る。
struct CollapsingTitle: View {
    let text: String
    let hidden: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(Theme.ink)
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden ? -16 : 0)
            .animation(.easeOut(duration: 0.2), value: hidden)
            .accessibilityHidden(hidden)
    }
}
