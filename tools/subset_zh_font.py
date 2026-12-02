"""Cuts the Chinese game font down to what the game writes.

The full LXGW 975 Yuan SC 700W (~15 MB, 27,810 Han characters) sits in
tools/fonts_src/ (ignored by Godot, never exported). The game font
assets/fonts/LXGW975YuanSC-700W.ttf keeps every non-Han character of the full
font (Latin, Cyrillic, punctuation, currency signs: text from the store or the
system can use them) and only the Han characters written somewhere in
scripts/, scenes/ or data/ (all 17 languages' texts). tests/font_subset_tests.gd
fails when a text uses a Han character the cut font lacks: run this again.

usage: python tools/subset_zh_font.py   (needs fontTools)
1.1.9 (66): the Redmi paid ~0.7 s on the first Chinese label; this also takes
~14 MB off the package.
"""
import glob
import os
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "tools/fonts_src/LXGW975YuanSC-700W.full.ttf"
OUT = ROOT / "assets/fonts/LXGW975YuanSC-700W.ttf"


def is_han(u: int) -> bool:
    return 0x3400 <= u <= 0x4DBF or 0x4E00 <= u <= 0x9FFF or 0xF900 <= u <= 0xFAFF or u >= 0x20000


def used_chars() -> set:
    chars = set()
    for pat in ("scripts/**/*.gd", "scenes/**/*.tscn", "data/**/*.json"):
        for f in glob.glob(str(ROOT / pat), recursive=True):
            chars |= set(Path(f).read_text(encoding="utf-8", errors="ignore"))
    return chars


def main() -> None:
    cmap = TTFont(SRC).getBestCmap()
    han = sorted(ord(c) for c in used_chars() if is_han(ord(c)) and ord(c) in cmap)
    keep = [u for u in cmap if not is_han(u)] + han
    opts = subset.Options()
    opts.layout_features = ["*"]
    opts.name_IDs = ["*"]
    opts.name_languages = ["*"]
    opts.notdef_outline = True
    opts.hinting = True
    opts.glyph_names = False
    font = TTFont(SRC)
    sub = subset.Subsetter(opts)
    sub.populate(unicodes=keep)
    sub.subset(font)
    font.save(OUT)
    print(f"kept {len(keep)} code points ({len(han)} Han of {sum(1 for u in cmap if is_han(u))}); "
          f"{os.path.getsize(SRC):,} -> {os.path.getsize(OUT):,} bytes")


if __name__ == "__main__":
    main()
