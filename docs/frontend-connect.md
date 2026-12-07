# フロントとバックエンドの接続

画面の入口は `AppServices` です。アプリの最上位で1つ作り、SwiftUI から `@StateObject` または `@ObservedObject` で監視します。画面確認には `try AppServices(backend: .mock)`、実機での通信と保存には `try AppServices(backend: .device)` を使います。切り替えるのはこの引数です。

| 画面 | 読む値・呼ぶ操作 |
| --- | --- |
| 初回起動・ホーム | `services.quest.state` が `.onboarding` なら名前入力を表示し、決定で `services.quest.setNickname(名前)`。登録済みの端末はホームから始まります。 |
| クエスト・リザルト | 同じ `state` を読み、ボタンは `services.quest` の操作を呼びます。`.result(info)` の `info` から自分の役・内訳・合計・レベルの前後・触れ合った人を表示できます。`isProvisional` が真なら「仮」、`levelAfter > levelBefore` ならレベルアップを表示します。 |
| ランキング | 画面を開いたときに `services.rankingDidOpen()`。順位は `try services.ranking.thisWeek()`、最後に往復できた日時と今回の端末数は `services.lastRankingSync` と `services.syncedDeviceCount`。デモ用の得点は `try services.demo.load().scoreEntries` で読めます。 |
| 履歴・プロフィール | `try services.history.displayEntries()`、`try services.history.displayPartnerHistory()`、`services.samples.profile(for: 名前)`。 |
| デモ設定 | 3台とも `services.quest.setDemoMode(true)` → `applyDemoStart()`。みのり、しんのすけ、3人目を登録し、接続後に1台で `startManually()`。 |

実機版は最上位の画面を開いたときに `services.open()` を呼びます。バックグラウンド／復帰は `services.appDidEnterBackground()` と `services.appWillEnterForeground()` につなぎます。保存エラーは `services.storageError`、読み取りの `try` で発生するエラーは画面側で扱います。

12/9 の確認で過去の履歴をサンプルに切り替える場合は、アプリ開始前に `try services.featureFlags.save(FeatureFlags(usesSampleHistory: true))` を実行します。以降のリアルタイムクエストで再会点を加算せず、今回のリザルトには実際の点を表示します。

## 変更履歴

| 日付 | 変更 |
| --- | --- |
| 2026-12-07 | Mock／実機の切り替え、永続保存、ランキング同期、デモ設定の接続手順を追加。 |
