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

    static func playlists() -> [MPMediaPlaylist] {
        guard isAuthorized else { return [] }
        return (MPMediaQuery.playlists().collections as? [MPMediaPlaylist]) ?? []
    }

    static func artists() -> [MPMediaItemCollection] {
        guard isAuthorized else { return [] }
        return MPMediaQuery.artists().collections ?? []
    }

    static func genres() -> [MPMediaItemCollection] {
        guard isAuthorized else { return [] }
        return MPMediaQuery.genres().collections ?? []
    }

    static func albums(filter: MPMediaPropertyPredicate? = nil) -> [MPMediaItemCollection] {
        guard isAuthorized else { return [] }
        let q = MPMediaQuery.albums()
        if let f = filter { q.addFilterPredicate(f) }
        return q.collections ?? []
    }

    static func songs(filter: MPMediaPropertyPredicate? = nil) -> [MPMediaItem] {
        guard isAuthorized else { return [] }
        let q = MPMediaQuery.songs()
        if let f = filter { q.addFilterPredicate(f) }
        return q.items ?? []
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
}
