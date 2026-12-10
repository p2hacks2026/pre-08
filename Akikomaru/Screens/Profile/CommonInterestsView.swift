import SwiftUI

struct CommonInterestsView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome
    @Environment(\.dismiss) private var dismiss
    @State private var tags: [String] = []
    @State private var loaded = false
    @State private var error: String?

    private static let knownItems = Set(Interests.genres.flatMap(\.items))

    var body: some View {
        let selected = tags.indices.filter { Self.knownItems.contains(tags[$0]) }
        let legacy = tags.indices.filter { !Self.knownItems.contains(tags[$0]) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: "選んだもの（\(tags.count)/\(Rules.maximumProfileTags)）")
                selectedChips(selected)

                if !legacy.isEmpty {
                    Text("一覧にない共通点").font(.subheadline).foregroundColor(Theme.sub)
                    selectedChips(legacy)
                }

                if let error { Text(error).font(.footnote).foregroundColor(.red) }

                PrimaryButton(title: "保存", action: save)
                    .disabled(!loaded)

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Interests.genres) { genre in
                        if genre.id != Interests.genres.first?.id { Divider() }
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(genre.items, id: \.self) { item in
                                    Toggle(item, isOn: Binding(
                                        get: { tags.contains(item) },
                                        set: { setSelected($0, item: item) }
                                    ))
                                    .tint(Theme.accent)
                                    .padding(.vertical, 8)
                                }
                            }
                        } label: {
                            Label(genre.name, systemImage: genre.symbol)
                                .foregroundColor(Theme.ink)
                        }
                        .padding(.vertical, 8)
                    }
                }
                .padding(16)
                .kitCard()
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
