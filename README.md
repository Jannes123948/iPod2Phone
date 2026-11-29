# iPod2Phone

Eine iPod-classic-artige Musik-App für **iOS 12+** mit Click Wheel, die deine Musik-Mediathek
(inkl. Apple-Music-Titel, die du der Mediathek hinzugefügt hast) abspielt.

![Skizze](docs/mockup.png)

## Funktionen

- Hauptmenü: Wiedergabelisten, Interpreten, Alben, Titel, Genres, Podcasts, Hörbücher, Extras, Einstellungen,
  Titel mischen, Wird wiedergegeben
- Rechts im Hauptmenü: aktuelles Cover bzw. Cover-Diashow mit langsamem Zoom
- **Click Wheel**
  - Drehen → scrollen (mit Klickgeräusch + Vibration, Beschleunigung bei langen Listen)
  - Schnell drehen → Buchstaben-Schnellsprung (großer Anfangsbuchstabe wird eingeblendet)
  - Mitte → auswählen, **Mitte halten** → als Nächstes spielen (Titel, Album, Wiedergabeliste)
  - MENU → zurück (alternativ: auf dem Bildschirm nach rechts wischen), **MENU halten** → Tastensperre
  - ⏮ / ⏭ → vorheriger/nächster Titel, gedrückt halten = spulen
  - ⏯ → Wiedergabe/Pause
- **Wiedergabelisten** mit intelligenten Listen: Zuletzt hinzugefügt, Meistgespielt (Top 25), Zuletzt gespielt
- **Wird wiedergegeben**: Cover mit Spiegelung, Titel/Interpret/Album, Bewertung (Sterne), „3 / 12“, Fortschritt,
  Spulen, Lautstärke, Liedtext
- **Extras**: Uhr, Stoppuhr (mit Runden), Spiel „Blöcke“ (Ball und Schläger, Rad steuert)
- Einstellungen: Musikquelle, Cloud-Titel ausblenden, Verhalten, Darstellung (Farben, Gehäuse, Lichteffekt beim
  Bewegen des iPhones, Bildschirm hell/dunkel, Alben als Cover Flow/Liste), Sprache (Deutsch/Englisch)
- Wiedergabe läuft über den System-Musikplayer, spielt also im Hintergrund weiter und erscheint im Kontrollzentrum

> Hinweis: Apple Music wird über die **Mediathek** angesprochen. Titel aus dem Apple-Music-Katalog,
> die nicht in deiner Mediathek sind, tauchen nicht auf (das bräuchte einen MusicKit-Developer-Token).

## Bauen

- **GitHub Actions**: Jeder Push auf `main` baut eine unsignierte `iPod2Phone.ipa` (Artifact).
  Ein Tag `v*` erstellt zusätzlich ein Release mit der IPA.
- **Lokal auf dem Mac**: `iPod2Phone.xcodeproj` in Xcode 15/16 öffnen, Team wählen, auf das iPhone ausführen.

## Installieren (von Windows aus)

1. IPA aus dem Release herunterladen.
2. Mit [Sideloadly](https://sideloadly.io) oder AltStore und deiner Apple-ID auf das iPhone (iOS 12) laden.
3. Beim ersten Start den Zugriff auf „Apple Music und Mediathek“ erlauben.
