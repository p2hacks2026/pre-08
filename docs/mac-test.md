# Macでのビルドとテストの手順

Windows では Swift のビルドとテストができないため、Mac 担当がこの手順で確かめる。回ごとに下に節を足していく。Swift や Xcode に慣れていなくても、書いてあるとおりに進めればよい。

## 1回目（GameEngine の最初のコード）

### 目的

GameEngine の1回目のコード（ブランチ `feature/game-engine`）が、Mac でビルドとテストを通るかを確かめる。

### 準備

- Xcode 16 を入れておく（App Store から）。一度起動して、追加の部品のインストールを終わらせておく
- リポジトリ `pre-08` を手元に用意しておく（まだなら GitHub Desktop で Clone する）
- テストするブランチ `feature/game-engine` に切り替える。次のどちらかで行う
  - GitHub Desktop: 「Fetch origin」を押す → 上の「Current Branch」で `feature/game-engine` を選ぶ
  - ターミナル:
    ```
    cd （pre-08 のフォルダ）
    git fetch origin
    git switch feature/game-engine
    ```

### 手順

1. ターミナルでリポジトリのフォルダに移動し、テストを動かす
   ```
   cd （pre-08 のフォルダ）
   swift test
   ```
   初回は部品の準備で数分かかることがある。
2. 最後に出る行を見る
   - `Executed N tests, with 0 failures` と出れば成功（N はテストの数）
   - `with 1 failure` などと 0 以外が出たら失敗。`error:` で始まる行が失敗したテストの内容
3. Xcode で `Akikomaru.xcodeproj` を開く。画面上の端末選択で iPhone のシミュレータ（例: iPhone 16）を選び、Cmd+B でビルドする。左上に「Build Succeeded」と出れば成功
4. 失敗したら、赤いエラーの全文をコピーして Discord か Issue に貼る。要約せず、そのまま貼る（ターミナルなら出力の全体、Xcode なら左の三角のマークのエラー一覧から）

### やってはいけないこと

- `ContentView.swift` と `Akikomaru.xcodeproj` を変えない
- `develop` と `main` に Push しない
- エラーを直そうとしてコードを書き換えない（エラーの全文を送るだけでよい）

### 結果

| 日付 | Mac と Xcode の版 | swift test の結果 | ビルドの結果 | エラー |
| --- | --- | --- | --- | --- |
|  |  |  |  |  |

## 変更履歴

| 日付 | 変更 | 理由 |
| --- | --- | --- |
| 2026-12-07 | 1回目の手順を作成 | GameEngine の最初のコードを Mac でビルド・テストするため |
