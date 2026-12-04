#!/usr/bin/env python3
"""Create the small, OFL-licensed brush font used only for duel titles."""
import argparse
import csv
import json
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[1]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("original_font", type=Path, help="MasaFont-Medium.ttf from max32002/masafont")
    args = parser.parse_args()
    techniques = json.loads((ROOT / "game/data/techniques.json").read_text())["techniques"]
    names = {t["name_key"] for t in techniques.values() if "duel" in t}
    with (ROOT / "game/i18n/strings.csv").open() as stream:
        rows = [row for row in csv.reader(stream) if row and row[0] in names]
    primary = "".join(row[1] for row in rows)
    texts = "".join("".join(row[1:4]) for row in rows)
    font = TTFont(args.original_font)
    cmap = font.getBestCmap()
    missing = sorted(set(primary) - {chr(cp) for cp in cmap})
    if missing:
        raise ValueError("Missing glyphs: " + "".join(missing))
    options = subset.Options()
    options.name_IDs = ["*"]
    options.name_languages = ["*"]
    sub = subset.Subsetter(options=options)
    sub.populate(text="".join(c for c in texts if ord(c) in cmap))
    sub.subset(font)
    original_names = font["name"]
    license_text = original_names.getDebugName(13)
    copyright_text = sorted({n.toUnicode() for n in original_names.names if n.nameID == 0})
    aliases = {1: "Sect Duel Brush", 2: "Regular", 3: "SectDuelBrush-Subset", 4: "Sect Duel Brush",
               6: "SectDuelBrush", 16: "Sect Duel Brush", 17: "Regular", 18: "Sect Duel Brush",
               20: "SectDuelBrush", 21: "Sect Duel Brush", 22: "Regular", 25: "SectDuelBrush"}
    for record in original_names.names:
        if record.nameID in aliases:
            original_names.setName(aliases[record.nameID], record.nameID, record.platformID, record.platEncID, record.langID)
    out = ROOT / "game/assets/fonts"
    font.save(out / "sect-duel-brush.ttf")
    (out / "LICENSE-sect-duel-brush.txt").write_text(
        "Sect Duel Brush is a renamed subset of MasaFont Medium (正風毛筆).\n"
        "Upstream: https://github.com/max32002/masafont\n"
        "Upstream copyright metadata: " + ", ".join(copyright_text) + "\n\n" + license_text + "\n"
    )


if __name__ == "__main__":
    main()
