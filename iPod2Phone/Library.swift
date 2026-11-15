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
        return (MPMediaQuery.playlists().collections as? [MPMediaPlaylist]) ?? []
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

    /// Cover für die Diashow im Hauptmenü.
    static func artworkPool(limit: Int = 120) -> [MPMediaItemArtwork] {
        let all = albums().compactMap { $0.representativeItem?.artwork }
        return Array(all.shuffled().prefix(limit))
    }

    static func titleCount(_ n: Int) -> String {
        return "\(n) Titel"
    }
}

/// Zwischenspeicher für Cover-Bilder (wird unter Einstellungen → Cache leeren geleert).
enum ArtworkCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 400
        return c
    }()

    static func image(for item: MPMediaItem?, size: CGFloat) -> UIImage? {
        guard let item = item, let art = item.artwork else { return nil }
        let id = item.albumPersistentID != 0 ? item.albumPersistentID : item.persistentID
        let key = "\(id)-\(Int(size))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let img = art.image(at: CGSize(width: size, height: size)) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }

    static func clear() {
        cache.removeAllObjects()
    }
}
