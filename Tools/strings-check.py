#!/usr/bin/env python3
"""Compares the words in the app with its translations.

Reads iOS/App/*.swift for text its owner can see and every zh-Hans table for
a translation. Fails on a missing or unused one, a duplicate, or a different
number of values. Run it after changing any text: python3 Tools/strings-check.py
"""
import json
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
app = root / "iOS/App"
STRING = r'"((?:[^"\\\n]|\\.)*)"'
# Calls and labels whose first text is looked up. L() is ours, the rest is SwiftUI's.
SEEN = re.compile(r"(?:\b(?:L|Text|Button|Label|Toggle|Picker|TextField|SecureField|Section|FlightSection|ChoicePage|Page|FlightRow|Switch|Step|Outside|Option|"
                  r"navigationTitle|confirmationDialog|alert|accessibilityLabel|accessibilityHint|accessibilityValue|said|GlideError(?:\.\w+)?|service|account|issue)\(|"
                  r"\b(?:title|note|footer|prompt|message|detail|text|label):\s*)" + STRING)
# Never shown, or the same in every language.
SAME = json.loads((root / "Tools/strings-same.json").read_text(encoding="utf-8"))


def read(path):
    """A .strings table as pairs, in order. Escapes stay as they are written."""
    text = re.sub(r"/\*.*?\*/", "", path.read_text(encoding="utf-8"), flags=re.S)
    pairs = []
    for line in text.split("\n"):
        if not line.strip():
            continue
        entry = re.fullmatch(STRING + r"\s*=\s*" + STRING + ";", line.strip())
        if not entry:
            sys.exit(f"{path.name}: not an entry: {line[:120]}")
        pairs.append(entry.groups())
    return pairs


def plain(text):
    """Swift and .strings write the same character differently."""
    text = re.sub(r"\\u\{([0-9A-Fa-f]+)\}", lambda m: chr(int(m[1], 16)), text)
    text = re.sub(r"\\U([0-9A-Fa-f]{4})", lambda m: chr(int(m[1], 16)), text)
    return text.replace('\\"', '"').replace("\\n", "\n").replace("\\\\", "\\")


def values(text):
    return sorted(re.sub(r"\d+\$", "", part) for part in re.findall(r"%(?:\d+\$)?(?:@|lld|d)", text))


def main():
    problems = []
    table = {}
    for key, value in read(app / "zh-Hans.lproj/Localizable.strings"):
        key, value = plain(key), plain(value)
        if key in table:
            problems.append(f"twice: {key}")
        if values(key) != values(value) or not value.strip():
            problems.append(f"values differ: {key}")
        table[key] = value
    for name in ("InfoPlist", "AppShortcuts"):
        if {k for k, _ in read(app / f"en.lproj/{name}.strings")} != {k for k, _ in read(app / f"zh-Hans.lproj/{name}.strings")}:
            problems.append(f"{name}.strings differs between the languages")

    sources = {path.name: path.read_text(encoding="utf-8") for path in sorted(app.glob("*.swift"))}
    everything = ""
    for name, source in sources.items():
        source = re.sub(r"^\s*//.*$", "", source, flags=re.M)
        everything += plain(source)
        # A looked-up text can sit inside another one, which hides it from the first.
        listed = [step for steps in re.findall(r"\bsteps(?:: | = )\[(.*?)\]", source, flags=re.S) for step in re.finditer(STRING, steps)]
        for found in [*SEEN.finditer(source), *re.finditer(r"\bL\(" + STRING, source), *listed]:
            text = plain(found[1])
            # What is put together at run time looks up its parts by itself.
            if "\\(" in text or not re.search(r"[A-Za-z]{2}", text) or text in SAME["same"] or name in SAME["files"]:
                continue
            if text not in table:
                problems.append(f"{name}: not translated: {text}")
    layouts = {layout["name"] for layout in json.loads((app / "KeyboardLayouts.json").read_text(encoding="utf-8"))}
    for key in table:
        if f'"{key}"' not in everything and key not in layouts:
            problems.append(f"translated but not in the app: {key}")
    def sections(name):
        """Fault codes with the title below each, in order."""
        return re.findall(r"^### (MD-\d+)\n+\*\*(.+?)\*\*$", (root / "Docs" / name).read_text(encoding="utf-8"), flags=re.M)
    english, chinese = sections("Troubleshooting.md"), sections("zh-Hans/Troubleshooting.md")
    if not english or [code for code, _ in english] != [code for code, _ in chinese]:
        problems.append("the guides have different codes")
    for (code, title), (_, translated) in zip(english, chinese):
        if title in table and table[title] != translated:
            problems.append(f"{code}: the Chinese guide says {translated}, the app says {table[title]}")
    # Links between documents that lead nowhere.
    for page in [*root.glob("*.md"), *(root / "Docs").rglob("*.md")]:
        for link in re.findall(r"\]\(([^)\s#]+)[^)]*\)|(?:src|href)=\"([^\"#]+)", page.read_text(encoding="utf-8")):
            link = link[0] or link[1]
            if "://" not in link and not link.startswith("mailto:") and not (page.parent / link).exists():
                problems.append(f"{page.relative_to(root)}: there is no {link}")
    if problems:
        print("\n".join(dict.fromkeys(problems)))
        sys.exit(f"{len(problems)} problems")
    print(f"Passed {len(table)} translated texts")


if __name__ == "__main__":
    main()
