# App Store に出すまでに残っていること

Capsulets（`CapsuletsLite`）を App Store（途中で TestFlight）に出すための残りの作業と、だれがやるか（**本人** = 持ち主が Apple のアカウントや画面で行う / **コード** = このリポジトリの変更）。
2026-12-01 時点で Apple の文書を見て書いた。Apple の文書で確かめられなかったことは「未確認」、個人の見立ては「（意見）」と書いてある。

キーボード（Kanaria）と足あと（Wherebook）の App Store の準備は、それぞれのリポジトリ（[nasa9084/kanaria](https://github.com/nasa9084/kanaria)、[nasa9084/wherebook](https://github.com/nasa9084/wherebook)）に移した。

## ターゲット

| ターゲット | 中身 | 許可・拡張機能 | 配布 |
| --- | --- | --- | --- |
| `Capsulets` | 小さな道具をまとめたアプリ（今はごはんくじとクリップ帳。1 つだけならタブは出さない） | App Group（ごはんくじのデータの保存先）・URL スキーム | SideStore で配り続ける（`build.yml`） |
| `CapsuletsLite` | 同じ中身の App Store 向け | なし | TestFlight（`testflight.yml`）。App Store に出すかは未定 |

- 新しい道具は `Sources/App/Capsulet.swift` の `CapsuletRegistry`（`CAPSULETS_LITE` の側）と `project.yml` の `CapsuletsLite` のソースに足す
- 名前と Bundle ID: `CapsuletsLite` は `tech.web-apps.capsulets`（`project.yml` の先頭の `CAPSULETS_LITE_BUNDLE_ID`）、名前は Capsulets。SideStore で配る `Capsulets` 本体の `com.nasa9084.capsulets` とは別の ID。Bundle ID は公開後に変えられない。App Store の名前は 30 文字まで（[App Review Guidelines 2.3.7](https://developer.apple.com/app-store/review/guidelines/)）で、ほかのアプリと重ねられない

### 道具をまとめたアプリか、1 つだけのアプリか（審査）

- 1 つの機能だけの小さなアプリでも禁止ではないが、「特に役に立たない・アプリらしくない」ものは通らないことがある（[4.2 Minimum Functionality](https://developer.apple.com/app-store/review/guidelines/)）。くじ引き・占い・簡単なタイマーのような、すでにたくさんある種類は「意味のある違い」がないと受け付けないと書かれている（4.3(b)）
- （意見）ごはんくじ単体は、4.2・4.3(b) で止められる心配がいちばん大きい。お店のリンク・プリセットなどの独自の部分を説明文とスクリーンショットで見せる必要がある。道具を足してまとめたアプリにした方が「十分に役に立つ」と言いやすい
- まとめたアプリを禁じる規定は見当たらない。禁じられているのは、リンクやほかのアプリを並べただけのもの（4.2.2、3.2.2(i)）。どの道具も作りかけでないこと（2.1）
- 同じアプリを Bundle ID を変えて何本も出すのは禁止（4.3(a)）。`Capsulets`（SideStore 版）は App Store には出さない

## やること

| やること | だれ | 状態 |
| --- | --- | --- |
| `tech.web-apps.capsulets` の App ID と App Store Connect のアプリを作る | 本人 | 未（下の「TestFlight へ送る」の手順 1・2） |
| CI での署名と TestFlight への送信 | 本人（下の手順）＋コード | コードは済（`testflight.yml`）。API キーと Environment `testflight` は済（2026-12-04） |
| プライバシーマニフェスト（`Apps/CapsuletsLite/PrivacyInfo.xcprivacy`） | コード | 済（下の「プライバシー」） |
| App Store Connect の「App のプライバシー」の回答 | 本人 | 未（「データの収集なし」で答えられる見込み） |
| プライバシーポリシーの URL（App Store Connect とアプリの中の両方に必要） | 本人（ページ）＋コード（アプリの中のリンク） | 未 |
| 輸出規制（暗号） | コード（済）＋本人が確認 | `ITSAppUsesNonExemptEncryption = NO` を付けた |
| スクリーンショット・説明文・キーワード・カテゴリ・サポート URL・年齢区分 | 本人 | 未 |
| アイコン（今は仮のもの） | 本人が決め、コードで差し替え | 未 |

### TestFlight へ送る（Mac なし・CI だけで）

`CapsuletsLite` だけ。`Capsulets` の未署名＋ad-hoc の IPA と SideStore の `source.json`（`build.yml`）は**そのまま**。

しくみ（コードは済）:

- `.github/workflows/testflight.yml`。Actions の画面から手で動かすときだけ動く（`workflow_dispatch`。PR・push では動かない）。main 以外を選んで動かしても、ジョブは飛ばされる
- 秘密の値は GitHub の Environment `testflight` に置き、見えるのはこのワークフローの `upload` ジョブだけ。`build.yml` のジョブ（PR で外のコードが動く）には渡らない。API キーは署名と送信のステップの中だけでファイルにし、終わったら消す
- 秘密の値かチーム ID が無いときは、何もせずに（エラーにせずに）終わる
- 署名: `xcodebuild archive` は署名しない（`CODE_SIGNING_ALLOWED=NO`。API キーも渡さない）。署名するのは `-exportArchive` だけで、`-allowProvisioningUpdates -authenticationKeyPath/-authenticationKeyID/-authenticationKeyIssuerID` を付けた自動署名（method `app-store-connect`）。配布用の証明書は Apple 側のクラウド証明書（[Cloud-managed certificates](https://developer.apple.com/help/account/create-certificates/cloud-managed-certificates/)）で、秘密鍵は CI に来ない。プロファイルは xcodebuild が作る。書き出しの `destination` を `upload` にして、そのまま App Store Connect に送る
  - archive で署名すると「Apple Development」の証明書が要り、毎回まっさらな CI のマシンには秘密鍵が無いので、xcodebuild が実行のたびに開発用の証明書を API で作り、上限に達して失敗した（2026-12）
  - 書き出しは archive の署名に入っている entitlements しか引き継がない。そのため archive のあと、各バンドルをそのターゲットの entitlements で ad-hoc 署名（証明書なし）してから書き出す（`CapsuletsLite` には entitlements がないので、署名するだけ）
- 版は `1.0`、ビルド番号はこのワークフローの実行番号（`github.run_number`。送るたびに増える）
- チーム ID は `project.yml` の先頭の `APP_STORE_TEAM_ID`（`DEVELOPMENT_TEAM` に入る）。秘密ではないのでリポジトリに書く
- API キーは Admin の役割のチームキー（App Manager ではクラウド証明書を使えない見込み。[Forums 698117](https://developer.apple.com/forums/thread/698117)）

本人の手順（この順で。鍵の中身はチャットや PR に書かない）:

1. [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list) → Identifiers → App IDs を 1 つ登録（Explicit）: `tech.web-apps.capsulets`（Capabilities は何もオンにしない）
2. [App Store Connect](https://appstoreconnect.apple.com/) → アプリ → ＋ → 新規 App。プラットフォーム iOS、言語は日本語、Bundle ID は `tech.web-apps.capsulets`、SKU は自由（例 `capsulets`）。名前は App Store に出す名前（ほかのアプリと重ねられない）。API には App レコードを作る口がないので手で作る（[Apps](https://developer.apple.com/documentation/appstoreconnectapi/apps)）
3. API キーと GitHub の Environment `testflight`（`main` だけ、secrets `ASC_KEY_ID`・`ASC_ISSUER_ID`・`ASC_KEY_P8`）は作ってある（2026-12-04）。作り直すときは、チームキーを Admin で作り、.p8 の中身すべてを `ASC_KEY_P8` に入れる
4. Actions → 「Upload to TestFlight (CapsuletsLite)」→ Run workflow（main）
5. 送ったビルドは App Store Connect の TestFlight に出る（処理に十数分かかる）。内部テスターに自分を足せば、TestFlight アプリから入れられる

うまくいかないとき:

- 「cloud-managed distribution certificates」の権限エラー: キーの役割が Admin か確かめる。Admin でも出るときは、Apple 側の権限の更新が要った例がある（[Forums 810658](https://developer.apple.com/forums/thread/810658)）
- 「No profiles for ...」: 手順 1 の App ID、チーム ID が合っているかを確かめる
- 「maximum number of certificates」: 以前の archive が作った開発用の証明書（Certificates の一覧で「Created via API」の Apple Development）がたまっている。使っていないものを Revoke する
- 「No suitable application records were found」: 手順 2 のアプリが無いか、Bundle ID が違う
- Xcode: 2026-04-28 から、App Store Connect に送るアプリは Xcode 26 以降・iOS 26 SDK 以降でのビルドが必要（[Upcoming requirements](https://developer.apple.com/news/upcoming-requirements/?id=04282026a)）。いまの CI は入っている最新の Xcode（27）を使うので満たす

### プライバシー

- プライバシーマニフェスト: `Apps/CapsuletsLite/PrivacyInfo.xcprivacy`。「追跡なし・収集なし」。理由が要る API は UserDefaults だけ（アプリだけで読む `CA92.1`）
- 「App のプライバシー」の回答（**本人**）: 「収集」は端末の外に送ってアクセスできる状態にすることで、端末の中だけで扱うデータは「収集」に当たらない（[App privacy details](https://developer.apple.com/support/app-privacy-on-the-app-store)）。通信するコードがなく、データは端末の中だけなので「データの収集なし」で答えられる見込み

## Capsulets（道具のまとめ）

- `CapsuletsLite` には位置情報・拡張機能・App Group がなく、許可を求めるものはない
- 旧アプリ「ごはんくじ」からの移行（`capsulets://import/...`）は `CapsuletsLite` には入れていない（URL スキームなし）。ごはんくじのデータは書き出し・読み込みで移す（候補の見出しの「…」→ データを書き出す / 読み込む。置き換え）
- 審査の見立ては上の「道具をまとめたアプリか、1 つだけのアプリか」

## 実機・有料アカウントでしか確かめられないこと

- 書き出したファイルを別のアプリで読み込めること（「ファイル」・Google Drive 経由）
- CI からの署名と TestFlight への送信
