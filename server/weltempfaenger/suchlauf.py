#!/usr/bin/env python3
"""Sendersuchlauf: findet UKW- und DAB+-Sender mit Namen und Empfangsstärke und schreibt die Senderliste.

Aufruf: suchlauf.py ZIEL.json [GAIN] [welt]     Fortschritt: je Zeile ein JSON {"pct", "msg", "found"} auf stdout

UKW   rtl_power sucht Spitzen im Band, danach wird jede kurz angehört: Pilotton (dB) und Sendername (RDS).
DAB+  rtl_power sucht Kanäle mit Energie, danach meldet welle-cli Ensemble, Sender und SNR (dB).
welt  nur Lang-, Mittel- und Kurzwelle: sucht im Raster der Rundfunkbänder nach Trägern (dB über dem Rauschen).
"""
import json
import os
import signal
import statistics
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

import numpy as np

import rds
import welt

HOER_SEKUNDEN = 7           # je UKW-Sender höchstens so lange auf den Namen warten
DAB_PORT = int(os.environ.get("WELT_DAB_PORT", "7980"))
DAB_FREQ = {f"{n}{b}": 174.928 + d + i * 1.712
            for n, d in ((5, 0), (6, 7.008), (7, 14), (8, 21.008), (9, 28), (10, 35.008), (11, 42), (12, 49.008))
            for i, b in enumerate("ABCD")}
DAB_FREQ |= {"13A": 230.784, "13B": 232.496, "13C": 234.208, "13D": 235.776, "13E": 237.488, "13F": 239.2}
gefunden = 0


class StickWeg(Exception):
    """Der Stick liefert nichts mehr, zum Beispiel nach einem Wackler am USB-Anschluss."""


class Wache:
    """Beendet ein Programm, das zu lange braucht: rtl_fm bleibt ohne Fehlermeldung stehen, wenn der Stick wegbricht."""
    def __init__(self, prozess, sekunden):
        self.prozess, self.ausgeloest = prozess, False
        self.uhr = threading.Timer(sekunden, self._ende)
        self.uhr.daemon = True
        self.uhr.start()

    def _ende(self):
        self.ausgeloest = True
        self.prozess.kill()

    def fertig(self):
        self.uhr.cancel()
        if self.ausgeloest:
            raise StickWeg


def melde(pct, msg):
    print(json.dumps({"pct": round(pct), "msg": msg, "found": gefunden}, ensure_ascii=False), flush=True)


def spektrum(bereich, sekunden):
    """Ein Durchlauf rtl_power → ([MHz], [dB])."""
    with tempfile.TemporaryDirectory() as ordner:
        datei = os.path.join(ordner, "scan.csv")
        try:
            subprocess.run(["rtl_power", "-f", bereich, "-g", "30", "-i", str(sekunden), "-1", datei],
                           capture_output=True, timeout=120)
            with open(datei) as f:
                zeilen = [z.split(",") for z in f if z.strip()]
        except (OSError, subprocess.TimeoutExpired):
            return [], []
    punkte = {}
    for z in zeilen:                                    # Datum, Zeit, von Hz, bis Hz, Schritt Hz, Proben, dB …
        von, schritt = float(z[2]), float(z[4])
        for i, db in enumerate(z[6:]):
            if np.isfinite(float(db)):
                punkte[(von + i * schritt) / 1e6] = float(db)
    f = sorted(punkte)
    return f, [punkte[x] for x in f]


def ukw_anhoeren(mhz, gain):
    """→ (Name, Pilotton in dB oder None)"""
    g = ["-g", f"{gain:g}"] if gain > 0 else []
    p = subprocess.Popen(["rtl_fm", "-M", "fm", "-l", "0", "-A", "std", "-F", "9", "-s", str(rds.MPX_RATE),
                          "-f", f"{mhz:.3f}M", *g, "-"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    dekoder, pilot = rds.RdsDecoder(), []
    wache = Wache(p, HOER_SEKUNDEN + 15)
    try:
        for n in range(HOER_SEKUNDEN * 2):
            roh = p.stdout.read(rds.MPX_RATE)           # 0,5 s
            if len(roh) < rds.MPX_RATE:
                break
            x = np.frombuffer(roh[:len(roh) // 2 * 2], dtype="<i2")
            if n:                                       # der erste Block ist Einschwingen
                pilot.append(rds.pilot_quality(x))
            dekoder.process(x)
            i = dekoder.info()
            if (i["ps"] and i["stable"] and n >= 4) or (n >= 5 and statistics.median(pilot) < 3 and not i["synced"]):
                break
    finally:
        p.terminate()
        try:
            p.wait(timeout=4)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait()
        time.sleep(0.4)                                 # der Stick braucht einen Moment bis zum nächsten Öffnen
    wache.fertig()
    return dekoder.info()["ps"], round(statistics.median(pilot), 1) if pilot else None


def ukw(gain):
    global gefunden
    melde(2, "UKW-Band wird abgetastet")
    f, db = spektrum("87.4M:108.1M:10k", 4)
    if not f:
        return None
    boden = statistics.median(db)
    raster = {}
    for x, d in zip(f, db):
        k = round(x * 10)
        if 875 <= k <= 1080:
            raster[k] = max(raster.get(k, -999), d)
    # echte Spitzen: stärker als die Nachbarn ±200 kHz und deutlich über dem Rauschen
    spitzen = [k for k, d in raster.items()
               if d > boden + 8 and all(d >= raster.get(k + n, -999) for n in (-2, -1, 1, 2))]
    liste = []
    for n, k in enumerate(spitzen):
        melde(5 + 45 * n / len(spitzen), f"UKW {k / 10:.1f} MHz".replace(".", ","))
        name, pilot = ukw_anhoeren(k / 10, gain)
        if name or (pilot or 0) >= 6:                   # ohne Pilotton und RDS: Störung oder Spiegelsender
            liste.append({"freq": k / 10, "name": name, "pilot": pilot})
            gefunden += 1
    return liste


def text(s):
    """Manche welle-cli-Fassungen liefern Umlaute doppelt kodiert."""
    try:
        return s.encode("latin-1").decode("utf-8").strip()
    except UnicodeError:
        return s.strip()


def dab():
    global gefunden
    melde(50, "DAB+-Band wird abgetastet")
    f, db = spektrum("174M:240.5M:25k", 3)
    kanaele = list(DAB_FREQ)
    if f:
        pegel = {}
        for k, mhz in DAB_FREQ.items():
            block = [d for x, d in zip(f, db) if abs(x - mhz) < 0.7]
            pegel[k] = statistics.fmean(block) if block else -999
        boden = statistics.median(pegel.values())
        kanaele = sorted((k for k in pegel if pegel[k] > boden + 2), key=lambda k: -pegel[k])
    if not kanaele:
        return []
    time.sleep(1)
    basis = f"http://127.0.0.1:{DAB_PORT}"
    p = subprocess.Popen(["welle-cli", "-T", "-c", kanaele[0], "-w", str(DAB_PORT), "-g", "-1"],      # -1 = regelt selbst
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    liste = []
    try:
        for n, kanal in enumerate(kanaele):
            melde(55 + 44 * n / len(kanaele), f"DAB+ Kanal {kanal}")
            if n:                                       # nur umschalten, nicht neu starten: schont den Stick
                try:
                    urllib.request.urlopen(urllib.request.Request(basis + "/channel", data=kanal.encode(), method="POST"),
                                           timeout=5).close()
                except OSError:
                    continue
            ergebnis, vorher = None, -1
            for versuch in range(8):                    # bis 16 s auf Senderliste warten
                time.sleep(2)
                if p.poll() is not None:
                    return liste or None
                try:
                    with urllib.request.urlopen(basis + "/mux.json", timeout=3) as r:
                        mux = json.load(r)
                    label, snr = text(mux["ensemble"]["label"]["label"]), float(mux["demodulator"]["snr"])
                    dienste = [d for d in mux.get("services", []) if d.get("url_mp3")]
                except (OSError, ValueError, KeyError, TypeError):
                    continue
                if label and dienste:
                    ergebnis = {"channel": kanal, "ensemble": label, "snr": round(snr, 1), "services": sorted(
                        ({"sid": d["url_mp3"].rsplit("/", 1)[-1], "name": text(d["label"]["label"])} for d in dienste),
                        key=lambda d: d["name"].lower())}
                    if len(dienste) == vorher:
                        break
                    vorher = len(dienste)
                elif versuch >= 3 and snr < 3:
                    break
            if ergebnis and all(e["ensemble"] != ergebnis["ensemble"] or e["services"] != ergebnis["services"] for e in liste):
                liste.append(ergebnis)
                gefunden += len(ergebnis["services"])
    finally:
        p.terminate()
        try:
            p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            p.kill()
    return liste


def schreiben(ziel, daten):
    with open(ziel + ".neu", "w", encoding="utf-8") as f:
        json.dump(daten, f, ensure_ascii=False, indent=1)
    os.replace(ziel + ".neu", ziel)


IQ_RATE, IQ_HALB = 1200000, 0.27     # je Abschnitt ± so viele MHz: darüber faltet rtl_fm, bei +0,3 liegt sein Gleichanteil
FFT = 2048


def iq_spektrum(mhz, sekunden=1.5):
    """Mittleres Spektrum um eine Frequenz → ([MHz], [dB]) oder None."""
    p = subprocess.Popen(welt.rtl_iq(mhz, IQ_RATE, 0, filtern=False), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    summe, n = np.zeros(FFT), 0
    fenster = np.hanning(FFT)
    wache = Wache(p, 25)
    try:
        p.stdout.read(IQ_RATE * 4 // 2)                 # 0,5 s Einschwingen
        while n < sekunden * 10:
            roh = p.stdout.read(IQ_RATE // 10 // FFT * FFT * 4)
            if len(roh) < IQ_RATE // 10 // FFT * FFT * 4:
                break
            x = np.frombuffer(roh, "<i2").astype(np.float32).view(np.complex64)
            x = (x - x.mean()).reshape(-1, FFT)     # Schein-Träger von rtl_fm auf der Mitte
            summe += (np.abs(np.fft.fft(x * fenster, axis=1)) ** 2).mean(axis=0)
            n += 1
    finally:
        p.terminate()
        try:
            p.wait(timeout=4)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait()
        time.sleep(0.4)
    wache.fertig()
    if not n:
        return None
    return mhz + np.fft.fftshift(np.fft.fftfreq(FFT, 1 / IQ_RATE)) / 1e6, 10 * np.log10(np.fft.fftshift(summe / n) + 1e-3)


def traeger(f, db, kanaele):
    """Kanäle mit einem Träger: eine schmale Spitze, die auch aus dem eigenen Seitenband herausragt."""
    boden, liste = float(np.percentile(db[np.abs(f - f[FFT // 2]) < IQ_HALB], 30)), []
    for k in kanaele:
        ab = np.abs(f - k) * 1000
        spitze, daneben = float(db[ab < 1].max()), float(db[(ab > 1.8) & (ab < 3.5)].mean())
        if spitze - boden >= 12 and spitze - daneben >= 8:
            liste.append({"freq": k, "db": round(spitze - boden, 1)})
    return liste


def weltband():
    """→ Liste der Träger in den Rundfunkbändern oder None, wenn der Stick nichts liefert."""
    global gefunden
    teile = []
    for name, von, bis, raster in welt.RUNDFUNK:
        kanaele = [round(von + i * raster / 1000, 3) for i in range(round((bis - von) * 1000 / raster) + 1)]
        n = int((bis - von) // (2 * IQ_HALB)) + 1
        for i in range(n):
            a, b = von + (bis - von) * i / n, von + (bis - von) * (i + 1) / n
            teile.append((name, (a + b) / 2 + raster / 2000, [k for k in kanaele if a <= k < b or (i == n - 1 and k == bis)]))
    liste, da = [], False
    for i, (name, mitte, kanaele) in enumerate(teile):
        melde(1 + 98 * i / len(teile), name)
        s = iq_spektrum(mitte)
        if s:
            da = True
            liste += traeger(*s, kanaele)
            gefunden = len(liste)
    return liste if da else None


def main():
    ziel, gain = sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else 0.0
    try:
        with open(ziel, encoding="utf-8") as f:
            alt = json.load(f)
    except (OSError, ValueError):
        alt = {}
    if sys.argv[3:] == ["welt"]:
        try:
            w = weltband()
        except ValueError as e:
            melde(100, f"Fehler: {e}")
            return 1
        if w is None:
            melde(100, "Fehler: Der Stick antwortet nicht (belegt oder ohne Treiber)")
            return 1
        schreiben(ziel, {"fm": [], "dab": [], **alt, "welt": w})
        melde(100, f"Fertig: {len(w)} Sender auf Lang-, Mittel- und Kurzwelle")
        return 0
    fm, d = ukw(gain), dab()
    if fm is None and d is None:
        melde(100, "Fehler: Der Stick antwortet nicht (belegt oder ohne Treiber)")
        return 1
    # None = dieser Teil ging nicht: die alte Liste behalten
    neu = {**alt, "fm": alt.get("fm", []) if fm is None else fm, "dab": alt.get("dab", []) if d is None else d}
    schreiben(ziel, neu)
    melde(100, f"Fertig: {len(neu['fm'])} UKW-Sender, {sum(len(e['services']) for e in neu['dab'])} DAB+-Sender")
    return 0


if __name__ == "__main__":
    # Abbruch vom Dienst: über die finally-Blöcke gehen, damit rtl_fm und welle-cli den Stick freigeben
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(2))
    try:
        sys.exit(main())
    except StickWeg:
        melde(100, "Fehler: Der Stick antwortet nicht mehr. Bitte fest einstecken oder einen anderen USB-Anschluss nehmen. Die alte Liste bleibt.")
        sys.exit(1)
