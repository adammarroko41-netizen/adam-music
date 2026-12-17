"""Renders the Adam Music app icon (1024x1024, no alpha). Run: python scripts/make_icon.py"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = 1024
TOP, BOTTOM = (0xFA, 0x5C, 0x70), (0xFA, 0x23, 0x3B)
FONTS = [
    "C:/Windows/Fonts/ARLRDBD.TTF",   # Arial Rounded MT Bold (rund, kräftig)
    "C:/Windows/Fonts/seguibl.ttf",   # Segoe UI Black
    "C:/Windows/Fonts/ariblk.ttf",    # Arial Black
]
OUT = Path(__file__).resolve().parent.parent / "AdamMusic/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"

img = Image.new("RGB", (SIZE, SIZE))
draw = ImageDraw.Draw(img)
for y in range(SIZE):
    t = y / (SIZE - 1)
    draw.line([(0, y), (SIZE, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))

font_path = next((f for f in FONTS if Path(f).exists()), None)
if font_path is None:
    sys.exit("Keine passende Schrift gefunden")
probe = ImageFont.truetype(font_path, 700)
left, top, right, bottom = draw.textbbox((0, 0), "A", font=probe)
font = ImageFont.truetype(font_path, round(700 * 0.60 * SIZE / (bottom - top)))
left, top, right, bottom = draw.textbbox((0, 0), "A", font=font)
draw.text(((SIZE - (right - left)) / 2 - left, (SIZE - (bottom - top)) / 2 - top), "A", font=font, fill="white")

OUT.parent.mkdir(parents=True, exist_ok=True)
img.save(OUT)
print(OUT)
