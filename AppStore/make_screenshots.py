"""App Store screenshots: each raw 6.9-inch capture (1320 x 2868) on the app's dark green-black with a gold glow,
a serif headline and a plain line under it, the screen itself below in a rounded frame.
Run with the coreml venv (Pillow): python make_screenshots.py  ->  AppStore/screenshots/*.png"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 1320, 2868
BG, GOLD, INK, MUTED = (10, 13, 11), (234, 181, 77), (244, 239, 228), (154, 166, 159)

SHOTS = [   # file, headline, line under it
    ("02-result.png", "Know the bird\nin a second", "829 species of the United States, identified on your iPhone", "Your photo: kayler09, CC BY 4.0 (iNaturalist)"),
    ("09-scanning.png", "Even distant,\nblurry birds", "Finds the bird in the bushes, zooms in and names it", "Photo © alinamartin, CC BY 4.0 (iNaturalist)"),
    ("10-walk.png", "Every bird\non your walk", "Your route, your birds and a trip card to share", "Photos: Polinova, Rodney Campbell, Rhododendrites, Charles J. Sharp (CC BY / BY-SA, Wikimedia Commons)"),
    ("11-map.png", "Every bird,\non your map", "Your sightings pinned where you saw them. Private to you"),
    ("07-photo-results.png", "Find the birds\nin your photos", "Build your life list from photos you’ve already taken"),
    ("01-home.png", "Make birding\na daily habit", "Streaks, a daily challenge and the birds near you"),
    ("05-sound.png", "Name the song\nyou hear", "Sound ID for 488 species, in beta"),
    ("04-list.png", "Every bird you find,\nkept", "Your life list, with milestones along the way"),
    ("03-species.png", "Every bird,\nin detail", "Photos from every angle, all credited"),
    ("08-streak.png", "Keep your\nstreak going", "See every day you went birding"),
]

def font(name, size): return ImageFont.truetype(f"/System/Library/Fonts/{name}", size)

def make(src, headline, line, out, credit=None):
    canvas = Image.new("RGB", (W, H), BG)
    glow = Image.new("RGB", (W, H), BG)
    ImageDraw.Draw(glow).ellipse((W * 0.15, -650, W * 1.25, 650), fill=(78, 60, 22))
    canvas = Image.blend(canvas, glow.filter(ImageFilter.GaussianBlur(260)), 0.9)
    d = ImageDraw.Draw(canvas)
    serif, sans = font("NewYork.ttf", 118), font("SFNS.ttf", 50)
    y = 200
    for ln in headline.split("\n"):
        w = d.textlength(ln, font=serif); d.text(((W - w) / 2, y), ln, font=serif, fill=INK); y += 138
    w = d.textlength(line, font=sans); d.text(((W - w) / 2, y + 28), line, font=sans, fill=MUTED)

    shot = Image.open(os.path.join(HERE, "raw", src)).convert("RGB")
    sw = 1050; sh = int(shot.height * sw / shot.width)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    top = y + 150
    mask = Image.new("L", (sw, sh), 0); ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw, sh), radius=120, fill=255)
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(((W - sw) // 2, top + 30, (W + sw) // 2, top + sh + 30), radius=120, fill=(0, 0, 0, 170))
    canvas.paste(Image.new("RGB", (W, H), (0, 0, 0)), (0, 0), shadow.filter(ImageFilter.GaussianBlur(50)).split()[3])
    canvas.paste(shot, ((W - sw) // 2, top), mask)
    ImageDraw.Draw(canvas).rounded_rectangle(((W - sw) // 2 - 2, top - 2, (W + sw) // 2 + 2, top + sh + 2), radius=122, outline=(60, 66, 62), width=4)
    if credit:   # CC BY photos shown in a screenshot are credited on it
        f = font("SFNS.ttf", 30); dr = ImageDraw.Draw(canvas); w = dr.textlength(credit, font=f)
        dr.rounded_rectangle(((W - w) / 2 - 22, H - 84, (W + w) / 2 + 22, H - 26), radius=29, fill=(10, 13, 11))
        dr.text(((W - w) / 2, H - 72), credit, font=f, fill=(150, 158, 152))
    canvas.save(out)

os.makedirs(os.path.join(HERE, "screenshots"), exist_ok=True)
for i, (src, h, l, *c) in enumerate(SHOTS, 1):
    make(src, h, l, os.path.join(HERE, "screenshots", f"{i:02d}.png"), c[0] if c else None)
    print("made", i, src)
