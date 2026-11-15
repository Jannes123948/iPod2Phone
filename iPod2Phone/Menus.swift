import UIKit
import MediaPlayer

/// Baut die iPod-Menüstruktur aus der Mediathek.
enum Menus {
    static func main(slideshow: ArtworkSlideshowView) -> MenuScreen {
        let screen = MenuScreen(title: "Menü", sidePanel: slideshow) {
            var items: [MenuItem] = []
            switch Library.status {
            case .denied, .restricted:
                items.append(MenuItem("Zugriff erlauben") { _ in Library.openAppSettings() })
            case .notDetermined:
                items.append(MenuItem("Zugriff erlauben") { host in
                    Library.requestAccess { _ in host.libraryAccessChanged() }
                })
            default:
                break
            }
            items += [
                MenuItem("Wiedergabelisten") { $0.push(playlists()) },
                MenuItem("Interpreten") { $0.push(artists()) },
                MenuItem("Alben") { $0.push(albums()) },
                MenuItem("Titel") { $0.push(songs(title: "Titel") { Library.songs() }) },
                MenuItem("Genres") { $0.push(genres()) },
                MenuItem("Einstellungen") { $0.push(settings()) },
                MenuItem("Titel mischen") { host in
                    Player.shared.shuffleAll()
                    host.showNowPlaying()
                }
            ]
            if Player.shared.nowPlayingItem != nil {
                items.append(MenuItem("Wird wiedergegeben") { $0.showNowPlaying() })
            }
            return items
        }
        screen.reloadsOnAppear = true
        return screen
    }

    static func playlists() -> MenuScreen {
        return MenuScreen(title: "Wiedergabelisten") {
            Library.playlists().map { (list: MPMediaPlaylist) -> MenuItem in
                let name = list.name ?? "Wiedergabeliste"
                return MenuItem(name) { $0.push(songs(title: name) { list.items }) }
            }
        }
    }

    static func artists() -> MenuScreen {
        return MenuScreen(title: "Interpreten") {
            Library.artists().map { (col: MPMediaItemCollection) -> MenuItem in
                let name = col.representativeItem?.artist ?? "Unbekannter Interpret"
                let id = col.representativeItem?.artistPersistentID ?? 0
                return MenuItem(name) { $0.push(albumList(title: name, filter: Library.artistFilter(id))) }
            }
        }
    }

    static func genres() -> MenuScreen {
        return MenuScreen(title: "Genres") {
            Library.genres().map { (col: MPMediaItemCollection) -> MenuItem in
                let name = col.representativeItem?.genre ?? "Unbekanntes Genre"
                let id = col.representativeItem?.genrePersistentID ?? 0
                return MenuItem(name) { $0.push(albumList(title: name, filter: Library.genreFilter(id))) }
            }
        }
    }

    /// "Alle Titel" + Alben (für Interpret bzw. Genre).
    static func albumList(title: String, filter: MPMediaPropertyPredicate) -> MenuScreen {
        return MenuScreen(title: title) {
            var items = [MenuItem("Alle Titel") { $0.push(songs(title: title) { Library.songs(filter: filter) }) }]
            items += Library.albums(filter: filter).map(albumItem)
            return items
        }
    }

    static func albums() -> MenuScreen {
        return MenuScreen(title: "Alben") {
            Library.albums().map(albumItem)
        }
    }

    private static func albumItem(_ col: MPMediaItemCollection) -> MenuItem {
        let name = col.representativeItem?.albumTitle ?? "Unbekanntes Album"
        return MenuItem(name) { $0.push(songs(title: name) { col.items }) }
    }

    static func songs(title: String, _ load: @escaping () -> [MPMediaItem]) -> MenuScreen {
        return MenuScreen(title: title) {
            let list = load()
            guard !list.isEmpty else { return [] }
            var items: [MenuItem] = []
            if list.count > 1 {
                items.append(MenuItem("Zufällig wiedergeben", chevron: false) { host in
                    Player.shared.play(list, startAt: nil, shuffle: true)
                    host.showNowPlaying()
                })
            }
            for (i, song) in list.enumerated() {
                items.append(MenuItem(song.title ?? "Unbekannter Titel", chevron: false) { host in
                    Player.shared.play(list, startAt: i)
                    host.showNowPlaying()
                })
            }
            return items
        }
    }

    static func settings() -> MenuScreen {
        let p = Player.shared
        let screen = MenuScreen(title: "Einstellungen") {
            [
                MenuItem("Zufällig", detail: { p.shuffleText }, chevron: false) { _ in p.cycleShuffle() },
                MenuItem("Wiederholen", detail: { p.repeatText }, chevron: false) { _ in p.cycleRepeat() },
                MenuItem("Klickgeräusch", detail: { Settings.clickSound ? "Ein" : "Aus" }, chevron: false) { _ in
                    Settings.clickSound.toggle()
                },
                MenuItem("Vibration", detail: { Settings.haptics ? "Ein" : "Aus" }, chevron: false) { _ in
                    Settings.haptics.toggle()
                },
                MenuItem("Gehäuse", detail: { Settings.caseStyle == .black ? "Schwarz" : "Silber" }, chevron: false) { host in
                    Settings.caseStyle = Settings.caseStyle == .black ? .silver : .black
                    host.applyTheme()
                },
                MenuItem("Info") { $0.push(about()) }
            ]
        }
        screen.reloadsOnAppear = true
        return screen
    }

    static func about() -> MenuScreen {
        return MenuScreen(title: "Info") {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
            let songCount = Library.songs().count
            let albumCount = Library.albums().count
            let artistCount = Library.artists().count
            return [
                MenuItem("iPod2Phone", detail: { version }, chevron: false),
                MenuItem("Titel", detail: { "\(songCount)" }, chevron: false),
                MenuItem("Alben", detail: { "\(albumCount)" }, chevron: false),
                MenuItem("Interpreten", detail: { "\(artistCount)" }, chevron: false),
                MenuItem("iOS", detail: { UIDevice.current.systemVersion }, chevron: false)
            ]
        }
    }
}
