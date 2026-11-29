import UIKit
import MediaPlayer

/// Baut die iPod-Menüstruktur aus der Mediathek.
enum Menus {
    // MARK: Hauptmenü

    static func main(slideshow: ArtworkSlideshowView) -> MenuScreen {
        let screen = MenuScreen(title: "Menü", sidePanel: slideshow, toolbar: false) {
            var items: [MenuItem] = []
            switch Library.status {
            case .denied, .restricted:
                items.append(MenuItem("Zugriff erlauben").onSelect { _ in Library.openAppSettings() })
            case .notDetermined:
                items.append(MenuItem("Zugriff erlauben").onSelect { host in
                    Library.requestAccess { _ in host.libraryAccessChanged() }
                })
            default:
                break
            }
            items += [
                MenuItem("Wiedergabelisten").onSelect { $0.push(playlists()) },
                MenuItem("Interpreten").onSelect { $0.push(artists()) },
                MenuItem("Alben").onSelect { $0.push(albums()) },
                MenuItem("Titel").onSelect { $0.push(songs(title: "Titel") { Library.songs() }) },
                MenuItem("Genres").onSelect { $0.push(genres()) },
                MenuItem("Einstellungen").onSelect { $0.push(settings()) },
                MenuItem("Titel mischen").onSelect { host in
                    Player.shared.shuffleAll()
                    host.showNowPlaying()
                }
            ]
            if Player.shared.nowPlayingItem != nil {
                items.append(MenuItem("Wird wiedergegeben").onSelect { $0.showNowPlaying() })
            }
            return items
        }
        screen.reloadsOnAppear = true
        return screen
    }

    // MARK: Mediathek

    static func playlists() -> MenuScreen {
        return MenuScreen(title: "Wiedergabelisten", thumbnails: true, sortable: true) {
            Library.playlists().map { (list: MPMediaPlaylist) -> MenuItem in
                let name = list.name ?? "Wiedergabeliste"
                let count = Library.visibleItems(list).count
                return MenuItem(name)
                    .withArtwork(list.representativeItem)
                    .withDetail { Library.titleCount(count) }
                    .onSelect { $0.push(songs(title: name) { Library.visibleItems(list) }) }
            }
        }
    }

    static func artists() -> MenuScreen {
        return MenuScreen(title: "Interpreten", thumbnails: true, sortable: true) {
            var items: [MenuItem] = []
            let comps = Library.compilations()
            if !comps.isEmpty {
                items.append(MenuItem("Compilations")
                    .withArtwork(comps.first?.representativeItem)
                    .onSelect { $0.push(albumList(title: "Compilations", albums: { Library.compilations() },
                                                  allSongs: { Library.compilations().flatMap { $0.items } })) })
            }
            items += Library.artists().map { (col: MPMediaItemCollection) -> MenuItem in
                let name = col.representativeItem?.artist ?? "Unbekannter Interpret"
                let filter = Library.artistFilter(col.representativeItem?.artistPersistentID ?? 0)
                return MenuItem(name)
                    .withArtwork(col.representativeItem)
                    .onSelect { $0.push(albumList(title: name, albums: { Library.albums(filter: filter) },
                                                  allSongs: { Library.songs(filter: filter) })) }
            }
            return items
        }
    }

    static func genres() -> MenuScreen {
        return MenuScreen(title: "Genres", thumbnails: true, sortable: true) {
            Library.genres().map { (col: MPMediaItemCollection) -> MenuItem in
                let name = col.representativeItem?.genre ?? "Unbekanntes Genre"
                let filter = Library.genreFilter(col.representativeItem?.genrePersistentID ?? 0)
                return MenuItem(name)
                    .withArtwork(col.representativeItem)
                    .onSelect { $0.push(albumList(title: name, albums: { Library.albums(filter: filter) },
                                                  allSongs: { Library.songs(filter: filter) })) }
            }
        }
    }

    /// "Alle Titel" + Alben (für Interpret, Genre, Compilations).
    static func albumList(title: String,
                          albums: @escaping () -> [MPMediaItemCollection],
                          allSongs: @escaping () -> [MPMediaItem]) -> MenuScreen {
        return MenuScreen(title: title, thumbnails: true, sortable: true) {
            var items = [MenuItem("Alle Titel").withIcon(Icons.noteImage).asPinned()
                .onSelect { $0.push(songs(title: title, allSongs)) }]
            items += albums().map(albumItem)
            return items
        }
    }

    /// Alben – je nach Einstellung als Cover Flow oder Liste. Umschalten über das Symbol in der Leiste.
    static func albums() -> ScreenView {
        let toggle = ActionButton(image: Icons.coverFlowImage)
        toggle.isActive = Settings.albumsCoverFlow
        toggle.handler = { [weak toggle] in
            Settings.albumsCoverFlow.toggle()
            guard let screen = toggle?.superview?.superview as? ScreenView else { return }
            screen.host?.replaceTop(with: albums())
        }
        if Settings.albumsCoverFlow {
            return CoverFlowScreen(albums: Library.albums(), extraButtons: [toggle]) { album in
                albumSongs(album)
            }
        }
        return MenuScreen(title: "Alben", thumbnails: true, sortable: true, extraButtons: [toggle]) {
            Library.albums().map(albumItem)
        }
    }

    private static func albumItem(_ col: MPMediaItemCollection) -> MenuItem {
        let item = col.representativeItem
        return MenuItem(item?.albumTitle ?? "Unbekanntes Album")
            .withSubtitle(item?.albumArtist ?? item?.artist)
            .withArtwork(item)
            .withDetail { Library.titleCount(col.count) }
            .onSelect { $0.push(albumSongs(col)) }
    }

    static func albumSongs(_ col: MPMediaItemCollection) -> MenuScreen {
        return songs(title: col.representativeItem?.albumTitle ?? "Album") { col.items }
    }

    static func songs(title: String, _ load: @escaping () -> [MPMediaItem]) -> MenuScreen {
        return MenuScreen(title: title, thumbnails: true, sortable: true) {
            let list = load()
            guard !list.isEmpty else { return [] }
            var items: [MenuItem] = []
            if list.count > 1 {
                items.append(MenuItem("Zufällig wiedergeben")
                    .withIcon(Icons.shuffleSmall)
                    .withAccessory(.none)
                    .asPinned()
                    .onSelect { host in
                        Player.shared.play(list, startAt: nil, shuffle: true)
                        host.showNowPlaying()
                    })
            }
            for (i, song) in list.enumerated() {
                let artist = song.artist ?? "Unbekannter Interpret"
                let sub = song.albumTitle.map { "\(artist) — \($0)" } ?? artist
                items.append(MenuItem(song.title ?? "Unbekannter Titel")
                    .withSubtitle(sub)
                    .withArtwork(song)
                    .asCloud(song.isCloudItem)
                    .asSong(song.persistentID)
                    .onSelect { host in
                        // Warteschlange in der angezeigten Reihenfolge (auch bei Z–A).
                        let descending = (host.topScreen as? MenuScreen)?.isDescending ?? false
                        let queue: [MPMediaItem] = descending ? Array(list.reversed()) : list
                        Player.shared.play(queue, startAt: descending ? list.count - 1 - i : i)
                        host.showNowPlaying()
                    })
            }
            return items
        }
    }

    // MARK: Einstellungen

    static func settings() -> MenuScreen {
        var cacheCleared = false
        let screen = MenuScreen(title: "Einstellungen") {
            [
                MenuItem("Musikquelle")
                    .withIcon(Icons.settingsIcon(Icons.database))
                    .withDetail { "Mediathek" }
                    .withAccessory(.none),
                MenuItem("Cloud-Titel ausblenden")
                    .withIcon(Icons.settingsIcon(Icons.cloud))
                    .withAccessory(.toggle({ Settings.hideCloud }))
                    .onSelect { host in
                        Settings.hideCloud.toggle()
                        host.libraryAccessChanged()
                    },
                MenuItem("Verhalten")
                    .withIcon(Icons.settingsIcon(Icons.sliders))
                    .onSelect { $0.push(behavior()) },
                MenuItem("Darstellung")
                    .withIcon(Icons.settingsIcon(Icons.palette))
                    .onSelect { $0.push(appearance()) },
                MenuItem("Einstellungen zurücksetzen")
                    .withIcon(Icons.settingsIcon(Icons.reset))
                    .onSelect { $0.push(resetConfirm()) },
                MenuItem("Cache leeren")
                    .withIcon(Icons.settingsIcon(Icons.trash))
                    .withDetail { cacheCleared ? "Geleert" : nil }
                    .withAccessory(.none)
                    .onSelect { _ in
                        ArtworkCache.clear()
                        cacheCleared = true
                    },
                MenuItem("Version")
                    .withIcon(Icons.settingsIcon(Icons.info))
                    .withDetail { Settings.version }
                    .withAccessory(.none)
            ]
        }
        screen.reloadsOnAppear = true
        return screen
    }

    static func behavior() -> MenuScreen {
        let p = Player.shared
        return MenuScreen(title: "Verhalten") {
            [
                MenuItem("Zufällig").withDetail { p.shuffleText }.withAccessory(.none).onSelect { _ in p.cycleShuffle() },
                MenuItem("Wiederholen").withDetail { p.repeatText }.withAccessory(.none).onSelect { _ in p.cycleRepeat() },
                MenuItem("Klickgeräusch").withAccessory(.toggle({ Settings.clickSound })).onSelect { _ in Settings.clickSound.toggle() },
                MenuItem("Vibration").withAccessory(.toggle({ Settings.haptics })).onSelect { _ in Settings.haptics.toggle() }
            ]
        }
    }

    static func appearance() -> MenuScreen {
        let screen = MenuScreen(title: "Darstellung") {
            [
                MenuItem("Gerätefarbe")
                    .withIcon(Icons.settingsIcon(Icons.device))
                    .withDetail { Settings.deviceColor.name }
                    .onSelect { $0.push(choice(title: "Gerätefarbe", options: DeviceColor.allCases, name: { $0.name },
                                               get: { Settings.deviceColor }, set: { Settings.deviceColor = $0 })) },
                MenuItem("Radfarbe")
                    .withIcon(Icons.settingsIcon(Icons.wheel))
                    .withDetail { Settings.wheelColor.name }
                    .onSelect { $0.push(choice(title: "Radfarbe", options: WheelColor.allCases, name: { $0.name },
                                               get: { Settings.wheelColor }, set: { Settings.wheelColor = $0 })) },
                MenuItem("Systemfarbe")
                    .withIcon(Icons.settingsIcon(Icons.drop))
                    .withDetail { Settings.accentColor.name }
                    .onSelect { $0.push(choice(title: "Systemfarbe", options: AccentColor.allCases, name: { $0.name },
                                               get: { Settings.accentColor }, set: { Settings.accentColor = $0 })) },
                MenuItem("Gehäuse")
                    .withIcon(Icons.settingsIcon(Icons.device))
                    .withDetail { Settings.caseFinish.name }
                    .onSelect { $0.push(choice(title: "Gehäuse", options: CaseFinish.allCases, name: { $0.name },
                                               get: { Settings.caseFinish }, set: { Settings.caseFinish = $0 })) },
                MenuItem("Lichteffekt")
                    .withIcon(Icons.settingsIcon(Icons.sun))
                    .withAccessory(.toggle({ Settings.motionLight }))
                    .onSelect { host in
                        Settings.motionLight.toggle()
                        host.applyTheme()
                    },
                MenuItem("Bildschirm")
                    .withIcon(Icons.settingsIcon(Icons.screen))
                    .withDetail { Settings.screenStyle.name }
                    .onSelect { $0.push(choice(title: "Bildschirm", options: ScreenStyle.allCases, name: { $0.name },
                                               get: { Settings.screenStyle }, set: { Settings.screenStyle = $0 })) },
                MenuItem("Alben anzeigen als")
                    .withIcon(Icons.settingsIcon(Icons.coverFlow))
                    .withDetail { Settings.albumsCoverFlow ? "Cover Flow" : "Liste" }
                    .withAccessory(.none)
                    .onSelect { _ in Settings.albumsCoverFlow.toggle() }
            ]
        }
        screen.reloadsOnAppear = true
        return screen
    }

    /// Auswahlliste mit Häkchen; Änderungen werden sofort sichtbar.
    static func choice<T: Equatable>(title: String, options: [T], name: @escaping (T) -> String,
                                     get: @escaping () -> T, set: @escaping (T) -> Void) -> MenuScreen {
        return MenuScreen(title: title) {
            options.map { option in
                MenuItem(name(option))
                    .withAccessory(.check({ get() == option }))
                    .onSelect { host in
                        set(option)
                        host.applyTheme()
                    }
            }
        }
    }

    static func resetConfirm() -> MenuScreen {
        return MenuScreen(title: "Zurücksetzen?") {
            [
                MenuItem("Abbrechen").withAccessory(.none).onSelect { $0.pop() },
                MenuItem("Einstellungen zurücksetzen").withAccessory(.none).onSelect { host in
                    Settings.reset()
                    ArtworkCache.clear()
                    host.applyTheme()
                    host.libraryAccessChanged()
                    host.pop()
                }
            ]
        }
    }
}
