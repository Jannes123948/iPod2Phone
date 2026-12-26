#!/usr/bin/env python3
"""Weltempfänger – Radio-Dienst für einen RTL-SDR-Stick (DAB+, UKW, Kurzwelle, Amateurfunk) mit Webseite.

Läuft für sich allein: Python-Standardbibliothek, dazu welle-cli, rtl_fm, lame und numpy (nur in Unterprozessen). Einrichten: install.sh
Alle Zuhörer hören denselben Sender (ein Stick = ein Sender); wer umschaltet, schaltet für alle um.
Hört niemand mehr zu (IDLE_STOP Sekunden), wird alles beendet und der Stick ist frei.

Schnittstellen:
  /                   Webseite
  GET  /api/stations  Senderliste des letzten Suchlaufs
  GET  /api/status    was läuft, Empfang, Stand des Suchlaufs
  POST /api/tune      {"band":"dab","channel":"9A","sid":"0x1234"} oder {"band":"fm","freq":101.5}
                      oder {"band":"welt","freq":7.15,"mode":"lsb"} (MHz; am, usb, lsb, cw, nfm)
  POST /api/scan      Sender suchen; {"was":"welt"} sucht auf Lang-, Mittel- und Kurzwelle
  POST /api/scan/abbrechen   Suche abbrechen, die bisherige Senderliste bleibt
  GET  /api/spektrum  Weltempfang: was rund um die eingestellte Frequenz los ist
  POST /api/aufnahme  {"an":true} oder {"an":false}
  GET  /api/aufnahmen Liste, /aufnahmen/NAME.mp3 zum Laden, POST /api/aufnahmen/loeschen {"datei":"NAME.mp3"}
  POST /api/login     {"pin":"…"} meldet an, wenn eine PIN oder ein Passwort vergeben ist (Cookie welt_token)
  POST /api/zugang    {"alt":"…","neu":"…"} vergibt oder ändert sie, "neu":"" entfernt sie
  GET  /stream.mp3    der Ton
  /api/digitalradio/sdr, /api/radio/*.mp3, /api/login, /api/lautsprecher   gleiche Form für ältere Apps

Freiwillig: WELT_ZENTRALE=http://… einer SDR-Zentrale. Dann fragt der Dienst dort nach, ob der Stick frei ist.
"""
import json
import os
import queue
import re
import select
import shutil
import signal
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import mp3
import welt
from zugang import Zugang

BASE = Path(__file__).resolve().parent
PORT = int(os.environ.get("WELT_PORT", "8120"))
DAB_PORT = int(os.environ.get("WELT_DAB_PORT", "7980"))
GAIN = float(os.environ.get("WELT_GAIN", "49.6"))        # 0 = Automatik
MAX_LISTENERS = int(os.environ.get("WELT_MAX_HOERER", "15"))
IDLE_STOP = int(os.environ.get("WELT_IDLE", "45"))        # Sekunden ohne Zuhörer, dann Stick freigeben
TUNE_COOLDOWN = float(os.environ.get("WELT_TUNE_PAUSE", "4"))   # Sekunden je Besucher zwischen zwei Umschaltungen
ZENTRALE = os.environ.get("WELT_ZENTRALE", "")          # leer = es gibt keine
STATIONS_FILE = Path(os.environ.get("WELT_STATIONS", str(BASE / "stations.json")))
AUFNAHMEN = Path(os.environ.get("WELT_AUFNAHMEN", str(STATIONS_FILE.parent / "aufnahmen")))
VORLAUF = float(os.environ.get("WELT_VORLAUF", "15"))      # Sekunden, die eine Aufnahme schon vor dem Drücken beginnt
AUFNAHME_MAX = float(os.environ.get("WELT_AUFNAHME_MAX", "180")) * 60     # Minuten, dann hört sie von selbst auf
STILLE_MAX = float(os.environ.get("WELT_STILLE", "15"))     # Sekunden ohne Daten, dann gilt der Stick als weg (nicht bei DAB+)
PLATZ_FREI = 500 * 1024 * 1024                             # so viel bleibt auf der Speicherkarte immer frei

RE_CHANNEL = re.compile(r"^\d{1,2}[A-F]$")
RE_SID = re.compile(r"^0x[0-9a-fA-F]{1,8}$")


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def stick_da() -> bool:
    """Ist ein RTL-SDR (Realtek 0bda) angeschlossen?"""
    try:
        for d in Path("/sys/bus/usb/devices").iterdir():
            v = d / "idVendor"
            # nur die Empfänger-Chips: Realtek (0bda) baut auch Netzwerkkarten
            if v.exists() and v.read_text().strip() == "0bda" and (d / "idProduct").read_text().strip() in ("2832", "2838"):
                return True
    except OSError:
        pass
    return False


def zentrale_betrieb() -> str:
    """Betriebsart der SDR-Zentrale ('' = aus/frei). Nicht erreichbar = frei."""
    if not ZENTRALE:
        return ""
    try:
        with urllib.request.urlopen(ZENTRALE.rstrip("/") + "/api/status", timeout=3) as r:
            mode = json.load(r).get("mode") or "aus"
    except (OSError, ValueError):
        return ""
    return "" if mode == "aus" else str(mode)


def dateiname(text: str) -> str:
    """Text aus der Luft → ungefährlicher Dateiname."""
    text = re.sub(r"[^\w .,&()+-]", " ", text.replace("–", "-").replace("’", "").replace("'", ""))
    return re.sub(r"\s+", " ", text).strip(" .-")[:90].strip()


def aufnahme_datei(name: str):
    """Fertige Aufnahme mit diesem Namen oder None. Nur Dateien direkt im Ordner, nichts Verstecktes."""
    if not name.endswith(".mp3") or name.startswith(".") or "/" in name or "\\" in name or "\0" in name:
        return None
    datei = AUFNAHMEN / name
    return datei if datei.is_file() and not datei.is_symlink() else None


def aufnahmen_liste() -> list:
    liste = []
    try:
        for d in AUFNAHMEN.glob("*.mp3"):
            if aufnahme_datei(d.name):
                s = d.stat()
                liste.append({"datei": d.name, "bytes": s.st_size, "zeit": int(s.st_mtime)})
    except OSError:
        pass
    return sorted(liste, key=lambda e: -e["zeit"])


class Aufnahme:
    """Schreibt den laufenden MP3-Strom mit. Bis zum Ende heißt die Datei .laufend-…, dann bekommt sie ihren Namen."""
    def __init__(self, sender: str, text: str, vorlauf: list):
        AUFNAHMEN.mkdir(parents=True, exist_ok=True)
        if shutil.disk_usage(AUFNAHMEN).free < PLATZ_FREI:
            raise RuntimeError("Der Speicher ist fast voll. Bitte alte Aufnahmen löschen")
        self.beginn = time.time()
        self.id, self.sender, self.titel = int(self.beginn * 1000), sender, ""
        self.pfad = AUFNAHMEN / f".laufend-{self.id}.mp3"
        self.f = mp3.Mp3Datei(self.pfad)
        self.text(text)
        self.schreiben(b"".join(vorlauf))

    @property
    def bytes(self):
        return self.f.bytes

    def text(self, t: str):
        """Als Titel zählt der erste Text der Form „Interpret - Titel“."""
        if not self.titel and re.search(r"\s[-–/]\s", t):
            self.titel = t

    def schreiben(self, daten: bytes):
        self.f.schreiben(daten)

    def ende(self) -> str:
        """→ Dateiname, leer wenn nichts aufgenommen wurde."""
        try:
            self.f.schliessen()
        except OSError:
            pass
        if not self.f.anzahl:
            self.pfad.unlink(missing_ok=True)
            return ""
        teile = [dateiname(t) for t in (self.titel, self.sender)]
        stamm = " - ".join(t for t in teile if t) + time.strftime(" %Y-%m-%d %H-%M", time.localtime(self.beginn))
        ziel, n = AUFNAHMEN / f"{stamm}.mp3", 2
        while ziel.exists():
            ziel, n = AUFNAHMEN / f"{stamm} ({n}).mp3", n + 1
        self.pfad.rename(ziel)
        return ziel.name


def aufnahmen_retten():
    """Nach einem Absturz oder Stromausfall: angefangene Aufnahmen behalten."""
    for d in AUFNAHMEN.glob(".laufend-*.mp3"):
        try:
            ziel = AUFNAHMEN / f"Aufnahme {time.strftime('%Y-%m-%d %H-%M-%S', time.localtime(d.stat().st_mtime))}.mp3"
            neu = d.with_suffix(".neu")
            if mp3.reparieren(d, neu):
                neu.rename(ziel)
            else:
                neu.unlink()
            d.unlink()
        except OSError as e:
            log("Aufnahme nicht gerettet:", e)


class Radio:
    def __init__(self):
        self.lock = threading.RLock()
        self.station = None          # {"band","name","freq"|"channel","sid"}
        self.gen = 0                 # Zähler: veraltete Lese-Threads erkennen sich daran
        self.procs = []
        self.listeners = {}          # queue.Queue je offenem Strom → Kennung der Webseite (oder leer)
        self.ready = False           # erste Tondaten sind da
        self.error = ""
        self.text = ""               # DAB+: Laufschrift (DLS)
        self.snr = None
        self.idle_since = time.time()
        self.started = 0.0
        self.vorlauf = deque()       # (Zeit, MP3-Häppchen) der letzten VORLAUF Sekunden
        self.aufnahme = None
        self.letzte_aufnahme = None  # {"id", "datei", "grund"}
        self.mitte = 0.0             # Weltempfang: Frequenz, auf der der Stick steht
        self.steuer = -1             # … Schreibende der Leitung zu demod.py
        self.spektrum, self.offen = [], True

    # ----------------------------------------------------------------- Zuhörer
    def add_listener(self, kennung=""):
        with self.lock:
            if kennung:                       # dieselbe Seite hat neu verbunden: ihr alter Strom zählt nicht mehr
                for alt in [q for q, k in self.listeners.items() if k == kennung]:
                    del self.listeners[alt]
                    alt.ersetzt = True
            if self.station is None or len(self.listeners) >= MAX_LISTENERS:
                return None
            q = queue.Queue(maxsize=300)
            q.ersetzt = False
            self.listeners[q] = kennung
            return q

    def remove_listener(self, q):
        with self.lock:
            self.listeners.pop(q, None)
            if not self.listeners:
                self.idle_since = time.time()

    def _broadcast(self, gen, chunk):
        with self.lock:
            if gen != self.gen:
                return
            jetzt = time.time()
            self.vorlauf.append((jetzt, chunk))
            while self.vorlauf[0][0] < jetzt - VORLAUF:
                self.vorlauf.popleft()
            if self.aufnahme:
                try:
                    self.aufnahme.schreiben(chunk)
                except OSError as e:
                    self._aufnahme_ende(f"Aufnahme beendet: {e.strerror}")
            for q in list(self.listeners):
                try:
                    q.put_nowait(chunk)
                except queue.Full:            # langsamer Zuhörer: ältestes Häppchen verwerfen, live bleiben
                    try:
                        q.get_nowait()
                        q.put_nowait(chunk)
                    except (queue.Empty, queue.Full):
                        pass

    # ----------------------------------------------------------------- Start / Stopp
    def tune(self, st: dict):
        """Sender einstellen. Wirft RuntimeError mit Klartext, wenn es nicht geht."""
        with self.lock:
            if suchlauf.laeuft:
                raise RuntimeError("Der Sendersuchlauf läuft gerade")
            if not stick_da():
                raise RuntimeError("Kein SDR-Stick angeschlossen")
            if self.station is None:        # frei → die Zentrale fragen; läuft schon unser Sender, gehört der Stick uns
                betrieb = zentrale_betrieb()
                if betrieb:
                    raise RuntimeError(f"Stick gerade belegt ({betrieb})")
            if self.station == st and self.error == "":
                self.idle_since = time.time()
                return
            if self._umstellen(st):
                return
            befehl = None
            if st["band"] == "welt":
                try:
                    befehl = welt.rtl_iq(st["freq"] + welt.NEBEN, welt.RATE, GAIN)
                except ValueError as e:
                    raise RuntimeError(str(e))
            self._stop_locked(end_streams=False)
            self.gen += 1
            gen = self.gen
            self.station, self.error, self.text, self.snr, self.ready = st, "", "", None, False
            self.started = self.idle_since = time.time()
            try:
                if befehl:
                    self._start_welt(gen, st, befehl)
                elif st["band"] == "fm":
                    rtl = ["rtl_fm", "-M", "wbfm", "-f", f"{st['freq']:.3f}M", "-s", "200000", "-r", "48000"]
                    if GAIN > 0:
                        rtl += ["-g", f"{GAIN:g}"]
                    p1 = subprocess.Popen(rtl + ["-"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
                    p2 = subprocess.Popen(["lame", "-r", "-s", "48", "--signed", "--little-endian", "-m", "m",
                                           "-b", "96", "--quiet", "-", "-"],
                                          stdin=p1.stdout, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
                    p1.stdout.close()
                    self.procs = [p1, p2]
                    threading.Thread(target=self._read_pipe, args=(gen, p2), daemon=True).start()
                else:
                    # -1 = regelt selbst. welle-cli will sonst die Nummer der Stufe, nicht dB, und bleibt bei falschen taub
                    cmd = ["welle-cli", "-T", "-c", st["channel"], "-w", str(DAB_PORT), "-g", "-1"]
                    self.procs = [subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)]
                    threading.Thread(target=self._read_dab, args=(gen, st["sid"]), daemon=True).start()
                    threading.Thread(target=self._poll_dab, args=(gen, st["sid"]), daemon=True).start()
            except OSError as e:
                self._stop_locked()
                raise RuntimeError(f"Start fehlgeschlagen: {e}")
            log("Sender:", st)

    def _start_welt(self, gen, st, befehl):
        """rtl_fm (IQ) → demod.py → lame"""
        lesen, self.steuer = os.pipe()
        self.mitte = st["freq"] + welt.NEBEN
        try:
            p1 = subprocess.Popen(befehl, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            self.procs = [p1]
            p2 = subprocess.Popen([sys.executable, str(BASE / "demod.py"), str(lesen), st["mode"], f"{-welt.NEBEN * 1e6:.0f}"], pass_fds=(lesen,),
                                  stdin=p1.stdout, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            p1.stdout.close()
            self.procs.append(p2)
            p3 = subprocess.Popen(["lame", "-r", "-s", "24", "--signed", "--little-endian", "-m", "m", "-b", "64", "--quiet",
                                   "--flush", "-", "-"], stdin=p2.stdout, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            p2.stdout.close()
            self.procs.append(p3)
        finally:
            os.close(lesen)
        threading.Thread(target=self._read_pipe, args=(gen, p3), daemon=True).start()
        threading.Thread(target=self._read_messwerte, args=(gen, p2), daemon=True).start()

    def _umstellen(self, st) -> bool:
        """Weltempfang: liegt die neue Frequenz im schon empfangenen Ausschnitt, geht es sofort und ohne Unterbrechung."""
        if not self.schnell(st):
            return False
        try:
            os.write(self.steuer, f"{st['mode']} {(st['freq'] - self.mitte) * 1e6:.0f}\n".encode())
        except OSError:
            return False
        self.station, self.snr, self.idle_since = st, None, time.time()
        return True

    def schnell(self, st) -> bool:
        with self.lock:
            return bool(self.station and not self.error and self.station["band"] == st["band"] == "welt" and self.steuer >= 0
                        and abs(st["freq"] - self.mitte) <= welt.FENSTER and (st["freq"] < 24) == (self.mitte < 24))

    # ----------------------------------------------------------------- Aufnahme
    def aufnehmen(self, an: bool) -> dict:
        with self.lock:
            if not an:
                return {"datei": self._aufnahme_ende("")}
            if self.aufnahme:
                raise RuntimeError("Es läuft schon eine Aufnahme")
            if not self.station or not self.ready:
                raise RuntimeError("Aufnehmen geht erst, wenn ein Sender läuft")
            try:
                self.aufnahme = Aufnahme(self.station["name"], self.text, [c for _, c in self.vorlauf])
            except OSError as e:
                raise RuntimeError(f"Aufnahme startet nicht: {e.strerror}")
            log("Aufnahme:", self.station["name"])
            return {"id": self.aufnahme.id}

    def _aufnahme_ende(self, grund) -> str:
        a, self.aufnahme = self.aufnahme, None
        if not a:
            return ""
        try:
            datei = a.ende()
        except OSError as e:
            datei, grund = "", f"Aufnahme nicht gespeichert: {e.strerror}"
        self.letzte_aufnahme = {"id": a.id, "datei": datei, "grund": grund}
        log("Aufnahme fertig:", datei or "leer", grund)
        return datei

    def stop(self):
        with self.lock:
            self._stop_locked()

    def _stop_locked(self, end_streams=True):
        self._aufnahme_ende("Aufnahme beendet, weil der Empfang endete oder umgeschaltet wurde")
        self.gen += 1
        self.vorlauf.clear()
        if self.steuer >= 0:
            os.close(self.steuer)
        self.steuer, self.spektrum, self.offen = -1, [], True
        for p in self.procs:
            try:
                p.terminate()
            except OSError:
                pass
        for p in self.procs:
            try:
                p.wait(timeout=4)
            except subprocess.TimeoutExpired:
                p.kill()
        self.procs = []
        if end_streams:
            for q in list(self.listeners):
                try:
                    q.put_nowait(None)
                except queue.Full:
                    pass
            self.listeners.clear()
            self.station = None
        self.ready = False

    def _fail(self, gen, msg):
        with self.lock:
            if gen != self.gen:
                return
            log("Fehler:", msg)
            self._stop_locked()
            self.error = msg

    # ----------------------------------------------------------------- Lesen
    def _read_pipe(self, gen, proc):
        try:
            while gen == self.gen and (data := proc.stdout.read(2048)):
                self.ready = True
                self._broadcast(gen, data)
        except (OSError, ValueError):
            pass
        if gen == self.gen:
            self._fail(gen, "Kein Empfang (Stick belegt oder Sender nicht empfangbar)")

    def _read_messwerte(self, gen, proc):
        try:
            for zeile in proc.stderr:
                try:
                    d = json.loads(zeile)
                    with self.lock:
                        if gen != self.gen:
                            return
                        self.snr, self.offen, self.spektrum = d["snr"], d["offen"], d["spektrum"]
                except (ValueError, KeyError, TypeError):
                    log("demod.py:", zeile.decode(errors="replace").rstrip())
        except (OSError, ValueError):
            pass

    def spektrum_lesen(self) -> dict:
        with self.lock:
            return {"mitte": self.mitte, "breite": welt.RATE * 0.75 / 1e6, "db": self.spektrum,
                    "freq": self.station["freq"] if self.spektrum and self.station else None}

    def _read_dab(self, gen, sid):
        url = f"http://127.0.0.1:{DAB_PORT}/mp3/{sid}"
        for _ in range(25):                       # welle-cli braucht nach dem Start einige Sekunden
            if gen != self.gen:
                return
            try:
                with urllib.request.urlopen(url, timeout=20) as src:
                    while gen == self.gen and (data := src.read(2048)):
                        self.ready = True
                        self._broadcast(gen, data)
                if gen == self.gen:
                    time.sleep(1)
                else:
                    return
            except OSError:
                time.sleep(1.5)
        self._fail(gen, "Kein Empfang (Sender nicht gefunden)")

    def _poll_dab(self, gen, sid):
        """Laufschrift (DLS) und Signalstärke aus welle-cli."""
        while gen == self.gen:
            time.sleep(3)
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{DAB_PORT}/mux.json", timeout=4) as r:
                    mux = json.load(r)
            except (OSError, ValueError):
                continue
            try:
                snr = (mux.get("demodulator") or {}).get("snr")
                self.snr = float(snr) if snr is not None else None
                for s in mux.get("services") or []:
                    if str(s.get("sid", "")).lower().lstrip("0x") == sid.lower().lstrip("0x"):
                        text = ((s.get("dls") or {}).get("label") or "").strip()
                        with self.lock:
                            if gen == self.gen:
                                self.text = text
                                if self.aufnahme:
                                    self.aufnahme.text(text)
            except (TypeError, ValueError, AttributeError):
                pass

    # ----------------------------------------------------------------- Status
    def status(self) -> dict:
        with self.lock:
            st = self.station
            betrieb = "" if st else zentrale_betrieb()
            ist_welt = bool(st) and st["band"] == "welt"
            stufen = (10, 15, 20, 30, 40) if ist_welt else (4, 7, 10, 14, 18)
            bars = None if self.snr is None else sum(1 for t in stufen if self.snr >= t)
            text = "Rauschsperre zu, gerade kein Signal" if ist_welt and not self.offen else self.text
            now = None
            if st:
                now = {"name": st["name"], "text": text, "snr": self.snr,
                       "snr_label": "SNR" if st["band"] == "dab" else "Signal" if ist_welt else "",
                       "bars": bars, "stereo": False, "quality": None, "pty": None, "pi": "", "rds": bool(text)}
            a = self.aufnahme
            return {"radio": st is not None, "ready": st is not None and self.ready, "busy": st is not None and not self.ready,
                    "previous": "", "installed": True, "dab_ok": True, "scan": suchlauf.status(),
                    "gain": GAIN, "zentrale": "Weltempfänger", "betrieb": betrieb, "listeners": len(self.listeners),
                    "max_listeners": MAX_LISTENERS, "station": st, "now": now, "error": self.error, "stick": stick_da(),
                    "aufnahme": {"id": a.id, "sekunden": int(time.time() - a.beginn), "bytes": a.bytes} if a else None,
                    "letzte_aufnahme": self.letzte_aufnahme, "aufnahme_moeglich": True}

    def watchdog(self):
        while True:
            time.sleep(5)
            with self.lock:
                if self.station and self.station["band"] != "dab" and not self.error and \
                        time.time() - max(self.started, self.vorlauf[-1][0] if self.vorlauf else 0) > STILLE_MAX:
                    self._fail(self.gen, "Der Stick liefert nichts mehr. Bitte prüfen, ob er fest steckt")
                if self.aufnahme:
                    if time.time() - self.aufnahme.beginn > AUFNAHME_MAX:
                        self._aufnahme_ende("Aufnahme beendet: längste Dauer erreicht")
                    elif shutil.disk_usage(AUFNAHMEN).free < PLATZ_FREI:
                        self._aufnahme_ende("Aufnahme beendet: Der Speicher ist fast voll")
                    self.idle_since = time.time()       # auch ohne Zuhörer weiter aufnehmen
                elif self.station and not self.listeners and not self.error:
                    # Tune-Gnadenfrist: der Strom wird erst kurz nach dem Umschalten geöffnet
                    if time.time() - max(self.idle_since, self.started) > IDLE_STOP:
                        log("Niemand hört zu – Stick wird freigegeben")
                        self._stop_locked()
                elif self.error and time.time() - self.idle_since > 30:
                    self.error = ""


class Suchlauf:
    """Startet suchlauf.py als eigenen Prozess: numpy bleibt so aus dem Dauerbetrieb heraus."""
    def __init__(self):
        self.laeuft, self.pct, self.msg, self.found = False, 0, "", 0
        self.prozess, self.abbruch = None, False

    def status(self) -> dict:
        return {"moeglich": True, "abbrechbar": True, "running": self.laeuft, "pct": self.pct, "msg": self.msg, "found": self.found}

    def start(self, was=""):
        with radio.lock:
            if self.laeuft:
                raise RuntimeError("Der Sendersuchlauf läuft schon")
            if radio.aufnahme:
                raise RuntimeError("Es läuft gerade eine Aufnahme – danach noch einmal versuchen")
            if radio.listeners:
                raise RuntimeError("Es hört gerade jemand zu – danach noch einmal versuchen")
            if not stick_da():
                raise RuntimeError("Kein SDR-Stick angeschlossen")
            betrieb = zentrale_betrieb()
            if betrieb:
                raise RuntimeError(f"Stick gerade belegt ({betrieb})")
            radio._stop_locked()
            self.laeuft, self.pct, self.msg, self.found = True, 0, "Suchlauf startet …", 0
            self.prozess, self.abbruch = None, False
        threading.Thread(target=self._lauf, args=(was,), daemon=True).start()

    def abbrechen(self):
        with radio.lock:
            if not self.laeuft:
                raise RuntimeError("Es läuft keine Sendersuche")
            self.abbruch, self.msg = True, "Wird abgebrochen …"
            if self.prozess:
                self.prozess.terminate()

    def _lauf(self, was):
        try:
            p = subprocess.Popen([sys.executable, str(BASE / "suchlauf.py"), str(STATIONS_FILE), f"{GAIN:g}",
                                  *([was] if was else [])],
                                 stdout=subprocess.PIPE, text=True)
            with radio.lock:
                self.prozess = p
                if self.abbruch:                    # kam schon, bevor der Prozess lief
                    p.terminate()
            for zeile in p.stdout:
                if self.abbruch:
                    continue
                try:
                    d = json.loads(zeile)
                except ValueError:
                    continue
                self.pct, self.msg, self.found = d["pct"], d["msg"], d["found"]
            code = p.wait()
            if self.abbruch and code:
                self.msg = "Abgebrochen. Die bisherige Senderliste bleibt."
            elif code and not self.msg.startswith("Fehler"):
                self.msg = "Fehler: Der Suchlauf wurde abgebrochen"
        except OSError as e:
            self.msg = f"Fehler: {e}"
        finally:
            self.laeuft = False
            log("Suchlauf:", self.msg)


radio = Radio()
suchlauf = Suchlauf()
zugang = Zugang(STATIONS_FILE.with_name("zugang.json"))
last_tune = {}      # IP → Zeitpunkt


def load_stations() -> dict:
    try:
        d = json.loads(STATIONS_FILE.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        d = {"fm": [], "dab": []}
    d["welt"] = welt.liste(d.get("welt") or [])
    return d


def station_from_request(body: dict) -> dict:
    band = str(body.get("band", ""))
    if band == "dab":
        ch, sid = str(body.get("channel", "")).upper(), str(body.get("sid", "")).lower()
        if not (RE_CHANNEL.match(ch) and RE_SID.match(sid)):
            raise ValueError("Kanal/Sender ungültig")
        name = ""
        for e in load_stations().get("dab", []):
            if e.get("channel") == ch:
                for s in e.get("services", []):
                    if str(s.get("sid", "")).lower() == sid:
                        name = s.get("name", "")
        return {"band": "dab", "channel": ch, "sid": sid, "name": name or f"DAB+ {ch}"}
    if band in ("fm", "ukw"):
        try:
            f = round(float(body.get("freq")), 1)
        except (TypeError, ValueError):
            raise ValueError("Frequenz ungültig")
        if not 87.5 <= f <= 108.0:
            raise ValueError("UKW: 87,5 bis 108 MHz")
        name = next((e.get("name") for e in load_stations().get("fm", []) if abs(e.get("freq", 0) - f) < 0.05 and e.get("name")), "")
        return {"band": "fm", "freq": f, "name": name or f"UKW {f:.1f}".replace(".", ",")}
    if band == "welt":
        try:
            f = round(float(body.get("freq")), 5)
        except (TypeError, ValueError, OverflowError):
            raise ValueError("Frequenz ungültig")
        modus = body.get("mode")
        if modus not in welt.MODI:
            raise ValueError("Betriebsart: am, usb, lsb, cw oder nfm")
        if not welt.erlaubt(f):
            raise ValueError("Geht nur von 150 kHz bis 30 MHz und in den Amateurfunkbändern 6 m, 2 m, 70 cm und 23 cm")
        name = next((e["name"] for e in load_stations()["welt"] if abs(e["freq"] - f) < 1e-6 and e["mode"] == modus), "")
        zusatz = f"{welt.freq_text(f)} {modus.upper()}"
        return {"band": "welt", "freq": f, "mode": modus, "name": f"{name} · {zusatz}" if name and name != welt.freq_text(f) else zusatz}
    raise ValueError("band: dab, fm oder welt")


class Handler(BaseHTTPRequestHandler):
    server_version = "Weltempfaenger"
    protocol_version = "HTTP/1.0"      # Strom ohne Längenangabe, Verbindung schließt am Ende

    def log_message(self, *a):
        pass

    # ---- Hilfen
    def _send(self, code, data, ctype="application/json; charset=utf-8", extra=None):
        body = data if isinstance(data, bytes) else json.dumps(data, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Access-Control-Allow-Origin", "*")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def _body(self) -> dict:
        try:
            n = min(int(self.headers.get("Content-Length") or 0), 4096)
            return json.loads(self.rfile.read(n) or b"{}") if n else {}
        except (ValueError, OSError):
            return {}

    def _ip(self) -> str:
        return self.client_address[0]

    def _cookie(self) -> str:
        m = re.search(r"(?:^|;)\s*welt_token=([0-9a-f]+)", self.headers.get("Cookie") or "")
        return m[1] if m else ""

    def _angemeldet(self) -> dict:
        """Antwortkopf mit frischem Cookie nach Anmelden oder Ändern."""
        token = zugang.schluessel().get("token", "")
        return {"Set-Cookie": f"welt_token={token}; Path=/; HttpOnly; SameSite=Lax; Max-Age={365 * 86400 if token else 0}"}

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.end_headers()

    # ---- GET
    def do_GET(self):
        path, _, query = self.path.partition("?")
        if path in ("/", "/index.html"):
            try:
                return self._send(200, (BASE / "index.html").read_bytes(), "text/html; charset=utf-8")
            except OSError:
                return self._send(404, {"detail": "index.html fehlt"})
        strom = path in ("/stream.mp3", "/api/radio/dab.mp3", "/api/radio/stream.mp3") or path.startswith("/aufnahmen/")
        if not zugang.gueltig(self._cookie(), urllib.parse.parse_qs(query).get("k", [""])[0] if strom else None):
            if path == "/api/status" or (path == "/api/digitalradio/sdr" and "action=status" in query):
                return self._send(200, {"gesperrt": True, "zugang": zugang.art})
            return self._send(401, {"detail": "Bitte zuerst anmelden"})
        if path in ("/api/stations",) or (path == "/api/digitalradio/sdr" and "action=stations" in query):
            return self._send(200, load_stations())
        if path == "/api/status" or (path == "/api/digitalradio/sdr" and "action=status" in query):
            return self._send(200, {**radio.status(), "zugang": zugang.art, "zugang_moeglich": True})
        if path in ("/stream.mp3", "/api/radio/dab.mp3", "/api/radio/stream.mp3"):
            return self._stream(urllib.parse.parse_qs(query).get("h", [""])[0][:40])
        if path == "/api/spektrum":
            return self._send(200, radio.spektrum_lesen())
        if path == "/api/aufnahmen":
            return self._send(200, {"aufnahmen": aufnahmen_liste()})
        if path.startswith("/aufnahmen/"):
            return self._datei(urllib.parse.unquote(path.removeprefix("/aufnahmen/")))
        self._send(404, {"detail": "nicht gefunden"})

    def _datei(self, name):
        datei = aufnahme_datei(name)
        if not datei:
            return self._send(404, {"detail": "Aufnahme nicht gefunden"})
        try:
            with open(datei, "rb") as f:
                self.send_response(200)
                self.send_header("Content-Type", "audio/mpeg")
                self.send_header("Content-Length", str(os.fstat(f.fileno()).st_size))
                self.send_header("Content-Disposition", "attachment; filename*=UTF-8''" + urllib.parse.quote(name))
                self.end_headers()
                shutil.copyfileobj(f, self.wfile)
        except OSError:
            pass

    def _fremd(self) -> bool:
        """Kommt der Aufruf aus dem Browser von einer anderen Webseite? Die darf hier nichts aufnehmen oder löschen."""
        herkunft = self.headers.get("Origin")
        return bool(herkunft) and herkunft.partition("://")[2] != self.headers.get("Host")

    def _weg(self) -> bool:
        """Hat der Zuhörer die Verbindung geschlossen? Fällt sonst erst beim nächsten Senden auf."""
        try:
            return bool(select.select([self.connection], [], [], 0)[0]) and not self.connection.recv(1024)
        except (OSError, ValueError):
            return True

    def _stream(self, kennung):
        q = radio.add_listener(kennung)
        if q is None:
            full = radio.station is not None
            return self._send(503 if full else 404, {"detail": "Zu viele Zuhörer" if full else "Kein Sender eingestellt"})
        try:
            self.send_response(200)
            self.send_header("Content-Type", "audio/mpeg")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Access-Control-Allow-Origin", "*")
            self.end_headers()
            self.connection.settimeout(20)          # nimmt der Zuhörer so lange nichts ab, ist er weg
            zuletzt = time.time()
            while not q.ersetzt and not self._weg():
                try:
                    chunk = q.get(timeout=1)
                except queue.Empty:
                    if time.time() - zuletzt > 40:
                        break
                    continue
                zuletzt = time.time()
                if chunk is None:
                    break
                self.wfile.write(chunk)
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass
        finally:
            radio.remove_listener(q)

    # ---- POST
    def do_POST(self):
        path, _, query = self.path.partition("?")
        body = self._body()
        if path == "/api/login":                       # ohne vergebene PIN geht jede Anmeldung, wie bisher
            try:
                zugang.pruefen(str(body.get("pin", "")), self._ip())
            except PermissionError as e:
                return self._send(403, {"detail": str(e)})
            return self._send(200, {"ok": True, **zugang.schluessel()}, extra=self._angemeldet() if zugang.art else None)
        if not zugang.gueltig(self._cookie()):
            return self._send(401, {"detail": "Bitte zuerst anmelden"})
        if path == "/api/zugang":
            if self._fremd():
                return self._send(403, {"detail": "Nur von der eigenen Webseite aus"})
            try:
                zugang.setzen(str(body.get("alt", "")), str(body.get("neu", "")), self._ip())
            except ValueError as e:
                return self._send(400, {"detail": str(e)})
            except PermissionError as e:
                return self._send(403, {"detail": str(e)})
            except OSError as e:
                return self._send(500, {"detail": f"Nicht gespeichert: {e.strerror}"})
            log("Zugang:", zugang.art or "offen")
            return self._send(200, {"ok": True, "zugang": zugang.art, **zugang.schluessel()}, extra=self._angemeldet())
        if path == "/api/lautsprecher":                # Lautsprecher am Pi gibt es hier nicht
            return self._send(200, {"ok": True})
        if path in ("/api/aufnahme", "/api/aufnahmen/loeschen"):
            if self._fremd():
                return self._send(403, {"detail": "Nur von der eigenen Webseite aus"})
            if path == "/api/aufnahme":
                try:
                    return self._send(200, {"ok": True, **radio.aufnehmen(body.get("an") is True)})
                except RuntimeError as e:
                    return self._send(409, {"detail": str(e)})
            datei = aufnahme_datei(str(body.get("datei", "")))
            if not datei:
                return self._send(404, {"detail": "Aufnahme nicht gefunden"})
            try:
                datei.unlink()
            except OSError as e:
                return self._send(500, {"detail": f"Nicht gelöscht: {e.strerror}"})
            return self._send(200, {"ok": True})
        action = ""
        if path == "/api/digitalradio/sdr":
            action = query.partition("action=")[2].split("&")[0]
        elif path == "/api/tune":
            action = "tune"
        elif path == "/api/scan":
            action = "scan"
        elif path == "/api/scan/abbrechen":
            action = "scancancel"
        elif path == "/api/stop":
            action = "stop"
        if action in ("enter", "leave", "idle", "gain"):
            return self._send(200, {"ok": True})
        if action == "scancancel":
            try:
                suchlauf.abbrechen()
            except RuntimeError as e:
                return self._send(409, {"detail": str(e)})
            return self._send(200, {"ok": True})
        if action in ("scan",):
            try:
                suchlauf.start("welt" if body.get("was") == "welt" else "")
            except RuntimeError as e:
                return self._send(409, {"detail": str(e)})
            return self._send(200, {"ok": True})
        if action == "stop":
            return self._send(403, {"detail": "Stoppen übernimmt der Dienst selbst, wenn niemand zuhört"})
        if action == "tune":
            now = time.time()
            ip = self._ip()
            wait = TUNE_COOLDOWN - (now - last_tune.get(ip, 0))
            try:
                st = station_from_request(body)
            except ValueError as e:
                return self._send(400, {"detail": str(e)})
            schnell = radio.schnell(st)
            if wait > 0 and not schnell:
                return self._send(429, {"detail": f"Bitte {wait:.0f} s warten"})
            try:
                radio.tune(st)
            except RuntimeError as e:
                return self._send(503, {"detail": str(e)})
            if not schnell:
                last_tune[ip] = now
            if len(last_tune) > 2000:
                last_tune.clear()
            return self._send(200, {"ok": True, "station": st, "nahtlos": schnell})
        self._send(404, {"detail": "nicht gefunden"})


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 64


def main():
    aufnahmen_retten()
    threading.Thread(target=radio.watchdog, daemon=True).start()
    srv = Server(("0.0.0.0", PORT), Handler)
    log(f"Weltempfänger läuft auf Port {PORT}")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        radio.stop()


def beenden(*_):
    raise KeyboardInterrupt         # damit eine laufende Aufnahme noch ihren Namen bekommt


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, beenden)
    main()
