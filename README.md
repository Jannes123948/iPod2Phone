# iPod2Phone

Eine iPod-classic-artige Musik-App für **iOS 12+** mit Click Wheel, die deine Musik-Mediathek
(inkl. Apple-Music-Titel, die du der Mediathek hinzugefügt hast) abspielt.

![Vorschau: Hauptmenü, Cover Flow, Wird wiedergegeben und Radio (Weltradio)](docs/mockup.png)

## Funktionen

- Hauptmenü: Wiedergabelisten, Interpreten, Alben, Titel, Genres, Podcasts, Hörbücher, Extras, Einstellungen,
  Titel mischen, Wird wiedergegeben
- Rechts im Hauptmenü: aktuelles Cover bzw. Cover-Diashow mit langsamem Zoom – **antippen** spielt das gezeigte Album
  bzw. öffnet „Wird wiedergegeben“
- **Click Wheel**
  - Drehen → scrollen (mit Klickgeräusch + Vibration, Beschleunigung bei langen Listen)
  - Schnell drehen → Buchstaben-Schnellsprung (großer Anfangsbuchstabe wird eingeblendet)
  - Mitte → auswählen, **Mitte halten** → Optionen: als Nächstes spielen, zu On-The-Go / zu einer Wiedergabeliste hinzufügen
  - MENU → zurück (alternativ: auf dem Bildschirm nach rechts wischen), **MENU halten** → Tastensperre
  - ⏮ / ⏭ → vorheriger/nächster Titel, gedrückt halten = spulen
  - ⏯ → Wiedergabe/Pause
- **Wiedergabelisten**: eigene Listen erstellen (inkl. On-The-Go), umbenennen, leeren, löschen, Titel entfernen;
  intelligente Listen: Zuletzt hinzugefügt, Meistgespielt (Top 25), Zuletzt gespielt; dazu die Listen der Mediathek
- **Cover Flow** wie beim iPod classic: fließendes Scrollen im Tempo des Rads, Mitte dreht das Cover um und zeigt
  die Titelliste, MENU dreht zurück
- **Wird wiedergegeben**: Cover mit Spiegelung, Titel/Interpret/Album, Bewertung (Sterne), „3 / 12“, Fortschritt,
  Spulen, Lautstärke, Liedtext (aus der Datei oder aus dem Internet über [LRCLIB](https://lrclib.net), wenn vorhanden
  mitlaufend mit hervorgehobener Zeile; abschaltbar unter Verhalten)
- **Extras**: Uhr (analog, digital oder beides), Stoppuhr (mit Runden), Spiel „Blöcke“ (Ball und Schläger, Rad steuert)
- **Modell iPod classic oder iPod nano** (7. Generation: Touchscreen, Home-Taste, Startbildschirm mit Symbolen);
  beide auch im Stil „Holo“
- **Radio**: NDR 1 Welle Nord (Lübeck), Ostseewelle, NDR 90,3 und eigene Sender per Stream-Adresse; laufender Titel aus
  dem Stream, ⏮/⏭ wechseln den Sender
- **DAB+ und UKW über den Raspberry Pi** mit SDR-Stick (SDR-Zentrale): Suchlauf, Sender und DAB+-Kanäle nach Signal
  sortiert, **Signalstärke als Balken + dB**, Lauftext; Pi wählbar (Jannes-Pi / Lars-Pi / Weltradio / eigene Adresse)
- **Weltradio** (Radio → Weltradio): eigener Radio-Dienst auf dem Pi (Port 8120, siehe unten) mit DAB+, UKW,
  **Kurzwelle & AM** und **Amateurfunk**, Sendersuche, **Frequenz von Hand** mit Spektrum und **Aufnahmen**
  (15 Sekunden rückwirkend; anhören, teilen, löschen)
- **PIN**: Bei der SDR-Zentrale (Port 8090) nötig, bei Weltradio nur, wenn dort eine PIN oder ein Passwort vergeben ist.
  Bei **Eigene Adresse** speichert die App Adresse und – freiwillig – die PIN gleich mit (PIN im Schlüsselbund)
- **Wetter**: Wetter-App wie unter iOS (aktuell, stündlich, 10 Tage, DWD-Niederschlagsradar, Kacheln); Werte einzeln
  von der eigenen Station (Wittboy) oder vom DWD, unterwegs automatisch alles vom DWD
- **Zuletzt hinzugefügt** (Hauptmenü): neueste Alben/Titel zuerst, mit Datum („Heute“, „Gestern“, „Vor 3 Tagen“, …)
- **Stil „Holo“**: der normale iPod flach in 2D als durchsichtiges, leuchtendes Hologramm (Umriss, Glaskante,
  Zeilenraster, Abtastlinie, Lichtstrahlen von unten); Hintergrund- und Holo-Farbe wählbar, Animation abschaltbar
- **Bildschirm anlassen** (Verhalten): keine automatische Sperre, solange die App offen ist
- Einstellungen: Musikquelle, Cloud-Titel ausblenden, Verhalten, Darstellung (Stil, Farben, Gehäuse, Lichteffekt beim
  Bewegen des iPhones, Kantenglättung, Bildschirm hell/dunkel, Akku in der Statusleiste, Alben als Cover Flow/Liste),
  Sprache (Deutsch/Englisch)
- Wiedergabe spielt im Hintergrund weiter und erscheint im Kontrollzentrum; wird die App beendet, endet auch die Musik

> Hinweis: Apple Music wird über die **Mediathek** angesprochen. Titel aus dem Apple-Music-Katalog,
> die nicht in deiner Mediathek sind, tauchen nicht auf (das bräuchte einen MusicKit-Developer-Token).

## Weltempfänger (Server für Weltradio)

`server/weltempfaenger/` ist der Radio-Dienst mit Webseite für das Gerät, an dem der RTL-SDR-Stick steckt (Raspberry Pi OS,
Debian, Ubuntu). Er empfängt DAB+, UKW, Lang-, Mittel- und Kurzwelle und Amateurfunk. Eine SDR-Zentrale ist nicht nötig.
Im Release liegt er als `weltempfaenger-server.tar.gz`:

```bash
tar xf weltempfaenger-server.tar.gz
cd weltempfaenger-server
sudo ./install.sh
```

- Das Skript richtet Programme, Stick-Treiber, Port (8120) und Dienst ein und sucht alle Sender; erneut aufrufen = aktualisieren
- Einstellungen: `/etc/weltempfaenger.conf`; entfernen: `sudo ./remove.sh`
- Ein Stick empfängt einen Sender: Wer umschaltet, schaltet für alle um. Hört 45 Sekunden niemand zu, ist der Stick frei
- PIN oder Passwort vergibst du unten auf der Webseite. **Trotzdem nur im Heimnetz benutzen** (Verbindung unverschlüsselt),
  den Port also nicht im Router freigeben
- Kurzwelle braucht einen passenden Stick (RTL-SDR Blog V3/V4) **und** eine passende Antenne (ein paar Meter Draht)
- Aufnahmen liegen auf dem Server in `/var/lib/weltempfaenger/aufnahmen`; nur für den privaten Gebrauch

## Bauen

- **GitHub Actions**: Jeder Push auf `main` baut eine unsignierte `iPod2Phone.ipa` (Artifact).
  Ein Tag `v*` erstellt zusätzlich ein Release mit der IPA.
- **Lokal auf dem Mac**: `iPod2Phone.xcodeproj` in Xcode 15/16 öffnen, Team wählen, auf das iPhone ausführen.

## Installieren (von Windows aus)

1. IPA aus dem Release herunterladen.
2. Mit [Sideloadly](https://sideloadly.io) oder AltStore und deiner Apple-ID auf das iPhone (iOS 12) laden.
3. Beim ersten Start den Zugriff auf „Apple Music und Mediathek“ erlauben.
