#!/usr/bin/env python3
"""Generates the two "Try a sample dinner" illustrations (original flat art,
drawn procedurally here, so there is no third-party photo or licence involved).

    python3 Tools/make_sample_photos.py

Writes App/Resources/SampleDinner/sample-salmon.jpg and sample-potatoes.jpg,
plus the Thanksgiving set (2.3.0): sample-turkey, sample-stuffing,
sample-mashed, sample-greenbeans, sample-pie.
"""
import math, os, random
from PIL import Image, ImageDraw, ImageFilter

W, H, S = 1400, 900, 2          # output size, supersampling factor
OUT = os.path.join(os.path.dirname(__file__), "..", "App", "Resources", "SampleDinner")


def gradient(top, bottom):
    img = Image.new("RGB", (W * S, H * S))
    px = ImageDraw.Draw(img)
    for y in range(H * S):
        t = y / (H * S - 1)
        px.line([(0, y), (W * S, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return img


def shadow(img, box, radius=40, offset=(0, 28), opacity=70, ellipse=True):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    b = [box[0] + offset[0] * S, box[1] + offset[1] * S, box[2] + offset[0] * S, box[3] + offset[1] * S]
    (d.ellipse if ellipse else d.rounded_rectangle)(b, fill=(40, 25, 10, opacity)) if ellipse else d.rounded_rectangle(b, radius=60 * S, fill=(40, 25, 10, opacity))
    layer = layer.filter(ImageFilter.GaussianBlur(radius * S / 2))
    img.paste(layer, (0, 0), layer)


def blob(d, cx, cy, rx, ry, rot, fill, outline=None):
    pts = []
    for i in range(48):
        a = 2 * math.pi * i / 48
        x, y = rx * math.cos(a), ry * math.sin(a)
        pts.append((cx + x * math.cos(rot) - y * math.sin(rot), cy + x * math.sin(rot) + y * math.cos(rot)))
    d.polygon(pts, fill=fill, outline=outline)


def sprig(d, x, y, length, angle, color, leaves=9):
    ex, ey = x + length * math.cos(angle), y + length * math.sin(angle)
    d.line([(x, y), (ex, ey)], fill=color, width=5 * S)
    for i in range(1, leaves + 1):
        t = i / (leaves + 1)
        px, py = x + (ex - x) * t, y + (ey - y) * t
        for side in (-1, 1):
            a = angle + side * 1.0
            d.line([(px, py), (px + 34 * S * math.cos(a), py + 34 * S * math.sin(a))], fill=color, width=4 * S)


def lemon(d, cx, cy, r):
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(246, 214, 84))
    d.ellipse([cx - r * .9, cy - r * .9, cx + r * .9, cy + r * .9], fill=(252, 238, 150))
    for i in range(8):
        a = i * math.pi / 4
        d.line([(cx, cy), (cx + r * .85 * math.cos(a), cy + r * .85 * math.sin(a))], fill=(246, 214, 84), width=4 * S)
    d.ellipse([cx - 9 * S, cy - 9 * S, cx + 9 * S, cy + 9 * S], fill=(246, 214, 84))


def salmon():
    random.seed(7)
    img = gradient((222, 236, 232), (192, 214, 208))
    d = ImageDraw.Draw(img, "RGBA")
    # table edge
    d.rectangle([0, 640 * S, W * S, H * S], fill=(205, 170, 130))
    cx, cy, r = 700 * S, 460 * S, 330 * S
    shadow(img, [cx - r, cy - r, cx + r, cy + r])
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(252, 250, 246))
    d.ellipse([cx - r * .82, cy - r * .82, cx + r * .82, cy + r * .82], fill=(240, 237, 230))
    d.ellipse([cx - r * .78, cy - r * .78, cx + r * .78, cy + r * .78], fill=(250, 248, 243))
    # asparagus
    for i in range(6):
        y = cy + 90 * S + i * 26 * S
        d.rounded_rectangle([cx - 250 * S, y, cx + 90 * S, y + 16 * S], radius=8 * S, fill=(98, 150, 70))
        d.ellipse([cx + 70 * S, y - 2 * S, cx + 108 * S, y + 18 * S], fill=(70, 120, 52))
    # fillet
    blob(d, cx - 10 * S, cy - 70 * S, 230 * S, 105 * S, -0.12, (238, 128, 98))
    blob(d, cx - 10 * S, cy - 82 * S, 205 * S, 84 * S, -0.12, (247, 150, 116))
    for i in range(7):
        t = -165 + i * 55
        d.line([(cx + (t - 40) * S, cy - 58 * S - (t * .12) * S), (cx + (t + 40) * S, cy - 130 * S - (t * .12) * S)], fill=(255, 190, 160, 190), width=7 * S)
    # lemon slices + herbs
    lemon(d, cx + 215 * S, cy - 40 * S, 62 * S)
    lemon(d, cx - 230 * S, cy + 20 * S, 54 * S)
    sprig(d, cx - 150 * S, cy - 190 * S, 180 * S, -0.35, (76, 130, 62), 8)
    for _ in range(40):  # pepper / zest flecks
        a, rr = random.random() * 6.28, random.random() * 170 * S
        x, y = cx - 10 * S + rr * math.cos(a) * 1.3, cy - 70 * S + rr * math.sin(a) * .5
        d.ellipse([x, y, x + 5 * S, y + 5 * S], fill=(60, 40, 30, 150))
    return img


def potatoes():
    random.seed(11)
    img = gradient((246, 232, 205), (231, 208, 170))
    d = ImageDraw.Draw(img, "RGBA")
    box = [170 * S, 140 * S, 1230 * S, 780 * S]
    shadow(img, box, ellipse=False, offset=(0, 30), opacity=80)
    d = ImageDraw.Draw(img, "RGBA")
    d.rounded_rectangle(box, radius=70 * S, fill=(88, 92, 98))
    d.rounded_rectangle([190 * S, 160 * S, 1210 * S, 760 * S], radius=55 * S, fill=(120, 125, 132))
    d.rounded_rectangle([215 * S, 185 * S, 1185 * S, 735 * S], radius=40 * S, fill=(104, 109, 115))
    spots = []
    tries = 0
    while len(spots) < 15 and tries < 4000:
        tries += 1
        x, y = random.randint(330, 1070), random.randint(280, 640)
        if all((x - a) ** 2 + (y - b) ** 2 > 150 ** 2 for a, b in spots):
            spots.append((x, y))
    for (x, y) in spots:
        rot = random.uniform(-0.8, 0.8)
        rx, ry = random.randint(74, 92) * S, random.randint(50, 62) * S
        blob(d, x * S + 8 * S, y * S + 14 * S, rx, ry, rot, (60, 50, 40, 120))        # contact shadow
        blob(d, x * S, y * S, rx, ry, rot, (196, 132, 58))                              # skin
        blob(d, x * S - 4 * S, y * S - 6 * S, rx * .86, ry * .8, rot, (226, 168, 82))   # golden top
        blob(d, x * S - 14 * S, y * S - 14 * S, rx * .45, ry * .35, rot, (244, 204, 120, 200))
        for _ in range(4):
            sx, sy = x * S + random.randint(-50, 50) * S, y * S + random.randint(-30, 30) * S
            d.ellipse([sx, sy, sx + 9 * S, sy + 7 * S], fill=(150, 90, 36, 190))
    sprig(d, 300 * S, 330 * S, 300 * S, -0.5, (66, 112, 70), 11)
    sprig(d, 1000 * S, 640 * S, 320 * S, 3.5, (66, 112, 70), 11)
    for _ in range(90):  # salt
        x, y = random.randint(260, 1140) * S, random.randint(210, 710) * S
        d.ellipse([x, y, x + 5 * S, y + 5 * S], fill=(255, 255, 255, 190))
    return img


# ---- Thanksgiving (2.3.0) -------------------------------------------------

def plate(img, cx, cy, r, rim=(252, 250, 246), well=(244, 240, 232)):
    shadow(img, [cx - r, cy - r, cx + r, cy + r])
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=rim)
    d.ellipse([cx - r * .8, cy - r * .8, cx + r * .8, cy + r * .8], fill=well)
    return d


def autumn_table(top, bottom, seed):
    random.seed(seed)
    img = gradient(top, bottom)
    d = ImageDraw.Draw(img, "RGBA")
    d.rectangle([0, 660 * S, W * S, H * S], fill=(150, 98, 60))
    for i in range(0, H * S - 660 * S, 26 * S):  # wood grain
        d.line([(0, 660 * S + i), (W * S, 660 * S + i + 6 * S)], fill=(128, 82, 48, 120), width=3 * S)
    return img


def leaf(d, x, y, size, rot, color):
    blob(d, x, y, size, size * .5, rot, color)
    d.line([(x - size * math.cos(rot), y - size * math.sin(rot)), (x + size * math.cos(rot), y + size * math.sin(rot))], fill=(90, 50, 20, 160), width=3 * S)


def turkey():
    img = autumn_table((247, 228, 196), (236, 204, 160), 21)
    cx, cy = 700 * S, 450 * S
    shadow(img, [cx - 440 * S, cy - 250 * S, cx + 440 * S, cy + 250 * S])
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse([cx - 440 * S, cy - 250 * S, cx + 440 * S, cy + 250 * S], fill=(250, 248, 242))
    d.ellipse([cx - 390 * S, cy - 210 * S, cx + 390 * S, cy + 210 * S], fill=(238, 232, 220))
    # herbs around the platter
    for a in range(0, 360, 30):
        r = math.radians(a)
        leaf(d, cx + 330 * S * math.cos(r), cy + 175 * S * math.sin(r), 34 * S, r + 1.2, (92, 130, 72))
    # drumsticks
    for side in (-1, 1):
        blob(d, cx + side * 215 * S, cy + 70 * S, 120 * S, 62 * S, side * 0.5, (176, 98, 40))
        blob(d, cx + side * 215 * S, cy + 62 * S, 102 * S, 48 * S, side * 0.5, (206, 128, 58))
        d.ellipse([cx + side * 315 * S - 22 * S, cy + 120 * S - 22 * S, cx + side * 315 * S + 22 * S, cy + 120 * S + 22 * S], fill=(250, 240, 220))
    # body
    blob(d, cx, cy - 10 * S, 250 * S, 165 * S, 0, (170, 92, 36))
    blob(d, cx, cy - 26 * S, 228 * S, 145 * S, 0, (204, 124, 52))
    blob(d, cx - 30 * S, cy - 60 * S, 150 * S, 82 * S, -0.1, (226, 152, 76))
    blob(d, cx - 60 * S, cy - 86 * S, 70 * S, 30 * S, -0.2, (244, 190, 120, 200))
    for _ in range(60):
        x, y = cx + random.randint(-200, 200) * S, cy + random.randint(-130, 100) * S
        d.ellipse([x, y, x + 5 * S, y + 5 * S], fill=(90, 50, 20, 130))
    lemon(d, cx + 360 * S, cy - 120 * S, 46 * S)
    return img


def stuffing():
    img = autumn_table((240, 226, 204), (226, 204, 172), 23)
    box = [240 * S, 170 * S, 1160 * S, 760 * S]
    shadow(img, box, ellipse=False, offset=(0, 30), opacity=80)
    d = ImageDraw.Draw(img, "RGBA")
    d.rounded_rectangle(box, radius=60 * S, fill=(236, 236, 232))
    d.rounded_rectangle([280 * S, 210 * S, 1120 * S, 720 * S], radius=40 * S, fill=(150, 104, 58))
    for _ in range(170):
        x, y = random.randint(300, 1080) * S, random.randint(230, 680) * S
        sz = random.randint(34, 52) * S
        tone = random.choice([(214, 160, 84), (192, 132, 62), (232, 186, 110), (176, 116, 54)])
        d.rounded_rectangle([x, y, x + sz, y + sz * .85], radius=8 * S, fill=tone)
        d.rounded_rectangle([x + 4 * S, y + 4 * S, x + sz * .6, y + sz * .4], radius=6 * S, fill=(246, 210, 140, 140))
    for _ in range(45):  # celery + herbs
        x, y = random.randint(310, 1090) * S, random.randint(240, 690) * S
        d.ellipse([x, y, x + 14 * S, y + 10 * S], fill=random.choice([(110, 150, 70), (80, 120, 60)]))
    sprig(d, 1150 * S, 250 * S, 220 * S, 2.4, (92, 130, 72), 7)
    return img


def mashed():
    img = autumn_table((236, 230, 220), (220, 210, 196), 29)
    cx, cy, r = 700 * S, 440 * S, 320 * S
    d = plate(img, cx, cy, r, rim=(70, 98, 120), well=(84, 114, 138))
    d.ellipse([cx - r * .74, cy - r * .74, cx + r * .74, cy + r * .74], fill=(250, 244, 222))
    # swirls
    for i in range(5):
        rr = r * (.62 - i * .11)
        d.arc([cx - rr, cy - rr * .9, cx + rr, cy + rr * .9], 200 + i * 25, 520 + i * 25, fill=(228, 216, 182), width=10 * S)
    blob(d, cx + 10 * S, cy - 10 * S, 60 * S, 46 * S, 0.3, (250, 214, 96))      # butter pat
    blob(d, cx + 2 * S, cy - 18 * S, 40 * S, 28 * S, 0.3, (255, 232, 150))
    for _ in range(80):
        a, rr = random.random() * 6.28, random.random() * 200 * S
        x, y = cx + rr * math.cos(a), cy + rr * math.sin(a)
        d.ellipse([x, y, x + 4 * S, y + 4 * S], fill=(60, 60, 50, 150))
    for _ in range(25):
        a, rr = random.random() * 6.28, random.random() * 180 * S
        x, y = cx + rr * math.cos(a), cy + rr * math.sin(a)
        d.ellipse([x, y, x + 10 * S, y + 6 * S], fill=(80, 130, 60))
    return img


def greenbeans():
    img = autumn_table((232, 236, 222), (214, 222, 200), 31)
    cx, cy, r = 700 * S, 440 * S, 330 * S
    d = plate(img, cx, cy, r)
    for _ in range(46):
        a = random.uniform(-0.9, 0.9)
        x, y = cx + random.randint(-200, 200) * S, cy + random.randint(-150, 150) * S
        L = random.randint(150, 220) * S
        x2, y2 = x + L * math.cos(a), y + L * math.sin(a)
        d.line([(x, y), (x2, y2)], fill=(60, 120, 50), width=22 * S)
        d.line([(x, y - 5 * S), (x2, y2 - 5 * S)], fill=(104, 168, 80), width=9 * S)
    for _ in range(40):  # almonds
        x, y = cx + random.randint(-220, 220) * S, cy + random.randint(-170, 170) * S
        blob(d, x, y, 20 * S, 11 * S, random.random() * 3, (236, 210, 160))
    for _ in range(30):  # zest
        x, y = cx + random.randint(-220, 220) * S, cy + random.randint(-170, 170) * S
        d.line([(x, y), (x + 14 * S, y + 4 * S)], fill=(246, 208, 70), width=4 * S)
    lemon(d, cx + 300 * S, cy + 220 * S, 54 * S)
    return img


def pie():
    img = autumn_table((246, 232, 210), (232, 212, 182), 37)
    cx, cy, r = 700 * S, 440 * S, 330 * S
    d = plate(img, cx, cy, r, rim=(232, 226, 214), well=(222, 214, 200))
    d.ellipse([cx - r * .86, cy - r * .86, cx + r * .86, cy + r * .86], fill=(214, 160, 92))       # crust
    for i in range(36):                                                                             # crimp
        a = i * math.pi / 18
        x, y = cx + r * .8 * math.cos(a), cy + r * .8 * math.sin(a)
        d.ellipse([x - 22 * S, y - 22 * S, x + 22 * S, y + 22 * S], fill=(228, 180, 110))
    d.ellipse([cx - r * .7, cy - r * .7, cx + r * .7, cy + r * .7], fill=(196, 102, 36))            # filling
    d.ellipse([cx - r * .6, cy - r * .64, cx + r * .58, cy + r * .52], fill=(208, 116, 44))
    # cut slice wedge
    d.pieslice([cx - r * .72, cy - r * .72, cx + r * .72, cy + r * .72], 300, 340, fill=(222, 214, 200))
    for i in range(3):  # whipped cream dollops
        x, y = cx - 90 * S + i * 90 * S, cy - 10 * S + (i % 2) * 40 * S
        for k in range(3):
            rr = (42 - k * 11) * S
            d.ellipse([x - rr, y - rr - k * 14 * S, x + rr, y + rr - k * 14 * S], fill=(255, 252, 244))
        d.ellipse([x - 4 * S, y - 40 * S, x + 4 * S, y - 32 * S], fill=(150, 90, 40))
    for _ in range(6):
        leaf(d, random.randint(80, 300) * S, random.randint(700, 860) * S, 40 * S, random.random() * 3, random.choice([(206, 96, 36), (224, 150, 44), (170, 60, 30)]))
    return img


def save(img, name):
    img = img.resize((W, H), Image.LANCZOS)
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name)
    img.save(path, "JPEG", quality=88, optimize=True)
    print("wrote", os.path.normpath(path), os.path.getsize(path), "bytes")


if __name__ == "__main__":
    save(salmon(), "sample-salmon.jpg")
    save(potatoes(), "sample-potatoes.jpg")
    for fn in (turkey, stuffing, mashed, greenbeans, pie):
        save(fn(), "sample-%s.jpg" % fn.__name__)
