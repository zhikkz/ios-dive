#!/usr/bin/env python3
"""Reads the stills of the Chinese app back: python3 Tests/Flight/stills.py <folder>

Fails when a page shows little Chinese, the same as another page, or a text
that has a translation in English. Prints every line for a person to look at, and marks those that were
cut off or touch the side. The end of the log has each page as a small picture, in base64, for whoever
can read the log but not download the stills. Needs Pillow and Tesseract with chi_sim. Apple's own
recognition doesn't run on GitHub's virtual Macs.
"""
import base64
import csv
import io
import pathlib
import re
import subprocess
import sys
import textwrap

from PIL import Image, ImageOps

root = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / "Tools"))
table = __import__("strings-check")
FEWEST = 8
# The report itself stays in English, for whoever looks into it.
REPORT = {"developermode", "pairingservice"}


def signs(text):
    return sum("\u4e00" <= sign <= "\u9fff" for sign in text)


def letters(text):
    return "".join(re.findall(r"[a-z]+", text.lower()))


def lines(picture):
    """What Tesseract reads, as (text, left, right), from the top down."""
    data = io.BytesIO()
    picture.save(data, "PNG")
    out = subprocess.run(["tesseract", "-", "-", "-l", "chi_sim+eng", "--psm", "11", "--dpi", "460", "tsv"],
                         input=data.getvalue(), capture_output=True, check=True).stdout.decode()
    found = {}
    for word in csv.DictReader(io.StringIO(out), delimiter="\t", quoting=csv.QUOTE_NONE):
        if word["text"].strip() and float(word["conf"]) > 40:
            found.setdefault((word["block_num"], word["par_num"], word["line_num"]), []).append(word)
    result = []
    for words in found.values():
        text = words[0]["text"]
        for before, word in zip(words, words[1:]):
            text += ("" if signs(before["text"][-1]) or signs(word["text"][0]) else " ") + word["text"]
        result.append((min(int(w["top"]) for w in words), text, min(int(w["left"]) for w in words), max(int(w["left"]) + int(w["width"]) for w in words)))
    return [line[1:] for line in sorted(result)]


def page(picture):
    """The page as text. White on a dark button is only read the other way round."""
    seen, other = sorted((lines(picture), lines(ImageOps.invert(picture))), key=lambda found: -sum(signs(line[0]) for line in found))
    read = "".join(line[0] for line in seen)
    return seen + [line for line in other if signs(line[0]) > 1 and line[0] not in read or signs(line[0]) == 0 and len(letters(line[0])) >= 12 and letters(line[0]) not in letters(read)]


def small(still):
    picture = Image.open(still).convert("RGB")
    picture.thumbnail((402, 874))
    data = io.BytesIO()
    picture.save(data, "JPEG", quality=60)
    return "\n".join(textwrap.wrap(base64.b64encode(data.getvalue()).decode(), 1000))


def main(folder):
    stills = sorted(pathlib.Path(folder).rglob("*.png"))
    if not stills:
        sys.exit(f"There are no stills in {folder}")
    pairs = [(table.plain(key), table.plain(value)) for key, value in table.read(root / "iOS/App/zh-Hans.lproj/Localizable.strings")]
    english = [letters(key) for key, value in pairs if key != value]
    failed, pages = False, {}
    for still in stills:
        picture = ImageOps.grayscale(Image.open(still).convert("RGB"))
        # Now and then a whole line is read as nonsense. At another size it isn't.
        half = picture.resize((picture.width // 2, picture.height // 2), Image.LANCZOS)
        reads = [(picture, page(picture)), (half, page(half))]
        picture, seen = max(reads, key=lambda each: sum(signs(line[0]) for line in each[1]))
        count = sum(signs(line[0]) for line in seen)
        # Short ones may be a name, like OpenRouter.
        left = [text for text in dict.fromkeys(line[0] for _, found in reads for line in found)
                if signs(text) == 0 and len(letters(text)) >= 12 and letters(text) not in REPORT
                and any(letters(text) in key and len(letters(text)) > 0.6 * len(key) for key in english)]
        cut = [text for text, *_ in seen if re.search(r"(…|\.\.\.?)$", text)]
        side = [text for text, start, end in seen if signs(text) > 1 and (start < picture.width * 0.012 or end > picture.width * 0.988)]
        # A page that shows the same as another isn't the one that was asked for.
        twin = pages.setdefault("".join(text for text, *_ in seen if signs(text)), still.stem)
        good = count >= FEWEST and not left and twin == still.stem
        failed = failed or not good
        print(f"{'ok  ' if good else 'FAIL'} {still.stem}: {count} Chinese characters")
        print("     " + " | ".join(line[0] for line in seen))
        for name, found in (("Same as", [twin] if twin != still.stem else []), ("Still English", left), ("Cut off", cut), ("At the side", side)):
            if found:
                print(f"     {name}: " + " | ".join(found))
    print("::group::Small pictures")
    for still in stills:
        print(f"{still.stem}.jpg\n{small(still)}")
    print("::endgroup::")
    sys.exit(failed)


if __name__ == "__main__":
    main(sys.argv[1])
