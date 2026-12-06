# Capsulets

自分用の小さなアプリ（capsulet）をひとつにまとめるためのiOSアプリ。今の capsulet は ごはんくじ と クリップ帳。

| capsulet | 内容 |
| --- | --- |
| ごはんくじ | 食事の候補を複数選んで、ボタンを押すとその中から1つ選ばれる |
| クリップ帳 | クリップボードの中身を、自分で「ペースト」ボタンを押したときだけ保存しておく（自動では見に行かない）。タップでコピー、固定、検索、スワイプで削除。固定していないものは新しい 200 件まで残す。ショートカットの「クリップ帳に保存」（テキストを渡す）と「最新のクリップを取得」からも使える。SideStore 版（Capsulets）は共有シートの「Capsulets」からも保存できる（共有拡張 `CapsuletsShare`。App Group を使うので CapsuletsLite にはない） |

capsulet が2つ以上あるので、画面下部のタブで切り替える（1つだけのときはタブを出さず、その画面だけを出す）。

GitHub Actionsで未署名のIPAをビルドし、SideStoreで無料Apple IDで署名してiPhoneにインストールする。

## 別のリポジトリに移したアプリ

以前ここにあったキーボードと足あとは、git の履歴ごと別のリポジトリに移した。

| アプリ | リポジトリ | 配布 |
| --- | --- | --- |
| Kanaria（カナリア）: 日本語入力キーボード | [nasa9084/kanaria](https://github.com/nasa9084/kanaria) | TestFlight / App Store |
| Wherebook（足あと）: 位置の記録 | [nasa9084/wherebook](https://github.com/nasa9084/wherebook) | TestFlight / App Store |

- このリポジトリの古いコミットや PR（#1〜#21）にはキーボードと足あとの変更が含まれる。移したあとの変更はそれぞれのリポジトリにある
- SideStore 版の Capsulets からは、キーボード（拡張機能）と足あとのタブがなくなった。データは移す前に各アプリの書き出し・読み込みで移す（キーボード → データの引き継ぎ、足あと → 設定 → バックアップ）

## 構成

- `project.yml` — XcodeGenの定義（Actions上で `.xcodeproj` を生成する。プロジェクトファイルはコミットしない）
- `Sources/App/` — タブの土台。`Capsulet.swift` の `CapsuletRegistry` に並べたものがタブになる
- `Sources/Capsulets/<名前>/` — 各 capsulet の画面（`Common/` はデータの書き出し・読み込みの共通部分）
- `Shared/` — データまわりのコード
  - `AppGroup.swift` — 保存先。capsulet ごとに `CapsuletStorage(prefix:)` でキーに接頭辞を付ける。SideStore 版は App Group `group.com.nasa9084.capsulets` に保存する
  - `Shared/<名前>/` — 各 capsulet のデータ
- `Apps/CapsuletsLite/` — App Store 向けの `CapsuletsLite` だけで使うファイル（プライバシーマニフェスト）
- `tools/draw_icon.py` — アイコン（`icon.png` と AppIcon）を生成する
- `.github/workflows/build.yml` — PR と mainへのpushでビルドし、mainのときだけ次を行う
  - `build-<番号>` リリースに `Capsulets.ipa` を添付
  - `source` リリースの `source.json`（SideStore用ソース）を最新ビルドで上書き
- `.github/workflows/test.yml` — テスト（`docs/testing.md`）
- `.github/workflows/testflight.yml` — `CapsuletsLite` を TestFlight へ送る（手で動かすときだけ）

## アプリ（ターゲット）

| ターゲット | Bundle ID | 配布 |
| --- | --- | --- |
| `Capsulets` | `com.nasa9084.capsulets`（App Group `group.com.nasa9084.capsulets`、URL スキーム `capsulets`） | SideStore（`build.yml`） |
| `CapsuletsLite` | `tech.web-apps.capsulets`（App Group なし） | TestFlight（`testflight.yml`）。App Store に出すかはまだ決めていない |

- 中身は同じソース。`CapsuletsLite` は `CAPSULETS_LITE`・`NO_APP_GROUP` を付けてビルドし、App Group と URL スキームを持たない
- Bundle ID とチーム ID は `project.yml` の先頭。App Store まわりで残っている作業は `docs/app-store-readiness.md`

## capsulet の足し方

1. `Sources/Capsulets/<名前>/` に画面を作る
2. `Sources/App/Capsulet.swift` の `CapsuletRegistry.all` に追加する（タブ名・SF Symbolsのアイコン・画面）。`CapsuletsLite` にも入れるなら、`CAPSULETS_LITE` の側の一覧と、`project.yml` の `CapsuletsLite` のソースにも足す
3. 保存するデータがあれば `CapsuletStorage(prefix: "<名前>")` を使う（`@AppStorage` を使うときもキーに `<名前>.` を付ける）
4. ウィジェットを作るなら、すべての capsulet で1つのウィジェット拡張機能にまとめる（App IDを増やさないため）。ごはんくじのウィジェットを入れていたときの構成は git の履歴にある

## 外からのデータ読み込み

`capsulets://import/<capsulet id>?data=<base64url の JSON>` を開くと、確認ダイアログのあとでその capsulet にデータを読み込む（`Capsulet` の `importer` で受け付ける。SideStore 版の `Capsulets` だけ）。

- 旧アプリ「ごはんくじ」（nasa9084/fortune-meal）のメニューの「Capsulets へ移行」がこれを使う

## インストール

1. リポジトリは**public**のままにする（SideStoreが認証なしでリリースからダウンロードするため）
2. SideStoreの Sources → ＋ で次のURLを追加し、「Capsulets」をインストール
   `https://github.com/nasa9084/capsulets/releases/download/source/source.json`

## 更新

- mainにpushするとビルド番号が上がる。SideStoreの「My Apps」を下に引っぱって更新するとアップデートが表示される（タップで更新）
- キーボードが入っていた版から更新すると、キーボード（拡張機能）は消え、設定 → 一般 → キーボード の一覧からもなくなる。ごはんくじのデータはそのまま残る

## 注意

- 無料Apple IDでは同時に有効なアプリが3つまで（SideStore自身を含む）。Capsulets は App ID を1つ使う（以前のキーボード拡張機能の App ID はもう使わない）
