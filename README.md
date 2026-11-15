# iPod2Phone

Eine iPod-classic-artige Musik-App für **iOS 12+** mit Click Wheel, die deine Musik-Mediathek
(inkl. Apple-Music-Titel, die du der Mediathek hinzugefügt hast) abspielt.

![Skizze](docs/mockup.png)

## Funktionen

- Hauptmenü: Wiedergabelisten, Interpreten, Alben, Titel, Genres, Einstellungen, Titel mischen, Wird wiedergegeben
- Rechts im Hauptmenü: aktuelles Cover bzw. Cover-Diashow mit langsamem Zoom
- **Click Wheel**
  - Drehen → scrollen (mit Klickgeräusch + Vibration, Beschleunigung bei langen Listen)
  - Mitte → auswählen
  - MENU → zurück (alternativ: auf dem Bildschirm nach rechts wischen)
  - ⏮ / ⏭ → vorheriger/nächster Titel, gedrückt halten = spulen
  - ⏯ → Wiedergabe/Pause
- **Wird wiedergegeben**: Cover mit Spiegelung, Titel/Interpret/Album, „3 von 12“, Fortschritt.
  Rad drehen = Lautstärke, Mitte drücken = Spulmodus (5-s-Schritte)
- Einstellungen: Zufällig (Aus/Titel/Alben), Wiederholen (Aus/Eins/Alle), Klickgeräusch, Vibration, Gehäuse (Silber/Schwarz)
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
