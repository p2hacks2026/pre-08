import SwiftUI

// 配色と見た目の部品。
// スタイルは「Task manager - Mobile App」（Saber Ali, CC BY 4.0,
// https://www.figma.com/community/file/983247483237345112）を参考にした
// フロントのWeb版デモ（akikoma-quest の try/task-manager-kit）をSwiftUIで作り直したもの。
// 変更点: 配色・角丸・グラデーションタイルをコードで再現。素材（画像・イラスト）は使っていない。
//
// 演出のルール（大会ルール・要件定義書 §10）: 点滅、赤の明滅、強い明暗の反転、急な画面の切り替えをしない。
// 動きはフェードや拡大などの1回きりにする。

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum Theme {
    static let ink = Color(hex: 0x1F1D3A)
    static let sub = Color(hex: 0x8A88A6)
    static let faint = Color(hex: 0xB8B6CC)
    static let line = Color(hex: 0xECEBF6)
    static let soft = Color(hex: 0xF3F1FF)
    static let bg = Color(hex: 0xF7F6FE)
    static let accent = Color(hex: 0x7B61FF)
    static let accent2 = Color(hex: 0x9D8BFF)

    static let mint1 = Color(hex: 0x5EE0B8)
    static let mint2 = Color(hex: 0x26C294)
    static let sun1 = Color(hex: 0xFFC078)
    static let sun2 = Color(hex: 0xFF9B42)
    static let rose1 = Color(hex: 0xFF8AA6)
    static let rose2 = Color(hex: 0xFF5C86)
    static let sky1 = Color(hex: 0x7FDCFF)
    static let sky2 = Color(hex: 0x3CB6F2)

    static let accentGradient = LinearGradient(
        colors: [accent2, accent], startPoint: .topLeading, endPoint: .bottomTrailing
    )

    /// 画面の左右の余白
    static let padding: CGFloat = 24
}

/// 4色のグラデーションタイル
enum Tile: CaseIterable {
    case mint, sun, rose, sky

    var gradient: LinearGradient {
        let colors: [Color]
        switch self {
        case .mint: colors = [Theme.mint1, Theme.mint2]
        case .sun: colors = [Theme.sun1, Theme.sun2]
        case .rose: colors = [Theme.rose1, Theme.rose2]
        case .sky: colors = [Theme.sky1, Theme.sky2]
        }
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    var base: Color {
        switch self {
        case .mint: return Theme.mint2
        case .sun: return Theme.sun2
        case .rose: return Theme.rose2
        case .sky: return Theme.sky2
        }
    }

    static func at(_ index: Int) -> Tile { allCases[index % allCases.count] }
}

extension View {
    /// キットのカード: 白、角丸24、やわらかい影
    func kitCard(radius: CGFloat = 24) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.white)
                .shadow(color: Color(hex: 0x4C3CA0, opacity: 0.12), radius: 12, x: 0, y: 8)
        )
    }

    /// メイン色の影
    func kitShadow() -> some View {
        shadow(color: Theme.accent.opacity(0.4), radius: 12, x: 0, y: 10)
    }

    /// タイルの影
    func tileShadow() -> some View {
        shadow(color: Theme.ink.opacity(0.25), radius: 10, x: 0, y: 8)
    }
}

/// 押したときに少し薄くなるボタンスタイル（.tap）
struct TapStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == TapStyle {
    static var tap: TapStyle { TapStyle() }
}

/// 数字の書体（等幅数字）
extension Font {
    static func num(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
}
