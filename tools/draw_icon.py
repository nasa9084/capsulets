"""Draw the Capsulets icon.

Run from the repository root to write icon.png (for SideStore) and AppIcon:
    python3 tools/draw_icon.py
"""
import math, random
from PIL import Image, ImageDraw, ImageFilter

S = 4096  # Draw at 4x and shrink at the end (anti-aliasing)
def sc(v): return int(v * 4)
random.seed(9084)

def layer():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))

# Background: a night-sky gradient
bg = Image.new("RGB", (S, S))
top, bot = (28, 30, 74), (74, 52, 140)
px = bg.load()
for y in range(S):
    t = y / (S - 1)
    c = tuple(int(top[i] * (1 - t) + bot[i] * t) for i in range(3))
    for x in range(S):
        px[x, y] = c
img = bg.convert("RGBA")

# Stars
stars = layer()
d = ImageDraw.Draw(stars)
for _ in range(70):
    x, y = random.uniform(30, 994), random.uniform(30, 994)
    # Do not place them over the capsule
    if math.hypot(x - 512, y - 512) < 360:
        continue
    r = random.choice((2, 2, 3, 3, 4, 6))
    a = random.randint(120, 255)
    d.ellipse((sc(x - r), sc(y - r), sc(x + r), sc(y + r)), fill=(255, 255, 255, a))
img = Image.alpha_composite(img, stars)

# Capsule: a round capsule like a gacha toy. The upper half is white and the lower half is colored. Tilted slightly
R = 330                  # Radius
cx = cy = 512
top_col, bottom_col = (250, 250, 255), (255, 190, 80)
band_col = (205, 190, 235)

cap = layer()
d = ImageDraw.Draw(cap)
box = (sc(cx - R), sc(cy - R), sc(cx + R), sc(cy + R))
d.pieslice(box, 180, 360, fill=top_col + (255,))
d.pieslice(box, 0, 180, fill=bottom_col + (255,))
# The band at the seam (the fitting part)
d.rectangle((sc(cx - R), sc(cy - 14), sc(cx + R), sc(cy + 14)), fill=band_col + (255,))
circle = layer()
ImageDraw.Draw(circle).ellipse(box, fill=(0, 0, 0, 255))
cap.putalpha(Image.composite(cap.getchannel("A"), Image.new("L", (S, S), 0), circle.getchannel("A")))

# Depth: darken slightly toward the bottom
shade = layer()
ImageDraw.Draw(shade).ellipse(
    (sc(cx - R * 1.25), sc(cy - R * 1.45), sc(cx + R * 0.95), sc(cy + R * 0.75)), fill=(0, 0, 0, 255)
)
inv = Image.eval(shade.getchannel("A").filter(ImageFilter.GaussianBlur(sc(60))), lambda v: int((255 - v) * 0.22))
dark = Image.new("RGBA", (S, S), (40, 20, 90, 0))
dark.putalpha(Image.composite(inv, Image.new("L", (S, S), 0), cap.getchannel("A")))
cap = Image.alpha_composite(cap, dark)

# Shine (a round highlight at the upper left)
gloss = layer()
gd = ImageDraw.Draw(gloss)
gd.ellipse((sc(cx - 230), sc(cy - 250), sc(cx - 90), sc(cy - 150)), fill=(255, 255, 255, 170))
gd.ellipse((sc(cx - 70), sc(cy - 275), sc(cx - 30), sc(cy - 245)), fill=(255, 255, 255, 140))
a = gloss.getchannel("A").filter(ImageFilter.GaussianBlur(sc(6)))
gloss = Image.new("RGBA", (S, S), (255, 255, 255, 0)); gloss.putalpha(a)
cap = Image.alpha_composite(cap, gloss)

cap = cap.rotate(-20, resample=Image.BICUBIC, center=(sc(cx), sc(cy)))

# Shadow
shadow = Image.new("RGBA", (S, S), (10, 8, 30, 0))
shadow.putalpha(cap.getchannel("A").point(lambda v: v * 0.55).filter(ImageFilter.GaussianBlur(sc(18))))
shadow = shadow.transform((S, S), Image.AFFINE, (1, 0, -sc(10), 0, 1, -sc(24)))
img = Image.alpha_composite(img, shadow)
img = Image.alpha_composite(img, cap)

out = img.convert("RGB").resize((1024, 1024), Image.LANCZOS)
out.save("icon.png")
out.save("Sources/Assets.xcassets/AppIcon.appiconset/icon.png")
