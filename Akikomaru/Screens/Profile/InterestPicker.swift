import SwiftUI

/// 共通点・得意分野・質問のジャンルを選ぶ部品。
/// ジャンルをプルダウンで選び、その中の項目をタップして選ぶ。選んだものは上に並び、×で外せる。
/// 項目が多い（全部で50ほど）ので、全部を一度に並べず、ジャンルごとに出す。
struct InterestPicker: View {
    let genres: [InterestCatalog.Genre]
    @Binding var selection: [String]
    let limit: Int

    @State private var genreName: String?

    private var genre: InterestCatalog.Genre? {
        genres.first { $0.name == genreName } ?? genres.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if selection.isEmpty {
                Text("まだ選んでいません").font(.system(size: 14)).foregroundColor(Theme.faint)
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(selection, id: \.self) { item in
                        Button { selection.removeAll { $0 == item } } label: {
                            HStack(spacing: 4) {
                                if let g = InterestCatalog.genre(of: item) {
                                    Text(g.name).foregroundColor(.white.opacity(0.75))
                                }
                                Text(item)
                                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Theme.accentGradient))
                        }
                        .buttonStyle(.tap)
                        .accessibilityLabel("\(item)を外す")
                    }
                }
            }

            Menu {
                Picker("ジャンル", selection: Binding(get: { genre?.name ?? "" }, set: { genreName = $0 })) {
                    ForEach(genres) { g in Text(g.name).tag(g.name) }
                }
            } label: {
                HStack {
                    Text("ジャンル").font(.system(size: 13)).foregroundColor(Theme.sub)
                    Text(genre?.name ?? "").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 12)).foregroundColor(Theme.sub)
                }
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line))
            }

            if let genre {
                FlowLayout(spacing: 8) {
                    ForEach(genre.items, id: \.self) { item in
                        let on = selection.contains(item)
                        Button { toggle(item) } label: {
                            Text(item)
                                .font(.system(size: 14, weight: on ? .semibold : .regular))
                                .foregroundColor(on ? .white : Theme.ink)
                                .padding(.horizontal, 14).frame(height: 34)
                                .background(Capsule().fill(on ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white)))
                                .overlay(Capsule().stroke(on ? Color.clear : Theme.line))
                        }
                        .buttonStyle(.tap)
                        .disabled(!on && selection.count >= limit)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }

            Text("\(selection.count) / \(limit)つ選択中").font(.num(12, weight: .regular)).foregroundColor(Theme.sub)
        }
    }

    private func toggle(_ item: String) {
        if let i = selection.firstIndex(of: item) { selection.remove(at: i) }
        else if selection.count < limit { selection.append(item) }
    }
}

/// プロフィールのタブに出す、いまのプロフィールのまとめ。押すとプロフィール設定を開く。
struct ProfileSummaryCard: View {
    let profile: ProfileFields
    let expertise: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("所属", [profile.faculty, profile.course, profile.grade].filter { !$0.isEmpty }.joined(separator: " "))
            Divider().overlay(Theme.line)
            row("ひとこと", profile.bio)
            Divider().overlay(Theme.line)
            tags("共通点", profile.tags)
            Divider().overlay(Theme.line)
            tags("得意分野", expertise)
        }
        .padding(.horizontal, 16)
        .kitCard()
        .contentShape(Rectangle())
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(label).font(.system(size: 13)).foregroundColor(Theme.sub).frame(width: 64, alignment: .leading)
            Text(value.isEmpty ? "未設定" : value)
                .font(.system(size: 15)).foregroundColor(value.isEmpty ? Theme.faint : Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
        }
        .padding(.vertical, 14)
    }

    private func tags(_ label: String, _ values: [String]) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(label).font(.system(size: 13)).foregroundColor(Theme.sub).frame(width: 64, alignment: .leading)
                .padding(.top, 4)
            if values.isEmpty {
                Text("未設定").font(.system(size: 15)).foregroundColor(Theme.faint)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                FlowTags(tags: values, highlighted: false).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 12)
    }
}
