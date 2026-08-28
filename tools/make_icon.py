#!/usr/bin/env python3
"""Ouchly app icon: a warm gradient tile with a sound wave, and cat ears on
the wave's centre peak. Our own shapes, nothing borrowed.

Run: python3 tools/make_icon.py  →  Resources/AppIcon.icns
"""
import os
from PIL import Image, ImageDraw

S = 1024
MARGIN = 56          # breathing room around the tile
RADIUS = 184         # corner radius, macOS-ish
TOP = (245, 158, 11)     # warm amber
BOTTOM = (225, 63, 94)   # into pink-red

OUT = os.path.join(os.path.dirname(__file__), "..", "Resources")


def build():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # Gradient tile, masked by a rounded square
    tile = Image.new("RGBA", (S, S))
    px = tile.load()
    for y in range(S):
        t = y / S
        r = int(TOP[0] + (BOTTOM[0] - TOP[0]) * t)
        g = int(TOP[1] + (BOTTOM[1] - TOP[1]) * t)
        b = int(TOP[2] + (BOTTOM[2] - TOP[2]) * t)
        for x in range(S):
            px[x, y] = (r, g, b, 255)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [MARGIN, MARGIN, S - MARGIN, S - MARGIN], RADIUS, fill=255)
    img.paste(tile, (0, 0), mask)

    draw = ImageDraw.Draw(img)

    # Sound wave: rounded bars, symmetrical around the centre
    heights = [0.16, 0.34, 0.52, 0.82, 0.52, 0.34, 0.16]
    bar_w = 74
    gap = 46
    total = len(heights) * bar_w + (len(heights) - 1) * gap
    x0 = (S - total) // 2
    cy = S // 2
    max_h = 560
    white = (255, 255, 255, 255)

    center = len(heights) // 2
    for i, h in enumerate(heights):
        bh = int(h * max_h)
        x = x0 + i * (bar_w + gap)
        draw.rounded_rectangle(
            [x, cy - bh // 2, x + bar_w, cy + bh // 2], bar_w // 2, fill=white)


    os.makedirs(OUT, exist_ok=True)
    img.save(os.path.join(OUT, "AppIcon.icns"))
    img.resize((256, 256)).save(os.path.join(OUT, "icon_preview.png"))
    print("AppIcon.icns + icon_preview.png ready")


if __name__ == "__main__":
    build()
