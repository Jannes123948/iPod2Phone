"""MP3-Datei mit Längenangabe mitschreiben.

DAB+ kommt mit wechselnder Bitrate. Ohne den „Xing“-Kopf am Dateianfang raten Player die Dauer und zeigen nur ein paar
Sekunden an. Der Platz dafür wird zu Beginn freigehalten, beim Schließen kommen Anzahl, Größe und Sprungtabelle hinein.
"""
BITRATEN = {True: (0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320),       # MPEG 1, Layer III
            False: (0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160)}          # MPEG 2 und 2.5
RATEN = {3: (44100, 48000, 32000), 2: (22050, 24000, 16000), 0: (11025, 12000, 8000)}
MERKSCHRITT = 40            # für die Sprungtabelle: etwa jede Sekunde eine Stelle


def rahmen(d, i=0) -> int:
    """Länge des MP3-Rahmens, der bei i beginnt, oder 0, wenn dort keiner ist."""
    if len(d) < i + 4 or d[i] != 0xFF or d[i + 1] & 0xE6 != 0xE2:
        return 0
    version, bit, rate = d[i + 1] >> 3 & 3, d[i + 2] >> 4, d[i + 2] >> 2 & 3
    if version == 1 or bit in (0, 15) or rate == 3:
        return 0
    return (144 if version == 3 else 72) * BITRATEN[version == 3][bit] * 1000 // RATEN[version][rate] + (d[i + 2] >> 1 & 1)


class Mp3Datei:
    def __init__(self, pfad):
        self.f = open(pfad, "wb")
        self.rest = b""             # noch nicht vollständig gelesener Rahmen
        self.kopf = None            # die 4 Kopfbytes des Rahmens mit der Längenangabe
        self.anzahl = self.bytes = 0
        self.stellen = []

    def _anfang(self):
        """Ersten echten Rahmen suchen: danach muss gleich der nächste folgen."""
        d = self.rest
        for i in range(len(d) - 4):
            n = rahmen(d, i)
            if n and rahmen(d, i + n):
                eins = d[i + 1] >> 3 & 3 == 3
                h = bytes((0xFF, d[i + 1] | 1, (5 if eins else 8) << 4 | d[i + 2] & 0x0C, d[i + 3]))      # 64 kbit/s
                self.kopf, self.rest = h, d[i:]
                self._raus(h + bytes(rahmen(h) - 4))
                return

    def _raus(self, daten):
        self.f.write(daten)
        self.bytes += len(daten)

    def schreiben(self, daten: bytes):
        self.rest += daten
        if not self.kopf:
            self._anfang()
            if not self.kopf:
                return
        d, i = self.rest, 0
        while i + 4 <= len(d):
            n = rahmen(d, i)
            if not n:                       # Lücke im Empfang: bis zum nächsten Rahmen überspringen
                i += 1
                continue
            if i + n > len(d):
                break
            if self.anzahl % MERKSCHRITT == 0:
                self.stellen.append(self.bytes)
            self._raus(d[i:i + n])
            self.anzahl += 1
            i += n
        self.rest = d[i:]

    def _xing(self) -> bytes:
        h = self.kopf
        eins, mono = h[1] >> 3 & 3 == 3, h[3] >> 6 == 3
        seite = (17 if mono else 32) if eins else (9 if mono else 17)
        tabelle = bytes(min(255, self.stellen[min(len(self.stellen) - 1, self.anzahl * p // 100 // MERKSCHRITT)] * 256 // self.bytes)
                        for p in range(100))
        x = h + bytes(seite) + b"Xing" + (7).to_bytes(4, "big") + self.anzahl.to_bytes(4, "big") + self.bytes.to_bytes(4, "big") + tabelle
        return x + bytes(rahmen(h) - len(x))

    def schliessen(self):
        try:
            if self.anzahl:
                self.f.seek(0)
                self.f.write(self._xing())
        finally:
            self.f.close()


def reparieren(quelle, ziel):
    """Vorhandene Datei mit Längenangabe neu schreiben. → Anzahl der Rahmen"""
    m = Mp3Datei(ziel)
    with open(quelle, "rb") as f:
        while d := f.read(65536):
            m.schreiben(d)
    m.schliessen()
    return m.anzahl
