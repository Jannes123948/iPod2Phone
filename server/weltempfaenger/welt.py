"""Weltempfang: Bandplan für Lang-, Mittel- und Kurzwelle und Amateurfunk, und wie der Stick dafür gestartet wird.

Unter 24 MHz kommt der Tuner der meisten Sticks nicht. WELT_KW sagt, wie es trotzdem geht:
  auto     RTL-SDR Blog V4 → tuner, sonst → q
  q / i    Direktabtastung am Q- oder I-Eingang (RTL-SDR Blog V3: q)
  tuner    der Stick kann es selbst (RTL-SDR Blog V4)
  125      Aufwärtsmischer davor, der um so viele MHz verschiebt
  aus      kein Empfang unter 24 MHz
"""
import os
from pathlib import Path

KW = os.environ.get("WELT_KW", "auto").strip().lower() or "auto"
RATE = 192000               # IQ-Proben je Sekunde für demod.py
FENSTER = 0.07              # MHz um die Mitte, in denen ohne Neustart des Sticks umgestellt wird
# rtl_fm rundet beim Verschieben ungleich und erzeugt genau auf seiner Mitte einen Schein-Träger. Darum steht der Stick
# immer etwas neben der gewünschten Frequenz, weiter weg als der breiteste Durchlass.
NEBEN = 0.0125              # MHz
MODI = ("am", "usb", "lsb", "cw", "nfm")
# Rundfunk, Kurzwelle und Amateurfunk. Anderes (Behörden, Flugfunk …) bleibt absichtlich draußen.
BEREICHE = ((0.148, 30.0), (50.0, 52.0), (144.0, 146.0), (430.0, 440.0), (1240.0, 1300.0))

# Name, von, bis (MHz), Raster (kHz)
RUNDFUNK = (
    ("Langwelle", 0.153, 0.279, 9), ("Mittelwelle", 0.531, 1.602, 9),
    ("75-m-Band", 3.9, 4.0, 5), ("60-m-Band", 4.75, 5.06, 5), ("49-m-Band", 5.9, 6.2, 5), ("41-m-Band", 7.2, 7.45, 5),
    ("31-m-Band", 9.4, 9.9, 5), ("25-m-Band", 11.6, 12.1, 5), ("22-m-Band", 13.57, 13.87, 5), ("19-m-Band", 15.1, 15.83, 5),
    ("16-m-Band", 17.48, 17.9, 5), ("15-m-Band", 18.9, 19.02, 5), ("13-m-Band", 21.45, 21.85, 5), ("11-m-Band", 25.67, 26.1, 5))

# Feste Einträge: (Gruppe, MHz, Betriebsart, Name)
FEST = (
    ("Langwelle", 0.225, "am", "Polskie Radio"),
    ("75-m-Band", 3.955, "am", "Channel 292"), ("49-m-Band", 6.07, "am", "Channel 292"),
)
FUNK = (
    ("160 m", 1.85, "lsb", "Sprechfunk"), ("160 m", 1.82, "cw", "Morsen"),
    ("80 m", 3.7, "lsb", "Sprechfunk, abends"), ("80 m", 3.76, "lsb", "Notfunk Region 1"), ("80 m", 3.55, "cw", "Morsen"),
    ("60 m", 5.354, "usb", "Sprechfunk"),
    ("40 m", 7.15, "lsb", "Sprechfunk"), ("40 m", 7.11, "lsb", "Notfunk Region 1"), ("40 m", 7.02, "cw", "Morsen"),
    ("30 m", 10.115, "cw", "Morsen"),
    ("20 m", 14.2, "usb", "Sprechfunk, tagsüber weltweit"), ("20 m", 14.3, "usb", "Notfunk weltweit"),
    ("20 m", 14.03, "cw", "Morsen"),
    ("17 m", 18.14, "usb", "Sprechfunk"), ("15 m", 21.28, "usb", "Sprechfunk"), ("12 m", 24.95, "usb", "Sprechfunk"),
    ("10 m", 28.5, "usb", "Sprechfunk"), ("10 m", 29.6, "nfm", "FM-Anruf"),
    ("6 m", 50.15, "usb", "Sprechfunk"),
    ("2 m", 145.5, "nfm", "FM-Anruf"), ("2 m", 144.3, "usb", "SSB-Anruf"), ("2 m", 145.8, "nfm", "Raumstation ISS"),
    ("70 cm", 433.5, "nfm", "FM-Anruf"), ("70 cm", 432.2, "usb", "SSB-Anruf"),
    ("23 cm", 1297.5, "nfm", "FM-Anruf"),
)


def khz(mhz):
    t = f"{mhz * 1000:.2f}".rstrip("0").rstrip(".").replace(".", ",")
    return f"{t} kHz"


def freq_text(mhz):
    if mhz < 30:
        return khz(mhz)
    return f"{mhz:.4f}".rstrip("0").rstrip(".").replace(".", ",") + " MHz"


def erlaubt(mhz):
    return any(a <= mhz <= b for a, b in BEREICHE)


def band_name(mhz):
    for name, von, bis, _ in RUNDFUNK:
        if von - 0.005 <= mhz <= bis + 0.005:
            return name
    return ""


def liste(gefunden):
    """Senderliste: feste Einträge plus das, was der letzte Suchlauf im Rundfunk gehört hat."""
    aus = []
    for band, von, bis, _ in RUNDFUNK:
        eintraege = {f: {"name": n, "mode": m} for g, f, m, n in FEST if g == band}
        for e in gefunden:
            f = e.get("freq")
            if isinstance(f, (int, float)) and band_name(f) == band:
                eintraege.setdefault(f, {"name": freq_text(f), "mode": "am"})["db"] = e.get("db")
        if not eintraege:
            mitte = round((von + bis) / 2, 3)
            eintraege[mitte] = {"name": "Bandmitte", "mode": "am"}
        aus += [{"art": "rundfunk", "gruppe": band, "freq": f, **e} for f, e in sorted(eintraege.items())]
    return aus + [{"art": "funk", "gruppe": f"Amateurfunk {g}", "freq": f, "mode": m, "name": f"{g} {n}"}
                  for g, f, m, n in FUNK]


def stick_v4():
    """RTL-SDR Blog V4: mischt Kurzwelle selbst hoch."""
    try:
        return any((d / "product").read_text().strip().startswith("Blog V4")
                   for d in Path("/sys/bus/usb/devices").iterdir() if (d / "product").exists())
    except OSError:
        return False


def rtl_iq(mhz, rate, gain, filtern=True):
    """rtl_fm-Aufruf, der rohe IQ-Proben (2 × 16 Bit) um diese Frequenz liefert. ValueError, wenn der Stick das nicht kann."""
    args, art = [], KW
    if mhz < 24:
        if art == "auto":
            art = "tuner" if stick_v4() else "q"
        if art in ("q", "i"):
            args, gain = ["-E", "direct2" if art == "q" else "direct"], 0      # ohne Tuner keine Verstärkung
        elif art != "tuner":
            try:
                mhz += float(art.replace(",", "."))
            except ValueError:
                raise ValueError("Empfang unter 24 MHz ist abgeschaltet (WELT_KW)")
    if gain > 0:
        args += ["-g", f"{gain:g}"]
    if filtern:
        args += ["-F", "9"]
    return ["rtl_fm", "-M", "raw", "-f", str(round(mhz * 1e6)), "-s", str(rate), *args, "-"]
