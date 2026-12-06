import SwiftUI

// Web版デモの components/ui.tsx をSwiftUIで作り直した部品。

// MARK: - Avatar

private let avatarTones: [(bg: Color, fg: Color)] = [
    (Color(hex: 0xEFEAFF), Theme.accent),
    (Color(hex: 0xDCF8EF), Theme.mint2),
    (Color(hex: 0xFFF0E0), Theme.sun2),
    (Color(hex: 0xFFE6ED), Theme.rose2),
    (Color(hex: 0xE0F5FF), Theme.sky2),
]

/// 名前の頭文字の丸いアイコン
struct AvatarView: View {
    var name: String
    var size: CGFloat = 40
    var inverse = false

    var body: some View {
        let scalar = name.unicodeScalars.first.map { Int($0.value) } ?? 0
        let tone = avatarTones[scalar % avatarTones.count]
        Text(String(name.prefix(1)))
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundColor(inverse ? .white : tone.fg)
            .frame(width: size, height: size)
            .background(Circle().fill(inverse ? Color.white.opacity(0.25) : tone.bg))
            .accessibilityLabel(name)
    }
}

/// アイコンを重ねて並べる
struct AvatarStack: View {
    var names: [String]
    var size: CGFloat = 24
    var inverse = false

    var body: some View {
        HStack(spacing: -8) {
            ForEach(Array(names.enumerated()), id: \.offset) { _, n in
                AvatarView(name: n, size: size, inverse: inverse)
                    .overlay(Circle().stroke(inverse ? Color.white.opacity(0.4) : .white, lineWidth: 2))
            }
        }
    }
}

// MARK: - Progress

struct ProgressBar: View {
    /// 0〜1
    var value: Double
    var inverse = false
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(inverse ? Color.white.opacity(0.25) : Theme.soft)
                Capsule()
                    .fill(inverse ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.accentGradient))
                    .frame(width: geo.size.width * min(1, max(0, value)))
                    .animation(.easeOut(duration: 0.5), value: value)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue("\(Int(min(1, max(0, value)) * 100))パーセント")
    }
}

// MARK: - Buttons

/// メインのボタン（グラデーション）
struct PrimaryButton: View {
    var title: String
    var systemImage: String? = nil
    var variant: Variant = .primary
    var action: () -> Void

    enum Variant { case primary, secondary, inverse }

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .foregroundColor(variant == .primary ? .white : Theme.accent)
            .background(background)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.tap)
    }

    @ViewBuilder private var background: some View {
        switch variant {
        case .primary:
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.accentGradient).kitShadow()
        case .secondary:
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.accent.opacity(0.3)))
        case .inverse:
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white)
                .shadow(color: Theme.ink.opacity(0.25), radius: 12, x: 0, y: 10)
        }
    }
}

/// ゲーム画面（紫の背景）で使う、白地の文字ボタン
struct GhostButton: View {
    var title: String
    var systemImage: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.18)))
        }
        .buttonStyle(.tap)
    }
}

// MARK: - Section

struct SectionHeader: View {
    var title: String
    var action: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 18, weight: .semibold)).foregroundColor(Theme.ink)
            Spacer()
            if let action, let onAction {
                Button(action, action: onAction)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Theme.accent)
                    .buttonStyle(.tap)
            }
        }
        .padding(.bottom, 8)
    }
}

/// ラベルと値の一覧（区切り線で整理）
struct DetailList: View {
    struct Row: Identifiable {
        var id: String { label }
        var label: String
        var value: String
    }

    var rows: [Row]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                HStack(alignment: .top, spacing: 16) {
                    Text(r.label).font(.system(size: 14)).foregroundColor(Theme.sub).frame(width: 88, alignment: .leading)
                    Text(r.value).font(.system(size: 16)).foregroundColor(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 16)
                if i < rows.count - 1 { Divider().overlay(Theme.line) }
            }
        }
        .padding(.horizontal, 16)
        .kitCard()
    }
}

/// 数値を横に並べる（縦線で区切る）
struct Figures: View {
    struct Item: Identifiable {
        var id: String { label }
        var label: String
        var value: String
        var unit: String = ""
    }

    var items: [Item]
    var inverse = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                if i > 0 {
                    Rectangle().fill(inverse ? Color.white.opacity(0.2) : Theme.line).frame(width: 1)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(it.label).font(.system(size: 12)).foregroundColor(inverse ? .white.opacity(0.7) : Theme.sub)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(it.value).font(.num(24, weight: .bold))
                        if !it.unit.isEmpty {
                            Text(it.unit).font(.system(size: 14, weight: .medium)).foregroundColor(inverse ? .white.opacity(0.7) : Theme.sub)
                        }
                    }
                    .foregroundColor(inverse ? .white : Theme.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, i > 0 ? 16 : 0)
                .padding(.trailing, 8)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 小さなラベル（カテゴリなど）
struct Chip: View {
    var text: String
    var tint: Color = Theme.accent

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.soft))
    }
}

/// 絞り込み用のカプセルボタン
struct FilterPill: View {
    var title: String
    var active: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: active ? .semibold : .regular))
                .foregroundColor(active ? .white : Theme.sub)
                .padding(.horizontal, 16)
                .frame(height: 32)
                .background(
                    Capsule().fill(active ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white))
                )
        }
        .buttonStyle(.tap)
    }
}

/// 一覧の行（アイコン・題・補足・右矢印）
struct MenuRow: View {
    var icon: String
    var title: String
    var note: String? = nil

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 20)).foregroundColor(Theme.accent).frame(width: 24)
            Text(title).font(.system(size: 16)).foregroundColor(Theme.ink)
            Spacer()
            if let note { Text(note).font(.num(14, weight: .regular)).foregroundColor(Theme.sub) }
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.faint)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

// MARK: - 役の形

/// 役の形（リザルトで本人にだけ見せる）。棒: 縦長、丸: 円、「？」: 文字。
struct RoleMark: View {
    var role: Role
    var size: CGFloat = 72
    var color: Color = Theme.accent

    var body: some View {
        Group {
            switch role {
            case .bar:
                RoundedRectangle(cornerRadius: size * 0.12, style: .continuous)
                    .fill(color)
                    .frame(width: size * 0.26, height: size * 0.8)
            case .dot:
                Circle().fill(color).frame(width: size * 0.34, height: size * 0.34)
            case .question:
                Text("？").font(.system(size: size * 0.7, weight: .heavy)).foregroundColor(color)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("役: \(role.label)")
    }
}

/// 「！」のマーク（棒と丸がそろった形）
struct BangMark: View {
    var size: CGFloat = 120
    var color: Color = .white

    var body: some View {
        VStack(spacing: size * 0.08) {
            RoundedRectangle(cornerRadius: size * 0.1, style: .continuous)
                .fill(color)
                .frame(width: size * 0.22, height: size * 0.6)
            Circle().fill(color).frame(width: size * 0.24, height: size * 0.24)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("！")
    }
}

// MARK: - Toast

/// 画面下に一時的に出すメッセージ
struct ToastView: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.ink))
            .padding(.horizontal, 16)
    }
}
