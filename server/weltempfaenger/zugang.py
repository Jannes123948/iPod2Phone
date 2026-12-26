"""PIN oder Passwort für den Weltempfänger. Freiwillig: ohne Datei ist der Dienst offen wie bisher.

Gespeichert wird nur ein scrypt-Hash. Vergessen? Datei zugang.json neben der Senderliste löschen und den Dienst neu starten.
"""
import hashlib
import hmac
import json
import os
import secrets
import threading
import time

VERSUCHE = 5                # so viele Fehlversuche je Gerät sind frei, danach wächst die Sperre
SPERRE = 60                 # Sekunden, verdoppelt sich mit jedem weiteren Fehlversuch
SPERRE_MAX = 3600


def art(wort: str) -> str:
    """→ pin4, pin6 oder passwort. ValueError mit Klartext, wenn es nicht passt."""
    if wort.isascii() and wort.isdigit():
        if len(wort) not in (4, 6):
            raise ValueError("Eine PIN hat 4 oder 6 Ziffern")
        return f"pin{len(wort)}"
    if not 6 <= len(wort) <= 64 or not wort.isprintable():
        raise ValueError("Ein Passwort hat 6 bis 64 Zeichen: Buchstaben, Ziffern, Sonderzeichen")
    return "passwort"


def _hash(wort: str, salz: str) -> str:
    return hashlib.scrypt(wort.encode(), salt=bytes.fromhex(salz), n=2 ** 14, r=8, p=1).hex()


class Zugang:
    def __init__(self, datei):
        self.datei, self.lock, self.fehler = datei, threading.Lock(), {}      # fehler: IP → (Anzahl, gesperrt bis)
        self.daten = None
        try:
            d = json.loads(datei.read_text(encoding="utf-8"))
            self.daten = {k: str(d[k]) for k in ("art", "salz", "hash", "geheim")}
        except FileNotFoundError:
            pass
        except (OSError, ValueError, KeyError, TypeError) as e:
            # lieber zu als aus Versehen offen
            raise SystemExit(f"{datei} ist nicht lesbar ({e!r}). Zum Zurücksetzen löschen und neu starten.")

    @property
    def art(self) -> str:
        d = self.daten
        return d["art"] if d else ""

    def schluessel(self) -> dict:
        """token: darf alles. strom: nur hören und Aufnahmen laden, steht im Weltradio-Tool in der Befehlszeile."""
        d = self.daten
        if not d:
            return {}
        return {k: hmac.new(bytes.fromhex(d["geheim"]), k.encode(), "sha256").hexdigest() for k in ("token", "strom")}

    def gueltig(self, token: str, strom=None) -> bool:
        s = self.schluessel()
        if not s:
            return True
        return hmac.compare_digest(token.encode(), s["token"].encode()) or \
            (strom is not None and hmac.compare_digest(strom.encode(), s["strom"].encode()))

    def pruefen(self, wort: str, ip: str):
        """Wirft PermissionError mit Klartext, wenn es nicht stimmt oder das Gerät gesperrt ist."""
        with self.lock:
            self._pruefen(wort, ip)

    def _pruefen(self, wort, ip):
        d = self.daten
        if not d:
            return
        jetzt = time.monotonic()
        n, bis = self.fehler.get(ip, (0, 0.0))
        if jetzt < bis:
            raise PermissionError(f"Zu viele Fehlversuche. Bitte {self._dauer(bis - jetzt)} warten")
        if hmac.compare_digest(_hash(wort[:200], d["salz"]), d["hash"]):
            self.fehler.pop(ip, None)
            return
        n += 1
        if len(self.fehler) > 5000:
            self.fehler.clear()
        self.fehler[ip] = (n, jetzt + min(SPERRE * 2 ** min(n - VERSUCHE, 10), SPERRE_MAX) if n >= VERSUCHE else 0.0)
        raise PermissionError("Die PIN stimmt nicht" if d["art"] != "passwort" else "Das Passwort stimmt nicht")

    @staticmethod
    def _dauer(s):
        return f"{int(s) + 1} s" if s < 90 else f"{int(s / 60) + 1} Minuten"

    def setzen(self, alt: str, neu: str, ip: str):
        """Vergeben, ändern oder (neu = "") entfernen. Alle anderen Geräte müssen sich danach neu anmelden."""
        a = art(neu) if neu else ""
        with self.lock:
            self._pruefen(alt, ip)
            if not neu:
                self.datei.unlink(missing_ok=True)
                self.daten = None
                return
            salz = secrets.token_hex(16)
            d = {"art": a, "salz": salz, "hash": _hash(neu, salz), "geheim": secrets.token_hex(32)}
            tmp = self.datei.with_name(self.datei.name + ".neu")
            with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
                json.dump(d, f)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, self.datei)
            self.daten = d
