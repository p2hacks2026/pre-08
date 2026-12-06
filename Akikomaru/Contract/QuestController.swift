import Foundation
import SwiftUI

/// 画面とゲームをつなぐ窓口（要件定義書 §3、§6）。
///
/// 画面は `state` を見て表示を決め、操作は下のメソッドで伝えるだけ。
/// このクラスは中身のない土台で、`MockQuestController`（台本どおりに状態を流す偽物）と、
/// バックが作る本物がこれを継承する。画面側はこの型だけを知っていればよい。
@MainActor
class QuestController: ObservableObject {
    @Published var state: QuestScreenState
    /// 【フロント追加】ホームのあいさつなどに出すニックネーム
    @Published var nickname: String
    /// 【フロント追加】デモ設定（S20）のオン・オフの表示用
    @Published var isDemoMode: Bool

    init(state: QuestScreenState, nickname: String = "", isDemoMode: Bool = false) {
        self.state = state
        self.nickname = nickname
        self.isDemoMode = isDemoMode
    }

    // MARK: - 操作（画面 → 処理）§6.1

    /// S00で決定
    func setNickname(_ name: String) {}
    /// S20 デモのオン・オフ
    func setDemoMode(_ on: Bool) {}
    /// S20 デモ用データの初期化（開始XP、再会の履歴を空に）
    func applyDemoStart() {}
    /// S01 「参加」
    func join() {}
    /// S01 参加の取り消し
    func cancelJoin() {}
    /// S20 手動開始（デモ）
    func startManually() {}
    /// S05 「抜ける」
    func requestLeave() {}
    /// S09 抜けるを確定
    func confirmLeave() {}
    /// S09 抜けるのをやめる
    func cancelLeave() {}
    /// S07 を閉じる
    func acknowledgeOutcome() {}
    /// S10 を閉じてホームへ。【フロント追加】S03（中止）と参加の失敗を閉じるときにも使う
    func dismissResult() {}
}
