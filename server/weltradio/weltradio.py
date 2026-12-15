#!/usr/bin/env python3
"""Weltradio – eigener Radio-Dienst für den SDR-Stick am Raspberry Pi (DAB+ und UKW) mit Webseite.

Läuft ohne die SDR-Zentrale und ohne Fremdpakete (nur Python-Standardbibliothek + welle-cli, rtl_fm, lame).
Alle Besucher hören denselben Sender (ein Stick = ein Sender); wer umschaltet, schaltet für alle um.

Der Stick gehört nur dann diesem Dienst, wenn jemand zuhört:
  * Hört niemand mehr zu (IDLE_STOP Sekunden), wird alles beendet und der Stick ist wieder frei.
  * Vor dem Start fragt der Dienst die SDR-Zentrale (nur lesend, GET /api/status), ob sie den Stick gerade
    in einer Betriebsart braucht; wenn ja, wird NICHT umgeschaltet, sondern „Stick belegt“ gemeldet.

Schnittstellen:
  /                          Webseite
  /api/stations  /api/status /api/tune (POST)  /stream.mp3
  /api/digitalradio/sdr, /api/radio/dab.mp3, /api/radio/stream.mp3, /api/login, /api/lautsprecher
                             gleiche Form wie bei der SDR-Zentrale – damit die iPod2Phone-App ohne PIN funktioniert
"""
import json
import os
import queue
import re
import subprocess
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

BASE = Path(__file__).resolve().parent
PORT = int(os.environ.get("WELT_PORT", "8120"))
DAB_PORT = int(os.environ.get("WELT_DAB_PORT", "7980"))
GAIN = float(os.environ.get("WELT_GAIN", "49.6"))        # 0 = Automatik
MAX_LISTENERS = int(os.environ.get("WELT_MAX_HOERER", "15"))
IDLE_STOP = int(os.environ.get("WELT_IDLE", "45"))        # Sekunden ohne Zuhörer, dann Stick freigeben
TUNE_COOLDOWN = float(os.environ.get("WELT_TUNE_PAUSE", "4"))   # Sekunden je Besucher zwischen zwei Umschaltungen
ZENTRALE = os.environ.get("WELT_ZENTRALE", "http://127.0.0.1:8090")   # nur lesend; leer = nicht fragen
STATIONS_FILE = Path(os.environ.get("WELT_STATIONS", str(BASE / "stations.json")))

RE_CHANNEL = re.compile(r"^\d{1,2}[A-D]$")
RE_SID = re.compile(r"^0x[0-9a-fA-F]{1,8}$")


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def stick_da() -> bool:
    """Ist ein RTL-SDR (Realtek 0bda) angeschlossen?"""
    try:
        for d in Path("/sys/bus/usb/devices").iterdir():
            v = d / "idVendor"
            if v.exists() and v.read_text().strip() == "0bda":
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


class Radio:
    def __init__(self):
        self.lock = threading.RLock()
        self.station = None          # {"band","name","freq"|"channel","sid"}
        self.gen = 0                 # Zähler: veraltete Lese-Threads erkennen sich daran
        self.procs = []
        self.listeners = set()       # queue.Queue je offenem Strom
        self.ready = False           # erste Tondaten sind da
        self.error = ""
        self.text = ""               # DAB+: Laufschrift (DLS)
        self.snr = None
        self.idle_since = time.time()
        self.started = 0.0

    # ----------------------------------------------------------------- Zuhörer
    def add_listener(self):
        with self.lock:
            if self.station is None or len(self.listeners) >= MAX_LISTENERS:
                return None
            q = queue.Queue(maxsize=300)
            self.listeners.add(q)
            return q

    def remove_listener(self, q):
        with self.lock:
            self.listeners.discard(q)
            if not self.listeners:
                self.idle_since = time.time()

    def _broadcast(self, chunk):
        with self.lock:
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
            if not stick_da():
                raise RuntimeError("Kein SDR-Stick angeschlossen")
            if self.station is None:        # frei → die Zentrale fragen; läuft schon unser Sender, gehört der Stick uns
                betrieb = zentrale_betrieb()
                if betrieb:
                    raise RuntimeError(f"Stick gerade belegt ({betrieb})")
            if self.station == st and self.error == "":
                self.idle_since = time.time()
                return
            self._stop_locked(end_streams=False)
            self.gen += 1
            gen = self.gen
            self.station, self.error, self.text, self.snr, self.ready = st, "", "", None, False
            self.started = self.idle_since = time.time()
            try:
                if st["band"] == "fm":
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
                    cmd = ["welle-cli", "-T", "-c", st["channel"], "-w", str(DAB_PORT)]
                    if GAIN > 0:
                        cmd += ["-g", f"{GAIN:g}"]
                    self.procs = [subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)]
                    threading.Thread(target=self._read_dab, args=(gen, st["sid"]), daemon=True).start()
                    threading.Thread(target=self._poll_dab, args=(gen, st["sid"]), daemon=True).start()
            except OSError as e:
                self._stop_locked()
                raise RuntimeError(f"Start fehlgeschlagen: {e}")
            log("Sender:", st)

    def stop(self):
        with self.lock:
            self._stop_locked()

    def _stop_locked(self, end_streams=True):
        self.gen += 1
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
                self._broadcast(data)
        except (OSError, ValueError):
            pass
        if gen == self.gen:
            self._fail(gen, "Kein Empfang (Stick belegt oder Sender nicht empfangbar)")

    def _read_dab(self, gen, sid):
        url = f"http://127.0.0.1:{DAB_PORT}/mp3/{sid}"
        for _ in range(25):                       # welle-cli braucht nach dem Start einige Sekunden
            if gen != self.gen:
                return
            try:
                with urllib.request.urlopen(url, timeout=20) as src:
                    while gen == self.gen and (data := src.read(2048)):
                        self.ready = True
                        self._broadcast(data)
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
                        self.text = ((s.get("dls") or {}).get("label") or "").strip()
            except (TypeError, ValueError, AttributeError):
                pass

    # ----------------------------------------------------------------- Status
    def status(self) -> dict:
        with self.lock:
            st = self.station
            betrieb = "" if st else zentrale_betrieb()
            bars = None if self.snr is None else sum(1 for t in (4, 7, 10, 14, 18) if self.snr >= t)
            now = None
            if st:
                now = {"name": st["name"], "text": self.text, "snr": self.snr, "snr_label": "SNR" if st["band"] == "dab" else "",
                       "bars": bars, "stereo": False, "quality": None, "pty": None, "pi": "", "rds": bool(self.text)}
            return {"radio": st is not None, "ready": st is not None and self.ready, "busy": st is not None and not self.ready,
                    "previous": "", "installed": True, "dab_ok": True, "scan": {"running": False},
                    "gain": GAIN, "zentrale": "Weltradio", "betrieb": betrieb, "listeners": len(self.listeners),
                    "max_listeners": MAX_LISTENERS, "station": st, "now": now, "error": self.error, "stick": stick_da()}

    def watchdog(self):
        while True:
            time.sleep(5)
            with self.lock:
                if self.station and not self.listeners and not self.error:
                    # Tune-Gnadenfrist: der Strom wird erst kurz nach dem Umschalten geöffnet
                    if time.time() - max(self.idle_since, self.started) > IDLE_STOP:
                        log("Niemand hört zu – Stick wird freigegeben")
                        self._stop_locked()
                elif self.error and time.time() - self.idle_since > 30:
                    self.error = ""


radio = Radio()
last_tune = {}      # IP → Zeitpunkt


def load_stations() -> dict:
    try:
        return json.loads(STATIONS_FILE.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {"fm": [], "dab": []}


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
    raise ValueError("band: dab oder fm")


class Handler(BaseHTTPRequestHandler):
    server_version = "Weltradio/1.0"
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
        if path in ("/api/stations",) or (path == "/api/digitalradio/sdr" and "action=stations" in query):
            return self._send(200, load_stations())
        if path == "/api/status" or (path == "/api/digitalradio/sdr" and "action=status" in query):
            return self._send(200, radio.status())
        if path in ("/stream.mp3", "/api/radio/dab.mp3", "/api/radio/stream.mp3"):
            return self._stream()
        self._send(404, {"detail": "nicht gefunden"})

    def _stream(self):
        q = radio.add_listener()
        if q is None:
            full = radio.station is not None
            return self._send(503 if full else 404, {"detail": "Zu viele Zuhörer" if full else "Kein Sender eingestellt"})
        try:
            self.send_response(200)
            self.send_header("Content-Type", "audio/mpeg")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Access-Control-Allow-Origin", "*")
            self.end_headers()
            while True:
                try:
                    chunk = q.get(timeout=40)
                except queue.Empty:
                    break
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
        if path == "/api/login":                       # für die App: kein PIN nötig
            return self._send(200, {"ok": True})
        if path == "/api/lautsprecher":                # Lautsprecher am Pi gibt es hier nicht
            return self._send(200, {"ok": True})
        action = ""
        if path == "/api/digitalradio/sdr":
            action = query.partition("action=")[2].split("&")[0]
        elif path == "/api/tune":
            action = "tune"
        elif path == "/api/stop":
            action = "stop"
        if action in ("enter", "leave", "idle", "scancancel", "gain"):
            return self._send(200, {"ok": True})
        if action in ("scan",):
            return self._send(403, {"detail": "Suchlauf gibt es hier nicht – die Senderliste ist fest"})
        if action == "stop":
            return self._send(403, {"detail": "Stoppen übernimmt der Dienst selbst, wenn niemand zuhört"})
        if action == "tune":
            now = time.time()
            ip = self._ip()
            wait = TUNE_COOLDOWN - (now - last_tune.get(ip, 0))
            if wait > 0:
                return self._send(429, {"detail": f"Bitte {wait:.0f} s warten"})
            try:
                st = station_from_request(body)
            except ValueError as e:
                return self._send(400, {"detail": str(e)})
            try:
                radio.tune(st)
            except RuntimeError as e:
                return self._send(503, {"detail": str(e)})
            last_tune[ip] = now
            if len(last_tune) > 2000:
                last_tune.clear()
            return self._send(200, {"ok": True, "station": st})
        self._send(404, {"detail": "nicht gefunden"})


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 64


def main():
    threading.Thread(target=radio.watchdog, daemon=True).start()
    srv = Server(("0.0.0.0", PORT), Handler)
    log(f"Weltradio läuft auf Port {PORT}")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        radio.stop()


if __name__ == "__main__":
    main()
