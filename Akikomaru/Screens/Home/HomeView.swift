import SwiftUI

/// S01 ホーム（F1、F5、F10）。
/// 直近の課題、リアルタイムクエストの欄、今日の開催、課題・時間割設定と HOPE とデモへの入口、レベルとXP。
struct HomeView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var chrome: AppChrome
    @State private var rulesOpen = false

    private static let scrollSpace = "homeScroll"

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // スクロールの向きを見て、上の「あきこまーる！」を引っ込める
                ScrollOffsetProbe(space: Self.scrollSpace)
                if case .home(let info) = services.quest.state {
                    let demoData = services.displayDemoMode ? (try? services.demo.load()) : nil
                    let demoRecord = demoData?.attendance?[Attendance.dayKey(for: Date())]
                    content(info, demoRecord: demoRecord, demoReadFailed: services.displayDemoMode && demoData == nil)
                } else {
                    // ゲームの画面を出しているあいだ（裏側）は直前の内容を出さない
                    Color.clear.frame(height: 1)
                }
            }
        }
        .modifier(ScrollDirectionReader(space: Self.scrollSpace, hidden: $chrome.homeTitleHidden))
        .background(Theme.bg.ignoresSafeArea())
        .sheet(isPresented: $rulesOpen) { RulesSheet() }
    }

    private func content(_ info: HomeInfo, demoRecord: AttendanceRecord?, demoReadFailed: Bool) -> some View {
        // 1秒ごとに締切までの時間を出し直す（表示だけ。状態は QuestController が持つ）
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: 0) {
                greeting(info, now: now)
                // 授業の残り時間 → リアルタイムクエスト をいちばん上に置く
                classPeriodsCard(now: now)
                questCard(info, now: now).padding(.top, 16)
                // 「今日／明日の開催」はリアルタイムクエストのすぐ下
                todaySection(info, now: now).padding(.top, 24)
                if let assignment = SampleData.nearestAssignment(now: now) {
                    assignmentCard(assignment, now: now).padding(.top, 16)
                } else {
                    Text("締切が近い課題・テストはありません")
                        .font(.system(size: 14))
                        .foregroundColor(Theme.sub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .kitCard()
                        .padding(.top, 16)
                }
                if services.deviceController != nil {
                    attendanceCard(status: attendanceStatus(at: now, demoRecord: demoRecord,
                                                            demoReadFailed: demoReadFailed))
                        .padding(.top, 16)
                }
                // 新しい回答は課題・時間割設定の上
                if let answer = newAnswer {
                    newAnswerCard(answer).padding(.top, 24)
                }
                timetableEntry.padding(.top, 32)
                hopeEntry.padding(.top, 16)
                chiebukuroPreviews
                // カラフルなタイル（レベル・XP・ランキング・履歴）は画面のいちばん下に置く
                levelSection(info).padding(.top, 32)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
    }

    private func attendanceStatus(at now: Date, demoRecord: AttendanceRecord?,
                                  demoReadFailed: Bool) -> AppServices.AttendanceStatus {
        if services.displayDemoMode {
            if demoReadFailed { return .storageFailed }
            if let record = demoRecord, JST.calendar.isDate(record.confirmedAt, inSameDayAs: now) {
                if case .awarded(let recent) = services.demoAttendanceStatus, recent == record {
                    return .awarded(record)
                }
                return .alreadyAwarded(record)
            }
            if case .storageFailed = services.demoAttendanceStatus { return .storageFailed }
            return .unchecked
        }
        if case .checking = services.attendanceStatus { return .checking }
        guard let date = services.attendanceStatusDate,
              JST.calendar.isDate(date, inSameDayAs: now) else { return .unchecked }
        return services.attendanceStatus
    }

    private func attendanceCard(status: AppServices.AttendanceStatus) -> some View {
        let message: String
        let buttonTitle: String?
        let retry = services.displayDemoMode ? "登校したことにする" : "再試行"
        switch status {
        case .unchecked:
            message = "未確認"
            buttonTitle = services.displayDemoMode ? "登校したことにする" : "登校した"
        case .checking:
            message = "位置を確認中"
            buttonTitle = nil
        case .awarded(let record):
            message = "\(JST.time(record.confirmedAt))に\(record.points)点を加点しました"
            buttonTitle = nil
        case .alreadyAwarded(let record):
            message = "今日は加点済み（\(JST.time(record.confirmedAt))・\(record.points)点）"
            buttonTitle = nil
        case .locationFailed(.denied):
            message = "位置情報が許可されていません。設定アプリで、このアプリの位置情報を許可してください。"
            buttonTitle = nil
        case .locationFailed(.missingUsageDescription):
            message = "Info の設定が足りません"
            buttonTitle = nil
        case .locationFailed(.unavailable):
            message = "位置を取得できませんでした。屋内の場合は、屋外に出て再試行してください。"
            buttonTitle = retry
        case .locationFailed(.stale):
            message = "位置が古かったため使えませんでした。もう一度お試しください。"
            buttonTitle = retry
        case .locationFailed(.insufficientAccuracy):
            message = "位置を正確に取得できませんでした。"
            buttonTitle = retry
        case .locationFailed(.outside):
            message = "大学の範囲外です。"
            buttonTitle = retry
        case .storageFailed:
            message = "登校記録を読み書きできませんでした。"
            buttonTitle = retry
        }

        return VStack(alignment: .leading, spacing: 8) {
            Text("今日の登校").font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
            Text(message).font(.system(size: 14)).foregroundColor(Theme.sub)
            if let buttonTitle {
                PrimaryButton(title: buttonTitle, systemImage: "location", variant: .secondary) {
                    if services.displayDemoMode { services.simulateAttendance() }
                    else { services.checkAttendance() }
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .kitCard()
    }

    // MARK: - あいさつ

    private func greeting(_ info: HomeInfo, now: Date) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(JST.dayHeader(now)).font(.system(size: 14)).foregroundColor(Theme.sub)
                Text("こんにちは、\(services.displayNickname)さん")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Theme.ink)
                    .lineLimit(2)
                Text("次のリアルタイムクエストは\(JST.relativeDay(info.nextStartAt, now: now)) \(JST.time(info.nextStartAt))から")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.sub)
            }
            Spacer(minLength: 8)
            Button { chrome.switchTab(.profile) } label: {
                AvatarView(name: services.displayNickname, size: 40)
            }
            .buttonStyle(.tap)
            .accessibilityLabel("プロフィール")
        }
    }

    private func weatherCard(now: Date) -> some View {
        let forecast = services.weather.forecast
        let upcoming = forecast?.upcoming(from: now) ?? []
        let hours = upcoming.isEmpty ? Array(forecast?.hours.suffix(5) ?? []) : upcoming

        return VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 6) {
                Text("函館の天気")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.ink)
                if upcoming.isEmpty || services.weather.lastFailed {
                    Text("天気を取得できません")
                        .font(.system(size: 14))
                        .foregroundColor(Theme.sub)
                }
                if let forecast, !hours.isEmpty {
                    HStack(alignment: .top, spacing: 4) {
                        ForEach(hours, id: \.time) { hour in
                            weatherHour(hour)
                        }
                    }
                    Text("\(JST.format(forecast.fetchedAt, "H時m分"))の予報")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.sub)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .kitCard()

            HStack(spacing: 8) {
                Link("天気: Open-Meteo.com", destination: Rules.Weather.sourceURL)
                Link("CC BY 4.0", destination: Rules.Weather.licenseURL)
            }
            .font(.system(size: 12))
            .foregroundColor(Theme.sub)
        }
    }

    private func weatherHour(_ hour: HourlyWeather) -> some View {
        let temperature = hour.temperature.map { value in
            let rounded = value.rounded()
            return String(format: "%.0f°", rounded == 0 ? 0 : rounded)
        } ?? "—"

        return VStack(spacing: 2) {
            Text(JST.format(hour.time, "H時"))
                .foregroundColor(Theme.sub)
            Image(systemName: WeatherCode.symbol(hour.code))
                .font(.system(size: 15))
                .accessibilityLabel(Text(WeatherCode.label(hour.code)))
            Text(temperature)
                .font(.system(size: 14, weight: .semibold))
            if let probability = hour.precipitationProbability {
                Text("\(probability)%")
                    .foregroundColor(Theme.sub)
            }
        }
        .font(.system(size: 11))
        .foregroundColor(Theme.ink)
        .frame(maxWidth: .infinity)
    }

    private func classPeriodsCard(now: Date) -> some View {
        let message: String?
        switch ClassPeriods.status(at: now) {
        case .inPeriod(let number, let endsAt):
            let minutes = Int((endsAt.timeIntervalSince(now) / 60).rounded(.up))
            message = "\(number)限が終わるまで あと\(minutes)分"
        case .beforePeriod(let number, let startsAt):
            let minutes = Int((startsAt.timeIntervalSince(now) / 60).rounded(.up))
            message = "次は\(number)限（\(JST.time(startsAt))〜）まで あと\(minutes)分"
        case .finished:
            message = "本日の授業は終了しました"
        case .noClasses:
            message = nil
        }

        return Group {
            if let message {
                Label(message, systemImage: "clock")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .kitCard()
                    .padding(.top, 16)
            }
        }
    }

    private func assignmentCard(_ assignment: SampleAssignment, now: Date) -> some View {
        let seconds = Int(assignment.dueAt.timeIntervalSince(now))
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let remaining = days > 0 ? "\(days)日\(hours)時間" : JST.duration(seconds)

        // 以前の半分ほどの高さ（約140pt）に詰める
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Chip(text: assignment.kind == .assignment ? "課題" : "テスト")
                Text(assignment.course)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Theme.sub)
                    .lineLimit(1)
                Spacer()
                Text("サンプル")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.sub)
            }
            Text(assignment.title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Theme.ink)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline) {
                Label("締切 \(JST.format(assignment.dueAt, "M月d日(E) HH:mm"))", systemImage: "clock")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.sub)
                Spacer()
                Text("あと\(remaining)")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.accent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .kitCard()
    }

    // MARK: - リアルタイムクエスト

    private func questCard(_ info: HomeInfo, now: Date) -> some View {
        let beforeDeadline = now < info.deadlineAt
        let secondsToDeadline = Int(info.deadlineAt.timeIntervalSince(now))
        let bonus = isBonus(info.nextStartAt)

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(info.isJoined ? "参加中" : "リアルタイムクエスト")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.2)))
                if services.displayDemoMode {
                    Text("デモ中")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.2)))
                }
                Spacer()
                Label("締切 \(JST.time(info.deadlineAt))", systemImage: "clock")
                    .font(.num(12, weight: .regular))
                    .foregroundColor(.white.opacity(0.85))
            }

            Text("みんなで「！」を完成させろ！")
                .font(.system(size: 20, weight: .semibold))
                .padding(.top, 16)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(JST.relativeDay(info.nextStartAt, now: now)).font(.system(size: 16, weight: .semibold))
                Text(JST.time(info.nextStartAt)).font(.num(40, weight: .bold))
                Text("開始").font(.system(size: 16, weight: .semibold))
                Spacer()
                if bonus {
                    Text("1.5倍の回")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(Color.white))
                }
            }
            .padding(.top, 8)

            Group {
                if info.isJoined && beforeDeadline {
                    Text("締切まで \(JST.duration(secondsToDeadline))・締切でアプリを開いたままにしてね")
                } else if info.isJoined {
                    Text("締め切りました。まもなく始まります")
                } else if beforeDeadline {
                    Text("制限時間10分・開始1分前に締切。2人以上で開催")
                } else {
                    Text("この回の参加は締め切りました")
                }
            }
            .font(.system(size: 13))
            .foregroundColor(.white.opacity(0.85))
            .padding(.top, 4)

            HStack(spacing: 8) {
                if info.isJoined {
                    Button { services.quest.cancelJoin() } label: {
                        Text("参加を取り消す")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.6)))
                    }
                    .disabled(!beforeDeadline)
                    .opacity(beforeDeadline ? 1 : 0.4)
                } else {
                    Button { services.quest.join() } label: {
                        Text("参加する")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Theme.accent)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                    }
                    .disabled(!beforeDeadline)
                    .opacity(beforeDeadline ? 1 : 0.4)
                }
                Button { rulesOpen = true } label: {
                    Image(systemName: "questionmark")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundColor(.white)
                        .frame(width: 48, height: 48)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.2)))
                }
                .accessibilityLabel("あそびかた")
            }
            .buttonStyle(.tap)
            .padding(.top, 24)
        }
        .foregroundColor(.white)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.accentGradient))
        .kitShadow()
    }

    private func isBonus(_ date: Date) -> Bool {
        let c = JST.calendar.dateComponents([.hour, .minute], from: date)
        return Schedule.isDisplayBonusSlot(hour: c.hour ?? 0, minute: c.minute ?? 0)
    }

    // MARK: - レベルとXP

    private func levelSection(_ info: HomeInfo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "レベルとXP")
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    tile(value: "Lv.\(info.level)", label: "いまのレベル", tone: .mint, height: 144) { chrome.switchTab(.profile) }
                    tile(value: "\(info.xp)", label: "累計XP", tone: .sun, height: 112) { chrome.push(.history) }
                }
                VStack(spacing: 16) {
                    tile(value: "今週", label: "ランキング", tone: .rose, height: 112) { chrome.switchTab(.ranking) }
                    tile(value: "履歴", label: "参加した回", tone: .sky, height: 144) { chrome.push(.history) }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Lv.\(info.level) → Lv.\(info.level + 1)").font(.num(14, weight: .semibold)).foregroundColor(Theme.ink)
                    Spacer()
                    Text("あと \(info.xpToNext) XP").font(.num(13, weight: .regular)).foregroundColor(Theme.sub)
                }
                ProgressBar(value: info.levelProgress)
                Text("1ポイント＝1XP。「！」を完成させるとたくさん貯まります")
                    .font(.system(size: 12)).foregroundColor(Theme.sub)
            }
            .padding(16)
            .kitCard()
            .padding(.top, 16)
        }
    }

    private func tile(value: String, label: String, tone: Tile, height: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(value).font(.num(28, weight: .semibold))
                Text(label).font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(tone.gradient))
            .tileShadow()
        }
        .buttonStyle(.tap)
    }

    // MARK: - 今日の開催

    private func todaySection(_ info: HomeInfo, now: Date) -> some View {
        let day = info.nextStartAt
        let dates = Schedule.displayDates(on: day)
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "\(JST.relativeDay(day, now: now))の開催", action: "通知と予約", onAction: { chrome.push(.notifications) })
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(dates, id: \.self) { d in
                        slotPill(d, next: d == info.nextStartAt, past: d < now)
                    }
                }
                .padding(.horizontal, Theme.padding)
                .padding(.vertical, 12)
            }
            .padding(.horizontal, -Theme.padding)
            Text("時刻は日本時間（JST）・9:10と18:00の回はポイント1.5倍")
                .font(.system(size: 12)).foregroundColor(Theme.sub)
        }
    }

    private func slotPill(_ d: Date, next: Bool, past: Bool) -> some View {
        let c = JST.calendar.dateComponents([.hour, .minute], from: d)
        let bonus = Schedule.isDisplayBonusSlot(hour: c.hour ?? 0, minute: c.minute ?? 0)
        let note: String
        if next { note = "次の回" } else if past { note = "終了" } else if bonus { note = "1.5倍" } else { note = " " }
        return VStack(spacing: 4) {
            Text(JST.time(d)).font(.num(16, weight: .semibold))
            Text(note)
                .font(.system(size: 11))
                .foregroundColor(next ? .white.opacity(0.85) : Theme.sub)
        }
        .foregroundColor(next ? .white : past ? Theme.faint : Theme.ink)
        .frame(width: 64, height: next ? 88 : 76)
        .background(
            Capsule().fill(next ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white))
        )
        .shadow(color: next ? Theme.accent.opacity(0.4) : .clear, radius: 10, x: 0, y: 8)
    }

    // MARK: - 入口

    private var timetableEntry: some View {
        Button { chrome.push(.timetable) } label: {
            entryRow(icon: "calendar", tile: .sun, title: "課題・時間割設定", note: "課題の締切と時間割を登録する")
        }
        .buttonStyle(.tap)
    }

    private var hopeEntry: some View {
        Link(destination: Rules.hopeURL) {
            HStack(spacing: 16) {
                Label("HOPE を開く", systemImage: "safari")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.ink)
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(Theme.faint)
            }
            .padding(16)
            .kitCard()
        }
        .buttonStyle(.tap)
    }

    private func entryRow(icon: String, tile: Tile, title: String, note: String,
                          trailing: String = "chevron.right") -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundColor(.white)
                .frame(width: 48, height: 48)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(tile.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                Text(note).font(.system(size: 13)).foregroundColor(Theme.sub)
            }
            Spacer()
            Image(systemName: trailing).foregroundColor(Theme.faint)
        }
        .padding(16)
        .kitCard()
    }

    /// まだ開いていない、自分の質問への新しい回答（いちばん新しいもの）
    private var newAnswer: (notification: BoardNotification, answer: BoardAnswer)? {
        guard let item = (try? services.questionBoard.notifications())?.first(where: { !$0.isRead }),
              let answer = (try? services.questionBoard.detail(questionID: item.questionID))??
                  .answers.first(where: { $0.id == item.id })
        else { return nil }
        return (item, answer)
    }

    /// 新しい回答を、リアルタイムクエストと同じ形の大きなカードで出す（回答の本文をそのまま見せる）
    private func newAnswerCard(_ new: (notification: BoardNotification, answer: BoardAnswer)) -> some View {
        Button {
            try? services.questionBoard.markRead(notificationID: new.notification.id)
            chrome.push(.question(new.notification.questionID))
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("回答が届きました")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .foregroundColor(Theme.accent)
                        .background(Capsule().fill(Color.white))
                    Spacer()
                    Label(JST.dayTime(new.answer.createdAt), systemImage: "clock")
                        .font(.num(12, weight: .regular))
                        .foregroundColor(Theme.sub)
                }

                Text(new.notification.questionTitle)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.sub)
                    .lineLimit(1)
                    .padding(.top, 16)

                Text(new.answer.body)
                    .font(.system(size: 20, weight: .semibold))
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)

                Text("回答者　\(new.answer.authorName)さん")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.sub)
                    .padding(.top, 8)

                Text("回答を見る")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.accentGradient))
                    .padding(.top, 16)
            }
            .foregroundColor(Theme.ink)
            .padding(24)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.soft))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Theme.accent.opacity(0.25)))
            .kitShadow()
        }
        .buttonStyle(.tap)
        .accessibilityHint("質問と回答を開きます")
    }

    @ViewBuilder
    private var chiebukuroPreviews: some View {
        if let preview = try? services.questionBoard.homePreview() {
            // 新しい回答は上の大きなカードで出しているので、ここでは開いたあとのものだけ
            if let answered = preview.myQuestion, newAnswer == nil {
                chiebukuroPreviewRow(questionID: answered.questionID,
                                     heading: "あなたの質問に回答が来ています",
                                     title: answered.question.title) {
                    Text(answered.answer.body).lineLimit(2)
                    Text("回答者　\(answered.answer.authorName)")
                }
                .padding(.top, 8)
            }
            if let unanswered = preview.unansweredQuestion {
                chiebukuroPreviewRow(questionID: unanswered.id,
                                     heading: "回答を待っている質問",
                                     title: unanswered.title) {
                    if !unanswered.tags.isEmpty {
                        Text(unanswered.tags.map { "#\($0)" }.joined(separator: " "))
                    }
                }
                .padding(.top, 8)
            }
        }
    }

    private func chiebukuroPreviewRow<Detail: View>(questionID: UUID, heading: String, title: String,
                                                    @ViewBuilder detail: () -> Detail) -> some View {
        Button { chrome.push(.question(questionID)) } label: {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(heading).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub)
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                    VStack(alignment: .leading, spacing: 8) {
                        detail()
                    }
                    .font(.system(size: 13))
                    .foregroundColor(Theme.sub)
                }
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(Theme.faint)
            }
            .padding(16)
            .kitCard()
        }
        .buttonStyle(.tap)
    }
}

/// あそびかた（ホームの「？」ボタン）
struct RulesSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    rule(1, "参加する", "ホームの「参加する」を押す。開始1分前に締め切り、2人以上なら開催。締切のときはアプリを開いたままにしてね。")
                    rule(2, "集まる", "開始すると集まる階（1階か3階）が出ます。制限時間は10分。")
                    rule(3, "探す", "あなたの役（棒か丸）はひみつ。画面を掲げて参加者を探そう。近くにいると知らせが変わります。")
                    rule(4, "iPhoneを近づける", "相手とiPhoneをくっつけて約1秒。棒と丸なら「！」が完成。同じマーク同士だと2人ともライフ−1。")
                    rule(5, "「？」に注意", "人数が奇数のときは1人だけ「？」がいます。「？」に触れると+1点・ライフ−1。")
                    rule(6, "終わり", "完成・ライフ0・時間切れ・最後の1人で終わり。リザルトで自分の役とポイントが分かります。")
                }
                .padding(Theme.padding)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("あそびかた")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.large])
    }

    private func rule(_ n: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text("\(n)")
                .font(.num(16, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Tile.at(n - 1).gradient))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                Text(text).font(.system(size: 14)).foregroundColor(Theme.sub).lineSpacing(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .kitCard()
    }
}
