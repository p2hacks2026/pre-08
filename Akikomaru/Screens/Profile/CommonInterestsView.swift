import SwiftUI

/// 共通点を選ぶ。細かい項目ではなく、広めのジャンル（学び8・趣味・生活7）から最大5つ。
struct CommonInterestsView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome
    @Environment(\.dismiss) private var dismiss
    @State private var tags: [String] = []
    @State private var loaded = false
    @State private var error: String?

    private static let knownItems = Set(Interests.commonChoices)

    var body: some View {
        let selected = tags.indices.filter { Self.knownItems.contains(tags[$0]) }
        let legacy = tags.indices.filter { !Self.knownItems.contains(tags[$0]) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: "選んだもの（\(tags.count)/\(Rules.maximumProfileTags)）")
                if tags.isEmpty {
                    Text("まだ選んでいません").font(.system(size: 14)).foregroundColor(Theme.faint)
                } else {
                    selectedChips(selected)
                }

                if !legacy.isEmpty {
                    Text("以前に選んだもの（×で外せます）").font(.subheadline).foregroundColor(Theme.sub)
                    selectedChips(legacy)
                }

                if let error { Text(error).font(.footnote).foregroundColor(.red) }

                PrimaryButton(title: "保存", action: save)
                    .disabled(!loaded)

                ForEach(Interests.commonGroups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub)
                        VStack(spacing: 0) {
                            ForEach(group.genres) { genre in
                                if genre.id != group.genres.first?.id { Divider().overlay(Theme.line) }
                                choiceRow(genre)
                            }
                        }
                        .padding(.horizontal, 16)
                        .kitCard()
                    }
                    .padding(.top, 8)
                }
                .disabled(!loaded)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("共通点を選ぶ")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            do {
                tags = try services.loadProfile().tags
                loaded = true
                error = nil
            } catch {
                self.error = "プロフィールを読み込めませんでした。"
            }
        }
    }

    /// 1行：アイコンとジャンル名を左にそろえ、スイッチは右端に収める（見切れないように）
    private func choiceRow(_ genre: Interests.Genre) -> some View {
        let name = genre.name
        return HStack(spacing: 12) {
            Image(systemName: genre.symbol)
                .font(.system(size: 16))
                .foregroundColor(Theme.accent)
                .frame(width: 24)
            Text(name)
                .font(.system(size: 16))
                .foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(name, isOn: Binding(
                get: { tags.contains(name) },
                set: { setSelected($0, item: name) }
            ))
            .labelsHidden()
            .fixedSize()
            .tint(Theme.accent)
        }
        .frame(minHeight: 52)
    }

    private func selectedChips(_ indices: [Int]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(indices, id: \.self) { index in
                    let tag = tags[index]
                    Button {
                        if let index = tags.firstIndex(of: tag) { tags.remove(at: index) }
                    } label: {
                        Chip(text: "\(tag) ×")
                    }
                    .buttonStyle(.tap)
                    .accessibilityLabel("\(tag)を外す")
                }
            }
        }
    }

    private func setSelected(_ selected: Bool, item: String) {
        if !selected {
            tags.removeAll { $0 == item }
        } else if tags.count >= Rules.maximumProfileTags {
            chrome.toast("最大\(Rules.maximumProfileTags)つです")
        } else if !tags.contains(item) {
            tags.append(item)
        }
    }

    private func save() {
        do {
            var profile = try services.loadProfile()
            profile.tags = tags
            _ = try services.saveProfile(profile)
            chrome.toast("プロフィールを保存しました")
            dismiss()
        } catch ProfileFields.ValidationError.tooManyTags {
            error = "タグは最大\(Rules.maximumProfileTags)つです。"
        } catch ProfileFields.ValidationError.tagTooLong {
            error = "タグは1つ\(Rules.maximumProfileTagLength)文字以内で入力してください。"
        } catch ProfileFields.ValidationError.bioTooLong {
            error = "ひとことは\(Rules.maximumProfileBioLength)文字以内で入力してください。"
        } catch {
            self.error = "プロフィールを保存できませんでした。"
        }
    }
}
