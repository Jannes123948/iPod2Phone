"""Erzeugt App-Icons und eine Mockup-Skizze für iPod2Phone (Maße wie in IPodViewController)."""
import json, os, sys, math
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = sys.argv[1]
FONTS = r"C:\Windows\Fonts"
S = 3  # Retina-Faktor


def font(name, size):
    return ImageFont.truetype(os.path.join(FONTS, name), int(size * S))


REG, SEMI, BOLD = "segoeui.ttf", "seguisb.ttf", "segoeuib.ttf"


def vgrad(size, stops):
    w, h = size
    img = Image.new("RGB", size)
    px = img.load()
    for y in range(h):
        t = y / max(1, h - 1)
        for i in range(len(stops) - 1):
            (t0, c0), (t1, c1) = stops[i], stops[i + 1]
            if t0 <= t <= t1:
                f = (t - t0) / max(1e-6, t1 - t0)
                c = tuple(int(c0[k] + (c1[k] - c0[k]) * f) for k in range(3))
                break
        for x in range(w):
            px[x, y] = c
    return img


def g(v):
    return (int(v * 255),) * 3


def R(*a):
    return [int(v * S) for v in a]


def tri(d, x, y, w, h, fill, flip=False):
    pts = [(x, y), (x + w, y + h / 2), (x, y + h)]
    if flip:
        pts = [(x + w, y), (x, y + h / 2), (x + w, y + h)]
    d.polygon([(px * S, py * S) for px, py in pts], fill=fill)


def next_icon(d, cx, cy, w, h, fill, prev=False):
    bar = w * 0.12
    tw = (w - bar) / 2
    x0 = cx - w / 2
    y0 = cy - h / 2
    if not prev:
        tri(d, x0, y0, tw, h, fill)
        tri(d, x0 + tw, y0, tw, h, fill)
        d.rectangle(R(x0 + w - bar, y0, x0 + w, y0 + h), fill=fill)
    else:
        d.rectangle(R(x0, y0, x0 + bar, y0 + h), fill=fill)
        tri(d, x0 + bar, y0, tw, h, fill, flip=True)
        tri(d, x0 + bar + tw, y0, tw, h, fill, flip=True)


def playpause(d, cx, cy, w, h, fill):
    x0, y0 = cx - w / 2, cy - h / 2
    tri(d, x0, y0, w * 0.48, h, fill)
    px = x0 + w * 0.58
    pw = w * 0.42
    bw = pw * 0.36
    d.rectangle(R(px, y0, px + bw, y0 + h), fill=fill)
    d.rectangle(R(px + pw - bw, y0, px + pw, y0 + h), fill=fill)


def artwork(w, h):
    """Platzhalter-Cover (kein echtes Albumcover)."""
    img = vgrad((int(w * S), int(h * S)), [(0, (40, 52, 90)), (0.5, (120, 60, 110)), (1, (230, 140, 70))])
    d = ImageDraw.Draw(img)
    for i in range(6):
        r = (20 + i * 22) * S
        d.ellipse([img.width * 0.6 - r, img.height * 0.35 - r, img.width * 0.6 + r, img.height * 0.35 + r],
                  outline=(255, 255, 255, 40), width=int(1.5 * S))
    f = font("seguisym.ttf", min(w, h) * 0.32)
    d.text((img.width / 2, img.height / 2), "♫", font=f, fill=(255, 255, 255), anchor="mm")
    return img


def device(screen_kind):
    W, H = 375, 812
    top, bottom = 44, 34
    img = vgrad((W * S, H * S), [(0, g(.74)), (.1, g(.93)), (.55, g(.86)), (1, g(.42))])
    d = ImageDraw.Draw(img)
    bx, by, bw, bh = 16, top, 343, 389
    d.rounded_rectangle(R(bx, by, bx + bw, by + bh), radius=10 * S, fill=g(.17))
    sx, sy, sw, sh = bx + 5, by + 5, bw - 10, bh - 10
    scr = Image.new("RGB", (sw * S, sh * S), "white")
    sd = ImageDraw.Draw(scr)
    barH = 24
    # Statusleiste
    sb = vgrad((sw * S, barH * S), [(0, g(.97)), (1, g(.84))])
    scr.paste(sb, (0, 0))
    sd.line([(0, barH * S - 1), (sw * S, barH * S - 1)], fill=g(.55), width=2)
    title = "Menü" if screen_kind == "menu" else "Wird wiedergegeben"
    sd.text((11 * S, barH * S / 2), title, font=font(REG, 14 if screen_kind == "menu" else 12.5), fill=g(.05), anchor="lm")
    sd.text((sw * S / 2, barH * S / 2), "12:46", font=font(REG, 15), fill=g(.05), anchor="mm")
    # Akku
    ax = sw - 11 - 26
    sd.rounded_rectangle(R(ax, 6.5, ax + 24, 17.5), radius=2 * S, outline=g(.05), width=int(1.5 * S))
    sd.rectangle(R(ax + 24.5, 9.5, ax + 26, 14.5), fill=g(.05))
    sd.rectangle(R(ax + 2.5, 9, ax + 17, 15), fill=g(.05))
    # Play-Symbol + Lautsprecher
    tri(sd, ax - 21, 7, 9, 10, g(.05))
    spx = ax - 41
    sd.polygon([(spx * S, 9 * S), ((spx + 3.5) * S, 9 * S), ((spx + 8) * S, 6 * S), ((spx + 8) * S, 18 * S),
                ((spx + 3.5) * S, 15 * S), (spx * S, 15 * S)], fill=g(.05))

    ch = sh - barH
    if screen_kind == "menu":
        rowH = 50
        lw = 167
        items = ["Wiedergabelisten", "Interpreten", "Alben", "Titel", "Genres",
                 "Einstellungen", "Titel mischen", "Wird wiedergegeben"]
        f = font(SEMI, 19)
        for i, it in enumerate(items):
            y = barH + i * rowH
            if i == 0:
                sel = vgrad((lw * S, rowH * S), [(0, (112, 163, 230)), (1, (54, 105, 176))])
                scr.paste(sel, (0, y * S))
                col, cc = (255, 255, 255), (255, 255, 255)
            else:
                sd.rectangle(R(0, y, lw, y + rowH), fill=g(.925) if i % 2 else (255, 255, 255))
                col, cc = g(.05), g(.74)
            txt = it
            while sd.textlength(txt, font=f) > (lw - 40) * S and len(txt) > 3:
                txt = txt[:-1]
            sd.text((15 * S, (y + rowH / 2) * S), txt, font=f, fill=col, anchor="lm")
            cx = lw - 15 - 9
            cy = y + rowH / 2
            sd.line([(cx * S, (cy - 6.5) * S), ((cx + 7) * S, cy * S), (cx * S, (cy + 6.5) * S)],
                    fill=cc, width=int(2.2 * S), joint="curve")
        art = artwork(sw - lw, ch).resize(((sw - lw) * S, ch * S))
        scr.paste(art, (lw * S, barH * S))
    else:
        bg = vgrad((sw * S, ch * S), [(0, (255, 255, 255)), (1, g(.87))])
        scr.paste(bg, (0, barH * S))
        W2, H2 = sw, ch
        oy = barH
        sd.text((W2 * .05 * S, (oy + H2 * .03 + 12) * S), "3 von 12", font=font(REG, 14), fill=g(.4), anchor="lm")
        side = min(W2 * .42, H2 * .5)
        ax0, ay0 = W2 * .06, oy + H2 * .14
        art = artwork(side, side).resize((int(side * S), int(side * S)))
        scr.paste(art, (int(ax0 * S), int(ay0 * S)))
        # Spiegelung
        rh = side * .3
        refl = art.transpose(Image.FLIP_TOP_BOTTOM).crop((0, 0, art.width, int(rh * S)))
        mask = Image.new("L", refl.size)
        mp = mask.load()
        for y in range(refl.height):
            a = int(255 * 0.35 * (1 - y / refl.height))
            for x in range(refl.width):
                mp[x, y] = a
        base = scr.crop((int(ax0 * S), int((ay0 + side + 1) * S), int(ax0 * S) + refl.width, int((ay0 + side + 1) * S) + refl.height))
        scr.paste(Image.composite(refl, base, mask), (int(ax0 * S), int((ay0 + side + 1) * S)))
        tx = ax0 + side + W2 * .05
        ty = ay0 + side / 2 - 34
        sd.text((tx * S, ty * S), "Sommerregen", font=font(BOLD, 18), fill=g(.05))
        sd.text((tx * S, (ty + 28) * S), "Beispiel-Band", font=font(REG, 16), fill=g(.05))
        sd.text((tx * S, (ty + 50) * S), "Greatest Hits", font=font(REG, 16), fill=g(.4))
        barY = oy + H2 * .8
        bh2 = 12
        x0, x1 = W2 * .05, W2 * .95
        tr = vgrad((int((x1 - x0) * S), bh2 * S), [(0, g(.8)), (1, g(.97))])
        m = Image.new("L", tr.size, 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, tr.width - 1, tr.height - 1], radius=bh2 * S // 2, fill=255)
        fillw = int(tr.width * .38)
        fl = vgrad((fillw, bh2 * S), [(0, (112, 163, 230)), (1, (54, 105, 176))])
        tr.paste(fl, (0, 0))
        scr.paste(tr, (int(x0 * S), int(barY * S)), m)
        sd.rounded_rectangle([x0 * S, barY * S, x1 * S, (barY + bh2) * S], radius=bh2 * S // 2, outline=g(.55), width=2)
        sd.text((x0 * S, (barY + bh2 + 4) * S), "1:24", font=font(SEMI, 15), fill=g(.05))
        sd.text((x1 * S, (barY + bh2 + 4) * S), "-2:17", font=font(SEMI, 15), fill=g(.05), anchor="ra")
    img.paste(scr, (sx * S, sy * S))

    # Click Wheel
    cx, cy, r = 56 + 131.5, 474 + 131.5, 131.5
    shadow = Image.new("L", img.size, 0)
    ImageDraw.Draw(shadow).ellipse(R(cx - r, cy - r + 2, cx + r, cy + r + 2), fill=70)
    shadow = shadow.filter(ImageFilter.GaussianBlur(6 * S))
    img.paste((0, 0, 0), (0, 0), shadow)
    d = ImageDraw.Draw(img)
    d.ellipse(R(cx - r, cy - r, cx + r, cy + r), fill=(255, 255, 255))
    cr = r * .35
    cb = vgrad((int(2 * cr * S), int(2 * cr * S)), [(0, g(.70)), (1, g(.90))])
    cm = Image.new("L", cb.size, 0)
    ImageDraw.Draw(cm).ellipse([0, 0, cb.width - 1, cb.height - 1], fill=255)
    img.paste(cb, (int((cx - cr) * S), int((cy - cr) * S)), cm)
    d.ellipse(R(cx - cr, cy - cr, cx + cr, cy + cr), outline=g(.8), width=2)
    lab = g(.40)
    d.text((cx * S, (cy - r * .75) * S), "MENU", font=font(BOLD, r * .135 * 1.05), fill=lab, anchor="mm")
    iw, ih = r * .21, r * .105
    next_icon(d, cx + r * .77, cy, iw, ih, lab)
    next_icon(d, cx - r * .77, cy, iw, ih, lab, prev=True)
    playpause(d, cx, cy + r * .77, iw, ih, lab)
    # Home-Indikator
    d.rounded_rectangle(R(W / 2 - 67, H - 13, W / 2 + 67, H - 8), radius=3 * S, fill=g(.25))
    return img


def make_icon(size):
    big = 1024
    img = vgrad((big, big), [(0, g(.95)), (1, g(.62))])
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([250, 90, 774, 470], radius=26, fill=g(.15))
    scr = vgrad((480, 336), [(0, (112, 163, 230)), (1, (54, 105, 176))])
    img.paste(scr, (272, 112))
    for i in range(3):
        d.rectangle([300, 150 + i * 90, 600 - i * 60, 190 + i * 90], fill=(255, 255, 255))
    d.ellipse([292, 520, 732, 960], fill=(255, 255, 255), outline=g(.7), width=4)
    d.ellipse([435, 663, 589, 817], fill=g(.8))
    return img.resize((size, size), Image.LANCZOS)


# --- App-Icons ---
iconset = os.path.join(ROOT, "iPod2Phone", "Assets.xcassets", "AppIcon.appiconset")
os.makedirs(iconset, exist_ok=True)
specs = [("20x20", "2x", 40), ("20x20", "3x", 60), ("29x29", "2x", 58), ("29x29", "3x", 87),
         ("40x40", "2x", 80), ("40x40", "3x", 120), ("60x60", "2x", 120), ("60x60", "3x", 180)]
images = []
for sz, sc, px in specs:
    name = f"icon-{px}.png"
    make_icon(px).save(os.path.join(iconset, name))
    images.append({"idiom": "iphone", "size": sz, "scale": sc, "filename": name})
make_icon(1024).save(os.path.join(iconset, "icon-1024.png"))
images.append({"idiom": "ios-marketing", "size": "1024x1024", "scale": "1x", "filename": "icon-1024.png"})
with open(os.path.join(iconset, "Contents.json"), "w") as f:
    json.dump({"images": images, "info": {"version": 1, "author": "xcode"}}, f, indent=2)
with open(os.path.join(ROOT, "iPod2Phone", "Assets.xcassets", "Contents.json"), "w") as f:
    json.dump({"info": {"version": 1, "author": "xcode"}}, f, indent=2)

# --- Skizze: Hauptmenü + Wird wiedergegeben nebeneinander ---
a, b = device("menu"), device("np")
gap = 60
sheet = Image.new("RGB", (a.width * 2 + gap * 3, a.height + gap * 2), (245, 245, 247))
sheet.paste(a, (gap, gap))
sheet.paste(b, (a.width + gap * 2, gap))
os.makedirs(os.path.join(ROOT, "docs"), exist_ok=True)
out = os.path.join(ROOT, "docs", "mockup.png")
sheet.resize((sheet.width // 2, sheet.height // 2), Image.LANCZOS).save(out)
print(out)
