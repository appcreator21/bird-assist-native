"""Instagram story (1080 x 1920): three app screens fanned across the lower half, cut off by the bottom edge,
headline and a call to try it and leave a rating up top. Reuses the phone/backdrop helpers from make_creatives.py.
Run with the coreml venv (Pillow): python make_story.py  ->  AppStore/creatives/story.png"""
import os
from PIL import Image, ImageDraw, ImageFilter
import importlib.util

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("mc", os.path.join(HERE, "make_creatives.py"))
mc = importlib.util.module_from_spec(spec)
_save = Image.Image.save
Image.Image.save = lambda *a, **k: None          # importing make_creatives renders its files; skip the writes
spec.loader.exec_module(mc)
Image.Image.save = _save

W, H = 1080, 1920
GOLD, INK, MUTED = mc.GOLD, mc.INK, mc.MUTED

c = mc.backdrop(W, H, glow_at=(0.5, 0.62)).convert("RGBA")

# phones: walk on the left, home on the right, the result in front, all running off the bottom
ph_h = 1500
c = mc.place(c, mc.phone("story-walk.png", round(ph_h * 0.86)), W / 2 - 330, 1600, 8)
c = mc.place(c, mc.phone("01-home.png", round(ph_h * 0.86)), W / 2 + 330, 1600, -8)
c = mc.place(c, mc.phone("02-result.png", ph_h), W / 2, 1720)

out = os.path.join(HERE, "creatives", "story-phones.png")
c.convert("RGB").save(out)
print("made", out)

# the logo alone: the gold mark from the dark app icon (already transparent), trimmed to its edges
icon = Image.open(os.path.join(HERE, "..", "BirdAssist", "Assets.xcassets", "AppIcon.appiconset", "AppIcon-dark.png")).convert("RGBA")
icon.crop(icon.getbbox()).save(os.path.join(HERE, "creatives", "logo.png"))
print("made logo.png")
