import SwiftUI

/// 課題・時間割設定（仮：まだ入力できない。見た目と入口だけ）
struct TimetableSettingsView: View {
    private let days = ["月", "火", "水", "木", "金"]
    private let periods = ["1", "2", "3", "4", "5"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("課題の締切と時間割をここで登録できるようにする予定です。いまは入力できません。")
                    .font(.system(size: 14)).foregroundColor(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.soft))

                SectionHeader(title: "時間割").padding(.top, 32)
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        Color.clear.frame(width: 20, height: 1)
                        ForEach(days, id: \.self) { d in
                            Text(d).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub).frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(periods, id: \.self) { p in
                        GridRow {
                            Text(p).font(.num(13, weight: .semibold)).foregroundColor(Theme.faint)
                            ForEach(days, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.white)
                                    .frame(height: 48)
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line))
                            }
                        }
                    }
                }

                SectionHeader(title: "課題").padding(.top, 32)
                VStack(spacing: 0) {
                    MenuRow(icon: "plus.circle", title: "課題を追加", note: "準備中")
                        .padding(.horizontal, 16)
                }
                .kitCard()
                .opacity(0.6)
            }
            .padding(Theme.padding)
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}
