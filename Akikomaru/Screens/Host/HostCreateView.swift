import SwiftUI

/// S15 ホストの作成（F11、端末内保存）。
struct HostCreateView: View {
    @EnvironmentObject private var chrome: AppChrome
    @EnvironmentObject private var services: AppServices
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var date = Date().addingTimeInterval(60 * 60)
    @State private var place = ""
    @State private var category: FrontendSamples.Category = .game
    @State private var bodyText = ""
    @State private var capacity = 4
    @State private var grades: Set<Int> = [1, 2, 3, 4]
    @State private var saveError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                field("タイトル") {
                    TextField("例: スマブラ4人でワイワイ対戦しよう", text: $title)
                        .inputBox()
                }
                field("日時") {
                    DatePicker("", selection: $date, displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                        .environment(\.timeZone, JST.timeZone)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                }
                field("場所") {
                    TextField("例: 学生ホール 2F ラウンジ", text: $place)
                        .inputBox()
                }
                field("カテゴリ") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(FrontendSamples.Category.allCases) { c in
                                FilterPill(title: c.rawValue, active: category == c) { category = c }
                            }
                        }
                    }
                }
                field("本文") {
                    TextEditor(text: $bodyText)
                        .font(.system(size: 16))
                        .frame(minHeight: 120)
                        .padding(8)
                        .scrollContentBackground(.hidden)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                        .overlay(alignment: .topLeading) {
                            if bodyText.isEmpty {
                                Text("やること、持ち物、雰囲気など")
                                    .font(.system(size: 16)).foregroundColor(Theme.faint)
                                    .padding(.horizontal, 13).padding(.vertical, 16)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                field("募集人数") {
                    Stepper(value: $capacity, in: 2...10) {
                        Text("\(capacity)人").font(.num(16, weight: .semibold)).foregroundColor(Theme.ink)
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                }
                field("参加できる学年") {
                    HStack(spacing: 8) {
                        ForEach(1...4, id: \.self) { g in
                            FilterPill(title: "\(g)年", active: grades.contains(g)) {
                                if grades.contains(g) { grades.remove(g) } else { grades.insert(g) }
                            }
                        }
                    }
                }

                if let saveError {
                    Text(saveError).font(.system(size: 14)).foregroundColor(Theme.rose2)
                }

                PrimaryButton(title: "投稿する", action: post)
                .disabled(BoardInput.text(title).isEmpty)
                .padding(.top, 8)

                Text("募集はこの端末にだけ保存され、近くの人には届きません（仮実装）")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("募集をつくる")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func post() {
        let recruit = HostRecruit(id: UUID(), title: BoardInput.text(title), place: BoardInput.text(place),
                                  category: category.rawValue, body: BoardInput.text(bodyText), startsAt: date,
                                  capacity: capacity, grades: grades.sorted(), createdAt: Date())
        do {
            try services.hostRecruits.add(recruit)
            services.objectWillChange.send()
            dismiss()
            chrome.toast("募集を投稿しました（この端末だけに保存）")
        } catch is HostRecruitStore.ValidationError {
            saveError = "タイトルまたは本文が長すぎます"
        } catch {
            saveError = "募集を保存できませんでした"
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
            content()
        }
    }
}

private extension View {
    func inputBox() -> some View {
        modifier(InputBox())
    }
}

/// 白い枠の入力欄。文字の行だけでなく、枠の中のどこを押しても入力できるようにする。
private struct InputBox: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .font(.system(size: 16))
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onTapGesture { focused = true }
    }
}
