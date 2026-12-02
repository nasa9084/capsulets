# キーボード拡張機能の注意

## キーボードの上端の帯では SwiftUI のジェスチャーが始まらない

本物のキーボード拡張機能では、キーボードの上端から約 17pt の帯に触れても、SwiftUI のジェスチャー（`Button`、`DragGesture` など）が始まらない。

- 拡張機能の画面（UIKit のビュー）にはタッチが届いていて、取り消されてもいない（2026-12 に調べた）。SwiftUI がそのタッチを受け取らない理由は分かっていない
- セーフエリアや背景の濃さとは関係ない（上のセーフエリアは 0、背景が 0.001 でも 0.02 でも同じ）
- テスト用アプリ（`KeyboardTestHost`、ふつうのアプリの中のキーボード）では起きないので、`KeyboardUITests` では見つからない

そのため、この帯に置く押せるものは、UIKit でタッチを受ける。

- 候補の欄: `Keyboard/CandidateStrip.swift`
- 候補の一覧の見出しの閉じるボタン: `Keyboard/TouchTarget.swift`（見た目は SwiftUI で描き、その上に重ねる透明な押せる範囲）

この帯に押せるものを足すときは、`TouchTarget` を重ねるか、UIKit で作る。`extension-e2e`（`KeyboardExtensionE2ETests`。本物の拡張機能を使うテスト、docs/testing.md）が、この帯の中のいろいろな高さを押して確かめている。
