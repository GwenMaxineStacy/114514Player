# /// script
# dependencies = ["fonttools==4.69.1"]
# ///
"""Run `uv run tool/generate_custom_icon.py` to rebuild the original icons."""

import re
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.reverseContourPen import ReverseContourPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path

ROOT = Path(__file__).resolve().parents[1]
FONTS = ROOT / "assets/fonts"

# Original 24 x 24 SVG paths, clockwise in screen coordinates.
# Each pair contains the filled contours and their cutouts.
SCREEN = "M4 3 H20 Q23 3 23 6 V18 Q23 21 20 21 H4 Q1 21 1 18 V6 Q1 3 4 3 Z"
WINDOW = "M4 5 H20 Q21 5 21 6 V18 Q21 19 20 19 H4 Q3 19 3 18 V6 Q3 5 4 5 Z"
SHIELD = "M12 1 L22 5 V10 Q22 19 12 23 Q2 19 2 10 V5 Z"

ICONS = {
    "dm_on": (
        SCREEN + "M5 8 H13 V10 H5 Z M15 8 H19 V10 H15 Z M8 14 H18 V16 H8 Z",
        WINDOW,
    ),
    "dm_off": (
        "M2.5 1 L23 21.5 L21.5 23 L1 2.5 Z"
        "M8 3 H20 Q23 3 23 6 V18 L21 16 V6 Q21 5 20 5 H10 Z"
        "M1 6 L3 8 V18 Q3 19 4 19 H14 L16 21 H4 Q1 21 1 18 Z"
        "M13 8 H19 V10 H15 Z M5 14 H9 L11 16 H5 Z",
        "",
    ),
    "dm_settings": (
        SCREEN
        + "M5 8 H8 V7 H11 V11 H8 V10 H5 Z M12 8 H19 V10 H12 Z"
        "M5 14 H12 V16 H5 Z M13 13 H16 V14 H19 V16 H16 V17 H13 Z",
        WINDOW,
    ),
    "flip_rotate_90": (
        "M4 2 H6 L20 7 V9 H4 Z M1 11 H23 V13 H1 Z M4 15 H20 V17 L6 22 H4 Z",
        "M6 17 H14 L6 20 Z",
    ),
    "folderDownloadOutline": (
        "M3 3 H10 L12 5 H21 Q23 5 23 7 V19 Q23 21 21 21 H3 Q1 21 1 19 V5 Q1 3 3 3 Z"
        "M11 9 H13 V14 L15 12 L16.5 13.5 L12 18 L7.5 13.5 L9 12 L11 14 Z",
        "M3 5 H9 L11 7 H21 V19 H3 Z",
    ),
    "identifier_circle": (
        "M12 1 Q23 1 23 12 Q23 23 12 23 Q1 23 1 12 Q1 1 12 1 Z"
        "M6 7 H8 V17 H6 Z M10 7 H13 Q18 7 18 12 Q18 17 13 17 H10 Z",
        "M12 3 Q21 3 21 12 Q21 21 12 21 Q3 21 3 12 Q3 3 12 3 Z"
        "M12 9 H13 Q16 9 16 12 Q16 15 13 15 H12 Z",
    ),
    "open_in_full_rotate_45": (
        "M1 12 L7 6 L8.5 7.5 L5 11 H19 L15.5 7.5 L17 6 L23 12"
        "L17 18 L15.5 16.5 L19 13 H5 L8.5 16.5 L7 18 Z",
        "",
    ),
    "shield_play_arrow": (SHIELD, "M9 6 L17 11 L9 16 Z"),
    "shield_published": (
        SHIELD,
        "M6 10 L12 5 L18 10 L16.5 11.5 L13 8.5 V16 H11 V8.5 L7.5 11.5 Z",
    ),
    "shield_reply": (
        SHIELD,
        "M6 7 H18 V14 H12 L8 17 V14 H6 Z",
    ),
    "shopping_bag_not_interested": (
        "M2.5 1 L23 21.5 L21.5 23 L1 2.5 Z"
        "M7 6 Q7 1 12 1 Q17 1 17 6 H21 L22 17 L11 6 H15 Q15 3 12 3 Q9 3 9 6 Z"
        "M3 8 L17 22 H4 Q2 22 2 20 Z",
        "",
    ),
    "splitscreen_rotate_90": (
        SCREEN,
        "M4 5 H11 V19 H4 Q3 19 3 18 V6 Q3 5 4 5 Z"
        "M13 5 H20 Q21 5 21 6 V18 Q21 19 20 19 H13 Z",
    ),
}


def make_glyph(fill, cutouts):
    pen = TTGlyphPen(None)
    # 48 font units per grid step, baseline at y=20.
    grid = TransformPen(pen, (48, 0, 0, -48, 0, 960))
    parse_path(fill, grid)
    parse_path(cutouts, ReverseContourPen(grid))
    return pen.glyph()


def main():
    dart = (ROOT / "lib/common/widgets/custom_icon.dart").read_text(encoding="utf-8")
    entries = re.findall(r"IconData\s+(\w+)\s*=\s*IconData\(\s*(0x[\da-f]+)", dart)
    cmap = {int(code, 16): name for name, code in entries}
    if len(cmap) != len(entries) or set(cmap.values()) != ICONS.keys():
        raise ValueError("Check custom_icon.dart for duplicate or missing code points")

    glyphs = {".notdef": TTGlyphPen(None).glyph()}
    glyphs.update({name: make_glyph(*ICONS[name]) for name in cmap.values()})
    font = FontBuilder(1152, isTTF=True)
    font.setupGlyphOrder(list(glyphs))
    font.setupCharacterMap(cmap)
    font.setupGlyf(glyphs)
    font.setupHorizontalMetrics({name: (1152, g.xMin) for name, g in glyphs.items()})
    font.setupHorizontalHeader(ascent=960, descent=-192)
    license_text = (FONTS / "custom_icon.OFL.txt").read_text(encoding="utf-8")
    font.setupNameTable({
        "familyName": "PiliTV Icons",
        "styleName": "Regular",
        "uniqueFontIdentifier": "PiliTVIcons-Regular 1.000",
        "fullName": "PiliTV Icons Regular",
        "psName": "PiliTVIcons-Regular",
        "version": "Version 1.000",
        "copyright": license_text.splitlines()[0],
        "licenseDescription": license_text,
        "licenseInfoURL": "https://openfontlicense.org/",
    })
    font.setupOS2(
        sTypoAscender=960, sTypoDescender=-192, usWinAscent=960, usWinDescent=192,
        fsType=0,
    )
    font.setupPost()
    font.font["head"].created = font.font["head"].modified = 3880137600
    font.save(FONTS / "custom_icon.ttf")


if __name__ == "__main__":
    main()
