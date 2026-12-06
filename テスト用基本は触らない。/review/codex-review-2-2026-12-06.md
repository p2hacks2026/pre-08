**隠し文字・AI向け命令の検査結果：異常なし（検査範囲内）。** Swift 3ファイルとMarkdown 3ファイルの原文を確認し、隠し表示に使われるHTML、不可視の制御文字、回答や動作を変えさせる指示は見つかりませんでした。Markdownのレンダリング画面との突き合わせは未実施です。

**Mac担当には、初回ビルドと修正確認を依頼する段階として渡せます。しきい値や猶予を決める実機試験は、保持バーのコンパイルエラーと、計測が途切れた相手を選ぶ不具合を直してからです。** このレビューはソースと資料の静的確認で、Xcodeでのビルド・実機動作は未確認です。

## 1. 前回の指摘ごとの判定

[前回レビュー](./codex-review-2026-12-06.md)の表の順に判定しました。前回の「主要APIに明白な誤りなし」という確認項目も含めています。

| 前回の指摘 | 判定 | 修正後の状態 |
|---|---|---|
| 1-1 `import Combine` | 解消 | `TouchTester.swift` の先頭に追加されています。 |
| 1-2 UI・判定状態のMain Actor隔離 | 解消 | `TouchTester` を `@MainActor` にし、周期処理とデリゲートからの状態更新もMain Actorに寄せています。引数の受け渡しは次項のとおりです。 |
| 1-3 Timer・デリゲートの並行処理 | 一部 | `Timer` を廃止し、デリゲートを `nonisolated` にしました。SDKのオブジェクトや `invitationHandler` のTaskへの持ち込みは残っています。 |
| 1-4 主要なMPC・NI APIの名前と型 | 解消 | 前回同様、主要なシグネチャに明白な不一致は見当たりません。追加された初期化・並行処理経路はXcodeで確認が必要です。 |
| 2-1 同名端末・UTF-8の長さ制限 | 一部 | 30バイトに切り詰めるため、接尾辞を含めても63バイト以内です。キーは依然として表示名と16ビット乱数の組み合わせで、衝突すると状態が混ざり、招待側の決定にも失敗します。 |
| 2-2 送信失敗・再送・接続とトークンの世代 | 一部 | 成功ログと送信失敗を区別し、1回再送します。世代や応答の確認はなく、NI作り直し直後にも手元の旧トークンで `run` します。 |
| 2-3 相手終了・タイムアウト・無効化からの復旧 | 一部 | `.peerEnded` で旧トークンを破棄し、再要求します。権限拒否・非対応の再作成停止と、計測復帰後の回数リセットも入りました。切断中の要求は保留されず、再接続時に相手からのトークン送信が成功することに依存します。 |
| 2-4 再招待・重複抑止・古いコールバック | 一部 | 招待側の決定、招待中フラグ、再招待、セッション・トークン照合が入りました。招待がタイムアウトした際に `.notConnected` が届かなければ自力で `inviting` を解除する経路がなく、受信データも現行の接続相手か確認していません。 |
| 3-1 欠損中の誤判定 | 一部 | 保持達成には新しい近距離サンプルが必要になりました。その後の待ち時間中に `nil`、しきい値超過、一時停止、無効化が起きても、猶予内なら最終判定に残ります。 |
| 3-2 猶予検査と単調時計 | 一部 | サンプル受信時に上書き前の時刻で検査し、判定時間には `systemUptime` を使っています。表示側に時刻型の不整合が残り、通常の更新間隔が猶予を超えると保持が切れる条件も残っています。 |
| 3-3 複数候補の比較・同値処理・相互選択 | 一部 | 待ち時間と同値時の順序が入り、2つのルールを比較できるようになりました。判定は端末ごとに確定し、相互一致はログに記録します。待ち時間の起点と候補の締切にもずれがあります。 |
| 3-4 ロック解除条件・試行中の設定変更 | 一部 | 判定した相手がしきい値＋10 cmを超えたときに解除し、手動解除も追加しました。ただし、近くに残ったCは次のサンプルから再び保持を開始でき、設定も試行中の状態に即時反映されます。 |
| 4-1 Xcodeプロジェクト作成・ファイル入れ替え・Swift 5 | 解消 | 別フォルダ、旧2ファイルの削除、新3ファイルのターゲット追加、`@main` が1つであること、Swift 5の指定がそろっています。 |
| 4-2 Bonjourと生成済みInfo.plist | 一部 | `_tcp` が必要という説明に変わりました。手順表とコードコメントは両方を追加する書き方で、ビルド済み `.app` のInfo.plistを確認する手順がありません。 |
| 4-3 自動署名・Developer Mode・端末登録 | 解消 | 自動署名、Personal Team、Bundle ID、再起動後の承認、3台試験前のインストール確認が入りました。 |
| 4-4 対応機種・最低OS・Xcodeと実機の条件 | 一部 | 16eの除外と最低OSは明記済みです。Xcode 16の小バージョンごとのmacOS要件と、実機OSを扱えるかの確認が不足しています。 |
| 5-1 T1〜T3のしきい値と保持時間 | 一部 | 接触寸前、ケース、辺・角、近距離の非接触、すれ違いを追加しました。条件別・端末別の反復記録と、最終保持時間でのT2全条件の再試験は不足しています。 |
| 5-2 T4の途切れ | 一部 | 保持途中・直前・判定後と、欠損中に離すケースを追加しました。猶予直前・直後の比較、復帰しない試行、離れた有効距離で復帰するケースの記録が不足しています。 |
| 5-3 T5の複数端末 | 一部 | 両ルールでの反復、選択が分かれる条件、期待ペアと4分類を追加しました。両候補が実際に成立したことを確認する欄がなく、分類が重なるケースも残っています。 |
| 5-4 試行の再現性と集計 | 一部 | 共通ラベル、開始合図、試行マーク、CSVでの集計は入りました。全台のロック解除と保持状態の初期化を確認する手順、集計範囲の終端がありません。 |

## 2. 修正で生じた不具合とビルド確認点

| 重要度 | 箇所 | 結果 |
|---|---|---|
| **高** | [ContentView.swift 107行](../TouchTest/ContentView.swift#L107) | **静的に確認できるコンパイルエラーです。** `now` は `Date`、`s` は `systemUptime` 基準の `TimeInterval` です。`Date.timeIntervalSince(_:)` は `Date` を受け取ります。保持バーも `ProcessInfo.processInfo.systemUptime - s` で計算し、`TimelineView` は再描画の契機として使えば、判定と同じ時計にそろいます。 [AppleのDate API](https://developer.apple.com/documentation/foundation/date/timeintervalsince(_:)) |
| **高** | [TouchTester.swift 369行](../TouchTest/TouchTester.swift#L369) | **待ち時間中に計測が途切れた候補を、古い距離で選べます。** たとえば待ち時間0.5秒、猶予1.0秒で、Bの保持達成直後に `nil` が来ても、締切でBの `heldAt` と `nearSince` が残っていれば判定します。`didInvalidate` で `distance` が `nil` になった場合も同様です。候補の連続保持と、最終確定に使える最新サンプルを区別し、最終判定で後者を確認する必要があります。 |
| **中** | [TouchTester.swift 688行](../TouchTest/TouchTester.swift#L688) | `@MainActor` クラスの `nonisolated` メソッドでデリゲート要件を満たす形は妥当です。別途、Taskが `MCSession`、`MCPeerID`、ブラウザー／広告オブジェクト、非 `@Sendable` の `invitationHandler`、NIのセッションやトークンを捕捉しています。NIで配列をタプルに変換しても、要素にトークンが残ります。`delegateQueue = .main` は配送キューの指定です。Swift 5で即コンパイルエラーと断定できる箇所ではなく、Xcode 16の小バージョン、SDKの宣言、Strict Concurrency Checking、警告のエラー化をそろえて診断を確認してください。NIはメインキュー配送を前提に同期的にMain Actorへ入る形、MPCは渡す値と招待応答の所有範囲を絞る形を検討できます。 [Swiftの並行処理移行ガイド](https://www.swift.org/migration/documentation/swift-6-concurrency-migration-guide/dataracesafety/) |
| **中** | [TouchTester.swift 108行](../TouchTest/TouchTester.swift#L108)、[TouchTestApp.swift 6行](../TouchTest/TouchTestApp.swift#L6) | `NSObject.init()` のオーバーライドで `@Published` の初期値を設定する箇所は、初回ビルドで診断を確認してください。Swift 6.0には `NSObject.init()` の隔離チェックに関する例外処理があり、一般の非隔離メソッドのオーバーライドと同じ根拠でエラーとは判定できません。SwiftUI側の `App`・`View` もXcode 16 SDKではMain Actor隔離を継承するため、`@StateObject` やビューの補助メソッドを一律に隔離違反と見る根拠はありません。 [Swift Forumsのコンパイラ変更記録](https://forums.swift.org/t/unexpected-error-with-implementing-init-in-a-subclass/73776)、[AppleのApp宣言](https://developer.apple.com/documentation/swiftui/app)、[AppleのView宣言](https://developer.apple.com/documentation/swiftui/view) |
| **中** | [TouchTester.swift 374行](../TouchTest/TouchTester.swift#L374) | 待ち時間は最初の `heldAt` からではなく、候補を見つけた `tick()` から始まります。さらに締切後の最初の `tick()` までに達成した相手も入ります。待ち時間0でも、その周期で複数台が達成すればルールで選ぶため、「最初の相手ですぐ決める」というREADMEと一致しません。 |
| **中** | [TouchTester.swift 441行](../TouchTest/TouchTester.swift#L441) | ロック解除は保持情報を消すだけです。Cがしきい値内に居続けると、A–Bが離れた直後のサンプルでCの保持が始まり、A–Bが再接触する前にCを選べます。T5-7で「2回目もA–B」を期待するなら、次の判定には一度離れたことを要求するなど、再判定条件をコードと試験でそろえる必要があります。 |
| **中** | [TouchTester.swift 646行](../TouchTest/TouchTester.swift#L646) | 停止→開始で端末キーが変わってもログは残り、CSVは全行に**書き出し時点**のキーを付けます。T4の復旧で再起動操作を挟むと、過去の判定の送信元を誤って集計できます。行を記録した時点のキーを保持する必要があります。 |
| **低** | [TouchTester.swift 150行](../TouchTest/TouchTester.swift#L150) | `try? await Task.sleep` はキャンセルを握りつぶすため、停止後にも古い周期Taskが1回 `tick()` し得ます。すぐ再開すると新しい試行に触れるので、キャンセル時はその場でループを終了させる方が確実です。 |

指定された **`Slider`、`onChange`、タプル型プロパティ**には、静的確認でコンパイルエラーは見当たりません。`Slider` の `onEditingChanged` は `Bool` を受け取り、引数1個の `onChange(of:perform:)` はiOS 16で使えます。後者はiOS 17 SDK以降で非推奨の診断対象です。`myLastJudge` と `remoteJudges` のラベル付きタプルは有効で、代入と `.target`／`.time` の参照も整合しています。 [AppleのSlider API](https://developer.apple.com/documentation/swiftui/slider/init(value:in:step:oneditingchanged:))、[AppleのonChange API](https://developer.apple.com/documentation/swiftui/view/onchange(of:perform:))

## 3. README・テストシートの誤りと不足

**README**

- [設定表](../README.md#L127)の「判定はしきい値以下の値が実際に届いた時点でだけ」は、現状では**保持達成**の説明です。最終判定は周期処理で行われます。切断後の再招待も、招待側で相手が発見済みなどの条件を満たした場合に試みます。
- [ビルド要件](../README.md#L11)には、使うXcode 16.x、対応macOS、接続する実機のOSを確認する手順が必要です。iOS 16.0はアプリの最低対象バージョンです。アプリ内の「iPhone 11以降が必要」も、16eなどを含む表現なので「UWBの精密距離計測に対応したiPhoneが必要」にそろえると正確です。 [AppleのXcode要件](https://developer.apple.com/xcode/system-requirements/)、[AppleのUWB対応表](https://support.apple.com/en-us/109512)
- [Info.plistの手順](../README.md#L69)には、生成された `.app` に3キーが入ったことの確認を加えてください。AppleのTN3179はMPC用に `_nitouchtest._tcp` を指定し、NIのサンプル文書は `.tcp` と `.udp` の両方を例示しています。どの案内に従って記載しているかを手順表とコードコメントで統一できます。Personal Teamの3台と7日についてもApple公式情報で確認できました。 [Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)、[AppleのNIサンプル](https://developer.apple.com/documentation/nearbyinteraction/discovering-peers-with-multipeer-connectivity)、[Personal Teamの制限](https://developer.apple.com/help/account/basics/about-your-developer-account/)

**テストシート**

- [共通手順](../test-sheet.md#L13)で、全台のロック解除と保持バーが空になったことを確認してから試行マークを押してください。マークは表示を消しますが、ロック・保持・直前の相互判定情報は初期化しません。CSVの範囲は同一端末の当該マークから次のマークの直前までと定義すると、後続試行の混入を防げます。
- [T2〜T3](../test-sheet.md#L49)では、`判定/5` が片側か両側かを定義し、ケース・接触姿勢ごとに端末別の結果を残してください。`近い開始→判定` は検出開始後の時間なので、物理的な接触からの遅延には共通映像などで接触時点も記録します。最終保持時間で再試験する範囲は、現在の(a)(c)(e)に(b)(d)も含める必要があります。
- [T4](../test-sheet.md#L81)では、保持時間を固定するかT3の値から相対時刻を計算してください。0.9秒が「保持の直前」になるのは保持1.0秒付近の場合です。「途切れ復帰」は有効値が戻り、前回から**0.3秒超**のときだけ記録されます。復帰なし、猶予直前・直後、離れた距離で復帰したケースを別に記録し、「判定が取り消されず」は保持の解除・判定漏れ・発行済み判定の二重発行のどれを指すか明確にしてください。
- [T5](../test-sheet.md#L118)では、T5-3・4でAのCSVにBとCが**両方とも候補として**載ったことを確認してください。最終しきい値が0.15 m未満なら、T5-4の約15 cmではBが候補にならない場合があります。また、片方が期待どおりで他方が別の相手を選ぶと「片」と「誤」が重なります。BやCを含めて各端末が選んだ相手を記録し、期待が「判定なし」の場合も正誤を決められる集計規則が必要です。

## 総合判断

**初回ビルドを依頼する目的なら、Mac担当に渡してよいです。測定結果から設定を決める段階への引き渡しは保留です。** 保持バーの型不整合を修正し、Xcode 16.x・Swift 5・Deployment Target 16.0でビルドを通したうえで、2台で「保持達成後に距離が欠けても確定しない」「離したあと再判定できる」「切断後に距離が戻る」を確認してください。その後、3台で両候補の成立とT5-7の再接触を確認できれば、テストシートを使った設定比較に進めます。

隠し文字・AI向け命令の検査結果は **異常なし（検査範囲内）** です。6ファイルの原文を対象とし、Markdown表示との照合は未実施です。
