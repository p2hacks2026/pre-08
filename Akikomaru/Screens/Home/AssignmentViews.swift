import SwiftUI

/// ホームから開く外部のページ
enum HomeLinks {
    /// 未来大の HOPE（授業の資料・課題の提出）
    static let hope = URL(string: "https://hope.fun.ac.jp/my/")!
}

/// 課題1件（仮実装：保存はまだない。課題の入力ができたら保存した内容に置き換える）
struct AssignmentItem: Identifiable {
    let id = UUID()
    let course: String
    let title: String
    let due: Date

    /// ホームに出すサンプル。いまの時刻から数えた締切にする
    static func samples(now: Date) -> [AssignmentItem] {
        let h: TimeInterval = 60 * 60
        return [
            AssignmentItem(course: "情報表現基礎Ⅱ", title: "第8回 課題（ポスター）", due: now.addingTimeInterval(9 * h)),
            AssignmentItem(course: "線形代数学Ⅱ", title: "演習プリント 7", due: now.addingTimeInterval(30 * h)),
            AssignmentItem(course: "英語Ⅲ", title: "Unit 9 ワークシート", due: now.addingTimeInterval(4 * 24 * h)),
        ]
    }
}

/// ホームのいちばん上：直近の課題（仮実装）
struct UpcomingAssignmentsCard: View {
    @EnvironmentObject private var chrome: AppChrome
    let now: Date

    var body: some View {
        let items = AssignmentItem.samples(now: now).sorted { $0.due < $1.due }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("直近の課題").font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                Chip(text: "サンプル", tint: Theme.sub)
                Spacer()
                Button("すべて") { chrome.push(.timetable) }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Theme.accent)
                    .buttonStyle(.tap)
            }
            .padding(.bottom, 8)
            ForEach(Array(items.prefix(3).enumerated()), id: \.element.id) { i, item in
                if i > 0 { Divider().overlay(Theme.line) }
                HStack(spacing: 12) {
                    Capsule().fill(tint(item.due)).frame(width: 4, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.system(size: 15, weight: .medium)).foregroundColor(Theme.ink).lineLimit(1)
                        Text(item.course).font(.system(size: 12)).foregroundColor(Theme.sub).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(left(item.due)).font(.num(14, weight: .semibold)).foregroundColor(tint(item.due))
                        Text(JST.dayTime(item.due)).font(.num(11, weight: .regular)).foregroundColor(Theme.faint)
                    }
                }
                .padding(.vertical, 10)
            }
        }
        .padding(16)
        .kitCard()
        .accessibilityElement(children: .contain)
    }

    private func left(_ due: Date) -> String {
        let minutes = max(0, Int(due.timeIntervalSince(now) / 60))
        if minutes < 60 { return "あと\(minutes)分" }
        if minutes < 24 * 60 { return "あと\(minutes / 60)時間" }
        return "あと\(minutes / (24 * 60))日"
    }

    private func tint(_ due: Date) -> Color {
        due.timeIntervalSince(now) < 24 * 60 * 60 ? Theme.rose2 : Theme.accent
    }
}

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
