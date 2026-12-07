# フロントエンド（SwiftUIの画面）

[要件定義書](requirements.md) §4 の画面 S00〜S20 を SwiftUI で作ったもの。ゲームの処理（判定・通信・保存）はまだなく、`MockQuestController` が台本どおりに状態を流す。

## 動かし方

1. Mac の Xcode 16 で `Akikomaru.xcodeproj` を開く
2. スキーム `Akikomaru` を選び、iPhone のシミュレーターか実機で実行する
3. 初回はニックネームを入れる。ホームの「参加する」を押すと、4秒後に締切が来たことにして待機 → 開始 → 探す → 判定 … と進む
4. ほかの流れ（「？」の人、ライフ0、時間切れ、中止、参加の失敗）は、メニュー →「デモ設定」→「画面の確認（Mock）」で台本を選び、「手動で開始する」を押す

- 外部ライブラリは使っていない。新しいファイルは `Akikomaru/` フォルダに置けば Xcode が自動で読み込む（フォルダ同期のプロジェクト）
- 最低 iOS はプロジェクトの設定どおり 16.0。iOS 17 以降だけの API は使っていない

## ファイルの構成

| フォルダ | 中身 |
| --- | --- |
| `Contract/` | 画面とゲームの接点（§6）。`QuestModels.swift`（状態の型）と `QuestController.swift`（操作のメソッドを持つ土台のクラス） |
| `Mock/` | `MockQuestController`（台本どおりに状態を流す偽の窓口）と `SampleData`（ランキング、履歴、ホスト、プロフィール、実績のサンプル） |
| `DesignSystem/` | 配色（`Theme`）、JSTの時刻表示（`JST`）、共通の部品（ボタン、カード、アバター、役のマークなど） |
| `Shell/` | タブ、メニュー（左から出る）、画面の行き先（`Route`）、トースト |
| `Screens/` | 各画面。下の表 |

| 画面 | ファイル |
| --- | --- |
| S00 初回起動 | `Screens/Onboarding/OnboardingView.swift` |
| S01 ホーム | `Screens/Home/HomeView.swift`（あそびかたのシートも） |
| S02 待機、S03 中止、S04 開始、参加の失敗 | `Screens/Play/PreGameViews.swift` |
| S05 探す、S09 抜けるの確認 | `Screens/Play/SearchingView.swift` |
| S06 判定中、S07 判定結果、S08 終わり | `Screens/Play/OutcomeViews.swift` |
| S10 リザルト | `Screens/Play/ResultView.swift` |
| ゲームの画面の切り替え | `Screens/Play/PlayFlowView.swift` |
| S11 相手のプロフィール | `Screens/Profile/PartnerProfileView.swift` |
| S12 ランキング | `Screens/Ranking/RankingView.swift` |
| S13 履歴 | `Screens/History/HistoryView.swift` |
| S14〜S16 ホストの掲示板・作成・詳細 | `Screens/Host/` |
| S17 プロフィール設定、S18 実績と報酬 | `Screens/Profile/ProfileView.swift` |
| S19 通知と参加予約 | `Screens/Settings/NotificationsView.swift` |
| S20 デモ設定 | `Screens/Settings/DemoSettingsView.swift` |

## バックとのつなぎ方

- 画面は `QuestController` の `state` だけを見て表示を決める。ゲームの画面（S02〜S10）は `state` がホーム以外のとき全画面で出て、ホームに戻ると閉じる
- 本物の窓口は `QuestController` を継承して作り、`AkikomaruApp.swift` の `MockQuestController()` を差し替える
- ランキングと履歴はいま `SampleData` から出している。`RankingStore`、`HistoryStore` ができたら差し替える

### 要件定義書 §6 の案から変えた点【フロント追加】

画面の都合で足した。バックと相談して、決まったら要件定義書 §6 を直す。

| 型 | 変えた点 | 理由 |
| --- | --- | --- |
| `HomeInfo` | `levelProgress`（いまのレベルの中での進み具合 0〜1）を追加 | レベルのバーを出すのに、レベルの計算を画面でしないため |
| `SearchInfo` | `questionPoints` をタプルから `QuestionPoints` 構造体に。`maxLives` を追加 | 状態を `Equatable` にしてアニメーションに使うため。ハートの数を出すため |
| `PartnerSummary` | `id`、`level`、`commonItems`（一致した項目）を持つ形にした | リザルトとプロフィールで共通点を出すため |
| `ResultInfo` | `isProvisional`（仮の結果）を追加 | §5.8 の「仮」を出すため |
| `OutcomeInfo.completed` | `role`（自分の役）を追加 | 完成の演出を役ごとに変えるため（丸の人は棒が近づく、棒の人は丸が近づいて回る）。完成した時点で本人は終わるので、役を見せてよい前提 |
| `OutcomeInfo.sameMark` | `livesLeft` を `Int?` に | デモで「同じ記号同士で失敗しても何回でも探せる」（nil ならライフを減らさない）を出すため。失敗画面では本人の記号（丸か棒か）を出さない |
| `QuestController` | `nickname`、`isDemoMode` を追加 | ホームのあいさつとデモ中の表示のため |
| `dismissResult()` | S03（中止）と参加の失敗を閉じるときにも使う | §6.1 に閉じるメソッドがなかったため |
| S04、S08 | 閉じるメソッドはなく、処理側が次の状態へ進める前提 | §6.1 に操作がないため |

## 守っていること

- 時刻の表示はすべて `Asia/Tokyo`（`DesignSystem/JST.swift`）
- 棒と丸の人には、プレイ中どの画面にも役を出さない。「？」の人にだけ S04 で「？」を出す。全員の役はリザルトで出す
- 点滅、赤の明滅、強い明暗の反転、急な画面の切り替えをしない。画面の切り替えはフェード、「！」「？」は1回だけ拡大して現れる。近さの知らせは表示の変化と振動で出す
- プレイ中は画面の自動ロックを止める（`PlayFlowView`）
- 仮実装・構想の画面（ホスト、プロフィール、実績、通知と予約）は、サンプルであることを画面に書いている

## デザインについて

- 見た目は、フロントのWeb版デモ（akikoma-quest の `try/task-manager-kit`）をSwiftUIで作り直した。ラベンダーの背景、紫のメイン色、4色のグラデーションタイル
- 要件定義書 §4 は「黒基調」と書いているが、今回はこのテンプレートに合わせた。どちらにするかはフロントで決める（配色は `DesignSystem/Theme.swift` にまとめてある）

## クレジット

UIスタイルは次の作品を参考にしている。

- 「Task manager - Mobile App」 by Saber Ali
  https://www.figma.com/community/file/983247483237345112
  ライセンス：CC BY 4.0（https://creativecommons.org/licenses/by/4.0/）
  変更点：配色・角丸・グラデーションタイルなどのスタイルをコードで再現し、あきこまーる！の画面に合わせて作り直した。素材（画像・イラスト）は使っていない。
