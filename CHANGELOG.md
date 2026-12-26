# Changelog

Alle Versionen von iPod2Phone. Ausführliche Notizen inkl. Funktionsübersicht je Release: `docs/releases/`.

## 0.1.5 „Fernweh“
- Neu: Unterwegs kommen alle Wetterwerte automatisch vom DWD, zu Hause wieder von der Wittboy
- Neu: Radio-Menü – ist der Raspberry Pi nicht erreichbar, sind Weltradio, DAB+ und UKW ausgegraut; Internetradio geht immer
- Geändert: Wetter wartet nur noch etwa 4 statt bis zu 30 Sekunden auf den Pi
- Behoben: Nach dem Verlassen des Hauses blieben alte Wittboy-Werte stehen
- Behoben: Nach dem Öffnen von Weltradio kam das Wetter auch zu Hause nur noch vom DWD

## 0.1.4 „Leuchtturm“
- Neu: Weltradio mit **Kurzwelle & AM** und **Amateurfunk**, Sendersuche, Anmeldung mit PIN oder Passwort, Knopf zur Webseite
- Neu: **Frequenz von Hand** (Rad, Tasten oder eintippen) mit Spektrum zum Antippen, auch für UKW
- Neu: **Aufnehmen** (15 s rückwirkend), Aufnahmen anhören, teilen und löschen
- Server: `server/weltradio/` ersetzt durch den neueren **Weltempfänger** 0.0.8 (`server/weltempfaenger/`), liegt mit Webseite im Release

## 0.1.3 „Polarstern“
- Geändert: iPod nano – dünne Leiste mit dem Zurück-Pfeil jetzt überall (Menüs, Cover Flow, Radio, Uhr, Stoppuhr, Blöcke), mehr Zeilen in den Listen
- Geändert: iPod nano, Radio – Größe der Tasten ⏮/⏯/⏭ begrenzt, damit sie auf schmalen Bildschirmen im Bild bleiben

## 0.1.2 „Nordlicht“
- Geändert: Wetter und Radar – dünne Leiste mit dem Zurück-Pfeil
- Behoben: iPod nano, Wiedergabe – Titel rutschte oben unter die Leiste, Tastflächen der Symbole überlappten; Schrift passt jetzt zur Breite
- Neu: Codename je Release, sichtbar unter Einstellungen → Codename

## 0.1.1
- Neu: **Weltradio** im Radio-Menü – eigener Radio-Dienst auf dem Pi (Port 8120, DAB+ und UKW aus Lübeck), ohne SDR-Zentrale, ohne PIN
- Geändert: **PIN nur noch bei Adressen mit Port 8090** (SDR-Zentrale); sonst keine Abfrage, nur optionaler Knopf „PIN“
- Neu: bei „Eigene Adresse“ lässt sich die PIN gleich mit einspeichern (freiwillig)
- Weltradio: kein Suchlauf-Knopf (feste Senderliste)

## 0.1.0
- Neu: Wetter-App wie unter iOS (aktuell, stündlich, 10 Tage, DWD-Radar, Kacheln), Werte einzeln von Wittboy oder DWD
- Neu: eigene Senderliste je Pi (Lars-Pi / Jannes-Pi)
- Radio: dünne Signalbalken + dB, Sendernamen nicht mehr abgeschnitten, Ton nur auf dem iPhone (Pi-Lautsprecher stumm)

## 0.0.9.1
- Neu: Analog-Uhr – Uhr-App zeigt Analog, Digital oder beides (Mitte drücken bzw. antippen wechselt)

## 0.0.9
- Neu: Radio über den Raspberry Pi mit SDR-Stick – DAB+ und UKW mit Suchlauf, Sender nach Signal sortiert,
  DAB+-Kanäle (z. B. 9D)
- Neu: Signalstärke als Balken + dB in den Listen und live beim Hören
- Neu: Pi wählbar (Jannes-Pi / Lars-Pi / eigene Adresse), PIN im Schlüsselbund
- Radio-Menü: Internetradio, DAB+, UKW, Raspberry Pi

## 0.0.8.1
- Neu: Holo-Strahlen abschaltbar (Darstellung → Holo-Strahlen)
- iPod nano: kleinere Statusleiste, Symbole liegen nicht mehr über der Uhrzeit

## 0.0.8
**Neu**
- Modell **iPod nano (7. Generation)**: Touchscreen in Glasfront mit Alu-Rahmen, Startbildschirm mit runden Symbolen
  (seitenweise), Home-Taste (drücken = Start, halten = Sperre), Wiedergabe mit Tasten ⏮ ⏯ ⏭, Fortschritt/Lautstärke
  per Finger, Blöcke-Schläger per Finger
- **Internetradio** bei allen Modellen: NDR 1 Welle Nord (Lübeck), Ostseewelle, NDR 90,3, eigene Sender per
  Stream-Adresse; Titel aus dem Stream, ⏮/⏭ wechseln den Sender, Kontrollzentrum
- **Holo** mit Lichtkegel und Strahlen aus der Unterkante; Holo für beide Modelle (Modell und Stil getrennt wählbar)

**Behoben**
- Absturz nach ca. 1,5 Minuten Scrollen (Speichermangel durch Cover-Laden im Hintergrund, seit 0.0.7)

## 0.0.7
- Holo neu: normaler iPod flach in 2D als durchsichtiges Hologramm (Projektor-Box, Strahlen und Holo-Quelle entfernt)
- Hauptmenü „Zuletzt hinzugefügt“ mit Datum
- Verhalten → „Bildschirm anlassen“
- Flüssigeres Scrollen: Listen-Cover im Hintergrund, bis 120 Hz auf ProMotion-iPhones

## 0.0.6.2
- Holo neu: kleine Projektor-Box unten (oder Strahl aus dem iPhone), Rad und Bildschirm werden projiziert,
  Einstellung Holo-Quelle

## 0.0.6.1
- Musik endet, wenn die App beendet wird (app-eigener Player, Hintergrund-Audio)

## 0.0.6
- Liedtext aus dem Internet (LRCLIB), mitlaufend mit hervorgehobener Zeile, abschaltbar
- Stil „Holo“ (Bildschirm als Projektion, Hintergrund- und Strahlfarbe wählbar)

## 0.0.5.2
- Cover Flow flüssiger (Spiegelung fest im Bild, Cover im Hintergrund laden), mehr Abstand

## 0.0.5.1
- Rad: nur Kreisbewegung auf dem Ring zählt; blauer Auswahlbalken bleibt beim schnellen Scrollen sichtbar;
  Buchstaben-Einblendung kleiner und rechts

## 0.0.5
- Neue Repo-Bilder, fließender Cover Flow, Wiedergabe per Antippen nur über das Cover im Hauptmenü,
  strengere Rad-Tasten, Wiederholen „Eins“, Lichteffekt-Untermenü

## 0.0.4
- Cover Flow wie iPod classic (Cover umdrehen → Titelliste), eigene Wiedergabelisten + On-The-Go,
  Mitte halten = Optionen, Lade-Blitz + Akku-Anzeige, Kantenglättung, Absturz-Absicherung

## 0.0.3.1
- MENU-Doppeldruck wird nachgeholt, Rad klickt nur bei echter Bewegung, reine Cloud-Listen ausgeblendet

## 0.0.3
- Lichteffekt beim Bewegen, Buchstaben-Schnellsprung, intelligente Listen, Podcasts/Hörbücher, Als Nächstes spielen,
  Deutsch/Englisch, Extras (Uhr, Stoppuhr, Blöcke), Tastensperre, Sterne-Bewertung

## 0.0.2.5
- Fehlerbehebungen: Sortieren, Zufall nach „Zufällig wiedergeben“, Z–A-Warteschlange, Lautstärkebalken, Restzeit > 1 h

## 0.0.2
- Dunkler Menü-Look, Toolbar, Cover/Untertitel in Listen, Cover Flow, neue Wiedergabe-Ansicht, Einstellungen mit Icons

## 0.0.1
- Grundgerüst: iPod-classic-Design, Click Wheel, Menüs, Wiedergabe, Release über CI
