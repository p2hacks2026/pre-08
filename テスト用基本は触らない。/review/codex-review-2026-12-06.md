# Codex レビュー（2026-12-06）

実行: `codex exec --sandbox read-only --skip-git-repo-check --ephemeral "<prompt>"`（touch-test フォルダで実行、終了コード 0）。以下は Codex の最終回答の全文（ファイル読み取りなどの途中ログは除く）。

---

**隠し文字・AI向け命令の検査結果 — 異常なし（検査範囲内）。** Swift 3ファイルとMarkdown 2ファイルの原文を確認しました。AIの回答や動作を変えようとする命令、隠し表示に使われるHTMLコメントや記述、不可視制御文字は検査範囲で見つかりませんでした。Markdownのレンダリング結果との突き合わせは未実施です。

**総合判断は、現状のまま検証用アプリとして渡すのは見送りです。** Mac担当に初回ビルドと修正のためのレビュー素材として共有することはできます。しきい値などを決める実機試験は、ビルド、再接続、計測欠損中の判定を修正・確認してから始めるのが妥当です。以下はソースとApple公式資料による静的レビューで、Xcodeでのビルドと実機動作は未確認です。

## 1. Xcode 16 / iOS 16 のコンパイル

| 重要度 | 箇所 | 指摘 |
|---|---|---|
| 高 | `TouchTester.swift` 1–4、44–59行 | `ObservableObject` と `@Published` を使うファイルに `import Combine` がありません。明示的に追加してください。`ContentView.swift` の `import SwiftUI` は別ファイルです。 |
| 高 | 同 97–152、245–303行 | `start()`、`stop()`、`tick()` にMain Actorの宣言がなく、`UIApplication.shared.isIdleTimerDisabled` やUIKitの触覚フィードバックを呼びます。Xcode 16のSDKとSwift言語モードの組み合わせで、actor隔離の診断が出る箇所です。UI・判定状態の所有を `@MainActor` にそろえ、タイマーとdelegateからの入口を明示してください。 [Apple UIKit](https://developer.apple.com/documentation/uikit/uifeedbackgenerator) |
| 高 | 同 123–126、402–507、515–570行 | Swift 6では、`@Sendable` な `Timer` クロージャーが非Sendableな `self` を捕捉する箇所と、MPCのdelegate引数や `invitationHandler` をメインキューに渡す箇所を要確認です。クラス全体に `@MainActor` を付ける場合は、非隔離のdelegate要件との適合も確認してください。NIの `delegateQueue = .main` は実行キューの指定なので、コンパイラにはactor隔離を別途示す必要があります。 [Timerのシグネチャ](https://developer.apple.com/documentation/foundation/timer/init%28timeinterval%3Arepeats%3Ablock%3A%29?changes=__1) · [Xcode 16リリースノート](https://developer.apple.com/documentation/xcode-release-notes/xcode-16-release-notes) |
| 低 | 同 62、167–197、453–457、515–553行 | `deviceCapabilities.supportsPreciseDistanceMeasurement`、`NINearbyPeerConfiguration(peerToken:)`、`distance` の `Float?` 扱い、主要なMPC・NI delegateの名前と引数ラベルに、静的レビューで明白な誤りは見つかりませんでした。 [NIの対応機能](https://developer.apple.com/videos/play/wwdc2022/10008/) · [NIのAPI一覧](https://developer.apple.com/documentation/nearbyinteraction/) |

## 2. MPCとNearby Interaction

相手ごとに `NISession` を持ち、相互に発見トークンを渡す構成はAppleの案内に沿っています。修正が必要なのは、接続やセッションが途中で変わったときの扱いです。 [MPCによるピア検出とトークン交換](https://developer.apple.com/documentation/nearbyinteraction/discovering-peers-with-multipeer-connectivity) · [NISession](https://developer.apple.com/documentation/nearbyinteraction/nisession)

| 重要度 | 箇所 | 指摘 |
|---|---|---|
| 高 | `TouchTester.swift` 101–106、406–419、463–475行 | 相手を `displayName` で識別するため、BとCに同じ名前を付けると、A側で別端末のセッション・トークン・計測状態が同じキーに入ります。`MCPeerID` または交換した端末IDをキーにし、名前は表示用にしてください。また `prefix(20)` は20文字で、`MCPeerID` の上限はUTF-8で63バイトです。絵文字などを含む名前で初期化時に例外が起き得ます。 [MCPeerID](https://developer.apple.com/documentation/multipeerconnectivity/mcpeerid) |
| 高 | 同 180–199、315–323、417–440、552–568行 | トークン送信に失敗しても「トークン送信」が記録され、再送や応答確認がありません。MPC切断時にはNIセッションと相手トークンが残り、NI無効化時には手元の旧トークンで即 `run` します。相手のNIセッションが生きている場合はそのトークンを再利用できますが、相手も再起動・再作成した場合は古い構成です。接続とNIセッションの世代を管理し、双方が現行セッションのトークンを交換できたことを確認できるようにしてください。切断後も既存NIを継続する仕様なら、復旧待ちと区別して記録が必要です。 [セッションの開始と維持](https://developer.apple.com/documentation/nearbyinteraction/initiating-and-maintaining-a-session) |
| 高 | 同 524–568行 | `.peerEnded` では距離を消すだけで、古い相手トークンを保持します。`.timeout` では同じセッション・同じ構成で `run` するだけなので、一時的な圏外から戻る場合と、相手終了・長時間の中断でそのトークンが失効した場合を扱い分けられません。短いsuspendの終了時に有効な構成で `run` する経路は妥当です。長い中断や相手終了後はfresh tokenの交換まで含めて復旧させ、権限拒否や非対応は自動再試行から外してください。今の再作成回数は復旧成功後も累積します。 [timeout](https://developer.apple.com/documentation/nearbyinteraction/ninearbyobject/removalreason/timeout) · [peerEnded](https://developer.apple.com/documentation/nearbyinteraction/ninearbyobject/removalreason/peerended) · [suspend終了](https://developer.apple.com/documentation/nearbyinteraction/nisessiondelegate/sessionsuspensionended%28_%3A%29) |
| 中 | 同 403–440、463–507、516–533行 | 招待は発見時の一度に依存し、招待失敗・切断後の再招待や招待中の重複抑止がありません。`didUpdate` もトークン不一致時に先頭要素を採用し、`didRemove` は対象トークンを検証しません。停止・再開をまたぐ遅延コールバックも含め、現行の接続・セッション・トークンに一致したイベントだけで状態を変えるようにしてください。MPCをメインキューへ戻し、NIのdelegateもメインキューに設定する方針は妥当です。 |

## 3. タッチ判定

| 重要度 | 箇所 | 指摘 |
|---|---|---|
| 高 | `TouchTester.swift` 203–274、524–559行 | **最後の近距離サンプルのあと、距離が `nil` のまま保持時間に達しても判定します。** 例えば保持1.0秒、猶予0.5秒で、開始0.8秒後を最後に距離が取れなくなると、1.0秒付近でその相手が候補になります。suspend・無効化でも保持情報が残ります。欠損中に保持を加算するか、復帰まで判定を保留するか、有効な近距離値で判定を確定するかを明文化してください。 |
| 高 | 同 209–258行 | 猶予切れの検査がタイマーにしかありません。前回の近距離値から猶予を超えた直後に次の近距離値が届き、その間にタイマーが走らなければ、`lastNear` が先に上書きされて古い保持を引き継ぎます。逆に、正常な更新間隔が猶予を超えるだけで保持が切れます。受信時にも上書き前の時刻で欠損を判定し、表示・CSV用の `Date` と保持・猶予用の単調時計を分けてください。 |
| 高 | 同 262–309行 | **2つの選択ルールを比較できるのは、同じタイマー周期で複数台が保持条件を満たした場合に限られます。** CがBの0.5秒後に近づくと、通常はBが先に確定してロックされ、Cの方が近くても比較されません。競合を比較したいなら、最初の候補が保持を満たしてから待つ時間と、それによる判定遅延を仕様に入れてください。現状では同値時の決定規則もなく、各端末の選択は独立です。`A→B` の通知を受けても、相互に選んだペアは確定されません。 |
| 中 | 同 47–50、218–227、262–269行 | しきい値を1サンプルでも超えると保持は即リセットされ、逆に全台が計測欠損で猶予切れになると「全員が離れた」としてロックが解除されます。端末を付けたまま計測が復帰すると再判定し得ます。一方、Cが近いままだとA–Bが離れて再接触してもロックが続きます。解除に距離・時間の条件を設けるか、解除対象を全台にするか確定ペアにするかを決めてください。設定の試行中変更も、保持状態に反映するタイミングを固定してください。 |

## 4. READMEの手順

| 重要度 | 箇所 | 指摘 |
|---|---|---|
| 高 | `README.md` 36–61、94–102行 | 配布物に `.xcodeproj` がないため、新規作成手順は必要です。**配布元と別の場所にプロジェクトを作る**と明記し、テンプレート側の2ファイルを削除してからSwift 3ファイルを対象ターゲットに入れ、`@main` が1つであることを確認する手順にしてください。Swift言語モードも最初に指定し、Swift 5への切り替えだけでactor隔離の問題が解消すると見込まない方がよいです。 [Xcode 16のSwift言語モード](https://developer.apple.com/documentation/xcode-release-notes/xcode-16-release-notes) |
| 中 | 同 63–78行 | `NSNearbyInteractionUsageDescription` と `NSLocalNetworkUsageDescription` はString、`NSBonjourServices` は文字列配列で合っています。AppleがMPCに指定しているサービス宣言は `_nitouchtest._tcp` です。`_udp` も必須という説明は修正し、生成された**アプリターゲットの**Info.plistに設定が反映されることを確認してください。 [Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy?changes=_9_5&language=objc) · [NIの使用目的キー](https://developer.apple.com/documentation/BundleResources/Information-Property-List/NSNearbyInteractionUsageDescription) |
| 中 | 同 80–102行 | `Signing & Capabilities` で **Automatically manage signing** をオンにし、Personal Teamと一意のBundle IDを確認する手順が不足しています。Developer Modeは再起動後に「オンにする」を承認してパスコードを入力するところまで必要です。無料アカウントでの実機検証と7日後の再ビルド・再インストールの説明は妥当です。登録上限は3台なので、3台試験の前に既存登録を含めて確認してください。 [実機署名](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices) · [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device/) · [Personal Teamの制限](https://developer.apple.com/help/account/basics/about-your-developer-account/) |
| 中 | 同 11–16、101–102行 | 「iPhone 11以降、SEを除く」ではiPhone 16eなどを拾ってしまいます。UWB対応機種を用意し、アプリの `supportsPreciseDistanceMeasurement` でも確認してください。最低対象OS、Mac側のXcode要件、接続する実機の対応条件もそれぞれ記載してください。 [AppleのUWB対応機種](https://support.apple.com/en-md/guide/iphone/iph771fd0aad/ios) · [Xcodeのシステム要件](https://developer.apple.com/jp/xcode/system-requirements/) |

## 5. テストシートに追加する試験

| 重要度 | 決めたいこと | 不足している試験 |
|---|---|---|
| 高 | **しきい値**（T1–T3） | T2の非接触条件は主に30〜50cmで、接触と最も混同しやすい近接を評価できません。接触寸前、ケース付き、辺・角の接触、手で持ったままの静止とすれ違いを別々に反復し、端末・持ち方も入れ替えてください。各条件で両端末の検出率・誤判定率・接触からの遅延を記録し、T3で保持時間を変えた場合は最終設定でT2を再実施してください。 |
| 高 | **途切れの扱い**（T4） | 猶予の直前・直後、保持の成立直前、判定後にそれぞれ欠損を入れ、**付けたまま復帰／欠損中に実際に離す／離れた値が戻る**を比較してください。`nil` 通知、通知自体の停止、suspend、切断・再接続も分けます。現在の「途切れ復帰」は0.3秒超の有効値間隔しか記録せず、復帰しない試行も測れません。「近い解除」は発行済み判定の取り消しではないため、欠損中の誤判定、復帰後の判定漏れ、ロック解除後の二重判定を別々に数えてください。 |
| 高 | **複数台の選び方**（T5） | 両ルールで同じ条件を反復し、**先に近づいたBと、保持成立時に最も近いCが異なり、両方が候補になるケース**を作ってください。等距離に近い場合、片方だけ値が欠ける場合、Cが残ったままA–Bが再接触する場合も必要です。期待するペアまたは判定保留を試行前に決め、正しい相互選択・片側のみ・誤相手・未判定を記録してください。単純な一致回数では、双方が意図と異なる相手を選んだケースを評価できません。 |
| 中 | **試行の再現性**（共通手順） | 各試行前に全端末のロック解除を確認し、同じ試行IDと設定を記録してください。「最新の判定」は前試行の結果を表示し得るため、集計は試行マーク以降に発生したCSVの判定行を使います。`elapsed_s` は端末ごとの開始時刻基準なので、端末間の遅延比較には共通の開始合図や映像を使ってください。 |

**引き渡しの条件**は、Xcode 16でiOS 16を最低対象にしたビルドが通り、2台で計測開始・切断後の復旧・欠損時の判定を確認でき、3台で各端末の2相手分の計測と複数候補の比較ができることです。隠し文字・AI向け命令の検査結果は**異常なし（検査範囲内）**で、Markdownの表示照合は未実施です。
