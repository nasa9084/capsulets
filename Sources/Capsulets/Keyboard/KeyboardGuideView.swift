import SwiftUI

/// キーボードの試し打ちの欄と設定（使い方の説明文は docs/keyboard-guide.md に置いてある）
struct KeyboardGuideView: View {
    @State private var text = ""
    @State private var deleteFlickDistance = KeyboardSettings.deleteFlickDistance
    @State private var accentColor = KeyboardSettings.accentColor
    @State private var wideAlignment = KeyboardSettings.wideAlignment

    var body: some View {
        NavigationStack {
            Form {
                Section("試し打ち") {
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                    Button("消去", role: .destructive) { text = "" }
                        .disabled(text.isEmpty)
                }
                Section {
                    NavigationLink("定型文") {
                        SnippetListView()
                    }
                    NavigationLink("キーボードのログ") {
                        KeyboardLogView()
                    }
                }
                Section {
                    Picker("キーボードの色", selection: $accentColor) {
                        ForEach(KeyboardSettings.accentColorChoices, id: \.hex) { choice in
                            Label {
                                Text(choice.title)
                            } icon: {
                                Image(systemName: "circle.fill")
                                    .foregroundStyle(Color(hex: choice.hex))
                            }
                            .tag(choice.hex)
                        }
                    }
                    .pickerStyle(.navigationLink)
                } footer: {
                    Text("フリックしたときの表示、変換候補の選択、定型文の選択、確定キーの色。次にキーボードを出したときから変わります。")
                }
                .onChange(of: accentColor) { _, color in
                    KeyboardSettings.accentColor = color
                }
                Section {
                    Picker("広い画面での位置", selection: $wideAlignment) {
                        ForEach(KeyboardSettings.WideAlignment.allCases, id: \.self) { alignment in
                            Text(alignment.title).tag(alignment)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("広い画面での位置")
                } footer: {
                    Text("iPhone Duo の内側の画面など横に広いときは、キーボードを iPhone くらいの幅にして、ここで選んだ側に寄せます。次にキーボードを出したときから変わります。")
                }
                .onChange(of: wideAlignment) { _, alignment in
                    KeyboardSettings.wideAlignment = alignment
                }
                Section {
                    Picker("行削除フリックの感度", selection: $deleteFlickDistance) {
                        ForEach(KeyboardSettings.deleteFlickDistanceChoices, id: \.distance) { choice in
                            Text(choice.title).tag(choice.distance)
                        }
                    }
                } footer: {
                    Text("削除キーを左・上にフリックして行頭・行末まで消すとき、どれだけ指を動かしたら反応するか。鈍めにするほど、長く動かさないと反応しません。")
                }
                .onChange(of: deleteFlickDistance) { _, distance in
                    KeyboardSettings.deleteFlickDistance = distance
                }
            }
            .navigationTitle("キーボード")
        }
    }
}

#Preview {
    KeyboardGuideView()
}
