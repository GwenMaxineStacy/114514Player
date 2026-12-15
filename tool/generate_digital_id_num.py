"""Run with Python 3 and fonttools==4.69.1 to rebuild the PiliTV ID font."""

# Copyright (c) 2026, The PiliTV Font Authors
# SPDX-License-Identifier: OFL-1.1
# See assets/fonts/digital_id_num.OFL.txt.

from io import BytesIO
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path
from fontTools.ttLib import TTFont


OUTPUT = Path(__file__).resolve().parents[1] / "assets/fonts/digital_id_num.ttf"
FAMILY = "digital_id_num"
CHARACTERS = ".0123456789CDNO"
DIGIT_NAMES = "zero one two three four five six seven eight nine".split()
CMAP = dict(zip(map(ord, CHARACTERS), ["period", *DIGIT_NAMES, *"CDNO"]))

# Original outlines on a 100-unit grid, y increasing from the baseline.
# The diagonal in zero joins the frame, leaving two separate counters.
PATHS = {
    ".notdef": "M0 0 V76 H60 V0 Z M10 10 H50 V66 H10 Z",
    "period": "M0 0 V17 H17 V0 Z",
    "zero": (
        "M0 14 V62 L14 76 H46 L60 62 V14 L46 0 H14 Z "
        "M14 29 L42 63 H19 L14 58 Z "
        "M46 47 L18 13 H41 L46 18 Z"
    ),
    "one": "M4 0 V13 H25 V58 L7 48 V63 L29 76 H40 V13 H56 V0 Z",
    "two": (
        "M0 0 V18 L45 52 V58 L40 63 H19 L14 58 V51 H0 V63 "
        "L13 76 H46 L60 62 V46 L16 13 H60 V0 Z"
    ),
    "three": (
        "M0 13 V22 H14 V18 L19 13 H41 L46 18 V27 L41 32 H20 V45 "
        "H40 L45 50 V58 L40 63 H19 L14 58 V54 H0 V63 L13 76 H46 "
        "L59 63 V46 L51 39 L60 31 V13 L47 0 H13 Z"
    ),
    "four": "M0 16 V30 L32 76 H50 V29 H60 V16 H50 V0 H36 V16 Z M15 29 H36 V60 Z",
    "five": (
        "M0 13 V22 H14 V18 L19 13 H40 L46 19 V29 L40 35 H1 V76 "
        "H58 V63 H15 V48 H46 L60 34 V14 L46 0 H13 Z"
    ),
    "six": (
        "M0 14 V59 L17 76 H55 V63 H23 L14 54 V45 L21 48 H47 "
        "L60 35 V14 L46 0 H14 Z M14 19 L20 13 H40 L46 19 V30 "
        "L41 35 H20 L14 30 Z"
    ),
    "seven": "M0 51 V76 H60 V62 L29 0 H12 L44 63 H14 V51 Z",
    "eight": (
        "M0 13 V31 L8 39 L1 46 V63 L14 76 H46 L59 63 V46 L52 39 "
        "L60 31 V13 L47 0 H13 Z M15 50 L20 45 H40 L45 50 V59 "
        "L40 64 H20 L15 59 Z M14 18 L19 13 H41 L46 18 V27 L41 32 H19 L14 27 Z"
    ),
    "nine": (
        "M5 0 V13 H37 L46 22 V31 L39 28 H13 L0 41 V62 L14 76 H46 "
        "L60 62 V17 L43 0 Z M14 46 L19 41 H40 L46 46 V57 L40 63 H20 L14 57 Z"
    ),
    "C": (
        "M0 16 V60 L16 76 H45 L60 61 V51 H46 V56 L39 63 H22 "
        "L15 56 V20 L22 13 H39 L46 20 V25 H60 V15 L45 0 H16 Z"
    ),
    "D": "M0 0 V76 H43 L60 59 V17 L43 0 Z M15 13 H37 L45 21 V55 L37 63 H15 Z",
    "N": "M0 0 V76 H15 L46 27 V76 H60 V0 H45 L14 49 V0 Z",
    "O": (
        "M0 16 V60 L16 76 H44 L60 60 V16 L44 0 H16 Z "
        "M15 20 L22 13 H38 L45 20 V56 L38 63 H22 L15 56 Z"
    ),
}


def build_font() -> bytes:
    builder = FontBuilder(1000, isTTF=True)
    builder.font.recalcTimestamp = False
    builder.setupHead(created=3888000000, modified=3888000000)
    builder.setupGlyphOrder(list(PATHS))
    builder.setupCharacterMap(CMAP)
    glyphs = {}
    metrics = {}
    for name, path in PATHS.items():
        pen = TTGlyphPen(None)
        parse_path(path, TransformPen(pen, (10, 0, 0, 10, 80, 0)))
        glyph = pen.glyph()
        glyph.recalcBounds(None)
        glyphs[name] = glyph
        metrics[name] = (330 if name == "period" else 760, glyph.xMin)

    builder.setupGlyf(glyphs)
    builder.setupHorizontalMetrics(metrics)
    builder.setupHorizontalHeader(ascent=860, descent=-140)
    builder.setupNameTable({
        "copyright": "Copyright (c) 2026, The PiliTV Font Authors",
        "familyName": FAMILY,
        "styleName": "Regular",
        "uniqueFontIdentifier": "1.000;PiliTV;DigitalIdNum-Regular",
        "fullName": FAMILY + " Regular",
        "psName": "DigitalIdNum-Regular",
        "version": "Version 1.000",
        "licenseDescription": "Licensed under the SIL Open Font License, Version 1.1.",
        "licenseInfoURL": "https://openfontlicense.org",
    })
    builder.setupOS2(
        sTypoAscender=860, sTypoDescender=-140, sTypoLineGap=0,
        usWinAscent=860, usWinDescent=140, sCapHeight=760,
        fsType=0, fsSelection=0x40,
    )
    builder.setupPost()
    buffer = BytesIO()
    builder.save(buffer)
    buffer.seek(0)
    with TTFont(buffer) as font:
        if font.getBestCmap() != CMAP or font["name"].getDebugName(1) != FAMILY:
            raise ValueError("Unexpected character map or family")
        for name in CMAP.values():
            if font["glyf"][name].numberOfContours <= 0:
                raise ValueError(f"Empty glyph: {name}")
    return buffer.getvalue()


if __name__ == "__main__":
    OUTPUT.write_bytes(build_font())
