"""RDS-Dekoder für UKW: Sendername und Radiotext aus dem FM-Multiplexsignal (int16, mono, 171 kHz)."""
import math
import re

import numpy as np

MPX_RATE = 171000

RDS_OFFSETS = {"A": 0x0FC, "B": 0x198, "C": 0x168, "Cp": 0x350, "D": 0x1B4}
RDS_NEXT = {"A": ("B",), "B": ("C", "Cp"), "C": ("D",), "Cp": ("D",), "D": ("A",)}
# RDS-Zeichensatz: Abweichungen von ASCII (deutsche Umlaute u. a.)
RDS_CHARS = {0x8D: "ß", 0x91: "ä", 0x97: "ö", 0x99: "ü", 0xD1: "Ä", 0xD7: "Ö", 0xD9: "Ü", 0x80: "á", 0x81: "à", 0x82: "é", 0x83: "è",
             0x84: "í", 0x85: "ì", 0x86: "ó", 0x87: "ò", 0x88: "ú", 0x89: "ù", 0x8A: "Ñ", 0x8B: "Ç", 0x90: "â", 0x92: "ê", 0x93: "ë",
             0x94: "î", 0x95: "ï", 0x96: "ô", 0x98: "û", 0x9A: "ñ", 0x9B: "ç", 0xC0: "Á", 0xC1: "À", 0xC2: "É", 0xC3: "È"}

DAB_STEPS = (4, 7, 10, 14, 18)          # SNR in dB
FM_STEPS = (6, 12, 18, 24, 30)          # Pilotton-Abstand in dB


def rds_crc(data16):
    """Rest von data(x)*x^10 geteilt durch g(x)=x^10+x^8+x^7+x^5+x^4+x^3+1."""
    reg = 0
    for i in range(15, -1, -1):
        fb = ((reg >> 9) & 1) ^ ((data16 >> i) & 1)
        reg = (reg << 1) & 0x3FF
        if fb:
            reg ^= 0x1B9
    return reg


def rds_block_type(word26):
    syn = rds_crc(word26 >> 10) ^ (word26 & 0x3FF)
    for t, off in RDS_OFFSETS.items():
        if syn == off:
            return t
    return None


def rds_char(c):
    if 0x20 <= c < 0x7F:
        return chr(c)
    return RDS_CHARS.get(c, " ")


class RdsDecoder:
    DEC = 9                       # 171000 / 9 = 19000 Hz  ->  genau 8 Abtastwerte pro halbem Bit
    TAPS = 191

    def __init__(self):
        k = np.arange(self.TAPS) - (self.TAPS - 1) / 2
        fc = 2600.0 / MPX_RATE
        h = np.sinc(2 * fc * k) * np.hamming(self.TAPS)
        self.h = (h / h.sum()).astype(np.float64)
        self.tail = np.zeros(self.TAPS - 1, dtype=np.complex128)
        self.n0 = 0
        self.dec_off = 0
        self.phi, self.fr = 0.0, 0.0                 # Costas-Schleife
        self.ibuf = np.zeros(0)
        self.hist = np.zeros(0)                      # letzte Sekunde Basisband (für die Takterkennung)
        self.since_acq = 0
        self.locked = False                          # Träger eingerastet?
        self.P = None                                # Startindex des nächsten Bits in ibuf
        self.acc = [0.0, 0.0, 0.0]
        self.nacc = 0
        self.prev = None
        self.reg, self.nbits = 0, 0
        self.synced, self.cand, self.next_pos, self.last_type, self.bad = False, None, 0, None, 0
        self.group = {}
        self.pi = None
        self.pty = None
        self.ps = [" "] * 8
        self.ps_have = [False] * 8
        self.ps_prev_full = None
        self.ps_stable = False
        self.rt = [" "] * 64
        self.rt_ab = None
        self.rt_text = ""
        self.good_blocks = 0
        self.total_blocks = 0
        self.groups = 0

    # ---- Signalweg: MPX -> 57-kHz-Träger herunter mischen -> Tiefpass -> /9 -> Costas -> Bits
    def process(self, samples):
        x = samples.astype(np.float64)
        n = self.n0 + np.arange(len(x))
        self.n0 += len(x)
        osc = np.exp(-2j * np.pi * (n % 3) / 3.0)            # 57 kHz = Abtastrate / 3
        buf = np.concatenate([self.tail, x * osc])
        self.tail = buf[-(self.TAPS - 1):]
        f = np.convolve(buf, self.h, mode="valid")
        d = f[self.dec_off::self.DEC]
        self.dec_off = (self.dec_off - len(f)) % self.DEC
        if not len(d):
            return
        dr, di = d.real.tolist(), d.imag.tolist()
        out = np.empty(len(d))
        phi, fr = self.phi, self.fr
        # Schleifenbandbreite: breit zum Einrasten (60 Hz), danach schmal (30 Hz); Dämpfung 0,707
        wn = 2 * math.pi * (30.0 if self.locked else 60.0) / 19000.0
        a, b = 2 * 0.707 * wn, wn * wn
        cos, sin = math.cos, math.sin
        for i in range(len(dr)):
            c, s = cos(phi), sin(phi)
            zr = dr[i] * c + di[i] * s
            zi = di[i] * c - dr[i] * s
            mag = zr * zr + zi * zi + 1e-12
            err = zr * zi / mag
            fr += b * err
            phi += fr + a * err
            if phi > 6.283185307179586:
                phi -= 6.283185307179586
            elif phi < 0:
                phi += 6.283185307179586
            out[i] = zr
        self.phi, self.fr = phi, fr
        self.locked = float(np.mean(np.abs(out)) / (np.mean(np.abs(d)) + 1e-12)) > 0.8
        self._symbols(out)

    @staticmethod
    def _acquire(seg):
        """Bit-Takt suchen: von 16 möglichen Lagen die mit der größten Biphase-Energie."""
        best = None
        for p in range(16):
            m = (len(seg) - p) // 16
            w = seg[p:p + 16 * m].reshape(m, 16)
            e = np.abs(w[:, :8].sum(1) - w[:, 8:].sum(1)).sum()
            if best is None or e > best[0]:
                best = (e, p)
        return best[1]

    # ---- Taktrückgewinnung und Biphase-Auswertung (16 Abtastwerte pro Bit)
    def _symbols(self, i_new):
        self.hist = np.concatenate([self.hist, i_new])[-19000:]
        self.since_acq = 0 if self.synced else self.since_acq + len(i_new)
        if self.P is None or (not self.synced and self.locked and self.since_acq >= 19000):
            if len(self.hist) < 19000:
                return
            # (erneut) Takt suchen, solange noch keine Blocksynchronisation besteht
            self.P = self._acquire(self.hist) + 16
            self.ibuf = self.hist.copy()
            self.since_acq = 0
            self.prev = None
        else:
            self.ibuf = np.concatenate([self.ibuf, i_new])
        buf = self.ibuf
        while self.P + 17 <= len(buf):
            P = self.P
            c = buf[P:P + 8].sum() - buf[P + 8:P + 16].sum()
            ce = buf[P - 1:P + 7].sum() - buf[P + 7:P + 15].sum()
            cl = buf[P + 1:P + 9].sum() - buf[P + 9:P + 17].sum()
            self.acc[0] += abs(c); self.acc[1] += abs(ce); self.acc[2] += abs(cl)
            self.nacc += 1
            if self.nacc >= 64:
                ac, ae, al = self.acc
                if al > ac * 1.03 and al > ae:
                    self.P += 1
                elif ae > ac * 1.03 and ae > al:
                    self.P -= 1
                self.acc, self.nacc = [0.0, 0.0, 0.0], 0
            s = c < 0
            if self.prev is not None:
                self._bit(1 if s != self.prev else 0)       # Differenzdecodierung
            self.prev = s
            self.P += 16
        keep = max(0, self.P - 2)
        self.ibuf = buf[keep:]
        self.P -= keep

    # ---- Blocksynchronisation und Gruppen
    def _bit(self, bit):
        self.reg = ((self.reg << 1) | bit) & 0x3FFFFFF
        self.nbits += 1
        if not self.synced:
            if self.nbits < 26:
                return
            t = rds_block_type(self.reg)
            if t:
                if self.cand and self.nbits - self.cand[1] == 26 and t in RDS_NEXT[self.cand[0]]:
                    self.synced, self.bad = True, 0
                    self.next_pos = self.nbits + 26
                    self.last_type = t
                    self.group = {}
                    self._block(self.cand[0], self.cand_word, True)
                    self._block(t, self.reg, True)
                self.cand, self.cand_word = (t, self.nbits), self.reg
            return
        if self.nbits < self.next_pos:
            return
        self.next_pos += 26
        want = RDS_NEXT[self.last_type]
        t = rds_block_type(self.reg)
        self.total_blocks += 1
        if t in want:
            self.good_blocks += 1
            self.bad = 0
            self.last_type = t
            self._block(t, self.reg, True)
        else:
            self.bad += 1
            self.last_type = want[0]
            self._block(want[0], self.reg, False)
            if self.bad >= 10:
                self.synced, self.cand = False, None

    def _block(self, t, word, ok):
        data = word >> 10
        key = "C" if t in ("C", "Cp") else t
        if key == "A":
            self.group = {}
        self.group[key] = data if ok else None
        if t == "Cp":
            self.group["Cp"] = True
        if key == "A" and ok:
            self.pi = data
        if key == "D":
            self._group(self.group)
            self.group = {}

    def _group(self, g):
        b = g.get("B")
        if b is None:
            return
        self.groups += 1
        gtype, ver = (b >> 12) & 0xF, (b >> 11) & 1
        self.pty = (b >> 5) & 0x1F
        if gtype == 0 and g.get("D") is not None:                 # Gruppe 0A/0B: Sendername (PS)
            addr, d = b & 3, g["D"]
            self.ps[addr * 2], self.ps[addr * 2 + 1] = rds_char(d >> 8), rds_char(d & 0xFF)
            self.ps_have[addr * 2] = self.ps_have[addr * 2 + 1] = True
            if all(self.ps_have):
                full = "".join(self.ps)
                self.ps_stable = (full == self.ps_prev_full)
                self.ps_prev_full = full
        elif gtype == 2:                                          # Gruppe 2A/2B: Radiotext
            addr, ab = b & 0xF, (b >> 4) & 1
            if self.rt_ab is not None and ab != self.rt_ab:
                self.rt = [" "] * 64
            self.rt_ab = ab
            if ver == 0 and g.get("C") is not None and g.get("D") is not None:
                chars, pos = [g["C"] >> 8, g["C"] & 0xFF, g["D"] >> 8, g["D"] & 0xFF], addr * 4
            elif ver == 1 and g.get("D") is not None:
                chars, pos = [g["D"] >> 8, g["D"] & 0xFF], addr * 2
            else:
                return
            for k, c in enumerate(chars):
                if pos + k < 64:
                    self.rt[pos + k] = "\r" if c == 0x0D else rds_char(c)
            txt = "".join(self.rt)
            self.rt_text = re.sub(r"\s+", " ", txt.split("\r")[0]).strip()

    # ---- Ergebnis
    def ps_text(self):
        return re.sub(r"\s+", " ", "".join(self.ps)).strip() if all(self.ps_have) else ""

    def info(self):
        return {"ps": self.ps_text(), "rt": self.rt_text, "pi": "%04X" % self.pi if self.pi is not None else "",
                "pty": self.pty, "synced": self.synced, "stable": self.ps_stable,
                "quality": round(100 * self.good_blocks / self.total_blocks) if self.total_blocks else 0}


def bars_from(value, steps):
    """Anzahl Balken (0..5): so viele Schwellen in `steps` (aufsteigend) werden erreicht."""
    return sum(1 for t in steps if value >= t)


def pilot_quality(samples):
    """Pegel des 19-kHz-Pilottons gegenüber der Umgebung in dB (Stereo-Anzeiger / Empfangsqualität).
    Erwartet dieselben MPX-Samples wie RdsDecoder.process(), mindestens 4096 Stück."""
    n = len(samples)
    if n < 4096:
        return None
    x = samples[:n].astype(np.float64) * np.hanning(n)
    sp = np.abs(np.fft.rfft(x)) ** 2
    fr = np.fft.rfftfreq(n, 1.0 / MPX_RATE)
    pil = sp[(fr > 18900) & (fr < 19100)].mean()
    bg = sp[((fr > 17000) & (fr < 18200)) | ((fr > 19800) & (fr < 21000))].mean() + 1e-9
    return 10 * math.log10(pil / bg + 1e-9)
