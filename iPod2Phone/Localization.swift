import Foundation

/// App-Sprache (Einstellungen → Sprache).
enum Language: String, CaseIterable {
    case auto, de, en

    var name: String {
        switch self {
        case .auto: return L("Automatisch")
        case .de: return "Deutsch"
        case .en: return "English"
        }
    }

    /// Tatsächlich verwendete Sprache ("Automatisch" folgt der iPhone-Sprache).
    static var effective: Language {
        switch Settings.language {
        case .auto:
            let preferred = Locale.preferredLanguages.first ?? "de"
            return preferred.hasPrefix("de") ? .de : .en
        case .de: return .de
        case .en: return .en
        }
    }

    var locale: Locale {
        return Locale(identifier: self == .en ? "en_US" : "de_DE")
    }
}

/// Übersetzt einen deutschen Text. Der deutsche Text ist zugleich der Schlüssel;
/// fehlt eine Übersetzung, bleibt er deutsch.
func L(_ german: String) -> String {
    guard Language.effective == .en else { return german }
    return englishStrings[german] ?? german
}

private let englishStrings: [String: String] = [
    // Hauptmenü
    "Menü": "Menu",
    "Zugriff erlauben": "Allow Access",
    "Wiedergabelisten": "Playlists",
    "Interpreten": "Artists",
    "Alben": "Albums",
    "Titel": "Songs",
    "Genres": "Genres",
    "Podcasts": "Podcasts",
    "Hörbücher": "Audiobooks",
    "Extras": "Extras",
    "Einstellungen": "Settings",
    "Titel mischen": "Shuffle Songs",
    "Wird wiedergegeben": "Now Playing",

    // Mediathek
    "Wiedergabeliste": "Playlist",
    "Compilations": "Compilations",
    "Unbekannter Interpret": "Unknown Artist",
    "Unbekanntes Genre": "Unknown Genre",
    "Unbekanntes Album": "Unknown Album",
    "Unbekannter Titel": "Unknown Song",
    "Alle Titel": "All Songs",
    "Album": "Album",
    "Podcast": "Podcast",
    "Hörbuch": "Audiobook",
    "Zufällig wiedergeben": "Shuffle",
    "Zuletzt hinzugefügt": "Recently Added",
    "Meistgespielt": "Top 25 Most Played",
    "Zuletzt gespielt": "Recently Played",
    "Keine Einträge": "No Items",
    "Keine Alben": "No Albums",
    "Spielt als Nächstes": "Playing Next",

    // Wiedergabe
    "Keine Wiedergabe": "Not Playing",
    "Wähle Musik im Menü": "Choose music in the menu",
    "Kein Liedtext verfügbar.": "No lyrics available.",
    "Liedtext wird geladen…": "Loading lyrics…",
    "Liedtext aus dem Internet": "Online Lyrics",
    "Bildschirm anlassen": "Keep Screen On",
    "Instrumental": "Instrumental",
    "Keine Internetverbindung – Liedtext konnte nicht geladen werden.": "No internet connection – couldn't load lyrics.",
    "Einstellungen → Verhalten → Liedtext aus dem Internet": "Settings → Behavior → Online Lyrics",
    "Aus": "Off",
    "Eins": "One",
    "Alle": "All",

    // Einstellungen
    "Musikquelle": "Music Source",
    "Mediathek": "Library",
    "Cloud-Titel ausblenden": "Hide Cloud Songs",
    "Verhalten": "Behavior",
    "Darstellung": "Appearance",
    "Sprache": "Language",
    "Einstellungen zurücksetzen": "Reset Settings",
    "Zurücksetzen?": "Reset?",
    "Abbrechen": "Cancel",
    "Cache leeren": "Clear Cache",
    "Geleert": "Cleared",
    "Version": "Version",
    "Zufällig": "Shuffle",
    "Wiederholen": "Repeat",
    "Klickgeräusch": "Clicker",
    "Vibration": "Haptics",
    "Tastensperre": "Hold",
    "MENU halten": "Hold MENU",
    "Gerätefarbe": "Device Color",
    "Radfarbe": "Wheel Color",
    "Systemfarbe": "Accent Color",
    "Gehäuse": "Case",
    "Lichteffekt": "Light Effect",
    "Bewegungssensor": "Motion Sensor",
    "Rad": "Wheel",
    "Bewegung": "Motion",
    "Fest": "Fixed",
    "Bildschirm": "Screen",
    "Alben anzeigen als": "Show Albums As",
    "Cover Flow": "Cover Flow",
    "Liste": "List",
    "Automatisch": "Automatic",
    "Hell": "Light",
    "Dunkel": "Dark",

    // Optionen / eigene Wiedergabelisten
    "Als Nächstes spielen": "Play Next",
    "Zu On-The-Go hinzufügen": "Add to On-The-Go",
    "Zu Wiedergabeliste hinzufügen": "Add to Playlist",
    "Aus Wiedergabeliste entfernen": "Remove from Playlist",
    "Neue Wiedergabeliste…": "New Playlist…",
    "Eigene Listen": "My Playlists",
    "Neue Wiedergabeliste": "New Playlist",
    "Name": "Name",
    "Erstellen": "Create",
    "Erstellt": "Created",
    "Umbenennen": "Rename",
    "Speichern": "Save",
    "Liste leeren": "Clear Playlist",
    "Wiedergabeliste löschen": "Delete Playlist",
    "Hinzugefügt zu": "Added to",
    "Entfernt": "Removed",
    "Gelöscht": "Deleted",

    "Akku in Statusleiste": "Battery in Status Bar",
    "Kantenglättung": "Smooth Edges",
    "Symbol": "Icon",
    "Symbol + Prozent": "Icon + Percent",
    "Prozent": "Percent",

    // Farben / Gehäuse
    "Silber": "Silver",
    "Schwarz": "Black",
    "Space Grau": "Space Gray",
    "Rot": "Red",
    "Blau": "Blue",
    "Grün": "Green",
    "Gold": "Gold",
    "Rosé": "Rose",
    "Lila": "Purple",
    "Weiß": "White",
    "Grau": "Gray",
    "Orange": "Orange",
    "Pink": "Pink",
    "Graphit": "Graphite",
    "Klassisch": "Classic",
    "Mitternacht": "Midnight",
    "Petrol": "Teal",
    "Bordeaux": "Burgundy",
    "Waldgrün": "Forest Green",
    "Cyan": "Cyan",

    // Holo
    "Stil": "Style",
    "Holo-Hintergrund": "Holo Background",
    "Holo-Farbe": "Holo Color",
    "Holo-Strahlen": "Holo Beams",
    "Holo-Animation": "Holo Animation",
    "Matt": "Matte",
    "Glänzend": "Glossy",

    // Sperre
    "Gesperrt – MENU halten zum Entsperren": "Locked – hold MENU to unlock",
    "Entsperrt": "Unlocked",
    "Gesperrt – Home-Taste halten zum Entsperren": "Locked – hold Home to unlock",

    // Radio
    "Radio": "Radio",
    "Adresse": "Address",
    "Adresse der SDR-Zentrale": "SDR hub address",
    "Alle DAB+-Kanäle, dauert einige Minuten": "All DAB+ channels, takes a few minutes",
    "Alle Sender": "All Stations",
    "Bestes Signal zuerst": "Best signal first",
    "DAB+-Suchlauf": "DAB+ Scan",
    "Dieselbe PIN wie auf der Weboberfläche des Pi.": "The same PIN as on the Pi's web interface.",
    "Eigene Adresse…": "Custom Address…",
    "Falsche PIN": "Wrong PIN",
    "Fehler vom Pi": "Error from the Pi",
    "Fehlt": "Missing",
    "Fertig": "Done",
    "Kanal": "Channel",
    "Nicht erreichbar": "Unreachable",
    "Noch kein Suchlauf": "No scan yet",
    "PIN der SDR-Zentrale": "SDR Hub PIN",
    "PIN der SDR-Zentrale fehlt": "SDR hub PIN missing",
    "Pi-Adresse ungültig": "Invalid Pi address",
    "Raspberry Pi nicht erreichbar": "Raspberry Pi unreachable",
    "Sender gefunden": "stations found",
    "Senderliste wird geladen…": "Loading stations…",
    "Sichern": "Save",
    "Stick": "Stick",
    "Stick wird auf Radio geschaltet…": "Switching the stick to radio…",
    "Suchlauf": "Scan",
    "Suchlauf starten": "Start Scan",
    "UKW": "FM",
    "UKW-Band, ca. 30 Sekunden": "FM band, about 30 seconds",
    "UKW-Suchlauf": "FM Scan",
    "Digitalradio über den": "Digital radio via",
    "FM über den": "FM via",
    "Internetradio": "Internet Radio",
    "Pi wählen, Adresse, PIN": "Choose Pi, address, PIN",
    "Stick wird anders genutzt": "Stick is in use elsewhere",
    "Über das Internet, überall": "Over the internet, anywhere",
    "Verbinde…": "Connecting…",
    "Live": "Live",
    "Angehalten": "Paused",
    "Sender nicht erreichbar": "Station unavailable",
    "Kein Sender gewählt": "No station selected",
    "Wird gespielt": "Now Playing",
    "Eigener Sender": "Custom station",
    "Läuft": "Playing",
    "Sender hinzufügen…": "Add Station…",
    "Sender hinzufügen": "Add Station",
    "Hinzugefügt": "Added",
    "Hinzufügen": "Add",
    "Ungültige Adresse": "Invalid address",
    "Abspielen": "Play",
    "Sender löschen": "Delete Station",
    "Adresse eines MP3/AAC-Streams, z. B. vom eigenen Raspberry Pi.": "Address of an MP3/AAC stream, e.g. from your own Raspberry Pi.",

    // iPod nano
    "Modell": "Model",
    "Musik": "Music",
    "Wiedergabe": "Now Playing",

    // Extras
    "Uhr": "Clock",
    "Analog": "Analog",
    "Digital": "Digital",
    "Analog + Digital": "Analog + Digital",
    "Antippen: Analog / Digital": "Tap: analog / digital",
    "Mitte: Analog / Digital": "Center: analog / digital",
    "Stoppuhr": "Stopwatch",
    "Blöcke": "Blocks",
    "Runde": "Lap",
    "Mitte: Start": "Center: Start",
    "Mitte: Stopp · Halten: Runde": "Center: Stop · Hold: Lap",
    "Mitte: Weiter · Halten: Zurücksetzen": "Center: Resume · Hold: Reset",
    "Punkte": "Score",
    "Leben": "Lives",
    "Rekord": "Best",
    "Mitte drücken zum Starten": "Press center to start",
    "Pause": "Paused",
    "Spiel vorbei": "Game Over",
    "Gewonnen!": "You Win!",
    "Mitte drücken für neues Spiel": "Press center for a new game"
]
