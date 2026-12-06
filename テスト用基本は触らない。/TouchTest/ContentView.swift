import SwiftUI
import UIKit

// 画面。Xcodeが自動で作る ContentView.swift をこのファイルで置き換える。
struct ContentView: View {
    @EnvironmentObject var tester: TouchTester
    @State private var shareItem: ShareItem?
    @State private var copied = false

    private let accent = Color(red: 1.0, green: 0.84, blue: 0.04)   // #FFD60A

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                judgement
                Divider()
                peerList
                Divider()
                settings
                Divider()
                logSection
            }
            .padding(16)
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(item: $shareItem) { item in
            ActivityView(items: [item.url])
        }
    }

    // MARK: 開始・名前

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("タッチ判定テスト")
                .font(.title2.bold())
            if !tester.isSupported {
                Text("この端末はUWBの精密な距離計測に対応していません（対応したiPhoneが必要）")
                    .font(.footnote)
                    .foregroundColor(accent)
            }
            HStack(spacing: 8) {
                TextField("端末の名前（例: A）", text: $tester.myName)
                    .textFieldStyle(.roundedBorder)
                    .disabled(tester.isRunning)
                Button(tester.isRunning ? "停止" : "開始") {
                    if tester.isRunning { tester.stop() } else { tester.start() }
                }
                .buttonStyle(.borderedProminent)
                .tint(tester.isRunning ? .gray : accent)
                .foregroundColor(.black)
            }
            if tester.isRunning {
                Text("この端末: \(tester.myKey)")
                    .font(.caption)
                    .foregroundColor(.gray)
            }
        }
    }

    // MARK: 判定結果

    private var judgement: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("最新の判定")
                .font(.caption)
                .foregroundColor(.gray)
            Text(tester.lastJudgement)
                .font(.title3.bold())
                .foregroundColor(tester.lastJudgement.hasPrefix("！") ? accent : .white)
            if let partner = tester.lockedPartner {
                HStack(spacing: 8) {
                    Text("\(partner) が離れるまで次の判定はしません")
                        .font(.caption)
                        .foregroundColor(.gray)
                    Spacer()
                    Button("判定リセット") { tester.resetJudgement() }
                        .buttonStyle(.bordered)
                        .font(.caption)
                }
            }
        }
    }

    // MARK: 相手一覧（距離と保持の進み具合）

    private var peerList: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("近くの端末")
                .font(.headline)
            if tester.peers.isEmpty {
                Text(tester.isRunning ? "探しています…" : "「開始」を押してください")
                    .foregroundColor(.gray)
            }
            // 0.1秒ごとに描き直して、保持の進み具合を表示する
            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(tester.peers.values.sorted { $0.id < $1.id }) { p in
                        peerRow(p, now: context.date)
                    }
                }
            }
        }
    }

    private func peerRow(_ p: PeerInfo, now: Date) -> some View {
        let isNear = p.nearSince != nil
        let progress: Double = {
            // 判定と同じ時計（端末の起動からの秒数）で計算する。now は再描画のきっかけにだけ使う
            guard let s = p.nearSince else { return 0 }
            let up = ProcessInfo.processInfo.systemUptime
            return min(1, max(0, up - s) / max(tester.holdSeconds, 0.01))
        }()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.id).font(.headline)
                Spacer()
                Text(p.distance.map { String(format: "%.2f m", $0) } ?? "計測なし")
                    .font(.title2.monospacedDigit().bold())
                    .foregroundColor(isNear ? accent : .white)
            }
            ProgressView(value: progress)
                .tint(accent)
            Text("接続: \(p.mcState)　計測: \(p.niState)　\(isNear ? "近い" : "")")
                .font(.caption)
                .foregroundColor(.gray)
        }
    }

    // MARK: 設定

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("設定").font(.headline)

            sliderRow(title: "距離のしきい値", value: $tester.threshold,
                      range: 0.05...1.00, step: 0.05, unit: "m")
            sliderRow(title: "保持時間", value: $tester.holdSeconds,
                      range: 0.3...3.0, step: 0.1, unit: "秒")
            sliderRow(title: "途切れの猶予", value: $tester.graceSeconds,
                      range: 0.2...3.0, step: 0.1, unit: "秒")
            sliderRow(title: "判定の待ち時間（他の候補を待つ）", value: $tester.windowSeconds,
                      range: 0.0...1.5, step: 0.1, unit: "秒")

            VStack(alignment: .leading, spacing: 8) {
                Text("2台以上が同時に条件を満たしたときの選び方")
                    .font(.subheadline)
                Picker("選び方", selection: $tester.pickRule) {
                    ForEach(PickRule.allCases) { r in
                        Text(r.rawValue).tag(r)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: tester.pickRule) { _ in tester.settingsChanged() }
            }

            Toggle("距離を0.2秒ごとに記録", isOn: $tester.recordDistance)
                .tint(accent)

            HStack(spacing: 8) {
                TextField("試行ラベル（例: T1-1）", text: $tester.trialLabel)
                    .textFieldStyle(.roundedBorder)
                Button("試行マーク") { tester.markTrial() }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>,
                           step: Double, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(String(format: "%.2f %@", value.wrappedValue, unit))
                    .font(.subheadline.monospacedDigit())
            }
            // 指を離したときに設定をログへ残す
            Slider(value: value, in: range, step: step, onEditingChanged: { editing in
                if !editing { tester.settingsChanged() }
            })
            .tint(accent)
        }
    }

    // MARK: ログ

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("ログ（\(tester.entries.count)件）").font(.headline)
                Spacer()
                Button("CSV書き出し") {
                    if let url = tester.writeCSVFile() {
                        shareItem = ShareItem(url: url)
                    }
                }
                .buttonStyle(.bordered)
                Button(copied ? "コピー済み" : "コピー") {
                    UIPasteboard.general.string = tester.csvText()
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                }
                .buttonStyle(.bordered)
            }
            Button("ログを消す", role: .destructive) { tester.clearLog() }
                .font(.caption)

            // 新しい順に最大200件だけ表示（全件はCSVに入る）
            VStack(alignment: .leading, spacing: 4) {
                ForEach(tester.entries.suffix(200).reversed()) { e in
                    Text(logLine(e))
                        .font(.caption2.monospaced())
                        .foregroundColor(e.event == "判定" ? accent : .gray)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func logLine(_ e: LogEntry) -> String {
        var s = String(format: "%7.2f ", e.elapsed) + e.event
        if !e.peer.isEmpty { s += " [\(e.peer)]" }
        if let d = e.distance { s += String(format: " %.2fm", d) }
        if !e.detail.isEmpty { s += " " + e.detail }
        return s
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

// iOS標準の共有シート（AirDrop、ファイルに保存、メッセージなど）
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
