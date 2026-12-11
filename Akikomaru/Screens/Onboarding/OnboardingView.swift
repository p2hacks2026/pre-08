import SwiftUI

/// S00 初回起動。ニックネームを決める（F0）。
struct OnboardingView: View {
    @EnvironmentObject private var services: AppServices
    @State private var name = ""
    @FocusState private var focused: Bool
    @State private var appeared = false

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // ロゴ
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Theme.accentGradient)
                        .frame(width: 96, height: 96)
                        .kitShadow()
                    BangMark(size: 64)
                }
                .scaleEffect(appeared ? 1 : 0.85)
                .opacity(appeared ? 1 : 0)
                .padding(.top, 48)

                Text("あきこまーる！")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(Theme.ink)
                    .padding(.top, 32)
                Text("空きコマに、ちょっとした「！」を。\niPhoneを近づけて、知らない誰かと「！」を完成させよう。")
                    .font(.system(size: 15))
                    .foregroundColor(Theme.sub)
                    .lineSpacing(4)
                    .padding(.top, 12)

                VStack(alignment: .leading, spacing: 16) {
                    feature("person.2", "リアルタイムクエスト", "1日11回。決まった時刻にみんなで参加", .sun)
                    feature("iphone.radiowaves.left.and.right", "iPhoneを近づけて判定", "棒と丸がそろうと「！」が完成", .sky)
                    feature("trophy", "ポイントとレベル", "週のランキングで競おう", .mint)
                }
                .padding(.top, 32)

                VStack(alignment: .leading, spacing: 8) {
                    Text("ニックネーム").font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                    TextField("例: しんのすけ", text: $name)
                        .font(.system(size: 17))
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(submit)
                        .padding(.horizontal, 16)
                        .frame(height: 56)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(focused ? Theme.accent : Theme.line, lineWidth: focused ? 2 : 1)
                        )
                        // 入力欄の文字の行だけでなく、白い枠の中のどこを押しても入力できるようにする
                        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .onTapGesture { focused = true }
                    Text("ほかの参加者の画面に出ます。あとからプロフィール設定で変えられます。")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.sub)
                }
                .padding(.top, 40)

                PrimaryButton(title: "はじめる", action: submit)
                    .disabled(trimmed.isEmpty || trimmed.count > 12)
                    .padding(.top, 24)
                if trimmed.count > 12 {
                    Text("12文字以内で入力してください").font(.system(size: 12)).foregroundColor(Theme.sun2).padding(.top, 8)
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear {
            withAnimation(.easeOut(duration: 0.5)) { appeared = true }
        }
    }

    private func submit() {
        guard !trimmed.isEmpty, trimmed.count <= 12 else { return }
        services.quest.setNickname(trimmed)
    }

    private func feature(_ icon: String, _ title: String, _ text: String, _ tile: Tile) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .regular))
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tile.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                Text(text).font(.system(size: 13)).foregroundColor(Theme.sub)
            }
        }
    }
}
