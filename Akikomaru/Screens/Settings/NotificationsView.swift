import SwiftUI

/// S19 通知と参加予約（F13、構想。画面だけ）。
/// 操作しても通知も予約も行わない。通知の許可も求めない。
struct NotificationsView: View {
    @EnvironmentObject private var chrome: AppChrome
    @State private var notifyRealtime = true
    @State private var notifyHost = false
    @State private var minutesBefore = 10
    @State private var reserved: Set<Date> = []

    var body: some View {
        let tomorrow = JST.calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let upcoming = (Schedule.displayDates(on: Date()) + Schedule.displayDates(on: tomorrow)).filter { $0 > Date() }.prefix(6)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                notice

                SectionHeader(title: "開催前の通知").padding(.top, 24)
                VStack(spacing: 0) {
                    toggleRow("リアルタイムクエスト", $notifyRealtime)
                    Divider().overlay(Theme.line)
                    toggleRow("ホストの募集", $notifyHost)
                    Divider().overlay(Theme.line)
                    HStack {
                        Text("知らせるタイミング").font(.system(size: 15)).foregroundColor(Theme.ink)
                        Spacer()
                        Picker("知らせるタイミング", selection: $minutesBefore) {
                            ForEach([5, 10, 15, 30], id: \.self) { m in Text("\(m)分前").tag(m) }
                        }
                        .labelsHidden()
                        .tint(Theme.accent)
                    }
                    .frame(minHeight: 52)
                }
                .padding(.horizontal, 16)
                .kitCard()

                SectionHeader(title: "参加予約（リアルタイム）").padding(.top, 32)
                VStack(spacing: 0) {
                    ForEach(Array(upcoming.enumerated()), id: \.element) { i, d in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(JST.relativeDay(d)) \(JST.time(d))").font(.num(15, weight: .semibold)).foregroundColor(Theme.ink)
                                Text("締切 \(JST.time(d.addingTimeInterval(-60)))").font(.num(12, weight: .regular)).foregroundColor(Theme.sub)
                            }
                            Spacer()
                            Button {
                                if reserved.contains(d) { reserved.remove(d) } else { reserved.insert(d) }
                            } label: {
                                Text(reserved.contains(d) ? "予約中" : "予約")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(reserved.contains(d) ? .white : Theme.accent)
                                    .padding(.horizontal, 16).frame(height: 34)
                                    .background(
                                        Capsule().fill(reserved.contains(d) ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.soft))
                                    )
                            }
                            .buttonStyle(.tap)
                        }
                        .padding(.vertical, 10)
                        if i < upcoming.count - 1 { Divider().overlay(Theme.line) }
                    }
                }
                .padding(.horizontal, 16)
                .kitCard()

                SectionHeader(title: "参加予約（ホスト）").padding(.top, 32)
                VStack(spacing: 0) {
                    ForEach(Array(FrontendSamples.recruits.prefix(3).enumerated()), id: \.element.id) { i, r in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(1)
                                Text("\(r.start)–\(r.end)・\(r.location)").font(.num(12, weight: .regular)).foregroundColor(Theme.sub).lineLimit(1)
                            }
                            Spacer()
                            Button("予約") { chrome.toast("予約はまだ使えません（構想）") }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Theme.accent)
                                .buttonStyle(.tap)
                        }
                        .padding(.vertical, 10)
                        if i < 2 { Divider().overlay(Theme.line) }
                    }
                }
                .padding(.horizontal, 16)
                .kitCard()
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("通知と参加予約")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var notice: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "info.circle").foregroundColor(Theme.accent)
            Text("この画面は構想です。設定しても、通知や予約は行われません。")
                .font(.system(size: 13)).foregroundColor(Theme.ink)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.soft))
    }

    private func toggleRow(_ title: String, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            Text(title).font(.system(size: 15)).foregroundColor(Theme.ink)
        }
        .tint(Theme.accent)
        .frame(minHeight: 52)
    }
}
