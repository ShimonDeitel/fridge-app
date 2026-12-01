"""Draws Fridge's app icon: a white instant photo held by a magnet, on fridge-magnet red. 1024 px, opaque.
Usage: python3 tools/icon.py <out.png>"""
import sys
from PIL import Image, ImageDraw, ImageFilter
S = 1024
SS = 3  # draw big, scale down for smooth edges
W = S * SS
red = (240, 79, 56)
bg = Image.new("RGB", (W, W), red)
card_w, card_h = int(560 * SS), int(680 * SS)
card = Image.new("RGBA", (card_w, card_h), (0, 0, 0, 0))
d = ImageDraw.Draw(card)
d.rounded_rectangle([0, 0, card_w - 1, card_h - 1], radius=26 * SS, fill=(254, 253, 250, 255))
b = int(34 * SS)
side = card_w - 2 * b
# the photo: a warm sky with a sun and two hills, kept inside its square
photo = Image.new("RGBA", (side, side), (255, 205, 102, 255))
p = ImageDraw.Draw(photo)
p.ellipse([side * 0.56, side * 0.14, side * 0.86, side * 0.44], fill=(255, 247, 226, 255))
p.ellipse([-side * 0.35, side * 0.64, side * 0.95, side * 1.57], fill=(247, 140, 72, 255))
p.ellipse([side * 0.35, side * 0.74, side * 1.5, side * 1.72], fill=(226, 96, 58, 255))
card.paste(photo, (b, b))
# a handwritten squiggle in the bottom strip
y0 = b + side + (card_h - b - side) * 0.5
pts = []
import math
for i in range(0, 101):
    x = b + side * 0.12 + side * 0.62 * i / 100
    y = y0 + math.sin(i / 100 * math.pi * 5) * 16 * SS * (1 - abs(i - 50) / 120)
    pts.append((x, y))
d.line(pts, fill=(40, 38, 44, 255), width=int(11 * SS), joint="curve")
card = card.rotate(-7, resample=Image.BICUBIC, expand=True)
# soft shadow
shadow = Image.new("RGBA", card.size, (0, 0, 0, 0))
shadow.paste((60, 10, 0, 90), mask=card.split()[3])
shadow = shadow.filter(ImageFilter.GaussianBlur(22 * SS))
cx, cy = (W - card.size[0]) // 2, (W - card.size[1]) // 2 + int(28 * SS)
bg.paste(shadow, (cx + int(8 * SS), cy + int(22 * SS)), shadow)
bg.paste(card, (cx, cy), card)
# the magnet holding it up
md = ImageDraw.Draw(bg)
mx, my, r = W // 2 + int(14 * SS), cy + int(60 * SS), int(58 * SS)
md.ellipse([mx - r + 6 * SS, my - r + 12 * SS, mx + r + 6 * SS, my + r + 12 * SS], fill=(176, 52, 36))
md.ellipse([mx - r, my - r, mx + r, my + r], fill=(46, 44, 52))
md.ellipse([mx - r * 0.55, my - r * 0.6, mx - r * 0.05, my - r * 0.15], fill=(110, 108, 120))
bg.resize((S, S), Image.LANCZOS).save(sys.argv[1] if len(sys.argv) > 1 else "icon.png")
