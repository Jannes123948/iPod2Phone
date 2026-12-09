import Foundation
import MediaPlayer

/// Eine Zeile eines mitlaufenden Liedtexts.
struct LyricLine {
    let time: TimeInterval
    let text: String
}

/// Liedtext: normaler Text und – wenn vorhanden – mitlaufend im LRC-Format ("[mm:ss.xx] Zeile").
struct Lyrics: Codable {
    var plain: String
    var synced: String?
    var instrumental: Bool

    /// Mitlaufende Zeilen, nach Zeit sortiert (leer, wenn es keine Zeitmarken gibt).
    var lines: [LyricLine] {
        guard let synced = synced else { return [] }
        var result: [LyricLine] = []
        for raw in synced.components(separatedBy: .newlines) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var times: [TimeInterval] = []
            // Eine Zeile kann mehrere Zeitmarken haben: "[00:12.30][01:40.00] Refrain".
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                guard let t = Lyrics.parseTime(tag) else { break }
                times.append(t)
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            times.forEach { result.append(LyricLine(time: $0, text: text)) }
        }
        return result.sorted { $0.time < $1.time }
    }

    /// "mm:ss.xx" → Sekunden. Metadaten wie "[ar:…]" ergeben nil.
    private static func parseTime(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) else { return nil }
        return m * 60 + s
    }
}

enum LyricsResult {
    case found(Lyrics)
    case notFound
    case offline
}

/// Lädt Liedtexte: zuerst aus der Mediathek (eigene Dateien mit Text), sonst aus dem Internet über
/// LRCLIB (lrclib.net, frei, ohne Konto). Apple-Music-Titel liefern über die Mediathek keinen Text –
/// die Texte der Musik-App gibt iOS an andere Apps nicht heraus.
/// Gefundene Texte werden im Cache-Ordner gespeichert (Einstellungen → Cache leeren löscht sie).
enum LyricsService {
    /// Nur auf dem Main-Thread benutzt.
    private static var memory: [MPMediaEntityPersistentID: Lyrics] = [:]
    private static var missing = Set<MPMediaEntityPersistentID>()

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        config.httpAdditionalHeaders = ["User-Agent": "iPod2Phone/\(Settings.version)"]
        return URLSession(configuration: config)
    }()

    private static var cacheFolder: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        return caches.appendingPathComponent("Lyrics", isDirectory: true)
    }

    private static func cacheFile(_ id: MPMediaEntityPersistentID) -> URL? {
        return cacheFolder?.appendingPathComponent("\(id).json")
    }

    static func clearCache() {
        memory.removeAll()
        missing.removeAll()
        if let folder = cacheFolder { try? FileManager.default.removeItem(at: folder) }
    }

    /// `completion` kommt immer auf dem Main-Thread.
    static func load(for item: MPMediaItem, completion: @escaping (LyricsResult) -> Void) {
        let id = item.persistentID
        if let cached = memory[id] {
            completion(.found(cached))
            return
        }
        let online = Settings.onlineLyrics
        if missing.contains(id) && online {
            completion(.notFound)
            return
        }
        let title = item.title ?? ""
        let artist = item.artist ?? item.albumArtist ?? ""
        let album = item.albumTitle ?? ""
        let duration = item.playbackDuration

        func finish(_ result: LyricsResult) {
            DispatchQueue.main.async {
                switch result {
                case .found(let lyrics): memory[id] = lyrics
                case .notFound: if online { missing.insert(id) }
                case .offline: break
                }
                completion(result)
            }
        }

        DispatchQueue.global(qos: .userInitiated).async {
            // 1. Text aus der Datei selbst (eigene Musik mit eingebettetem Liedtext).
            if let local = localLyrics(item, id: id) {
                finish(.found(Lyrics(plain: local, synced: nil, instrumental: false)))
                return
            }
            // 2. Früher gefundener Text aus dem Cache-Ordner.
            if let file = cacheFile(id), let data = try? Data(contentsOf: file),
               let lyrics = try? JSONDecoder().decode(Lyrics.self, from: data) {
                finish(.found(lyrics))
                return
            }
            // 3. Internet.
            guard online, !title.isEmpty, !artist.isEmpty else {
                finish(.notFound)
                return
            }
            fetch(title: title, artist: artist, album: album, duration: duration) { result in
                if case .found(let lyrics) = result, let folder = cacheFolder, let file = cacheFile(id),
                   let data = try? JSONEncoder().encode(lyrics) {
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
                    try? data.write(to: file, options: .atomic)
                }
                finish(result)
            }
        }
    }

    private static func localLyrics(_ item: MPMediaItem, id: MPMediaEntityPersistentID) -> String? {
        func clean(_ s: String?) -> String? {
            let t = s?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? nil : t
        }
        if let text = clean(item.lyrics) { return text }
        // Das nowPlayingItem des System-Players liefert den Text oft nicht – derselbe Titel aus der Mediathek schon.
        let q = MPMediaQuery()
        q.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: id),
                                                      forProperty: MPMediaItemPropertyPersistentID))
        return clean(q.items?.first?.lyrics)
    }

    // MARK: LRCLIB

    /// Reihenfolge: genaue Suche (Titel, Interpret, Album, Dauer) → Suche nach Titel + Interpret
    /// → Suche mit bereinigtem Titel ("Song (feat. X) - Remastered" → "Song").
    private static func fetch(title: String, artist: String, album: String, duration: TimeInterval,
                              completion: @escaping (LyricsResult) -> Void) {
        let short = simplified(title)
        var exact: [(String, String)] = [("track_name", title), ("artist_name", artist)]
        if !album.isEmpty { exact.append(("album_name", album)) }
        if duration > 0 { exact.append(("duration", String(Int(duration.rounded())))) }

        request("get", exact) { json, offline in
            if offline { completion(.offline); return }
            if let dict = json as? [String: Any], let found = lyrics(from: dict) {
                completion(.found(found))
                return
            }
            request("search", [("track_name", title), ("artist_name", artist)]) { json, offline in
                if offline { completion(.offline); return }
                if let best = pick(json, duration: duration) {
                    completion(.found(best))
                    return
                }
                guard short != title else { completion(.notFound); return }
                request("search", [("track_name", short), ("artist_name", artist)]) { json, offline in
                    if offline { completion(.offline); return }
                    if let best = pick(json, duration: duration) {
                        completion(.found(best))
                    } else {
                        completion(.notFound)
                    }
                }
            }
        }
    }

    private static func request(_ endpoint: String, _ query: [(String, String)],
                                completion: @escaping (Any?, Bool) -> Void) {
        guard var comps = URLComponents(string: "https://lrclib.net/api/\(endpoint)") else {
            completion(nil, false)
            return
        }
        comps.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // "+" würde sonst als Leerzeichen gelesen ("Simon + Garfunkel").
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = comps.url else {
            completion(nil, false)
            return
        }
        session.dataTask(with: url) { data, response, error in
            if let error = error as? URLError {
                let offlineCodes: [URLError.Code] = [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                                                     .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
                                                     .internationalRoamingOff, .dataNotAllowed]
                completion(nil, offlineCodes.contains(error.code))
                return
            }
            guard let data = data, let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                completion(nil, false)
                return
            }
            completion(try? JSONSerialization.jsonObject(with: data, options: []), false)
        }.resume()
    }

    private static func lyrics(from dict: [String: Any]) -> Lyrics? {
        let plain = (dict["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let synced = (dict["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let instrumental = dict["instrumental"] as? Bool ?? false
        if plain.isEmpty && synced.isEmpty && !instrumental { return nil }
        var text = plain
        if text.isEmpty && !synced.isEmpty {
            // Nur mitlaufender Text vorhanden: Zeitmarken für die normale Ansicht entfernen.
            text = Lyrics(plain: "", synced: synced, instrumental: false).lines.map { $0.text }.joined(separator: "\n")
        }
        return Lyrics(plain: text, synced: synced.isEmpty ? nil : synced, instrumental: instrumental)
    }

    /// Bester Treffer: passende Dauer (±3 s), mitlaufender Text bevorzugt.
    private static func pick(_ json: Any?, duration: TimeInterval) -> Lyrics? {
        guard let list = json as? [[String: Any]] else { return nil }
        var best: (score: Double, lyrics: Lyrics)?
        for dict in list {
            guard let found = lyrics(from: dict) else { continue }
            var score = 0.0
            if duration > 0, let d = dict["duration"] as? Double {
                let diff = abs(d - duration)
                if diff > 3 { continue }
                score += diff
            }
            if found.synced == nil { score += 2 }
            if best == nil || score < best!.score { best = (score, found) }
        }
        return best?.lyrics
    }

    /// Klammerzusätze und "- Remastered …" entfernen.
    private static func simplified(_ title: String) -> String {
        var s = title
        for (open, close) in [("(", ")"), ("[", "]")] {
            while let a = s.range(of: open), let b = s.range(of: close, range: a.upperBound..<s.endIndex) {
                s.removeSubrange(a.lowerBound..<b.upperBound)
            }
        }
        if let dash = s.range(of: " - ") { s = String(s[..<dash.lowerBound]) }
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? title : t
    }
}
