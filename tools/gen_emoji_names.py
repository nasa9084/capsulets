"""Generate the emoji name table (Keyboard/EmojiNameData.swift).

Extracts the Slack (iamcal) and GitHub names (the part inside :thinking_face:) from npm's emojibase-data.
Skin tone variants are not included. Run from the repository root:
    npm pack emojibase-data && tar xzf emojibase-data-*.tgz
    python3 tools/gen_emoji_names.py package/en
"""
import json
import sys

base = sys.argv[1]
emojis = json.load(open(f"{base}/data.json"))
sources = [json.load(open(f"{base}/shortcodes/{name}.json")) for name in ("iamcal", "github")]

lines = []
seen = set()
for entry in emojis:
    for source in sources:
        names = source.get(entry["hexcode"], [])
        for name in [names] if isinstance(names, str) else names:
            assert " " not in name and '"' not in name and "\\" not in name, name
            if name not in seen:  # If the same name is attached to different emoji, use the one that appeared first
                seen.add(name)
                lines.append(f"{name} {entry['emoji']}")

out = [
    "// tools/gen_emoji_names.py で生成したファイル。手で編集しない",
    "",
    "/// 絵文字の名前の表。1 行が「名前 絵文字」",
    "enum EmojiNameData {",
    '    static let table = """',
    *[f"    {line}" for line in lines],
    '    """',
    "}",
]
open("Keyboard/EmojiNameData.swift", "w").write("\n".join(out) + "\n")
print(len(lines))
