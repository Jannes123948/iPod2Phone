"""Erzeugt App-Icons und die README-Vorschau (docs/mockup.png) für iPod2Phone.

Aufruf:  python tools/render.py .

Die Maße entsprechen dem Layout in IPodViewController / MenuScreen / CoverFlowScreen / NowPlayingScreen
auf einem iPhone X (375 × 812 pt) mit den Standard-Einstellungen: Gerätefarbe Schwarz, Rad Automatisch (dunkel),
Systemfarbe Blau, Gehäuse Klassisch, Bildschirm Automatisch (dunkel), Lichteffekt in Ruhelage.
Die Cover sind erzeugte Platzhalter (keine echten Albumcover).
"""
import colorsys
import json
import math
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
FONTS = r"C:\Windows\Fonts"
S = 3  # Pixel pro Punkt
REG, SEMI, BOLD, SYM = "segoeui.ttf", "seguisb.ttf", "segoeuib.ttf", "seguisym.ttf"


def font(name, size):
    return ImageFont.truetype(os.path.join(FONTS, name), max(1, int(round(size * S))))


def g(v, a=255):
    return (int(v * 255),) * 3 + (a,)


def rgb(r, gg, b, a=255):
    return (int(r * 255), int(gg * 255), int(b * 255), a)


def P(*a):
    """Punkte → Pixel."""
    return [v * S for v in a]


def adjusted(c, delta):
    """Wie UIColor.adjusted: HSB-Helligkeit verschieben."""
    h, s, v = colorsys.rgb_to_hsv(*c)
    return colorsys.hsv_to_rgb(h, s, max(0.0, min(1.0, v + delta)))


# --- Farben wie in Theme.swift (Standard-Einstellungen) ---
BASE = (0.15, 0.15, 0.16)                       # DeviceColor.black
AMP = 0.10                                      # CaseFinish.classic
BODY = [adjusted(BASE, -AMP * 0.6), adjusted(BASE, AMP), adjusted(BASE, AMP * 0.25), adjusted(BASE, -AMP * 3)]
BODY_LOC = [0, 0.1, 0.55, 1]
BEZEL = 0.07
ACCENT = (0.30, 0.58, 0.92)                     # AccentColor.blue
SEL_TOP, SEL_BOTTOM = adjusted(ACCENT, 0.06), adjusted(ACCENT, -0.22)
WHEEL, WHEEL_LABEL = 0.11, 0.62
CENTER_TOP, CENTER_BOTTOM, CENTER_RIM = 0.17, 0.30, 0.20
# ScreenPalette.dark
BG, ROW_EVEN, ROW_ODD = 0.11, 0.135, 0.11
TEXT, TEXT2, CHEVRON = 0.97, 0.58, 0.36
STATUS_TOP, STATUS_BOTTOM, SEPARATOR = 0.16, 0.12, 0.06
TOOL_TOP, TOOL_BOTTOM, TOOL_ICON = 0.17, 0.11, 0.58
NP_TOP, NP_BOTTOM, TRACK = 0.15, 0.07, 0.30


# --- Verläufe ---

def lerp(a, b, t):
    return a + (b - a) * t


def stops_color(stops, t):
    t = max(0.0, min(1.0, t))
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            f = 0 if t1 == t0 else (t - t0) / (t1 - t0)
            return tuple(lerp(c0[k], c1[k], f) for k in range(len(c0)))
    return stops[-1][1]


def to255(c):
    c = tuple(int(round(v * 255)) for v in c)
    return c if len(c) == 4 else c + (255,)


def vgrad(w, h, stops):
    """Senkrechter Verlauf, stops = [(t, (r,g,b[,a]))] mit Werten 0…1."""
    col = Image.new("RGBA", (1, max(1, h)))
    for y in range(col.height):
        col.putpixel((0, y), to255(stops_color(stops, y / max(1, col.height - 1))))
    return col.resize((max(1, w), max(1, h)), Image.BILINEAR)


def gradient_field(w, h, func, scale=8):
    """Beliebiger Verlauf: func(u, v) → (r,g,b,a) mit u,v in 0…1; in niedriger Auflösung gerechnet."""
    lw, lh = max(2, w // scale), max(2, h // scale)
    img = Image.new("RGBA", (lw, lh))
    px = img.load()
    for y in range(lh):
        for x in range(lw):
            px[x, y] = to255(func(x / (lw - 1), y / (lh - 1)))
    return img.resize((w, h), Image.BICUBIC)


def axial(start, end, stops):
    sx, sy = start
    dx, dy = end[0] - sx, end[1] - sy
    n = dx * dx + dy * dy

    def f(u, v):
        return stops_color(stops, ((u - sx) * dx + (v - sy) * dy) / n)
    return f


def radial(center, radius, stops):
    def f(u, v):
        return stops_color(stops, math.hypot(u - center[0], v - center[1]) / radius)
    return f


def rounded_mask(w, h, r):
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, w - 1, h - 1], radius=r, fill=255)
    return m


def circle_mask(d):
    m = Image.new("L", (d, d), 0)
    ImageDraw.Draw(m).ellipse([0, 0, d - 1, d - 1], fill=255)
    return m


# --- Platzhalter-Cover ---

PALETTES = [
    [(0.16, 0.20, 0.42), (0.55, 0.25, 0.45), (0.95, 0.55, 0.28)],
    [(0.05, 0.35, 0.40), (0.10, 0.62, 0.55), (0.85, 0.92, 0.70)],
    [(0.45, 0.06, 0.12), (0.85, 0.25, 0.20), (0.98, 0.75, 0.35)],
    [(0.10, 0.10, 0.12), (0.30, 0.32, 0.38), (0.85, 0.85, 0.88)],
    [(0.20, 0.08, 0.40), (0.45, 0.30, 0.85), (0.70, 0.85, 0.98)],
    [(0.95, 0.80, 0.30), (0.95, 0.50, 0.20), (0.60, 0.15, 0.20)],
    [(0.08, 0.25, 0.15), (0.25, 0.55, 0.30), (0.90, 0.88, 0.55)],
    [(0.90, 0.40, 0.55), (0.55, 0.20, 0.50), (0.15, 0.10, 0.30)],
]


def cover(px, seed):
    """Abstraktes Cover (Kantenlänge px Pixel)."""
    rnd = random.Random(seed)
    pal = PALETTES[seed % len(PALETTES)]
    img = vgrad(px, px, [(0, pal[0]), (0.55, pal[1]), (1, pal[2])])
    d = ImageDraw.Draw(img, "RGBA")
    style = seed % 4
    cx, cy = rnd.uniform(0.3, 0.7) * px, rnd.uniform(0.3, 0.6) * px
    if style == 0:
        for i in range(7):
            r = px * (0.06 + i * 0.07)
            d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(255, 255, 255, 70), width=max(1, px // 150))
    elif style == 1:
        for i in range(9):
            y = px * (0.1 + i * 0.1)
            d.rectangle([0, y, px, y + px * 0.035], fill=(255, 255, 255, 45))
    elif style == 2:
        r = px * 0.28
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 255, 255, 60))
        r2 = px * 0.14
        d.ellipse([cx - r2, cy - r2, cx + r2, cy + r2], fill=(0, 0, 0, 60))
    else:
        for _ in range(5):
            x0, y0 = rnd.uniform(0, px), rnd.uniform(0, px)
            d.polygon([(x0, y0), (x0 + px * 0.5, y0 + px * 0.1), (x0 + px * 0.2, y0 + px * 0.5)],
                      fill=(255, 255, 255, 35))
    f = ImageFont.truetype(os.path.join(FONTS, SYM), int(px * 0.26))
    d.text((px * 0.5, px * 0.55), "\u266B", font=f, fill=(255, 255, 255, 230), anchor="mm")
    return img


def cover_with_reflection(px, seed, refl_h, alpha0, shade=0.0):
    """Cover + gespiegelter, ausgeblendeter Teil darunter (wie CoverView / NowPlaying)."""
    art = cover(px, seed)
    out = Image.new("RGBA", (px, px + 1 + refl_h), (0, 0, 0, 0))
    out.paste(art, (0, 0))
    refl = art.transpose(Image.FLIP_TOP_BOTTOM).crop((0, 0, px, refl_h))
    mask = vgrad(1, refl_h, [(0, (alpha0,) * 3), (1, (0, 0, 0))]).convert("L").resize((px, refl_h))
    out.paste(refl, (0, px + 1), mask)
    if shade > 0:
        overlay = Image.new("RGBA", out.size, (0, 0, 0, int(255 * shade)))
        out = Image.composite(Image.alpha_composite(out, overlay), out, out.split()[3])
    return out


# --- 3D-Projektion (CATransform3D mit m34-Perspektive) ---

def solve(a, b):
    """Lineares Gleichungssystem (Gauß)."""
    n = len(b)
    m = [row[:] + [b[i]] for i, row in enumerate(a)]
    for c in range(n):
        p = max(range(c, n), key=lambda r: abs(m[r][c]))
        m[c], m[p] = m[p], m[c]
        for r in range(n):
            if r != c:
                f = m[r][c] / m[c][c]
                for k in range(c, n + 1):
                    m[r][k] -= f * m[c][k]
    return [m[i][n] / m[i][i] for i in range(n)]


def perspective_coeffs(dst, src):
    """Koeffizienten für Image.transform(PERSPECTIVE): Zielpunkte → Quellpunkte."""
    a, b = [], []
    for (x, y), (u, v) in zip(dst, src):
        a.append([x, y, 1, 0, 0, 0, -u * x, -u * y]); b.append(u)
        a.append([0, 0, 0, x, y, 1, -v * x, -v * y]); b.append(v)
    return solve(a, b)


def project(lx, ly, angle, tx, tz, d):
    """Punkt im Layer (relativ zur Layer-Mitte) → Bildschirm (relativ zur Perspektiv-Mitte)."""
    x = lx * math.cos(angle) + tx
    z = -lx * math.sin(angle) + tz
    w = 1 - z / d
    return x / w, ly / w


def paste_3d(canvas, img, center_pt, size_pt, angle, tx, tz, d, persp_center_pt, layer_center_pt, ss=2):
    """Zeichnet img (Größe size_pt) gedreht um die Y-Achse mit Perspektive auf canvas (Pixel-Koordinaten).
    ss = Überabtastung gegen Treppenkanten (wie "Kantenglättung" in der App)."""
    w, h = size_pt
    pcx, pcy = persp_center_pt
    ox, oy = layer_center_pt[0] - pcx, layer_center_pt[1] - pcy
    corners = [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]
    dst = []
    for lx, ly in corners:
        x, y = project(lx, ly, angle, tx, tz, d)
        # Layer-Mitte relativ zur Perspektiv-Mitte (verschiebt nur, wird mit perspektivisch skaliert)
        wgt = 1 - (-lx * math.sin(angle) + tz) / d
        dst.append(((pcx + x + ox / wgt) * S * ss, (pcy + (ly + oy) / wgt) * S * ss))
    big = (canvas.width * ss, canvas.height * ss)
    src = [(0, 0), (img.width, 0), (img.width, img.height), (0, img.height)]
    layer = img.transform(big, Image.PERSPECTIVE, perspective_coeffs(dst, src), Image.BICUBIC)
    layer = layer.resize(canvas.size, Image.LANCZOS)
    canvas.alpha_composite(layer)


# --- Symbole ---

def chevron(d, x, y, w, h, color, lw=2.2, back=False):
    pts = [(x + w, y), (x, y + h / 2), (x + w, y + h)] if back else [(x, y), (x + w, y + h / 2), (x, y + h)]
    d.line([(px * S, py * S) for px, py in pts], fill=color, width=int(lw * S), joint="curve")


def tri(d, x, y, w, h, fill, flip=False):
    pts = [(x, y), (x + w, y + h / 2), (x, y + h)] if not flip else [(x + w, y), (x, y + h / 2), (x + w, y + h)]
    d.polygon([(px * S, py * S) for px, py in pts], fill=fill)


def next_icon(d, cx, cy, w, h, fill, prev=False):
    bar = w * 0.12
    tw = (w - bar) / 2
    x0, y0 = cx - w / 2, cy - h / 2
    if not prev:
        tri(d, x0, y0, tw, h, fill)
        tri(d, x0 + tw, y0, tw, h, fill)
        d.rectangle(P(x0 + w - bar, y0, x0 + w, y0 + h), fill=fill)
    else:
        d.rectangle(P(x0, y0, x0 + bar, y0 + h), fill=fill)
        tri(d, x0 + bar, y0, tw, h, fill, flip=True)
        tri(d, x0 + bar + tw, y0, tw, h, fill, flip=True)


def playpause(d, cx, cy, w, h, fill):
    x0, y0 = cx - w / 2, cy - h / 2
    tri(d, x0, y0, w * 0.48, h, fill)
    px, pw = x0 + w * 0.58, w * 0.42
    bw = pw * 0.36
    d.rectangle(P(px, y0, px + bw, y0 + h), fill=fill)
    d.rectangle(P(px + pw - bw, y0, px + pw, y0 + h), fill=fill)


def speaker(d, x, y, w, h, fill):
    bw, cone = w * 0.32, x + w * 0.68
    d.polygon([(px * S, py * S) for px, py in [(x, y + h * .32), (x + bw, y + h * .32), (cone, y), (cone, y + h),
                                                (x + bw, y + h * .68), (x, y + h * .68)]], fill=fill)


def battery(d, x, y, w, h, color, level=0.8):
    nub = w * 0.08
    d.rounded_rectangle(P(x + .75, y + .75, x + w - nub - .75, y + h - .75), radius=h * 0.2 * S, outline=color,
                        width=int(1.5 * S))
    d.rectangle(P(x + w - nub - .25, y + h * .3, x + w, y + h * .7), fill=color)
    ix0, iy0 = x + .75 + 2.5, y + .75 + 2.5
    iw, ih = (w - nub - 1.5) - 5, h - 1.5 - 5
    d.rectangle(P(ix0, iy0, ix0 + iw * level, iy0 + ih), fill=color)


def fit_text(d, text, fnt, max_w):
    """Abschneiden mit "…" wie UILabel (byTruncatingTail)."""
    if d.textlength(text, font=fnt) <= max_w:
        return text
    while len(text) > 1 and d.textlength(text + "\u2026", font=fnt) > max_w:
        text = text[:-1]
    return text + "\u2026"


# --- Bildschirm-Teile ---

SW, SH = 333, 379          # Bildschirm (Bezel 343 × 389 minus 5 Rand)
BAR = 24                   # Statusleiste
CH = SH - BAR              # Inhalt
TOOLBAR = 48               # round(max(34, 355 * 0.135))


def status_bar(scr, d, title):
    scr.alpha_composite(vgrad(SW * S, BAR * S, [(0, (STATUS_TOP,) * 3), (1, (STATUS_BOTTOM,) * 3)]), (0, 0))
    d.rectangle(P(0, BAR - 0.5, SW, BAR), fill=g(SEPARATOR))
    pad = 11
    time_w = BAR * 2.6
    max_w = (SW - time_w) / 2 - pad - 4
    size = 15.0
    while size > 15 * 0.65 and d.textlength(title, font=font(REG, size)) > max_w * S:
        size -= 0.25
    d.text((pad * S, BAR * S / 2), title, font=font(REG, size), fill=g(TEXT), anchor="lm")
    d.text((SW * S / 2, BAR * S / 2), "12:46", font=font(REG, 15), fill=g(TEXT), anchor="mm")
    bw, bh = BAR * 1.1, BAR * 0.48
    bx = SW - pad - bw
    battery(d, bx, (BAR - bh) / 2, bw, bh, g(TEXT))
    icon = BAR * 0.45
    sx = bx - BAR * 0.25 - icon - BAR * 0.2
    tri(d, sx + icon * 0.1, (BAR - icon) / 2, icon * 0.8, icon, g(TEXT))
    speaker(d, sx - icon - BAR * 0.4, (BAR - icon) / 2, icon, icon, g(TEXT))


def toolbar(scr, d, y0, left_extra=None, right=()):
    """Leiste unter der Statusleiste: Zurück-Pfeil, optional Knopf links, Knöpfe rechts."""
    h = TOOLBAR
    scr.alpha_composite(vgrad(SW * S, h * S, [(0, (TOOL_TOP,) * 3), (1, (TOOL_BOTTOM,) * 3)]), (0, y0 * S))
    d.rectangle(P(0, y0 + h - 0.5, SW, y0 + h), fill=g(SEPARATOR, 150))
    size, pad = round(h * 0.62), round(h * 0.35)
    by = y0 + (h - size) / 2
    chevron(d, pad + (size - 12) / 2, by + (size - 20) / 2, 12, 20, g(TOOL_ICON), lw=2.4, back=True)
    if left_extra:
        left_extra(d, pad + size + pad, by, size)
    x = SW - pad - size
    for draw in reversed(right):
        draw(d, x, by, size)
        x -= size + pad


def icon_sort(d, x, y, s, active=False):
    c = to255(ACCENT) if active else g(TOOL_ICON)
    ox, oy = x + (s - 24) / 2, y + (s - 24) / 2
    f = font(BOLD, 10)
    d.text(((ox + 2) * S, oy * S), "A", font=f, fill=c)
    d.text(((ox + 2) * S, (oy + 11) * S), "Z", font=f, fill=c)
    d.line([P(ox + 17, oy + 2), P(ox + 17, oy + 21)], fill=c, width=2 * S)
    d.line([P(ox + 13, oy + 17), P(ox + 17, oy + 21.5), P(ox + 21, oy + 17)], fill=c, width=2 * S, joint="curve")


def icon_coverflow(d, x, y, s, active=True):
    c = to255(ACCENT) if active else g(TOOL_ICON)
    ox, oy = x + (s - 26) / 2, y + (s - 18) / 2
    d.rectangle(P(ox + 26 * .28, oy, ox + 26 * .72, oy + 18), fill=c)
    d.rectangle(P(ox, oy + 18 * .15, ox + 26 * .2, oy + 18 * .85), fill=c)
    d.rectangle(P(ox + 26 * .8, oy + 18 * .15, ox + 26, oy + 18 * .85), fill=c)


def icon_quote(d, x, y, s):
    d.text(((x + s / 2) * S, (y + s / 2 + 6) * S), "\u201D", font=font(BOLD, 34), fill=g(TOOL_ICON), anchor="mm")


def icon_shuffle(d, x, y, s):
    c, ox, oy, w, h = g(TOOL_ICON), x + (s - 24) / 2, y + (s - 20) / 2, 24, 20
    y1, y2 = oy + h * .22, oy + h * .78
    d.line([P(ox, y1), P(ox + w * .35, y1), P(ox + w * .6, y2), P(ox + w - 1, y2)], fill=c, width=2 * S, joint="curve")
    d.line([P(ox, y2), P(ox + w * .35, y2), P(ox + w * .6, y1), P(ox + w - 1, y1)], fill=c, width=2 * S, joint="curve")
    for yy in (y1, y2):
        d.line([P(ox + w - 6, yy - 4), P(ox + w, yy), P(ox + w - 6, yy + 4)], fill=c, width=2 * S, joint="curve")


def icon_repeat(d, x, y, s):
    c, ox, oy, w, h = g(TOOL_ICON), x + (s - 24) / 2, y + (s - 20) / 2, 24, 20
    d.rounded_rectangle(P(ox + 1, oy + h * .18, ox + w - 1, oy + h * .82), radius=h * .64 * .35 * S, outline=c, width=2 * S)
    ax = ox + w * .62
    d.line([P(ax - 3.4, oy + h * .18 - 3.2), P(ax, oy + h * .18), P(ax - 3.4, oy + h * .18 + 3.2)], fill=c, width=2 * S)


# --- Bildschirme ---

def screen_menu():
    scr = Image.new("RGBA", (SW * S, SH * S), g(BG))
    d = ImageDraw.Draw(scr, "RGBA")
    status_bar(scr, d, "Men\u00fc")
    rh, lw = 49, 167                    # floor(355 / 7.2), round(333 / 2)
    items = ["Wiedergabelisten", "Interpreten", "Alben", "Titel", "Genres", "Podcasts", "H\u00f6rb\u00fccher", "Extras"]
    f = font(SEMI, round(rh * 0.38))
    pad = round(rh * 0.3)
    for i, it in enumerate(items):
        y = BAR + i * rh
        if i == 0:
            scr.alpha_composite(vgrad(lw * S, rh * S, [(0, SEL_TOP), (1, SEL_BOTTOM)]), (0, y * S))
            fg, cc = g(1), g(1)
        else:
            d.rectangle(P(0, y, lw, y + rh), fill=g(ROW_ODD if i % 2 else ROW_EVEN))
            fg, cc = g(TEXT), g(CHEVRON)
        right = lw - pad - 9 - 8
        d.text((pad * S, (y + rh / 2) * S), fit_text(d, it, f, (right - pad) * S), font=f, fill=fg, anchor="lm")
        chevron(d, lw - pad - 9, y + (rh - 15) / 2, 9, 15, cc)
    # Rechts: Cover-Diashow (Ausschnitt eines Covers, leicht gezoomt)
    pw, ph = SW - lw, CH
    art = cover(int(ph * S * 1.18), 0)
    left = (art.width - pw * S) // 2
    top = (art.height - ph * S) // 2
    scr.alpha_composite(art.crop((left, top, left + pw * S, top + ph * S)), (lw * S, BAR * S))
    return scr


def screen_coverflow():
    scr = Image.new("RGBA", (SW * S, SH * S), g(BG))
    d = ImageDraw.Draw(scr, "RGBA")
    status_bar(scr, d, "Alben")
    top = BAR
    ch = CH - TOOLBAR                    # contentRect-Höhe 307
    stage_y = top + TOOLBAR
    scr.alpha_composite(vgrad(SW * S, CH * S, [(0, (0.08,) * 3), (1, (0, 0, 0))]), (0, top * S))
    s = round(min(SW * 0.42, ch * 0.56))                      # Cover-Kantenlänge
    center_y = ch * 0.40                                        # Bildmitte in Stage-Koordinaten
    persp = (SW / 2, stage_y + ch / 2)                          # sublayerTransform wirkt um die Stage-Mitte
    dist = max(300, s * 3.2)
    view_center = (SW / 2, stage_y + center_y + s * 0.25)       # CoverView: s × 1.5 s
    # Hinten zuerst zeichnen
    stage = Image.new("RGBA", scr.size, (0, 0, 0, 0))
    for off in [-3, 3, -2, 2, -1, 1, 0]:
        seed = 3 + off
        shade = 0 if off == 0 else min(0.6, 0.25 + abs(off) * 0.07)
        img = cover_with_reflection(int(s * S), seed, int(s * 0.5 * S) - 1, 0.4, shade)
        if off == 0:
            angle, tx, tz = 0.0, 0.0, 0.0
        else:
            sign = 1 if off > 0 else -1
            angle = sign * 1.15
            tx = sign * (s * 0.85 + (abs(off) - 1) * s * 0.36)
            tz = -s * 0.45
        paste_3d(stage, img, view_center, (s, s * 1.5), angle, tx, tz, dist, persp, view_center)
    clip = Image.new("L", scr.size, 0)
    ImageDraw.Draw(clip).rectangle(P(0, stage_y, SW, SH), fill=255)
    stage.putalpha(Image.composite(stage.split()[3], clip, clip))
    scr.alpha_composite(stage)
    toolbar(scr, d, top, right=[lambda dd, x, y, sz: icon_coverflow(dd, x, y, sz, True),
                                lambda dd, x, y, sz: icon_sort(dd, x, y, sz)])
    ts = max(14, round(ch * 0.062))
    ty = stage_y + center_y + s / 2 + s * 0.28
    d.text((SW / 2 * S, ty * S), "Sommerregen", font=font(BOLD, ts), fill=g(1), anchor="mt")
    d.text((SW / 2 * S, (ty + ts * 1.35) * S), "Beispiel-Band", font=font(REG, round(ts * 0.85)), fill=g(0.62), anchor="mt")
    return scr


def screen_nowplaying():
    scr = Image.new("RGBA", (SW * S, SH * S), g(BG))
    d = ImageDraw.Draw(scr, "RGBA")
    status_bar(scr, d, "Wird wiedergegeben")
    top = BAR
    scr.alpha_composite(vgrad(SW * S, CH * S, [(0, (NP_TOP,) * 3), (1, (NP_BOTTOM,) * 3)]), (0, top * S))
    W, H = SW, CH - TOOLBAR             # contentRect
    cy0 = top + TOOLBAR
    dots_h = max(14, round(H * 0.07))
    dots_y = cy0 + H - dots_h - 2
    row_h = max(22, round(H * 0.1))
    row_y = dots_y - row_h
    # Cover (gekippt um 0,42 rad) + Spiegelung
    available = row_y - cy0
    side = round(min(W * 0.4, available * 0.62))
    art_x, art_y = round(W * 0.06), cy0 + round(available * 0.1)
    stage_h = side * 1.4
    img = cover_with_reflection(int(side * S), 1, int((side * 0.4 - 1) * S), 0.35)
    center = (art_x + side / 2, art_y + stage_h / 2)
    paste_3d(scr, img, center, (side, side * 1.4), 0.42, 0, 0, side * 3, center, center)
    # Text rechts
    pad = round(W * 0.05)
    tx = art_x + side + round(W * 0.07)
    tw = W - tx - pad
    ft, fa = font(BOLD, max(14, round(H * 0.06))), font(REG, max(12, round(H * 0.05)))
    th, lh, gap = 22, 18, round(H * 0.012)
    total = th + gap + lh * 3 + gap * 3 + lh
    y = art_y + (side - total) / 2
    d.text((tx * S, y * S), fit_text(d, "Sommerregen", ft, tw * S), font=ft, fill=g(TEXT)); y += th + gap
    d.text((tx * S, y * S), "Beispiel-Band", font=fa, fill=g(TEXT2)); y += lh
    d.text((tx * S, y * S), "Greatest Hits", font=fa, fill=g(TEXT2)); y += lh
    d.text((tx * S, y * S), "\u2605\u2605\u2605\u2605\u2606", font=font(SYM, max(12, round(H * 0.05))), fill=to255(ACCENT))
    y += lh + gap * 3
    d.text((tx * S, y * S), "3 / 12", font=fa, fill=g(TEXT2))
    # Fortschritt
    tf = font(REG, max(12, round(H * 0.048)))
    lw_ = d.textlength("-00:00", font=tf) / S + 4
    d.text((pad * S, (row_y + row_h / 2) * S), "1:24", font=tf, fill=g(TEXT), anchor="lm")
    d.text(((W - pad) * S, (row_y + row_h / 2) * S), "-2:17", font=tf, fill=g(TEXT), anchor="rm")
    sx0, sx1 = pad + lw_ + 6, W - pad - lw_ - 6
    my = row_y + row_h / 2
    d.rounded_rectangle(P(sx0, my - 1.75, sx1, my + 1.75), radius=1.75 * S, fill=g(TRACK))
    kx, kr = sx0 + (sx1 - sx0) * 0.38, 8
    shadow = Image.new("RGBA", scr.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).ellipse(P(kx - kr, my - kr + 1, kx + kr, my + kr + 1), fill=(0, 0, 0, 90))
    scr.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(2 * S)))
    d.ellipse(P(kx - kr, my - kr, kx + kr, my + kr), fill=g(1))
    # Seitenpunkte
    for i in range(4):
        x = W / 2 - 1.5 * 19 + i * 19
        d.ellipse(P(x - 3.5, dots_y + dots_h / 2 - 3.5, x + 3.5, dots_y + dots_h / 2 + 3.5),
                  fill=g(TEXT if i == 0 else TRACK))
    toolbar(scr, d, top, left_extra=icon_quote, right=[icon_shuffle, icon_repeat])
    return scr


def screen_radio():
    """Radio → Weltradio: Senderliste mit Untertitel, Signalbalken + dB (wie MenuCell mit withSignal)."""
    scr = Image.new("RGBA", (SW * S, SH * S), g(BG))
    d = ImageDraw.Draw(scr, "RGBA")
    status_bar(scr, d, "Weltradio")
    toolbar(scr, d, BAR, right=(icon_sort,))
    rows = [("NDR 1 SH HL", "DAB+ 9A", 4, 15), ("Ostseewelle HL", "DAB+ 9D", 4, 14), ("R.SH", "UKW 101,5", 5, 41),
            ("NDR 90,3", "DAB+ 10A", 2, 9), ("N-JOY", "DAB+ 9A", 4, 15), ("Dlf Kultur", "DAB+ 5C", 3, 10)]
    rh, pad = 54, 14
    y0 = BAR + TOOLBAR
    f1, f2, f3 = font(SEMI, 17), font(REG, 12), font(REG, 11)
    green = (int(0.30 * 255), int(0.80 * 255), int(0.45 * 255), 255)
    for i, (name, sub, bars, db) in enumerate(rows):
        y = y0 + i * rh
        if i == 0:
            scr.alpha_composite(vgrad(SW * S, rh * S, [(0, SEL_TOP), (1, SEL_BOTTOM)]), (0, y * S))
            fg, fg2, on, off = g(1), g(1, 200), g(1), g(1, 80)
        else:
            d.rectangle(P(0, y, SW, y + rh), fill=g(ROW_ODD if i % 2 else ROW_EVEN))
            fg, fg2, on, off = g(TEXT), g(TEXT2), green, g(0.30)
        d.text((pad * S, (y + rh / 2 - 9) * S), fit_text(d, name, f1, (SW - 2 * pad - 80) * S), font=f1, fill=fg, anchor="lm")
        d.text((pad * S, (y + rh / 2 + 11) * S), sub, font=f2, fill=fg2, anchor="lm")
        d.text(((SW - pad) * S, (y + rh / 2) * S), f"{db} dB", font=f3, fill=fg2, anchor="rm")
        bx, base = SW - pad - 34 - 22, y + rh / 2 + 7
        for k in range(5):
            h = 4 + k * 2.4
            x = bx + k * 4.2
            d.rounded_rectangle(P(x, base - h, x + 2.2, base), radius=S, fill=on if k < bars else off)
    return scr


# --- Gerät ---

def device(screen):
    W, H = 375, 812
    top, bottom = 44, 34
    img = vgrad(W * S, H * S, list(zip(BODY_LOC, BODY)))
    # Lichteffekt in Ruhelage: Schattenseite + diagonaler Glanzstreifen
    shade = gradient_field(W * S, H * S, axial((0.3, 0), (0.7, 1), [(0, (0, 0, 0, 0)), (0.45, (0, 0, 0, 0)), (1, (0, 0, 0, 0.22))]))
    shine = gradient_field(W * S, H * S, axial((0.2, -0.2), (0.8, 0.8),
                                               [(0, (1, 1, 1, 0)), (0.38, (1, 1, 1, 0)), (0.5, (1, 1, 1, 0.10)),
                                                (0.62, (1, 1, 1, 0)), (1, (1, 1, 1, 0))]))
    img.alpha_composite(shade)
    img.alpha_composite(shine)
    d = ImageDraw.Draw(img, "RGBA")
    # Bezel + Bildschirm + Glas-Spiegelung
    bx, by, bw, bh = 16, top, 343, 389
    d.rounded_rectangle(P(bx, by, bx + bw, by + bh), radius=10 * S, fill=g(BEZEL))
    glare = gradient_field(SW * S, SH * S, axial((0, 0), (1, 1), [(0, (1, 1, 1, 0)), (0.3, (1, 1, 1, 0)),
                                                                   (0.42, (1, 1, 1, 0.07)), (0.56, (1, 1, 1, 0)),
                                                                   (1, (1, 1, 1, 0))]))
    scr = screen.copy()
    scr.alpha_composite(glare)
    img.paste(scr, ((bx + 5) * S, (by + 5) * S), rounded_mask(SW * S, SH * S, 3 * S))
    # Click Wheel (dunkel, wie "Automatisch" bei schwarzem Gehäuse)
    wheel_top = by + bh
    area = H - bottom - wheel_top
    dia = round(min(W * 0.70, area * 0.86) + 0.0001)
    r = dia / 2
    cx, cy = W / 2, wheel_top + (area - dia) / 2 + r
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse(P(cx - r, cy - r + 2, cx + r, cy + r + 2), fill=(0, 0, 0, int(255 * 0.55)))
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(6 * S)))
    D = int(dia * S)
    ring = Image.new("RGBA", (D, D), g(WHEEL))
    ring.alpha_composite(gradient_field(D, D, radial((0.38, 0.28), 0.6, [(0, (1, 1, 1, 0.16)), (1, (1, 1, 1, 0))])))
    ring.alpha_composite(gradient_field(D, D, radial((0.668, 0.808), 0.75, [(0, (0, 0, 0, 0.18)), (1, (0, 0, 0, 0))])))
    img.paste(ring, (int((cx - r) * S), int((cy - r) * S)), circle_mask(D))
    cr = r * 0.35
    CD = int(2 * cr * S)
    btn = vgrad(CD, CD, [(0, (CENTER_TOP,) * 3), (1, (CENTER_BOTTOM,) * 3)])
    img.paste(btn, (int((cx - cr) * S), int((cy - cr) * S)), circle_mask(CD))
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse(P(cx - cr, cy - cr, cx + cr, cy + cr), outline=g(CENTER_RIM), width=S)
    lab = g(WHEEL_LABEL)
    d.text((cx * S, (cy - r * 0.75) * S), "MENU", font=font(BOLD, round(r * 0.135)), fill=lab, anchor="mm")
    iw, ih = r * 0.21, r * 0.105
    next_icon(d, cx + r * 0.77, cy, iw, ih, lab)
    next_icon(d, cx - r * 0.77, cy, iw, ih, lab, prev=True)
    playpause(d, cx, cy + r * 0.77, iw, ih, lab)
    d.rounded_rectangle(P(W / 2 - 67, H - 13, W / 2 + 67, H - 8), radius=3 * S, fill=g(0.85))
    return img


# --- App-Icon ---

def make_icon(size):
    big = 1024
    body = vgrad(big, big, [(0, BODY[1]), (0.55, BODY[2]), (1, (0.02, 0.02, 0.025))])
    body.alpha_composite(gradient_field(big, big, axial((0.2, -0.2), (0.8, 0.8),
                                                        [(0, (1, 1, 1, 0)), (0.36, (1, 1, 1, 0)), (0.5, (1, 1, 1, 0.12)),
                                                         (0.64, (1, 1, 1, 0)), (1, (1, 1, 1, 0))]), scale=16))
    d = ImageDraw.Draw(body, "RGBA")
    # Bildschirm mit Statusleiste, Auswahlbalken und Zeilen
    d.rounded_rectangle([232, 84, 792, 476], radius=30, fill=g(BEZEL))
    sx0, sy0, sx1, sy1 = 252, 104, 772, 456
    d.rectangle([sx0, sy0, sx1, sy1], fill=g(BG))
    d.rectangle([sx0, sy0, sx1, sy0 + 34], fill=g(STATUS_TOP))
    rows = [(sy0 + 34 + i * 70) for i in range(5)]
    for i, y in enumerate(rows):
        y1 = min(y + 70, sy1)
        if i == 0:
            body.alpha_composite(vgrad(sx1 - sx0, 70, [(0, SEL_TOP), (1, SEL_BOTTOM)]), (sx0, y))
            d.rectangle([sx0 + 30, y + 26, sx0 + 330, y + 44], fill=g(1))
        else:
            d.rectangle([sx0, y, sx1, y1], fill=g(ROW_ODD if i % 2 else ROW_EVEN))
            if y + 44 < sy1:
                d.rectangle([sx0 + 30, y + 26, sx0 + 330 - i * 40, y + 44], fill=g(0.55))
    # Click Wheel
    cx, cy, r = 512, 750, 230
    sh = Image.new("RGBA", body.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse([cx - r, cy - r + 8, cx + r, cy + r + 8], fill=(0, 0, 0, 160))
    body.alpha_composite(sh.filter(ImageFilter.GaussianBlur(14)))
    D = 2 * r
    ring = Image.new("RGBA", (D, D), g(WHEEL))
    ring.alpha_composite(gradient_field(D, D, radial((0.38, 0.28), 0.6, [(0, (1, 1, 1, 0.2)), (1, (1, 1, 1, 0))])))
    body.paste(ring, (cx - r, cy - r), circle_mask(D))
    cr = int(r * 0.36)
    body.paste(vgrad(2 * cr, 2 * cr, [(0, (CENTER_TOP,) * 3), (1, (CENTER_BOTTOM,) * 3)]), (cx - cr, cy - cr), circle_mask(2 * cr))
    d = ImageDraw.Draw(body, "RGBA")
    d.ellipse([cx - cr, cy - cr, cx + cr, cy + cr], outline=g(CENTER_RIM), width=3)
    return body.convert("RGB").resize((size, size), Image.LANCZOS)


if __name__ == "__main__":
    # App-Icons
    iconset = os.path.join(ROOT, "iPod2Phone", "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(iconset, exist_ok=True)
    specs = [("20x20", "2x", 40), ("20x20", "3x", 60), ("29x29", "2x", 58), ("29x29", "3x", 87),
             ("40x40", "2x", 80), ("40x40", "3x", 120), ("60x60", "2x", 120), ("60x60", "3x", 180)]
    master = make_icon(1024)
    images = []
    for sz, sc, px in specs:
        name = f"icon-{px}.png"
        master.resize((px, px), Image.LANCZOS).save(os.path.join(iconset, name))
        images.append({"idiom": "iphone", "size": sz, "scale": sc, "filename": name})
    master.save(os.path.join(iconset, "icon-1024.png"))
    images.append({"idiom": "ios-marketing", "size": "1024x1024", "scale": "1x", "filename": "icon-1024.png"})
    with open(os.path.join(iconset, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": {"version": 1, "author": "xcode"}}, f, indent=2)
    with open(os.path.join(ROOT, "iPod2Phone", "Assets.xcassets", "Contents.json"), "w") as f:
        json.dump({"info": {"version": 1, "author": "xcode"}}, f, indent=2)

    # Vorschau: Hauptmenü, Cover Flow, Wird wiedergegeben, Radio (Weltradio)
    devices = [device(screen_menu()), device(screen_coverflow()), device(screen_nowplaying()), device(screen_radio())]
    gap = 60
    w0, h0 = devices[0].size
    n = len(devices)
    sheet = Image.new("RGB", (w0 * n + gap * (n + 1), h0 + gap * 2), (245, 245, 247))
    for i, dev in enumerate(devices):
        sheet.paste(dev.convert("RGB"), (gap + i * (w0 + gap), gap))
    os.makedirs(os.path.join(ROOT, "docs"), exist_ok=True)
    out = os.path.join(ROOT, "docs", "mockup.png")
    sheet.resize((sheet.width // 3, sheet.height // 3), Image.LANCZOS).save(out, optimize=True)
    print(out)
