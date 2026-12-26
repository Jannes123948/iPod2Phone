#!/usr/bin/env python3
"""Demodulator für Weltempfang und Amateurfunk: AM, USB, LSB, CW und Schmalband-FM.

Aufruf: demod.py STEUER_FD MODUS VERSATZ_HZ
stdin   IQ, 2 × 16 Bit, 192 kHz (rtl_fm -M raw)
stdout  Ton, 16 Bit mono, 24 kHz
stderr  je Zeile ein JSON {"snr", "offen", "spektrum"}, zweimal je Sekunde
STEUER  Zeilen „MODUS VERSATZ_HZ“ stellen im Lauf um, ohne den Stick neu zu starten

rtl_fm könnte AM und SSB auch selbst, trennt aber die Seitenbänder nicht und regelt die Lautstärke nicht.
"""
import json
import os
import select
import sys

import numpy as np
from numpy.lib.stride_tricks import sliding_window_view

RATE, TON = 192000, 24000
TEILER = RATE // TON
BLOCK = RATE // 10                      # 0,1 s
FFT = 1024
PUNKTE = 384                            # Breite des Spektrums: mittlere 144 kHz
# Durchlass in Hz, bezogen auf die eingestellte Frequenz
DURCHLASS = {"am": (-4500, 4500), "usb": (200, 2800), "lsb": (-2800, -200), "cw": (-250, 250), "nfm": (-6000, 6000)}
CW_TON = 700
RAUSCH_ZU, RAUSCH_AUF = 0.15, 0.13      # Rauschsperre FM: Rauschen oberhalb der Sprache, ohne Signal 0,16 bis 0,19


def tiefpass(grenze, rate, n):
    t = np.arange(n) - (n - 1) / 2
    h = np.sinc(2 * grenze / rate * t) * np.blackman(n)
    return h / h.sum()


def bandpass(von, bis, rate, n):
    """Komplexer Filter: lässt nur von … bis durch, auch einseitig. So werden die Seitenbänder getrennt."""
    t = np.arange(n) - (n - 1) / 2
    return tiefpass((bis - von) / 2, rate, n) * np.exp(1j * np.pi * (von + bis) / rate * t)


class Filter:
    """FIR-Filter mit Gedächtnis über die Blöcke, auf Wunsch mit Teiler."""
    def __init__(self, h, teiler=1, typ=np.complex64):
        self.h, self.teiler = h[::-1].astype(np.complex64 if np.iscomplexobj(h) else np.float32), teiler
        self.rest = np.zeros(len(h) - 1, typ)

    def __call__(self, x):
        x = np.concatenate((self.rest, x))
        self.rest = x[len(x) - len(self.h) + 1:]
        return sliding_window_view(x, len(self.h))[::self.teiler] @ self.h


class Demod:
    def __init__(self, modus, versatz):
        self.vor = Filter(tiefpass(9000, RATE, 129), TEILER)
        self.phase = self.cw_phase = 0.0
        self.pegel, self.gain = 0.0, 0.0
        self.offen, self.gleich = True, None
        self.fenster = np.hanning(FFT).astype(np.float32)
        self.stellen(modus, versatz)

    def stellen(self, modus, versatz):
        self.modus, self.versatz = modus, versatz
        self.kanal = Filter(bandpass(*DURCHLASS[modus], TON, 257))
        self.vorher = 0j
        # FM: Sprache 300–3000 Hz mit Höhenabsenkung, dazu das Rauschen darüber für die Rauschsperre
        t = np.arange(120)
        absenkung = np.exp(-t / (TON * 300e-6))
        self.sprache = Filter(np.convolve(absenkung / absenkung.sum(), 2 * np.real(bandpass(300, 3000, TON, 129))), typ=np.float32)
        self.rauschen = Filter(2 * np.real(bandpass(4500, 8000, TON, 65)), typ=np.float32)
        self.traeger = None

    def _regeln(self, a):
        """Lautstärke angleichen: laut sofort zurücknehmen, leise langsam aufziehen."""
        spitze = float(np.abs(a).max()) + 1e-6
        self.pegel = spitze if spitze > self.pegel else self.pegel * 0.96 + spitze * 0.04
        neu = 0.6 / self.pegel
        alt = min(self.gain or neu, neu * 1.5)
        self.gain = neu
        return np.clip(a * np.linspace(alt, neu, len(a)), -1, 1)

    def ohne_gleichanteil(self, iq):
        """Schein-Träger von rtl_fm auf der Mitte entfernen. Langsam nachgeführt, damit echte Signale daneben bleiben."""
        mittel = complex(iq.mean())
        self.gleich = mittel if self.gleich is None else self.gleich * 0.95 + mittel * 0.05
        return iq - np.complex64(self.gleich)

    def ton(self, iq):
        w = -2 * np.pi * self.versatz / RATE
        x = iq * np.exp(1j * (self.phase + w * np.arange(len(iq)))).astype(np.complex64)
        self.phase = (self.phase + w * len(iq)) % (2 * np.pi)
        z = self.kanal(self.vor(x))
        if self.modus == "am":
            h = np.abs(z)
            mittel = float(h.mean())
            alt = mittel if self.traeger is None else self.traeger
            self.traeger = alt * 0.7 + mittel * 0.3
            return self._regeln(h - np.linspace(alt, self.traeger, len(h)))
        if self.modus == "nfm":
            d = np.angle(z * np.conj(np.concatenate(([self.vorher], z[:-1])))) / np.pi
            self.vorher = z[-1]
            hoch = float(self.rauschen(d).std())
            self.offen = hoch < (RAUSCH_ZU if self.offen else RAUSCH_AUF)
            return np.clip(self.sprache(d) * 3.5, -1, 1) * self.offen
        if self.modus == "cw":
            w = 2 * np.pi * CW_TON / TON
            z = z * np.exp(1j * (self.cw_phase + w * np.arange(len(z))))
            self.cw_phase = (self.cw_phase + w * len(z)) % (2 * np.pi)
        return self._regeln(z.real)

    def messen(self, iq):
        """→ Signal über Rauschen (dB) und Spektrum (dB über dem Rauschen, tiefste Frequenz zuerst)."""
        n = len(iq) // FFT
        s = np.abs(np.fft.fft(iq[:n * FFT].reshape(n, FFT) * self.fenster, axis=1)) ** 2
        db = 10 * np.log10(np.fft.fftshift(s.mean(axis=0)) + 1e-3)
        mitte = db[FFT // 2 - PUNKTE:FFT // 2 + PUNKTE]
        boden = float(np.percentile(mitte, 30))
        f = (np.arange(FFT) - FFT // 2) * RATE / FFT - self.versatz
        von, bis = DURCHLASS[self.modus]
        return max(0.0, float(db[(f >= von) & (f <= bis)].max()) - boden), \
            np.clip(mitte.reshape(-1, 2).max(axis=1) - boden, 0, 99).round().astype(int).tolist()


def main():
    fd, d = int(sys.argv[1]), Demod(sys.argv[2], float(sys.argv[3]))
    steuer, ein, aus, n = b"", sys.stdin.buffer, sys.stdout.buffer, 0
    while True:
        roh = ein.read(BLOCK * 4)
        if len(roh) < BLOCK * 4:
            return 0
        while fd >= 0 and select.select([fd], [], [], 0)[0]:
            stueck = os.read(fd, 4096)
            if not stueck:
                fd = -1
            steuer += stueck
        *zeilen, steuer = steuer.split(b"\n")
        if zeilen:                                          # nur der letzte Stand zählt
            modus, versatz = zeilen[-1].decode().split()
            d.stellen(modus, float(versatz))
        iq = np.frombuffer(roh, "<i2").astype(np.float32).view(np.complex64)
        iq = d.ohne_gleichanteil(iq)
        aus.write((d.ton(iq) * 32000).astype("<i2").tobytes())
        aus.flush()
        if n % 5 == 0:
            snr, spektrum = d.messen(iq)
            print(json.dumps({"snr": round(snr, 1), "offen": bool(d.offen or d.modus != "nfm"), "spektrum": spektrum},
                             separators=(",", ":")), file=sys.stderr, flush=True)
        n += 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except BrokenPipeError:
        os._exit(0)
