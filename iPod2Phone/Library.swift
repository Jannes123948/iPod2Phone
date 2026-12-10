import MediaPlayer
import UIKit

/// Zugriff auf die Musik-Mediathek (inkl. Apple-Music-Titel, die der Mediathek hinzugefügt wurden).
enum Library {
    static var status: MPMediaLibraryAuthorizationStatus { return MPMediaLibrary.authorizationStatus() }
    static var isAuthorized: Bool { return status == .authorized }

    static func requestAccess(_ completion: @escaping (Bool) -> Void) {
        if status == .notDetermined {
            MPMediaLibrary.requestAuthorization { s in
                DispatchQueue.main.async { completion(s == .authorized) }
            }
        } else {
            completion(isAuthorized)
        }
    }

    static func openAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    // MARK: Abfragen

    private static func prepared(_ q: MPMediaQuery, _ filter: MPMediaPropertyPredicate? = nil) -> MPMediaQuery {
        if let f = filter { q.addFilterPredicate(f) }
        if Settings.hideCloud {
            q.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: false),
                                                          forProperty: MPMediaItemPropertyIsCloudItem))
        }
        return q
    }

    static func playlists() -> [MPMediaPlaylist] {
        guard isAuthorized else { return [] }
        let all = (MPMediaQuery.playlists().collections as? [MPMediaPlaylist]) ?? []
        guard Settings.hideCloud else { return all }
        // Listen, die nur aus Cloud-Titeln bestehen, mit ausblenden (leere Listen bleiben sichtbar).
        return all.filter { $0.items.isEmpty || !visibleItems($0).isEmpty }
    }

    /// Titel einer Wiedergabeliste (ohne Cloud-Titel, falls ausgeblendet).
    static func visibleItems(_ list: MPMediaItemCollection) -> [MPMediaItem] {
        return Settings.hideCloud ? list.items.filter { !$0.isCloudItem } : list.items
    }

    static func artists() -> [MPMediaItemCollection] {
        guard isAuthorized else { return [] }
        return prepared(MPMediaQuery.artists()).collections ?? []
    }

    static func compilations() -> [MPMediaItemCollection] {
        guard isAuthorized else { return [] }
        return prepared(MPMediaQuery.compilations()).collections ?? []
    }

    static func genres() -> [MPMediaItemCollection] {
        guard isAuthorized else { return [] }
        return prepared(MPMediaQuery.genres()).collections ?? []
    }

    static func albums(filter: MPMediaPropertyPredicate? = nil) -> [MPMediaItemCollection] {
        guard isAuthorized else { return [] }
        return prepared(MPMediaQuery.albums(), filter).collections ?? []
    }

    static func songs(filter: MPMediaPropertyPredicate? = nil) -> [MPMediaItem] {
        guard isAuthorized else { return [] }
        return prepared(MPMediaQuery.songs(), filter).items ?? []
    }

    static func artistFilter(_ id: MPMediaEntityPersistentID) -> MPMediaPropertyPredicate {
        return MPMediaPropertyPredicate(value: NSNumber(value: id), forProperty: MPMediaItemPropertyArtistPersistentID)
    }

    static func genreFilter(_ id: MPMediaEntityPersistentID) -> MPMediaPropertyPredicate {
        return MPMediaPropertyPredicate(value: NSNumber(value: id), forProperty: MPMediaItemPropertyGenrePersistentID)
    }

    // MARK: Intelligente Listen

    static func recentlyAdded(limit: Int = 100) -> [MPMediaItem] {
        return Array(songs().sorted { $0.dateAdded > $1.dateAdded }.prefix(limit))
    }

    /// Zuletzt hinzugefügte Titel, nach Album gruppiert (neueste Gruppe zuerst, Titel in Album-Reihenfolge).
    struct AddedGroup {
        let date: Date
        let items: [MPMediaItem]
    }

    static func recentlyAddedGroups(limit: Int = 300) -> [AddedGroup] {
        var order: [MPMediaEntityPersistentID] = []
        var byAlbum: [MPMediaEntityPersistentID: [MPMediaItem]] = [:]
        for item in recentlyAdded(limit: limit) {
            // Titel ohne Album einzeln führen.
            let key = item.albumPersistentID != 0 ? item.albumPersistentID : item.persistentID
            if byAlbum[key] == nil { order.append(key) }
            byAlbum[key, default: []].append(item)
        }
        return order.compactMap { key -> AddedGroup? in
            guard let list = byAlbum[key], let newest = list.first else { return nil }
            let sorted = list.sorted { (a: MPMediaItem, b: MPMediaItem) -> Bool in
                if a.discNumber != b.discNumber { return a.discNumber < b.discNumber }
                return a.albumTrackNumber < b.albumTrackNumber
            }
            return AddedGroup(date: newest.dateAdded, items: sorted)
        }
    }

    /// "Heute", "Gestern", "Vor 3 Tagen" bzw. Datum.
    static func addedText(_ date: Date) -> String {
        let en = Language.effective == .en
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: Date())).day ?? 0
        switch days {
        case ...0: return en ? "Today" : "Heute"
        case 1: return en ? "Yesterday" : "Gestern"
        case 2...6: return en ? "\(days) days ago" : "Vor \(days) Tagen"
        default:
            let f = DateFormatter()
            f.locale = Locale(identifier: en ? "en_US" : "de_DE")
            f.setLocalizedDateFormatFromTemplate(cal.isDate(date, equalTo: Date(), toGranularity: .year) ? "d MMM" : "d MMM yyyy")
            return f.string(from: date)
        }
    }

    static func mostPlayed(limit: Int = 25) -> [MPMediaItem] {
        return Array(songs().filter { $0.playCount > 0 }.sorted { $0.playCount > $1.playCount }.prefix(limit))
    }

    static func recentlyPlayed(limit: Int = 50) -> [MPMediaItem] {
        let played = songs().filter { $0.lastPlayedDate != nil }
        let sorted = played.sorted { ($0.lastPlayedDate ?? .distantPast) > ($1.lastPlayedDate ?? .distantPast) }
        return Array(sorted.prefix(limit))
    }

    // MARK: Podcasts / Hörbücher (nur was in der Mediathek liegt)

    static func podcasts() -> [MPMediaItemCollection] {
        guard isAuthorized else { return [] }
        return prepared(MPMediaQuery.podcasts()).collections ?? []
    }

    static func audiobooks() -> [MPMediaItemCollection] {
        guard isAuthorized else { return [] }
        let q = MPMediaQuery.audiobooks()
        q.groupingType = .album
        return prepared(q).collections ?? []
    }

    /// Alben mit Cover für die Diashow im Hauptmenü.
    static func albumPool(limit: Int = 120) -> [MPMediaItemCollection] {
        let all = albums().filter { $0.representativeItem?.artwork != nil }
        return Array(all.shuffled().prefix(limit))
    }

    static func titleCount(_ n: Int) -> String {
        if Language.effective == .en { return n == 1 ? "1 song" : "\(n) songs" }
        return "\(n) Titel"
    }
}

/// Zwischenspeicher für Cover-Bilder (wird unter Einstellungen → Cache leeren und bei Speicherwarnung geleert).
///
/// `MPMediaItemArtwork.image(at:)` liefert oft das Original (z. B. 1200 × 1200 = 5,8 MB im Speicher).
/// Deshalb wird jedes Bild auf die angefragte Pixelgröße verkleinert und der Cache nach Bytes begrenzt –
/// sonst wird die App beim Scrollen durch viele Alben von iOS wegen Speichermangel beendet.
enum ArtworkCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 300
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()

    /// Nur aus dem Cache (für den Main-Thread, z. B. beim Scrollen durch Listen).
    static func cached(for item: MPMediaItem?, size: CGFloat) -> UIImage? {
        guard let item = item else { return nil }
        let id = item.albumPersistentID != 0 ? item.albumPersistentID : item.persistentID
        return cache.object(forKey: "\(id)-\(Int(size))" as NSString)
    }

    /// Hintergrund-Warteschlange für Listen-Cover (Laden + Verkleinern blockiert sonst das Scrollen).
    static let listQueue = DispatchQueue(label: "ipod2phone.list.artwork", qos: .userInitiated,
                                         autoreleaseFrequency: .workItem)

    /// `size` = gewünschte Kantenlänge in Pixeln.
    static func image(for item: MPMediaItem?, size: CGFloat) -> UIImage? {
        guard let item = item, let art = item.artwork else { return nil }
        let id = item.albumPersistentID != 0 ? item.albumPersistentID : item.persistentID
        let key = "\(id)-\(Int(size))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        // Das Original (oft mehrere MB) sofort wieder freigeben – im Hintergrund würde es sonst erst viel später
        // aufgeräumt, und beim Scrollen durch viele Titel stapeln sich die Originale bis zum Speichermangel.
        let loaded: UIImage? = autoreleasepool {
            guard let original = art.image(at: CGSize(width: size, height: size)) else { return nil }
            return downscaled(original, maxPixels: size)
        }
        guard let img = loaded else { return nil }
        let cost = Int(img.size.width * img.scale * img.size.height * img.scale * 4)
        cache.setObject(img, forKey: key, cost: cost)
        return img
    }

    /// Cover-Flow-Bild: Cover (size × size Pixel) mit fest eingerechneter, ausgeblendeter Spiegelung darunter
    /// (Gesamthöhe 1,5 × size). Ohne Masken muss iOS beim Scrollen nichts extra zeichnen → flüssig.
    /// `onlyCached: true` liefert nur ein fertiges Bild aus dem Cache (für den Main-Thread).
    static func reflected(for item: MPMediaItem?, size: CGFloat, onlyCached: Bool) -> UIImage? {
        guard let item = item, item.artwork != nil else { return nil }
        let id = item.albumPersistentID != 0 ? item.albumPersistentID : item.persistentID
        let key = "refl-\(id)-\(Int(size))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        if onlyCached { return nil }
        guard let base = image(for: item, size: size) else { return nil }
        let px = floor(size)
        let square = CGRect(x: 0, y: 0, width: px, height: px)
        // Seitenverhältnis wie .scaleAspectFill
        let iw = max(1, base.size.width), ih = max(1, base.size.height)
        let f = max(px / iw, px / ih)
        let fill = CGRect(x: (px - iw * f) / 2, y: (px - ih * f) / 2, width: iw * f, height: ih * f)
        let reflRect = CGRect(x: 0, y: px + 1, width: px, height: floor(px * 0.5) - 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: px, height: px * 1.5), format: format).image { ctx in
            let cg = ctx.cgContext
            cg.saveGState()
            cg.clip(to: square)
            base.draw(in: fill)
            cg.restoreGState()
            // Spiegelung: gekippt darunter …
            cg.saveGState()
            cg.clip(to: reflRect)
            cg.translateBy(x: 0, y: 2 * px + 1)
            cg.scaleBy(x: 1, y: -1)
            base.draw(in: fill)
            cg.restoreGState()
            // … und nach unten ausblenden (40 % → 0 % Deckkraft)
            cg.saveGState()
            cg.clip(to: reflRect)
            cg.setBlendMode(.destinationIn)
            let colors = [UIColor(white: 0, alpha: 0.4).cgColor, UIColor(white: 0, alpha: 0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: reflRect.minY),
                                      end: CGPoint(x: 0, y: reflRect.maxY), options: [])
            }
            cg.restoreGState()
        }
        cache.setObject(img, forKey: key, cost: Int(px * px * 1.5 * 4))
        return img
    }

    /// Verkleinert ein Bild, sodass die längere Kante höchstens `maxPixels` Pixel hat.
    static func downscaled(_ img: UIImage, maxPixels: CGFloat) -> UIImage {
        let w = img.size.width * img.scale, h = img.size.height * img.scale
        let longest = max(w, h)
        guard longest > maxPixels * 1.1, longest > 0 else { return img }
        let f = maxPixels / longest
        let target = CGSize(width: max(1, floor(w * f)), height: max(1, floor(h * f)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            img.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    static func clear() {
        cache.removeAllObjects()
    }
}
