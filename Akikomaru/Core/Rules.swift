import Foundation

public struct Rules: Codable, Equatable, Sendable {
    // start、本人の結果、招待の形式を版 2 から、lineupAck（開始XP入り）と start の経過秒数を版 3 から使う。
    public static let rulesVersion = 3
    public static let minimumPlayers = 2
    public static let floors = [1, 3]
    public static let demoStartXP = 25
    public static let maximumProfileTags = 5
    /// ニックネームの最大文字数（オンボーディングと同じ）
    public static let maximumNicknameLength = 12
    public static let maximumProfileTagLength = 20
    public static let maximumProfileBioLength = 200

    public static let demoBarName = "みのり"
    public static let demoDotName = "しんのすけ"
    // 仕様外: デモは台本の3人（棒・丸・「？」）まで。
    public static let demoMaxPlayers = 3
    public static let timeZoneIdentifier = "Asia/Tokyo"
    public static let hopeURL = URL(string: "https://hope.fun.ac.jp/my/")!

    /// 天気の出典（Open-Meteo、CC BY 4.0）。画面に出典とライセンスのリンクを出す。
    public enum Weather {
        public static let sourceURL = URL(string: "https://open-meteo.com/")!
        public static let licenseURL = URL(string: "https://creativecommons.org/licenses/by/4.0/")!
    }
    // ランキングの週は月曜0:00（JST）から。Calendar の曜日番号で 1 = 日曜、2 = 月曜。
    public static let weekStartWeekday = 2
    public static let entryLeadTime: TimeInterval = 60
    static let lineupAckWindow: TimeInterval = 10
    static let startReceiptLimit: TimeInterval = 20
    // 仕様外: 実機試験では共通の Unix 時刻の区切りを使い、別々に起動しても開催枠を共有する。
    static let debugSlotInterval: TimeInterval = 120
    // 仕様外: S04 と S08 の表示時間。
    static let questNoticeDuration: TimeInterval = 2
    public static let disconnectGrace: TimeInterval = 60
    public static let firstLevel = 1
    public static let xpPerPoint = 1

    public enum Attendance {
        public static let latitude = 41.8419825
        public static let longitude = 140.7670632
        public static let radius = 300.0
        public static let maximumAccuracy = 100.0
        public static let maximumLocationAge: TimeInterval = 60
        public static let locationTimeout: TimeInterval = 15

        static let firstClassCutoff: (hour: Int, minute: Int, points: Int) = (9, 0, 10)
        static let laterBands: [(hour: Int, minute: Int, points: Int)] = [
            (9, 30, 5), (10, 30, 4), (11, 30, 3), (12, 30, 2)
        ]
        static let remainingPoints = 1
    }
    private static let levelCoefficient = 5
    private static let levelOffset = 4
    static let bonusNumerator = 3
    static let bonusDenominator = 2

    public var completion: Int
    public var ending: Int
    public var leave = 0
    public var participationAward: Int
    public var hostActivity: Int
    public var questionGain: Int
    public var questionCap: Int
    public var touchingQuestionGain = 1
    public var lifeLoss = 1
    public var commonPerItem: Int
    public var reunion: Int
    public var startingLives = 3
    public var duration: TimeInterval = 600
    public var nearDistance = 4.5
    public var veryNearDistance = 1.0
    public var touchDistance = 0.20
    public var touchHold: TimeInterval = 1
    public var touchGrace: TimeInterval = 0.5
    public var judgmentDelay: TimeInterval = 0.5
    public var reportsTimeout: TimeInterval = 2
    static let rangingTick: TimeInterval = 0.1
    static let freshDistance: TimeInterval = 0.3
    static let touchReleaseMargin = 0.10
    static let rangingRetries = 3
    static let invitationTimeout: TimeInterval = 10
    static let reconnectInterval: TimeInterval = 2
    static let maximumPlayers = 4
    // MCSession は親機を含めて最大8台。
    static let maximumPracticePlayers = 8
    // 仕様外: 手動開始を押してから、ほかの端末の予告や start を待つ時間（同時押しの調停用）。
    static let startAnnouncementWait: TimeInterval = 1
    // 仕様外: 手動開始で lineup を送ってから lineupAck を待つ時間。
    static let manualAckWindow: TimeInterval = 1
    // 仕様外: 親機が開始までと終わりまでの残り秒数を配る間隔。各端末は表示をこれに合わせる。
    static let clockSyncInterval: TimeInterval = 5
    // 仕様外: 本人の結果を保存できなかったとき、親機に問い合わせ直す間隔。
    static let resultRetryInterval: TimeInterval = 5
    public var partnerSelection: PartnerSelection = .nearest

    public enum PartnerSelection: String, Codable, Sendable { case nearest }

    public static let realtime = Rules(
        completion: 10, ending: 5, participationAward: 1, hostActivity: 0,
        questionGain: 5, questionCap: 50, commonPerItem: 5, reunion: 2
    )
    public static let host = Rules(
        completion: 6, ending: 3, participationAward: 0, hostActivity: 3,
        questionGain: 3, questionCap: 9, commonPerItem: 0, reunion: 0
    )

    public static func standard(for kind: SessionKind) -> Rules {
        kind == .host ? .host : .realtime
    }

    static func requiredXP(for level: Int) -> Int {
        guard level > firstLevel else { return 0 }
        let (offset, offsetOverflow) = level.addingReportingOverflow(levelOffset)
        let (factor, factorOverflow) = (level - firstLevel)
            .multipliedReportingOverflow(by: levelCoefficient)
        let (threshold, overflow) = factor.multipliedReportingOverflow(by: offset)
        // 仕様外: Int で表せない XP 閾値は上限に丸める。
        return offsetOverflow || factorOverflow || overflow ? Int.max : threshold
    }

    public struct Slot: Codable, Equatable, Sendable {
        public let hour: Int
        public let minute: Int
        public var hasTimeBonus: Bool { self == Rules.firstSlot || self == Rules.lastSlot }
    }

    private static let firstSlot = Slot(hour: 9, minute: 10)
    private static let lastSlot = Slot(hour: 18, minute: 0)
    public static let slots = [
        firstSlot, Slot(hour: 9, minute: 40), Slot(hour: 10, minute: 50),
        Slot(hour: 11, minute: 20), Slot(hour: 13, minute: 20), Slot(hour: 13, minute: 50),
        Slot(hour: 15, minute: 0), Slot(hour: 15, minute: 30), Slot(hour: 16, minute: 40),
        Slot(hour: 17, minute: 10), lastSlot
    ]
}
