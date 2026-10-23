"""App Store creative assets (iOS 27 product page header and search results), from the raw 6.9-inch captures.
  header.jpg   3840 x 1646 (21:9)  three phones fanned on the app's dark green-black with a gold glow and route line
  search.jpg   3840 x 2560 (3:2)   three phones side by side, each with a short label above: the app in use
Apple: no alpha, key art centred in the safe area, a single clear idea, no prices/URLs/copyright symbols.
Run with the coreml venv (Pillow): python make_creatives.py  ->  AppStore/creatives/"""
import math, os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "creatives")
BG, GOLD, INK, MUTED = (10, 13, 11), (234, 181, 77), (244, 239, 228), (154, 166, 159)

def font(name, size): return ImageFont.truetype(f"/System/Library/Fonts/{name}", size)

def backdrop(w, h, glow_at=(0.5, 0.35), route=True):
    img = Image.new("RGB", (w, h), BG)
    glow = Image.new("RGB", (w, h), BG)
    gx, gy = glow_at
    ImageDraw.Draw(glow).ellipse((w * gx - w * 0.42, h * gy - h * 0.7, w * gx + w * 0.42, h * gy + h * 0.7), fill=(86, 66, 24))
    img = Image.blend(img, glow.filter(ImageFilter.GaussianBlur(w // 9)), 0.85)
    if route:   # the app's sketched walk route, faint, sweeping across behind everything
        layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        pts = []
        for i in range(201):
            t = i / 200
            x = -0.05 * w + t * 1.1 * w
            y = h * (0.72 - 0.38 * math.sin(t * math.pi * 1.15) + 0.07 * math.sin(t * math.pi * 5.0))
            pts.append((x, y))
        d.line(pts, fill=GOLD + (70,), width=max(6, w // 380), joint="curve")
        layer = Image.alpha_composite(layer.filter(ImageFilter.GaussianBlur(w // 260)), layer)
        img = Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB")
    return img

def phone(src, height):
    """A raw capture as a phone: rounded screen, thin dark bezel, as RGBA."""
    shot = Image.open(os.path.join(HERE, "raw", src)).convert("RGB")
    w = round(shot.width * height / shot.height)
    shot = shot.resize((w, height), Image.LANCZOS)
    r = round(w * 0.13)
    bez = max(8, w // 45)
    out = Image.new("RGBA", (w + bez * 2, height + bez * 2), (0, 0, 0, 0))
    ImageDraw.Draw(out).rounded_rectangle((0, 0, out.width - 1, out.height - 1), radius=r + bez, fill=(28, 32, 30, 255))
    mask = Image.new("L", (w, height), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, height - 1), radius=r, fill=255)
    out.paste(shot, (bez, bez), mask)
    ImageDraw.Draw(out).rounded_rectangle((1, 1, out.width - 2, out.height - 2), radius=r + bez, outline=(70, 76, 72, 255), width=max(2, bez // 4))
    return out

def place(canvas, ph, cx, cy, angle=0.0):
    """Drop shadow, then the phone, centred at (cx, cy), rotated by angle degrees."""
    if angle:
        ph = ph.rotate(angle, resample=Image.BICUBIC, expand=True)
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    a = ph.split()[3].point(lambda v: int(v * 0.75))
    sh = Image.new("RGBA", ph.size, (0, 0, 0, 255)); sh.putalpha(a)
    x, y = round(cx - ph.width / 2), round(cy - ph.height / 2)
    shadow.paste(sh, (x + ph.width // 40, y + ph.height // 25), sh)
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(ph.width // 12)))
    canvas.alpha_composite(ph, (x, y))
    return canvas

def header(W=3840, H=1646):
    c = backdrop(W, H, glow_at=(0.5, 0.45)).convert("RGBA")
    ph_h = 1380 * W // 3840   # same layout scaled; on 16:9 the phones stay in the centre band a 21:9 crop keeps
    side = [("01-home.png", -1, 9), ("08-streak.png", 1, -9)]
    for src, s, ang in side:   # back pair first
        c = place(c, phone(src, round(ph_h * 0.9)), W / 2 + s * 760 * W / 3840, H / 2 + 70 * W / 3840, ang)
    c = place(c, phone("02-result.png", ph_h), W / 2, H / 2 + 20 * W / 3840)
    return c.convert("RGB")

def search():
    W, H = 3840, 2560
    c = backdrop(W, H, glow_at=(0.5, 0.2)).convert("RGBA")
    items = [("02-result.png", "PHOTO ID", "Snap it, name it"), ("10-walk.png", "BIRD WALKS", "Every bird on your walk"), ("01-home.png", "EVERY DAY", "Build your life list")]
    ph_h = 1880
    xs = [W / 2 - 1180, W / 2, W / 2 + 1180]
    d = ImageDraw.Draw(c)
    eb, title = font("SFNS.ttf", 64), font("NewYork.ttf", 132)
    for (src, eyebrow, line), x in zip(items, xs):
        c = place(c, phone(src, ph_h), x, 1500)
        d = ImageDraw.Draw(c)
        w = d.textlength(eyebrow, font=eb); d.text((x - w / 2, 165), eyebrow, font=eb, fill=GOLD)
        w = d.textlength(line, font=title); d.text((x - w / 2, 255), line, font=title, fill=INK)
    credit = "Walk photos: Polinova, Rodney Campbell, Rhododendrites, Charles J. Sharp (CC BY / BY-SA, Wikimedia Commons)"
    f = font("SFNS.ttf", 36); w = d.textlength(credit, font=f)
    d.text((W / 2 - w / 2, H - 70), credit, font=f, fill=(120, 128, 122))
    return c.convert("RGB")

os.makedirs(OUT, exist_ok=True)
header().save(os.path.join(OUT, "header.jpg"), quality=92)
header(5244, 2950).save(os.path.join(OUT, "header-universal.png"))   # 16:9 universal: what Asset Library takes for headers
search().save(os.path.join(OUT, "search.jpg"), quality=92)
print("made header.jpg and search.jpg")
