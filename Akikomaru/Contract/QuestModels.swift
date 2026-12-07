import Foundation

// 画面とゲーム処理の接点（要件定義書 §6.2）。
// 画面はここにある状態だけを見て表示を決める。ゲームの計算は画面側でしない。
// 【フロント追加】と書いた項目は要件定義書の案に画面の都合で足したもの。バックと合わせて直す。

/// 役。棒と丸はプレイ中に本人へ見せない。
enum Role: String, Codable, Equatable, CaseIterable {
    case bar
    case dot
    case question

    var label: String {
        switch self {
        case .bar: return "棒"
        case .dot: return "丸"
        case .question: return "？"
        }
    }
}

/// 2段階の近さ（F3）。誰が近いかは出さない。
enum Proximity: Equatable {
    case none
    case near      // 1段階目
    case veryNear  // 2段階目
}

/// S01 ホームに出す情報。時刻はすべてJSTで表示する。
struct HomeInfo: Equatable {
    var nextStartAt: Date
    var isJoined: Bool
    var deadlineAt: Date
    var level: Int
    /// 累計XP
    var xp: Int
    /// 次のレベルまでの残りXP
    var xpToNext: Int
    /// 【フロント追加】いまのレベルの中での進み具合（0〜1）。レベルの計算は処理側でする。
    var levelProgress: Double
}

/// 「？」の人の点。上限まで貯まる。
/// 【フロント追加】要件定義書ではタプル。Equatableにするため構造体にした。
struct QuestionPoints: Equatable {
    var gained: Int
    var cap: Int
}

/// S05 探す画面の情報。
struct SearchInfo: Equatable {
    var remainingSeconds: Int
    var proximity: Proximity
    /// 棒・丸だけ。「？」の人は nil
    var lives: Int?
    /// 【フロント追加】ライフの最大値（ハートの数）
    var maxLives: Int
    /// 「？」の人だけ
    var questionPoints: QuestionPoints?
}

/// S07 判定結果。
enum OutcomeInfo: Equatable {
    /// 「！」完成。倍率は終わったときにかけるのでここには入れない
    /// 【フロント追加】role: 自分の役（.bar か .dot）。完成の演出を役ごとに変えるため。完成した時点で本人は終わるので、本人に役を見せてよい前提
    case completed(role: Role, base: Int, commonBonus: Int, reunionBonus: Int)
    /// 失敗（同じマーク同士）
    /// 【フロント追加】livesLeft が nil のときはライフを減らさない（デモ: 失敗しても何回でも探せる）。
    /// mark を入れると、丸と丸・棒と棒の演出を出す（デモ用）。nil なら役を出さない演出にする
    case sameMark(livesLeft: Int?)
    /// 「？」に触れた側（+1点・ライフ−1）
    case touchedQuestion(livesLeft: Int)
    /// 「？」の人の側。上限後は added = 0
    case gainedAsQuestion(added: Int, total: Int, cap: Int)
    /// 触れたことがある
    case alreadyTouched
}

/// S08 終わり方。
enum EndReason: Equatable {
    case livesOut
    case timeUp
    case lastOne
    case left
}

/// リザルトに出す終わり方。
enum FinishReason: Equatable {
    case completed
    case livesOut
    case timeUp
    case lastOne
    case left

    var label: String {
        switch self {
        case .completed: return "「！」完成"
        case .livesOut: return "ライフ0"
        case .timeUp: return "時間切れ"
        case .lastOne: return "最後の1人"
        case .left: return "途中で抜けた"
        }
    }
}

/// ポイントの内訳（基本、「？」、共通点、再会、時間帯）。
struct PointBreakdown: Equatable {
    var base: Int
    var question: Int
    var common: Int
    var reunion: Int
    /// 時間帯の倍率（1.5倍）で増えた分
    var timeBonus: Int
}

/// サンプルのプロフィール（F9、F12）。
struct SampleProfile: Equatable, Hashable {
    var faculty: String
    var grade: String
    var bio: String
    var tags: [String]
}

/// 触れ合った人。
struct PartnerSummary: Equatable, Hashable, Identifiable {
    var id: String
    var nickname: String
    var level: Int
    var profile: SampleProfile
    /// 【フロント追加】自分と一致した項目（共通点ボーナスの表示用）
    var commonItems: [String]
}

/// S10 リザルト。
struct ResultInfo: Equatable {
    var role: Role
    var reason: FinishReason
    var breakdown: PointBreakdown
    /// 倍率をかけたあとの合計
    var total: Int
    var levelBefore: Int
    var levelAfter: Int
    var partners: [PartnerSummary]
    /// 【フロント追加】親機から確定した結果を受け取れなかったとき true（§5.8「仮」）
    var isProvisional: Bool
}

/// 画面の状態（§6.2）。
enum QuestScreenState: Equatable {
    case onboarding                                         // S00
    case home(HomeInfo)                                     // S01
    case joinFailed(message: String)                        // 参加や開始に失敗。閉じるとホーム
    case waiting(secondsLeft: Int, participantCount: Int)   // S02
    case cancelled(award: Int)                              // S03
    case started(floor: Int, isQuestion: Bool)              // S04
    case searching(SearchInfo)                              // S05
    case judging                                            // S06
    case outcome(OutcomeInfo)                               // S07
    case confirmingLeave(SearchInfo)                        // S09
    case ended(EndReason)                                   // S08
    case result(ResultInfo)                                 // S10

    /// 画面の切り替えのアニメーションに使うキー。同じ画面の中で値が変わっても切り替えない。
    var screenKey: String {
        switch self {
        case .onboarding: return "onboarding"
        case .home: return "home"
        case .joinFailed: return "joinFailed"
        case .waiting: return "waiting"
        case .cancelled: return "cancelled"
        case .started: return "started"
        case .searching, .confirmingLeave: return "searching"
        case .judging: return "judging"
        case .outcome: return "outcome"
        case .ended: return "ended"
        case .result: return "result"
        }
    }

    /// ゲームの画面（全画面で出す）かどうか
    var isPlaying: Bool {
        switch self {
        case .onboarding, .home: return false
        default: return true
        }
    }
}
