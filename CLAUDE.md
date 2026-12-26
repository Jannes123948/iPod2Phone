# CLAUDE.md – iPod2Phone

iPod-classic-artige Musik-App für **iOS 12+** (UIKit, Swift 5). Greift über die Mediathek auf Apple Music / die Musik-App zu.
Sprache der App, der Commits und der Kommunikation mit dem Nutzer: **Deutsch**.

- Repo (**öffentlich!** – nichts Privates hineinschreiben): https://github.com/Jannes123948/iPod2Phone
- Releases: `v0.0.1`, `v0.0.2`, `v0.0.2.5`, `v0.0.3`, `v0.0.3.1`, `v0.0.4`, `v0.0.5`, `v0.0.5.1`, `v0.0.5.2`, `v0.0.6`, `v0.0.6.1`, `v0.0.6.2`, `v0.0.7`, `v0.0.8`, `v0.0.8.1`, `v0.0.9`, `v0.0.9.1`, `v0.1.0`, `v0.1.1`, `v0.1.3` „Polarstern“, `v0.1.4` „Leuchtturm“, `v0.1.5` „Fernweh“ (aktuell) – je mit unsignierter `iPod2Phone.ipa` (~16 MB)
- Lokal: Git + GitHub CLI installiert (`gh` als Jannes123948 angemeldet). In PowerShell ggf. PATH neu laden:
  `$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')`
- Python 3.12 + Pillow sind installiert (per winget, nur Benutzer): `& "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe" tools/gen_pbxproj.py .`
  bzw. `… tools/render.py .` (App-Icons + `docs/mockup.png`). IDs im Projekt sind deterministisch (`A1F…000NN`/`A1B…000NN`, NN = Position in `srcs`).
- Commit-Nachrichten mit Anführungszeichen: über Datei (`git commit -F`), PowerShell 5.1 zerlegt sonst die Argumente.
- Entwickelt wird auf **Windows** (kein Xcode lokal!). Gebaut wird ausschließlich über GitHub Actions (macOS-Runner).
- Installation beim Nutzer: Sideloadly / AltStore (signiert dort mit der eigenen Apple-ID).

## Harte Einschränkungen (iOS 12)

- **Kein SwiftUI, keine SF Symbols, kein Combine, keine Scene-Delegates.** Nur UIKit, `@UIApplicationMain` + `AppDelegate.window`.
- Icons werden mit `UIBezierPath` in `Icons.swift` gezeichnet (`UIGraphicsImageRenderer`, Template-Images).
- Deployment Target 12.0, nur iPhone (`TARGETED_DEVICE_FAMILY = 1`), nur Hochformat, arm64.
- Swift-Fallstrick: mehrdeutige Trailing Closures vermeiden → Closures bei `.toggle({ … })` / `.check({ … })` in Klammern,
  `MenuItem` über Builder-Methoden konfigurieren, in `map` explizite Closure-Typen.

## Build & Release

- **Kein Xcode lokal** → jede Änderung muss über CI geprüft werden. Compile-Fehler stehen im Log (Step gibt `error:`-Zeilen aus `build.log` aus).
- Workflow: `.github/workflows/build.yml`
  - Trigger: Push auf `main` und Tags `v*`.
  - Runner `macos-15`, wählt das **neueste** `/Applications/Xcode_16.*.app` (`sort -t. -k2 -n | tail -n1`) – Xcode 16.0 schlug fehl („iOS 18.0 Platform Not Installed“).
  - `xcodebuild … CODE_SIGNING_ALLOWED=NO`, danach Test, ob `build/Release-iphoneos/iPod2Phone.app/iPod2Phone` existiert (kein `|| true` verschlucken!).
  - Packt `Payload/` → `iPod2Phone.ipa`, lädt Artefakt hoch, bei Tag: `gh release create`.
- **Changelog bei jedem Release (Wunsch des Nutzers):** vor dem Tag `docs/releases/vX.Y.Z.md` schreiben (Neu / Geändert /
  Behoben / Bekannte Punkte + vollständige **Funktionsübersicht** + Installation) und `CHANGELOG.md` oben ergänzen.
  Der Workflow nimmt die Datei als Release-Text (`--notes-file`), fehlt sie, gibt es nur den Standardsatz.
- **Release-Ablauf:** Version in `tools/gen_pbxproj.py` erhöhen (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`) → Projekt neu generieren → committen → push `main` → CI grün abwarten (`gh run watch`) → `git tag vX.Y.Z && git push origin vX.Y.Z` → Release prüfen (`gh release view`).
- **Codename je Release (Wunsch des Nutzers, seit 0.1.2):** `Settings.codename` bei jedem Release neu setzen (Einstellungen → Codename;
  der Workflow übernimmt ihn in den Release-Titel), auch in `CHANGELOG.md` und den Release-Notizen nennen.
- Versionierung: 0.0.1, 0.0.2, … (Nutzer gibt die Nummer vor).
- Git-Identität im Repo: `user.name = Jannes123948`, E-Mail = GitHub-**noreply**-Adresse (niemals die private Mail verwenden).

## Xcode-Projekt (handgeneriert!)

`iPod2Phone.xcodeproj/project.pbxproj` wird **nicht** von Hand editiert, sondern erzeugt:

```
python tools/gen_pbxproj.py .
```

- Neue Swift-Datei → Namen in die `srcs`-Liste in `tools/gen_pbxproj.py` eintragen, dann neu generieren (Script prüft, dass alle Dateien existieren).
- objectVersion 54, Bundle-ID `com.ipod2phone.app`, Info.plist nutzt `$(MARKETING_VERSION)` / `$(CURRENT_PROJECT_VERSION)`.
- `tools/render.py` (Pillow, Windows-Fonts) erzeugt App-Icons (`Assets.xcassets/AppIcon.appiconset`) und `docs/mockup.png`.
  Mockup = vier Geräte (Hauptmenü, Cover Flow, Wiedergabe, Radio/Weltradio) im Standard-Look (schwarz/dunkel); Maße aus dem App-Code (iPhone X),
  Cover sind erzeugte Platzhalter. Bei Layout-Änderungen in der App auch `render.py` anpassen.

## Architektur (`iPod2Phone/`)

| Datei | Inhalt |
|---|---|
| `AppDelegate.swift` | Fenster, Root = `IPodViewController`, `Settings.registerDefaults()` |
| `IPodViewController.swift` | Gehäuse (Gradient), Bezel, Bildschirm, Statusleiste, Click Wheel; Navigations-Stack (`push`, `pop`, `replaceTop` mit Crossfade, `showNowPlaying`); `applyTheme()` färbt alles sofort neu; Wheel-Callbacks (Menu = zurück, Halten = Spulen); Wischen nach rechts = zurück |
| `Screen.swift` | Basisklasse `ScreenView` (host, title, Toolbar, `contentRect`, Hooks `wheelRotated`, `centerPressed`, `willAppear`, `didDisappear`, `applyPalette`); `ActionButton`; `ToolbarView` (Zurück-Pfeil + Buttons) |
| `MenuScreen.swift` | Listen: `MenuItem` (Builder: `withSubtitle`, `withDetail`, `withAccessory`, `withArtwork`, `withIcon`, `asCloud`, `asSong`, `asPinned`, `asDisabled`, `onSelect`), `Accessory` (none/chevron/toggle/check), A–Z-Sortierung (gepinnte Einträge bleiben oben), Wheel-Beschleunigung, `MenuCell` |
| `CoverFlowScreen.swift` | Cover Flow für Alben (CATransform3D, `m34`, Spiegelung), ±6 Cover sichtbar |
| `NowPlayingScreen.swift` | Wiedergabe: gekipptes Cover + Spiegelung, Seiten Fortschritt/Spulen/Lautstärke/Liedtext (Mitteltaste wechselt), Drehen auf Fortschrittsseite = Lautstärke für 2 s; Toolbar: Liedtext, Zufall, Wiederholen |
| `Menus.swift` | Alle Menüs: Hauptmenü (mit Cover-Slideshow), Wiedergabelisten, Interpreten (+ Compilations), Alben (Cover Flow ↔ Liste), Titel (gepinnt „Zufällig wiedergeben“), Genres, Einstellungen (Musikquelle, Cloud-Titel ausblenden, Verhalten, Darstellung, Zurücksetzen, Cache leeren, Version), generische `choice<T>`-Auswahlliste |
| `Library.swift` | `MPMediaQuery`-Wrapper (`prepared()` filtert Cloud-Titel bei `hideCloud`), `ArtworkCache` (NSCache) |
| `Player.swift` | `MPMusicPlayerController.applicationQueuePlayer` (seit 0.0.6.1; Hintergrundmodus `audio`, `AVAudioSession` `.playback` erst beim Abspielen aktiv, Kontrollzentrum; Musik endet mit der App, `applicationWillTerminate` → `Player.stop()`); Zufall/Wiederholen; `positionText` „x / N“; `VolumeController` über versteckten `MPVolumeView`-Slider |
| `ClickWheelView.swift` | Eigene Touch-Logik: Winkelschritte π/10, Tastenbereiche, Halten zum Spulen |
| `ArtworkSlideshowView.swift` | Ken-Burns-Slideshow im Hauptmenü |
| `StatusBarView.swift` | Titel, Uhrzeit, Lautsprecher, Play/Pause, Akku (`BatteryView`) |
| `Settings.swift` | UserDefaults-Keys + Defaults, `ScreenStyle`, `Feedback` (Haptik/Klick) |
| `Theme.swift` | `DeviceColor` (9), `WheelColor` (Auto/Weiß/Schwarz/Grau), `AccentColor` (7), `CaseFinish` (Klassisch/Matt/Glänzend), `Theme.current`, `ScreenPalette` (hell/dunkel), `Palette.accent` |
| `Icons.swift` | Alle Vektor-Icons + Hilfsfunktionen |
| `Localization.swift` | `Language` (Auto/Deutsch/English), `L("deutscher Text")` → Englisch aus Tabelle (deutscher Text = Schlüssel; neue Texte dort eintragen) |
| `Playlists.swift` | Eigene Wiedergabelisten `CustomPlaylists` (UserDefaults `customPlaylists`, Persistent-IDs, „On-The-Go“ immer vorhanden) + `Menus.actions` (Optionen beim Mitte-Halten), `addToPlaylist`, `playlistOptions` |
| `Lyrics.swift` | `LyricsService`: Liedtext aus Mediathek → Cache-Ordner `Caches/Lyrics/<id>.json` → LRCLIB (`lrclib.net/api/get`, dann `/api/search`, Dauer ±3 s, mitlaufend bevorzugt); `Lyrics.lines` parst LRC |
| `Holo.swift` | `DeviceStyle` (Klassisch/Holo), `DeviceModel` (iPod classic/iPod nano), `HoloBackground` (8), `HoloBeam` (8 = „Holo-Farbe“, inkl. Systemfarbe), `HoloStage` (nur CALayer: Hintergrund, Halo, Gehäuse-Umriss mit Glaskante, Raster + Abtastlinie über dem ganzen iPod, gemeinsames Schweben/Flackern) |
| `Radio.swift` | `RadioStation`/`RadioStations` (feste Sender NDR 1 Welle Nord Lübeck, Ostseewelle, NDR 90,3 + eigene in UserDefaults `radioStations`), `RadioPlayer` (AVPlayer, ICY-Titel über `AVPlayerItemMetadataOutput`, Kontrollzentrum + `MPRemoteCommandCenter`, Notification `.radioChanged`), `RadioScreen`, `Menus.radio()`, `askForStation` |
| `PiRadio.swift` | Radio über Raspberry Pi + SDR-Stick via „SDR-Zentrale“ (Port 8090, `/api/digitalradio/sdr`: `status`/`stations` ohne Login, `enter`/`tune`/`scan`/`scancancel`/`leave` mit PIN-Cookie über `/api/login`); `PiRadio.hosts` Jannes-Pi 10.0.10.25 / Lars-Pi 10.0.0.20, PIN je Pi im Schlüsselbund; `Signal` (Balken + dB: DAB+ SNR, UKW Pilot); Menüs `dabRadio` (Suchlauf, Alle Sender, Kanäle – bestes Signal zuerst), `fmRadio`, `piSettings`; `PiScanScreen`; `SignalBarsView`. Stick wird nur zurückgegeben (`leave`), wenn die App ihn umgeschaltet hat |
| `Weather.swift` | Wetter: `WeatherService` (Bright Sky = DWD: `current_weather`, `weather` 10 Tage, `radar` plain; Grundkarte DWD-WMS `dwd:Warngebiete_Kreise`; Wittboy über `/api/wetter/jetzt`, Standort `/api/standort` der Zentrale), `WeatherField`-Quelle je Wert (UserDefaults `weatherSource.*`), `WeatherScreen`, `RadarView`/`RadarScreen`, `WeatherIcons` (farbig), `Menus.weatherSettings` |
| `Nano.swift` | iPod nano 7G: `NanoHomeScreen` (runde Symbole, 2 Spalten, seitenweise), `NanoIconView`, `NanoHomeButton` (Drücken = Start, 1 s halten = Sperre, Holo-Variante) |
| `Extras.swift` | `ClockScreen` (Analog/Digital/beides, `ClockStyle` in UserDefaults `clockStyle`, Mitte/Antippen wechselt; `AnalogClockView` nur CALayer, Sekundenzeiger per CADisplayLink 30 fps), `Stopwatch` + `StopwatchScreen`, `BlocksGameScreen` (Ball und Schläger, CADisplayLink, Rekord in `blocksBest`) |

**Weltradio** = Server „Weltempfänger“ (`server/weltempfaenger/`, Kopie von `server/` aus dem Repo `Jannes123948/Weltempfaenger`, Stand v0.0.8;
Änderungen dort machen und hierher kopieren). Läuft auf Jannes-Pi 10.0.10.25, **Port 8120**, systemd `weltempfaenger.service`, `/opt/weltempfaenger`,
Daten `/var/lib/weltempfaenger`, Einstellungen `/etc/weltempfaenger.conf`. Der Workflow packt ihn als `weltempfaenger-server.tar.gz` ins Release.
Ein Stick = ein Sender für alle; 45 s ohne Hörer → Stick frei; Umschalten höchstens alle 4 s je IP (429 → App wiederholt von selbst).
Schnittstelle: Kopf von `weltempfaenger.py`. App-Seite: `Weltradio.swift` (Menüs, `TunerScreen` mit `SpectrumView`, Aufnahmen, Anmeldung) und
`PiRadio.isWelt`-Zweige (`tuneWelt`, `scan`); Kurzwelle = Quelle `RadioStation.piWelt` (`mhz` + `mode`), liegt die neue Frequenz < 70 kHz daneben,
läuft der Ton weiter (`nahtlos`). Suche nur ohne Zuhörer (App stoppt vorher ihr Radio). Der Server kann keine Teilabrufe (Range) →
Aufnahmen werden erst geladen (`Caches/Weltradio`), dann lokal abgespielt (Quelle `RadioStation.recording`, ⏮/⏭ = 15 s).
PIN/Passwort optional (`gesperrt` im Status, Cookie `welt_token`), im Schlüsselbund je Host **und Port**. Nicht im Router freigeben (kein HTTPS).

Weitere Mechaniken (0.0.3): `ScreenView.centerHeld()` (Mitte halten), `MenuItem.onHold` (+ langes Antippen) → `Menus.queueNext` /
`Player.playNext` (`prepend`); MENU halten (1 s) = Tastensperre (`IPodViewController.toggleLock`, Schloss in Statusleiste);
`showToast(_:)`; `rebuild(path:)` baut die Navigation neu (Sprachwechsel, Zurücksetzen); Buchstaben-Schnellsprung in sortierbaren
`MenuScreen`s (>40 Einträge, schnelles Drehen); `MotionLight` (CoreMotion) in `Theme.swift` für den Lichteffekt.

Einstellungen → **Darstellung**: Modell (iPod classic/iPod nano), Stil (Klassisch/Holo, gilt für beide Modelle; bei Holo zusätzlich Holo-Hintergrund, Holo-Farbe, Holo-Animation), Gerätefarbe, Radfarbe, Systemfarbe, Gehäuse, Bildschirm (Auto/Hell/Dunkel), Alben anzeigen als. Änderungen rufen `host.applyTheme()` auf und sind sofort sichtbar.

## Haptik / Vibration (`Feedback` in `Settings.swift`)

Modell per `uname` (`iPhoneX,Y`):
- iPhone 7+ (`major >= 9`): `UISelectionFeedbackGenerator` (Drehen), `UIImpactFeedbackGenerator(.medium)` (Drücken)
- iPhone 6s/6s Plus (`iPhone8,1/8,2`): `AudioServicesPlaySystemSound` 1519 (Drehen) / 1520 (Drücken)
- Ältere: nur `kSystemSoundID_Vibrate` beim Drücken
- Klickgeräusch: System-Sound 1104
- Hinweis an Nutzer: am iPhone „System-Haptik“ (Töne & Haptik) muss an sein.

## Apple Music

- Nur **Mediathek** über `MPMediaQuery` (inkl. zur Mediathek hinzugefügter Apple-Music-Titel). `NSAppleMusicUsageDescription` in Info.plist.
- Katalog-Titel außerhalb der Mediathek bräuchten MusicKit + Developer Token → bewusst nicht umgesetzt (im README dokumentiert).

## Bekannte Nutzerprobleme

- Sideloadly `LOCKDOWN_E_INVALID_HOST_ID` = Kopplungsproblem, nicht die IPA: iPhone „Standort & Datenschutz zurücksetzen“, `C:\ProgramData\Apple\Lockdown\*` löschen, iTunes von apple.com (nicht Microsoft Store), neu vertrauen, Sideloadly neu starten.

## Offene Punkte / Ideen


- Vibration und Sideloadly-Fix auf dem Gerät des Nutzers noch unbestätigt.
- Auf dem Gerät zu prüfen (0.0.3): „Als Nächstes spielen“ (`prepend` mit systemMusicPlayer), Stärke des Lichteffekts,
  Podcasts/Hörbücher (nur sichtbar, wenn sie in der Mediathek liegen).
- `ScreenView.wheelRotated(_:) -> Bool`: `true` nur, wenn sich etwas bewegt hat – nur dann klickt/vibriert das Rad.
- MENU-Drücke während einer Navigations-Animation werden gemerkt (`pendingPops`) und danach nachgeholt.
- Zurück immer über `IPodViewController.back()`: fragt erst `ScreenView.menuPressed()` (Cover Flow dreht so das Cover zurück).
  Weitere Hooks: `allowsSwipeBack` (Cover Flow: nein, dort blättert Wischen), `wheelHaptics` (Cover Flow: nur Klick, keine Vibration).
- Cover Flow wie iPod classic: Mitte dreht das Cover um → `AlbumBackView` (Titelliste) + `TrackCell` in `CoverFlowScreen.swift`.
  Scrollen fließend per `CADisplayLink` (`position` läuft `index` hinterher), `zPosition = -|Abstand|` in jedem Bild, Abstände `firstGap` 0,85 / `stepGap` 0,36, Cover = 42 % der Breite. Spiegelung fest im Bild (`ArtworkCache.reflected`), Laden im Hintergrund (`CoverView.load`) – keine Masken, sonst ruckelt es.
- Wiedergabe startet per Antippen nur über das Cover rechts im Hauptmenü (`ArtworkSlideshowView.onTap`); Rad-Tasten zählen nur bei
  kurzem Antippen (< 0,45 s, kaum Bewegung) – Finger auflegen/abheben startete sonst ⏯.
- Liedtext: Apple-Music-Titel liefern über `MPMediaItem.lyrics` **keinen** Text (nur eigene Dateien mit Text) →
  `LyricsService` lädt aus dem Internet (LRCLIB, ohne Konto, `Settings.onlineLyrics`, Verhalten → „Liedtext aus dem Internet“).
  Geladen wird erst beim Öffnen der Liedtext-Seite. Mitlaufender Text: aktuelle Zeile fett + automatisch zur Mitte gescrollt
  (Timer 0,25 s), nach Drehen/Wischen 4 s Pause. „Cache leeren“ löscht auch die gespeicherten Texte.
- Holo-Stil (`Settings.deviceStyle == .holo`, seit 0.0.7 neu): derselbe iPod wie Klassisch, flach in 2D und durchsichtig.
  Layout wie Klassisch, aber innerhalb von `device` (freistehendes Gehäuse mit Rand, Eckenradius 10 % der Breite);
  `body`/`shine`/`shade` ausgeblendet, `HoloStage.layout(bounds:device:radius:)` zeichnet Umriss (Leuchten nur am Rand
  per Band-`shadowPath`) + Überlagerung über den ganzen iPod. Rad als Hologramm (`ClickWheelView.hologram`).
  Rahmen leuchtet (Schatten mit `shadowPath`!). Projektor-Box/Lichtkegel/Holo-Quelle (0.0.6.2) wurden entfernt.
  Bildschirm bleibt deckend (kein `alpha` < 1 → sonst Offscreen-Rendering, Cover Flow ruckelt). Animationen nur mit
  `holoAnimation` und ohne „Bewegung reduzieren“, werden in `appBecameActive` neu gestartet.
- `ArtworkCache`: Bilder werden auf die angefragte Pixelgröße verkleinert (`downscaled`), Cache 40 MB, Leeren bei Speicherwarnung –
  `MPMediaItemArtwork.image(at:)` liefert sonst oft das Original (vermutete Absturzursache: Speichermangel).
- Click Wheel: Drehen zählt nur auf dem Ring (> 1,05 × Mittelradius) und nur tangential (radial/gerades Wischen wird ignoriert), max. 2 Schritte pro Bewegung; Tastendruck nur bei < 12 pt Weg und < 0,45 s.
- Lichteffekt-Untermenü: `Settings.lightCase` / `lightScreen` / `lightWheel` (3D je Teil) + `motionLight` (Bewegungssensor; aus = Ruhelage).
- Hauptmenü „Zuletzt hinzugefügt“ (`Menus.recentlyAdded`, `Library.recentlyAddedGroups` nach Album gruppiert,
  `Library.addedText` = Heute/Gestern/Vor N Tagen/Datum). Verhalten → „Bildschirm anlassen“ (`Settings.keepScreenOn` →
  `isIdleTimerDisabled`, angewendet in `applyTheme` und `appBecameActive`).
- Modell nano (`Settings.deviceModel`): Root = `NanoHomeScreen` statt `Menus.main` (`makeRoot`; Wechsel → `applyTheme`
  baut die Navigation neu). Kein Rad (Radfarbe ausgeblendet), Glasfront `nanoFront` im Alu-Rahmen, Home-Taste → `goHome()`.
  Touch-Ersatz fürs Rad: Tasten ⏮⏯⏭ + Slider ziehen in `NowPlayingScreen`, Cover antippen = Seite, Blöcke-Schläger ziehen.
  Holo + nano: gleicher Umriss/Lichtkegel, Home-Taste leuchtet (`setHologram`), schwebt mit (`HoloStage.install(parts:)`).
- Radio und Musik schließen sich aus (`Player.play/togglePlay` → `RadioPlayer.stop()`); bei aktivem Radio steuern ⏯/⏭/⏮
  das Radio (⏭/⏮ = Sender), `showNowPlaying()` zeigt dann `RadioScreen`. `NSAllowsArbitraryLoadsForMedia` für HTTP-Streams
  (z. B. später Raspberry Pi mit SDR-Stick als eigener Sender – noch offen).
- Unterwegs (Pi antwortet nicht, `PiRadio.probe`/`isReachable`, 4 s): im Radio-Menü sind Weltradio, DAB+ und UKW ausgegraut
  (alle 5 s neu geprüft), Internetradio und „Raspberry Pi“ bleiben; Wetter nimmt automatisch DWD (`WeatherService.fetchPi`).
- Pis per SSH: Schlüssel `~/.ssh/ipod2phone_pi` (root@10.0.10.25 „JannesPI“, root@10.0.0.20 „urbackupraspi“, beide Pi 5 mit
  SDR-Zentrale). Passwörter nirgends speichern. Auf den Pis laufen viele Dienste – nur lesend arbeiten, Stick nicht ungefragt umschalten.
- Holo: Lichtkegel + 9 Strahlen von der Unterkante (`HoloStage` `beam`/`rays`/`source`), iPod dafür kleiner (Platz unten 8 % H).
- Leiste oben: `ScreenView.slimToolbar` = dünn, nach der Breite bemessen (nano: überall; classic: nur Wetter, Radar). Beim nano Schrift und
  Symbole nie nach der Bildschirmhöhe bemessen (`unit` in `NowPlayingScreen.layoutSubviews`), sonst rutscht Text unter die Leiste.
- Performance: Listen-Cover laden im Hintergrund (`ArtworkCache.cached` / `listQueue` mit `autoreleaseFrequency: .workItem`, `autoreleasepool` beim Verkleinern,
  `DispatchWorkItem` je Zelle wird beim Neubelegen abgebrochen – ohne das stürzte 0.0.7 nach ~1,5 min Scrollen ab), `MenuCell.setCurrent`
  ändert nur Farben; `CADisableMinimumFrameDurationOnPhone` + `CADisplayLink.preferMaxFrameRate()` (bis 120 Hz).
- Statusleiste: Lade-Blitz, `Settings.batteryStyle` (Symbol / Symbol + Prozent / Prozent / Aus); `Settings.edgeSmoothing`
  (`allowsEdgeAntialiasing` auf gekippten Covern).

## Verlauf

- **0.0.1** – Grundgerüst nach Foto `IMG_0002.PNG`: helles iPod-classic-Design, Click Wheel, Menüs, Wiedergabe, Release über CI.
- **0.0.2** – Menü-Look nach `IMG_0100–0106.PNG`: dunkler Bildschirm, Toolbar mit Zurück + A–Z, Cover/Untertitel/Anzahl/Cloud-Symbol in Listen, Cover Flow, neue Wiedergabe-Ansicht (Seitenpunkte, Liedtext, Zufall, Wiederholen), Einstellungen mit Icons, Darstellungs-Optionen, Vibrations-Fallback für ältere iPhones.
- **0.0.2.5** – Fehlerbehebungen: Sortieren springt nicht mehr ans Ende, Zufall bleibt nach „Zufällig wiedergeben“ nicht an,
  Z–A-Reihenfolge in der Warteschlange, Lautstärkebalken folgt Tasten, Restzeit > 1 h.
- **0.0.3** – Lichteffekt beim Bewegen, Buchstaben-Schnellsprung, intelligente Listen, Podcasts/Hörbücher, Als Nächstes spielen,
  Sprache Deutsch/Englisch, Extras (Uhr, Stoppuhr, Blöcke), Tastensperre, Sterne-Bewertung.
- **0.0.3.1** – MENU-Doppeldruck wird nachgeholt, Rad klickt nur bei echter Bewegung, reine Cloud-Wiedergabelisten werden mit ausgeblendet.
- **0.0.4** – Cover Flow wie iPod classic (Cover umdrehen → Titelliste, nur Klicken, Wischen blättert), eigene Wiedergabelisten +
  On-The-Go, Wiedergabelisten-Umschalter Apple Music / Eigene Listen (`Settings.playlistsLibrary`), Mitte halten = Optionsmenü, Lade-Blitz + Akku-Anzeige-Einstellung, Kantenglättung, Absturz-Absicherung (Artwork-Speicher,
  Main-Thread).
- **0.0.5** – Neue Repo-Bilder (Mockup + App-Icon im dunklen Design), fließender Cover Flow (Tempo folgt dem Rad, nichts wird
  übersprungen, kein Überlappen, mehr Abstand), Wiedergabe per Antippen nur über das Cover im Hauptmenü, strengere Rad-Tasten,
  Liedtext über Mediathek-Eintrag, Wiederholen „Eins“ mit 1, Lichteffekt-Untermenü (3D je Teil + Bewegungssensor).
- **0.0.5.1** – Rad: nur Kreisbewegung auf dem Ring zählt (gerades Wischen springt nicht mehr, Wischen ≠ Tastendruck);
  blauer Auswahlbalken bleibt beim schnellen Scrollen sichtbar; Buchstaben-Einblendung kleiner und rechts.
- **0.0.5.2** – Cover Flow flüssiger (Spiegelung fest im Bild statt Maske, Cover im Hintergrund laden) und mehr Abstand
  (Cover 42 % der Breite, Abstände 0,85 / 0,36).
- **0.0.6** – Liedtext aus dem Internet (LRCLIB, mitlaufend mit hervorgehobener Zeile, abschaltbar), Stil „Holo“
  (iPod ohne Display, Bildschirm als Projektion; Hintergrund- und Strahlfarbe wählbar, Animation abschaltbar).
- **0.0.6.1** – Musik endet, wenn die App beendet wird (app-eigener Player statt System-Musikplayer, Hintergrund-Audio).
- **0.0.6.2** – Holo neu: kleine Projektor-Box unten (oder ohne Box, Strahl aus dem iPhone unten), Rad und Bildschirm
  werden beide projiziert (Rad als leuchtendes Hologramm), Einstellung Holo-Quelle.
- **0.0.7** – Holo neu: normaler iPod flach in 2D als durchsichtiges Hologramm (Box/Strahlen/Holo-Quelle entfernt),
  Hauptmenü „Zuletzt hinzugefügt“ mit Datum, Verhalten → „Bildschirm anlassen“, flüssigeres Scrollen (Listen-Cover im
  Hintergrund, bis 120 Hz).
- **0.0.8** – Modell iPod nano (7G: Touchscreen, Home-Taste, Symbole), Internetradio (NDR 1 Welle Nord Lübeck,
  Ostseewelle, NDR 90,3, eigene Sender), Holo mit Lichtstrahlen für beide Modelle, Absturz-Fix (Speicher beim Cover-Laden).
- **0.0.8.1** – Holo-Strahlen abschaltbar (`Settings.holoBeams`), nano-Statusleiste nach Breite bemessen und kleiner,
  Uhr weicht den Symbolen aus.
- **0.0.9** – Radio über den Raspberry Pi mit SDR-Stick (DAB+/UKW, Suchlauf, Kanäle, bestes Signal zuerst),
  Signalstärke als Balken + dB, Pi wählbar (Jannes-Pi / Lars-Pi), Radio-Menü Internetradio/DAB+/UKW/Raspberry Pi.
- **0.0.9.1** – Analog-Uhr (Analog / Digital / beides, Mitte bzw. Antippen wechselt).
- **0.1.0** – Wetter-App (DWD + Wittboy je Wert), Senderliste je Pi, dünne Signalbalken, Pi-Lautsprecher stumm.
- **0.1.1** – Weltradio (eigener Radio-Dienst auf dem Pi, Port 8120, ohne PIN) im Radio-Menü, PIN nur noch bei Port 8090.
- **0.1.2 „Nordlicht“** (ohne eigenes Release, in 0.1.3 enthalten) – dünne Leiste in Wetter/Radar, nano-Wiedergabe ohne Überlagerung (Schrift nach Breite), Codename in den Einstellungen.
- **0.1.3 „Polarstern“** – nano: dünne Leiste überall, mehr Zeilen in den Listen, Radio-Tasten nach Breite begrenzt.
- **0.1.4 „Leuchtturm“** – Weltradio: Kurzwelle, Amateurfunk, Frequenz von Hand mit Spektrum, Aufnahmen, Suche, Anmeldung; Server durch Weltempfänger 0.0.8 ersetzt.
- **0.1.5 „Fernweh“** – unterwegs: Wetter automatisch vom DWD, Pi-Radio ausgegraut; Wetter-Pi (`PiRadio.hubURL`) unabhängig von Weltradio.
