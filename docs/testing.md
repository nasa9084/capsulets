# テスト

Mac がないので、テストは GitHub Actions（`.github/workflows/test.yml`）の上だけで動かす。

キーボードと足あとのテストは、アプリと一緒に [nasa9084/kanaria](https://github.com/nasa9084/kanaria) と [nasa9084/wherebook](https://github.com/nasa9084/wherebook) に移した。

## テストの種類

| ターゲット | 中身 | 載せるアプリ |
| --- | --- | --- |
| `AppUnitTests` | アプリ本体のロジック（ごはんくじ・クリップ帳のデータ、データの引き継ぎのファイル、App Group の ID） | `AppTestHost` |
| `AppUITests` | アプリ本体の画面（ごはんくじ、クリップ帳、データの引き継ぎの入口） | `AppTestHost` |
| `CapsuletsLiteUITests` | CapsuletsLite が起動して、ごはんくじの画面とタブ（ごはんくじ・クリップ帳）が出る | `CapsuletsLite`（配布するものと同じターゲット） |

- `AppTestHost` は、アプリ本体の画面をテスト用のアプリに置いたもの。テスト用で、配布する IPA には入らない。`AppUnitTests`・`AppUITests` は `Tests` スキームで動かす
- `AppTestHost` は Capsulets と同じ設定（App Group あり、`CAPSULETS_LITE` なし）でビルドする。
  `CapsuletsLite` だけで使う `CAPSULETS_LITE` / `NO_APP_GROUP` のコードは、`CapsuletsLite` そのものを起動するテスト（`standalone-ui`）でだけ動く
- `CapsuletsLiteUITests` は、起動するアプリをテストのターゲット（`project.yml` の dependencies）で決める（`XCUIApplication()`）。
  Bundle ID はテストに書かないので、`project.yml` の先頭で ID を変えてもテストは直さなくてよい
- `CapsuletsLiteUITests` は、PR で使う `Tests` スキームとは別のスキーム（`StandaloneTests`）でビルドする

## ビルドの確認（`.github/workflows/build.yml`）

テストとは別に、`build.yml` も PR のたびに動く（main への push のときだけ配布まで進む）。

- `build` ジョブ: Capsulets の IPA を作り、続けて `CapsuletsLite`（スキーム `StandaloneApps`）をビルドする。`CapsuletsLite` はここでは配布しない
- そのあと、Info.plist などを確かめる（`CapsuletsLite` に PrivacyInfo.xcprivacy があること、位置情報の許可・裏での実行・拡張機能がどちらのアプリにもないこと、など）。違っていればジョブが失敗する
- `publish` ジョブ（リリースへの書き込み）は main への push のときだけ動く
- テストのワークフローとは何も共有しない（キャッシュも成果物も渡さない）

## いつ何が動くか

| いつ | スイート |
| --- | --- |
| PR と main への push | `unit smoke` |
| 毎晩 2:23（日本時間） | `all`（スイートごとに別のジョブ） |
| 手動 | 選んだもの |

- スイート
  - `unit`: `AppUnitTests`
  - `smoke`: UI テストのうち `AppSmokeUITests`（ごはんくじの基本だけ）
  - `app-ui`: アプリ本体の UI テストすべて。`ui` も同じ
  - `standalone-ui`: CapsuletsLite の起動の確かめ。毎晩と手動だけで動く
  - `all` は `unit`・`app-ui`・`standalone-ui`
- 時間は Actions の実行の Summary にも出る
- シミュレータの起動はマシンを使い切るので、ビルドが終わってから起動する（同時に起動すると、かえって全体が遅くなった）
- ユニットテストと UI テストの各スイートは、別々の `xcodebuild test-without-building` で動かす（ビルドは 1 回だけ）
- `app-ui` は、さらにテストのクラスごとに別の `xcodebuild` で動かし、失敗したクラスだけもう 1 回動かす。
  シミュレータが固まってテストが時間切れになると、xcodebuild はその回の残りのテストを動かさずに終わる（再試行もされない）ため
- UI テストは、失敗したものだけもう 1 回動かす（シミュレータがまれにアプリを起動できないため）。2 回とも失敗したら失敗になる。もう 1 回で通ったテストはログの `Test Case ... failed` で分かる
- 毎晩の実行が失敗すると、Actions に失敗した実行として残る
- リポジトリの変数 `UI_TESTS_ON_PUSH` を `false` にすると、PR と push では `smoke` も止まり `unit` だけになる
- 失敗したときは、実行の Artifacts の `test-results` に `.xcresult` が入っている

## 手で動かす

Actions → Test → Run workflow で、ブランチと「動かすスイート」（空白区切り、例: `app-ui`）を入れる。

```sh
gh workflow run test.yml --ref <ブランチ> -f suites="unit app-ui"
```

## テストの足し方

- ロジックで確かめられるものは、ユニットテスト（`Tests/AppUnitTests/`）に書く。速くて安定する
- 指の動き・画面の配置でしか確かめられないものだけ、UI テスト（`Tests/AppUITests/`）に書く
  - 起動時の状態は環境変数で渡す（`AppUITestCase.launch`。`CAPSULET` で出す capsulet を選ぶ。クリップ帳は `CLIPS_SEED` に JSON の配列（新しい順、`[{"text":"a","pinned":true}]`）を渡すと、起動時にクリップを入れる。ペーストボタンは UI テストでは押さない）
  - 決まった時間待つのではなく、表示が変わるのを待つ（`waitForExistence` など）
- 新しいテストのクラスは、既存のスイートに自動で入る（`unit` はターゲットごと、UI はターゲットごと）。PR で毎回動かしたいものだけ `AppSmokeUITests` に入れる。smoke は数を増やさない
- 新しいファイルは `project.yml` のフォルダに置けば、そのターゲットに入る
