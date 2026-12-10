import SwiftUI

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
            tags("共通点", profile.displayTags)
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
