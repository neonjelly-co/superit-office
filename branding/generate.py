#!/usr/bin/env python3
# Regenerate the raster images in branding/ from the Superit mark (branding/mark.svg): a rounded square in #1F2B36
# with a circle in #3CC274. No font is involved, so no font licence attaches to the images. Needs Pillow.
#   python3 branding/generate.py
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
from pathlib import Path
from PIL import Image, ImageDraw

DARK, GREEN, WHITE = (0x1F, 0x2B, 0x36, 255), (0x3C, 0xC2, 0x74, 255), (255, 255, 255, 255)
HERE = Path(__file__).resolve().parent
SS = 8  # supersampling for smooth edges


def mark(draw, x, y, size):
    r = size * 14 / 64
    draw.rounded_rectangle([x, y, x + size, y + size], radius=r, fill=DARK)
    c, cr = size / 2, size * 13 / 64
    draw.ellipse([x + c - cr, y + c - cr, x + c + cr, y + c + cr], fill=GREEN)


def intro(w, h, out):
    # The core's start-up image: the mark centred on white above a green rule.
    img = Image.new("RGBA", (w * SS, h * SS), WHITE)
    d = ImageDraw.Draw(img)
    size = int(h * 0.5) * SS
    mark(d, (w * SS - size) // 2, int(h * 0.18) * SS, size)
    d.rectangle([0, (h - 6) * SS, w * SS, h * SS], fill=GREEN)
    img.resize((w, h), Image.LANCZOS).save(out, optimize=True)


intro(500, 200, HERE / "engine" / "intro.png")
intro(640, 256, HERE / "engine" / "intro-highres.png")
