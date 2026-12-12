# 次期機能の実装計画（2026-12-09 修正案）

実装対象は、ホスト募集、未来大学向け質問掲示板、ホームのアプリ内通知。現行の対戦と端末内保存を利用する。企画・受け入れ条件は [企画書の改訂案](planning.md) と [要件定義書の改訂案](requirements.md) を参照。

1. **保存と同期の共通部分**。固定ID、作成者ID、更新番号を使い、端末内保存と再送キューを用意する。同期処理は画面から分離し、今は端末間通信、将来はサーバーを接続できるようにする。更新の再受信、競合・削除の反映、作成者の認証と権限検証を確認する。未共有・共有済み・失敗は項目ごとに画面に渡す。
2. **ホスト募集と質問掲示板**。フロントはモックで先行する。募集は `services.hostBoard.posts`、`createPost(_:)`、`requestJoin(postID:)`、`approveJoin(requestID:)`、`declineJoin(requestID:)`、`startGame(postID:)` を接続候補とする。開始ボタンはバックが返す `canStart` で制御する。質問は `services.questionBoard.search(query:filter:)`、`createQuestion(title:body:tags:)`、`replies(for:)`、`addReply(questionID:body:)`、`resolveQuestion(questionID:)` を接続候補とする。画面は `status`、`expiresAt`、`canReply` を使う。
3. **ホームの通知**。右上のベルを `services.notifications.unreadCount` に接続する。通知一覧は `items`、既読更新は `markRead(notificationID:)`、詳細への移動は `destination` を使う。通知は質問への回答・募集への参加希望・承認と見送りを対象にする。
4. **実機確認**。2台で投稿から相手の表示まで通し、再起動、オフライン保存と再接続、回答期限、解決済み、通知の既読と重複防止を試す。ホスト対戦では承認済みで接続中の人だけが開始できることを確認する。

掲載したAPI名は接続案。締切を168時間とし、締切後も投稿者は解決済みにできる。旧ビルドとの同期互換性、参加者の認証方法、保存件数・共有範囲は実装前にチームで確認する。
