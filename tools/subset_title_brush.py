#!/usr/bin/env python3
"""Build the small Sect Title Brush from OFL MasaFont Medium."""
import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont

root = Path(__file__).resolve().parents[1] / "game" / "assets" / "fonts"
font = TTFont(sys.argv[1])
glyphs = "摸魚掌門人工作室"
assert all(ord(c) in font.getBestCmap() for c in glyphs)
options = subset.Options()
options.name_IDs = ["*"]
options.name_languages = ["*"]
sub = subset.Subsetter(options=options)
sub.populate(text=glyphs)
sub.subset(font)
names = font["name"]
for rec in names.names:
    title = {1: "Sect Title Brush", 2: "Regular", 3: "SectTitleBrush-Subset", 4: "Sect Title Brush",
             6: "SectTitleBrush", 16: "Sect Title Brush", 17: "Regular", 18: "Sect Title Brush",
             20: "SectTitleBrush", 21: "Sect Title Brush", 22: "Regular", 25: "SectTitleBrush"}
    if rec.nameID in title:
        names.setName(title[rec.nameID], rec.nameID, rec.platformID, rec.platEncID, rec.langID)
font.save(root / "sect-title-brush.ttf")
license_text = (root / "LICENSE-sect-duel-brush.txt").read_text().replace("Sect Duel Brush", "Sect Title Brush", 1)
(root / "LICENSE-sect-title-brush.txt").write_text(license_text)
