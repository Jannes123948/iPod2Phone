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

    /// `size` = gewünschte Kantenlänge in Pixeln.
    static func image(for item: MPMediaItem?, size: CGFloat) -> UIImage? {
        guard let item = item, let art = item.artwork else { return nil }
        let id = item.albumPersistentID != 0 ? item.albumPersistentID : item.persistentID
        let key = "\(id)-\(Int(size))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let original = art.image(at: CGSize(width: size, height: size)) else { return nil }
        let img = downscaled(original, maxPixels: size)
        let cost = Int(img.size.width * img.scale * img.size.height * img.scale * 4)
        cache.setObject(img, forKey: key, cost: cost)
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
