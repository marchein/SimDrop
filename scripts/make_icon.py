"""Generates Resources/AppIcon-1024.png and Resources/AppIcon.icns.
Usage: python3 scripts/make_icon.py   (requires Pillow)
"""
import os
from PIL import Image, ImageDraw, ImageFilter

S = 4                      # Supersampling
W = 1024 * S
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources")

def rr(draw, box, r, **kw):
    draw.rounded_rectangle([int(v) for v in box], radius=int(r), **kw)

canvas = Image.new("RGBA", (W, W), (0, 0, 0, 0))

# macOS-Icon-Raster: 824x824 Körper, Rand 100
x0, y0, x1, y1 = 100*S, 100*S, 924*S, 924*S
rad = 185*S

# Schatten
shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
rr(ImageDraw.Draw(shadow), (x0, y0+12*S, x1, y1+12*S), rad, fill=(0, 0, 0, 90))
shadow = shadow.filter(ImageFilter.GaussianBlur(14*S))
canvas.alpha_composite(shadow)

# Verlauf (oben Cyan-Blau -> unten Indigo)
grad = Image.new("RGBA", (W, W))
top, bottom = (56, 189, 248), (79, 70, 229)
gd = ImageDraw.Draw(grad)
for y in range(W):
    t = min(max((y - y0) / (y1 - y0), 0), 1)
    c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
    gd.line([(0, y), (W, y)], fill=c + (255,))
mask = Image.new("L", (W, W), 0)
rr(ImageDraw.Draw(mask), (x0, y0, x1, y1), rad, fill=255)
canvas.paste(grad, (0, 0), mask)

# leichter Glanz oben
gloss = Image.new("RGBA", (W, W), (0, 0, 0, 0))
gl = ImageDraw.Draw(gloss)
for y in range(y0, y0 + 360*S):
    a = int(38 * (1 - (y - y0) / (360*S)))
    gl.line([(0, y), (W, y)], fill=(255, 255, 255, a))
glmask = Image.composite(gloss, Image.new("RGBA", (W, W), (0, 0, 0, 0)), mask)
canvas.alpha_composite(glmask)

d = ImageDraw.Draw(canvas)
white = (255, 255, 255, 255)

# iPhone-Silhouette
px0, py0, px1, py1 = 352*S, 340*S, 672*S, 850*S
pr = 62*S
lw = 30*S
# Phone-Schatten
ps = Image.new("RGBA", (W, W), (0, 0, 0, 0))
rr(ImageDraw.Draw(ps), (px0, py0+10*S, px1, py1+10*S), pr, fill=(20, 10, 80, 90))
ps = ps.filter(ImageFilter.GaussianBlur(12*S))
canvas.alpha_composite(Image.composite(ps, Image.new("RGBA", (W, W), (0,0,0,0)), mask))
d = ImageDraw.Draw(canvas)
rr(d, (px0, py0, px1, py1), pr, fill=white)
rr(d, (px0+lw, py0+lw, px1-lw, py1-lw), pr-lw, fill=(99, 102, 241, 255))
# Dynamic Island
rr(d, (472*S, py0+lw+18*S, 552*S, py0+lw+44*S), 13*S, fill=white)

# Dokument im Display (fällt hinein)
dx0, dy0, dx1, dy1 = 440*S, 490*S, 584*S, 670*S
fold = 40*S
d.polygon([(dx0, dy0), (dx1-fold, dy0), (dx1, dy0+fold), (dx1, dy1), (dx0, dy1)], fill=white)
d.polygon([(dx1-fold, dy0), (dx1-fold, dy0+fold), (dx1, dy0+fold)], fill=(199, 210, 254, 255))
for i, ly in enumerate((560, 598, 636)):
    w = 96 if i < 2 else 64
    rr(d, (dx0+24*S, ly*S, dx0+24*S+w*S, ly*S+14*S), 7*S, fill=(165, 180, 252, 255))

# Pfeil nach unten über dem Phone
ax = 512*S
shaft_w = 44*S
rr(d, (ax-shaft_w//2, 150*S, ax+shaft_w//2, 250*S), 22*S, fill=white)
d.polygon([(ax-88*S, 212*S), (ax+88*S, 212*S), (ax, 296*S)], fill=white)
# Pfeilspitze abrunden: kleiner Kreis an der Spitze

img = canvas.resize((1024, 1024), Image.LANCZOS)
img.save(os.path.join(ROOT, "AppIcon-1024.png"))
img.save(os.path.join(ROOT, "AppIcon.icns"),
         sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])
print("Icon written to Resources/")
