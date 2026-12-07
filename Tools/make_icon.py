#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""绘制 1024x1024 水墨风 App 图标：宣纸底 + 飞白圆相 + 墨笔代码符号 + 朱砂印章「墨码」。"""
import math, os, random
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "InkForge", "Assets.xcassets", "AppIcon.appiconset", "AppIcon.png")
S = 1024
SS = 2

PAPER = (246, 241, 228)
INK = (26, 24, 21)
RED = (176, 58, 46)

random.seed(20261208)


def paper_background(size):
    base = Image.new("RGB", (size, size), PAPER)
    d = ImageDraw.Draw(base)
    for _ in range(size * 24):
        x = random.uniform(0, size)
        y = random.uniform(0, size)
        l = random.uniform(1, 9)
        alpha = random.randint(6, 22)
        d.line([(x, y), (x + l, y + random.uniform(-1, 1))],
               fill=(214 - alpha, 204 - alpha, 182 - alpha), width=1)
    wash = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    wd = ImageDraw.Draw(wash)
    wd.ellipse([-size * 0.35, -size * 0.30, size * 0.55, size * 0.55], fill=(150, 120, 70, 26))
    wd.ellipse([size * 0.45, size * 0.55, size * 1.35, size * 1.30], fill=(60, 55, 45, 22))
    wash = wash.filter(ImageFilter.GaussianBlur(size * 0.09))
    return Image.alpha_composite(base.convert("RGBA"), wash).convert("RGB")


def mountains(size):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    layers = [
        (0.74, (70, 68, 60, 26), 0.012),
        (0.82, (55, 52, 46, 32), 0.010),
        (0.90, (40, 38, 34, 42), 0.008),
    ]
    for base_y, color, blur in layers:
        pts = [(0, size), (0, size * base_y)]
        x = 0
        while x < size:
            step = size * 0.11
            x += step
            y = size * base_y + math.sin(x / size * 6.0 + base_y * 9) * size * 0.032
            pts.append((x, y))
        pts.append((size, size))
        d.polygon(pts, fill=color)
    layer = layer.filter(ImageFilter.GaussianBlur(size * 0.012))
    return layer


def brush_stroke(layer, points, size, width_scale=1.0, alpha=225):
    """沿折线铺圆点形成毛笔笔画：两端收锋、中段饱满。"""
    d = ImageDraw.Draw(layer)
    n = len(points)
    for i, (x, y) in enumerate(points):
        t = i / max(1, n - 1)
        taper = 0.55 + 0.45 * math.sin(math.pi * min(1.0, max(0.0, t)))
        width = size * 0.026 * width_scale * taper
        d.ellipse([x - width / 2, y - width / 2, x + width / 2, y + width / 2],
                  fill=(*INK, alpha))
    return layer


def enso(size):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx, cy = size * 0.5, size * 0.47
    radius = size * 0.315
    start, end = 122, 122 + 290
    steps = 1500
    for i in range(steps):
        t = i / (steps - 1)
        angle = math.radians(start + (end - start) * t)
        width = size * (0.011 + 0.050 * math.sin(math.pi * min(1.0, t * 1.08)) ** 0.7)
        width *= 0.84 + 0.16 * random.random()
        rr = radius + math.sin(t * 9.3) * size * 0.005
        x = cx + math.cos(angle) * rr
        y = cy + math.sin(angle) * rr
        alpha = int(210 * (0.38 + 0.62 * math.sin(math.pi * min(1.0, t * 1.05))))
        d.ellipse([x - width / 2, y - width / 2, x + width / 2, y + width / 2],
                  fill=(*INK, max(30, min(232, alpha))))
    blob = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    bd = ImageDraw.Draw(blob)
    bx = cx + math.cos(math.radians(end)) * radius
    by = cy + math.sin(math.radians(end)) * radius
    bd.ellipse([bx - size * 0.042, by - size * 0.038, bx + size * 0.042, by + size * 0.038],
               fill=(*INK, 205))
    blob = blob.filter(ImageFilter.GaussianBlur(size * 0.006))
    layer = Image.alpha_composite(layer, blob)
    for _ in range(6):
        t = random.uniform(0.15, 0.85)
        angle = math.radians(start + (end - start) * t)
        x = cx + math.cos(angle) * radius
        y = cy + math.sin(angle) * radius
        w = size * random.uniform(0.02, 0.05)
        h = size * random.uniform(0.002, 0.005)
        d.ellipse([x - w / 2, y - h / 2, x + w / 2, y + h / 2],
                  fill=(PAPER[0], PAPER[1], PAPER[2], random.randint(120, 195)))
    for _ in range(16):
        angle = math.radians(random.uniform(0, 360))
        rr = radius * random.uniform(1.02, 1.26)
        x = cx + math.cos(angle) * rr
        y = cy + math.sin(angle) * rr
        r = random.uniform(size * 0.002, size * 0.007)
        d.ellipse([x - r, y - r, x + r, y + r], fill=(*INK, random.randint(30, 105)))
    return layer


def angle_bracket(cx, cy, size, opens_right, width_scale=1.0):
    """opens_right=True 画 <，False 画 >。"""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    h = size * 0.105
    w = size * 0.080
    apex_x = cx - w if opens_right else cx + w
    end_x = cx + w if opens_right else cx - w
    stroke_a = []
    stroke_b = []
    n = 26
    for i in range(n):
        t = i / (n - 1)
        stroke_a.append((end_x + (apex_x - end_x) * t, cy - h + h * t))
        stroke_b.append((apex_x + (end_x - apex_x) * t, cy + h * t))
    layer = brush_stroke(layer, stroke_a, size, width_scale=width_scale, alpha=236)
    layer = brush_stroke(layer, stroke_b, size, width_scale=width_scale, alpha=236)
    return layer


def slash(cx, cy, size):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    pts = []
    n = 30
    for i in range(n):
        t = i / (n - 1)
        pts.append((cx - size * 0.026 + size * 0.052 * t, cy - size * 0.100 + size * 0.20 * t))
    brush_stroke(layer, pts, size, width_scale=1.0, alpha=222)
    return layer


def code_mark(size):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    cx, cy = size * 0.5, size * 0.455
    layer = Image.alpha_composite(layer, angle_bracket(cx - size * 0.135, cy, size, opens_right=True, width_scale=1.55))
    layer = Image.alpha_composite(layer, slash(cx, cy, size))
    layer = Image.alpha_composite(layer, angle_bracket(cx + size * 0.135, cy, size, opens_right=False, width_scale=1.55))
    return layer


def seal(size):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    s = int(size * 0.20)
    pad = int(size * 0.095)
    box = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    bd = ImageDraw.Draw(box)
    bd.rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * 0.10), fill=(*RED, 232))
    bd.rounded_rectangle([int(s * 0.07), int(s * 0.07), s - int(s * 0.07), s - int(s * 0.07)],
                         radius=int(s * 0.06), outline=(PAPER[0], PAPER[1], PAPER[2], 235),
                         width=max(4, int(s * 0.032)))
    font = None
    for path in ["/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
                 "/usr/share/fonts/opentype/unifont/unifont_jp.otf"]:
        if os.path.exists(path):
            try:
                font = ImageFont.truetype(path, int(s * 0.36))
                break
            except Exception:
                continue
    if font:
        for idx, ch in enumerate("墨码"):
            bbox = bd.textbbox((0, 0), ch, font=font)
            w = bbox[2] - bbox[0]
            x = (s - w) / 2 - bbox[0]
            y = (s * 0.08 if idx == 0 else s * 0.50) - bbox[1]
            bd.text((x, y), ch, font=font, fill=(PAPER[0], PAPER[1], PAPER[2], 246))
    box = box.rotate(-8, resample=Image.BICUBIC, expand=True)
    layer.alpha_composite(box, (size - pad - box.width, size - pad - box.height))
    return layer


def main():
    size = S * SS
    img = paper_background(size).convert("RGBA")
    img = Image.alpha_composite(img, mountains(size))
    img = Image.alpha_composite(img, enso(size))
    img = Image.alpha_composite(img, code_mark(size))
    img = Image.alpha_composite(img, seal(size))
    noise = Image.effect_noise((size, size), 12).convert("L").point(lambda v: 128 + (v - 128) * 0.32)
    grain = Image.merge("RGBA", (noise, noise, noise, Image.new("L", (size, size), 14)))
    img = Image.alpha_composite(img, grain)
    img = img.convert("RGB").resize((S, S), Image.LANCZOS)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    img.save(OUT, "PNG")
    print("icon:", OUT, img.size)


if __name__ == "__main__":
    main()
