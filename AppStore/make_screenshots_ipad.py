"""iPad App Store screenshots (13-inch, 2064 x 2752), the same look as make_screenshots.py: each raw iPad Pro 13-inch
capture (raw-ipad/, 2064 x 2752) on the dark green-black with a gold glow, a serif headline and a line under it.
Run with the coreml venv (Pillow): python make_screenshots_ipad.py  ->  AppStore/screenshots-ipad/*.png
The raw captures come from the Simulator's debug hooks (BA_PRO, BA_SEEDLIFE, BA_WALKDEMO, BA_OPEN; see DebugHooks.swift)."""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 2064, 2752
BG, INK, MUTED = (10, 13, 11), (244, 239, 228), (154, 166, 159)

SHOTS = [   # file, headline, line under it
    ("result.png", "Know the bird in a second", "829 species of the United States, identified right on your iPad"),
    ("live.png", "Every bird on your walk", "Your route on the big screen, your birds beside it",
     "Photos: Polinova, Rodney Campbell, Rhododendrites, Charles J. Sharp (CC BY / BY-SA, Wikimedia Commons)"),
    ("map.png", "Every bird on your map", "Your sightings pinned where you saw them, private to you"),
    ("home.png", "Make birding a daily habit", "Streaks, a daily challenge and the birds near you"),
    ("species.png", "Every bird, in detail", "Photos from every angle, all credited"),
    ("list.png", "Every bird you find, kept", "Your whole life list at a glance"),
    ("summary.png", "A trip card for every walk", "Your route, your birds and your stats, ready to share",
     "Photos: Polinova, Rodney Campbell, Rhododendrites, Charles J. Sharp (CC BY / BY-SA, Wikimedia Commons)"),
    ("sound.png", "Name the song you hear", "Sound ID for 488 species, in beta"),
]

def font(name, size): return ImageFont.truetype(f"/System/Library/Fonts/{name}", size)

def make(src, headline, line, out, credit=None):
    canvas = Image.new("RGB", (W, H), BG)
    glow = Image.new("RGB", (W, H), BG)
    ImageDraw.Draw(glow).ellipse((W * 0.15, -800, W * 1.2, 800), fill=(78, 60, 22))
    canvas = Image.blend(canvas, glow.filter(ImageFilter.GaussianBlur(320)), 0.9)
    d = ImageDraw.Draw(canvas)
    serif, sans = font("NewYork.ttf", 132), font("SFNS.ttf", 58)
    y = 170
    w = d.textlength(headline, font=serif); d.text(((W - w) / 2, y), headline, font=serif, fill=INK)
    y += 170
    w = d.textlength(line, font=sans); d.text(((W - w) / 2, y), line, font=sans, fill=MUTED)

    shot = Image.open(os.path.join(HERE, "raw-ipad", src)).convert("RGB")
    top = y + 150
    sh = H - top - 120; sw = int(shot.width * sh / shot.height)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    r = 70
    mask = Image.new("L", (sw, sh), 0); ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw, sh), radius=r, fill=255)
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(((W - sw) // 2, top + 30, (W + sw) // 2, top + sh + 30), radius=r, fill=(0, 0, 0, 170))
    canvas.paste(Image.new("RGB", (W, H), (0, 0, 0)), (0, 0), shadow.filter(ImageFilter.GaussianBlur(50)).split()[3])
    canvas.paste(shot, ((W - sw) // 2, top), mask)
    ImageDraw.Draw(canvas).rounded_rectangle(((W - sw) // 2 - 2, top - 2, (W + sw) // 2 + 2, top + sh + 2), radius=r + 2, outline=(60, 66, 62), width=4)
    if credit:   # CC BY photos shown in a screenshot are credited on it
        f = font("SFNS.ttf", 32); dr = ImageDraw.Draw(canvas); w = dr.textlength(credit, font=f)
        dr.rounded_rectangle(((W - w) / 2 - 22, H - 88, (W + w) / 2 + 22, H - 28), radius=30, fill=(10, 13, 11))
        dr.text(((W - w) / 2, H - 76), credit, font=f, fill=(150, 158, 152))
    canvas.save(out)

os.makedirs(os.path.join(HERE, "screenshots-ipad"), exist_ok=True)
for i, (src, h, l, *c) in enumerate(SHOTS, 1):
    make(src, h, l, os.path.join(HERE, "screenshots-ipad", f"{i:02d}.png"), c[0] if c else None)
    print("made", i, src)
