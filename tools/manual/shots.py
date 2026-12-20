# Makes the manual's pictures from full-size screenshots, with numbered callouts.
# Usage: python3 shots.py <screenshot folder>
import sys, os
from PIL import Image, ImageDraw, ImageFont
SRC = sys.argv[1]
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "img")
D = 1.058  # displayed-to-original factor for the 2420-wide reference views
F = ImageFont.truetype("/System/Library/Fonts/HelveticaNeue.ttc", 46, index=1)
def d(x, y): return (x * D, y * D)
SPEC = {
 "mac/m-whole-color.png": ("whole", None, [d(540,146), d(800,238), d(822,478), d(2095,146), d(2010,1454)]),
 "mac/m-fixture.png": ("fixture", None, [d(200,650), d(1123,478), d(2100,330), d(2030,1454)]),
 "mac/m-preview.png": ("preview", None, []),
 "mac/m-whole-beam.png": ("beam", None, []),
 "mac/m-rig.png": ("rig", None, [d(712,228), d(1000,389), d(2150,300), d(1400,1050), d(2030,1454)]),
 "mac/m-auto1.png": ("auto1", None, [d(630,233), d(1810,233), d(1200,594), d(1790,1355)]),
 "mac/m-auto2.png": ("auto2", None, [(580,452), (680,640), (1860,972), (1890,1452)]),
 "mac/m-cuelist.png": ("cuelist", None, [(260,198), (1450,198), (700,700), (1880,198)]),
 "mac/m-patch.png": ("patch", None, [(2110,327), (973,1024), (1115,1365), (2330,902), (2200,1539)]),
 "mac/m-macros.png": ("macros", None, []),
 "mac/m-archive.png": ("archive", None, []),
 "mac/m-search.png": ("search", None, []),
 "mac/m-addfix.png": ("addfix", None, []),
 "ios/ipad-whole-land.png": ("ipad-whole", None, []),
 "ios/ipad-rig-light.png": ("ipad-rig", None, []),
 "ios/ipad-console.png": ("ipad-console", None, []),
 "ios/phone-palettes.png": ("phone-palettes", None, []),
 "ios/phone-rig.png": ("phone-rig", None, []),
 "ios/phone-cues.png": ("phone-cues", None, []),
}
for f, (name, crop, marks) in SPEC.items():
    im = Image.open(os.path.join(SRC, f)).convert("RGB")
    if crop: im = im.crop(crop)
    dr = ImageDraw.Draw(im)
    r = 38 if im.width > 2000 else 30
    for i, (x, y) in enumerate(marks, 1):
        dr.ellipse((x-r, y-r, x+r, y+r), fill="#e8920c", outline="white", width=6)
        dr.text((x, y-2), str(i), font=F, fill="white", anchor="mm")
    w = 1900 if im.width > im.height else 760
    im = im.resize((w, round(im.height * w / im.width)), Image.LANCZOS)
    im.save(os.path.join(OUT, name + ".jpg"), quality=86)
print("ok")
