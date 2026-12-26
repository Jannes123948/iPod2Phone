import UIKit
import MediaPlayer

/// Baut die iPod-Menüstruktur aus der Mediathek.
enum Menus {
    // MARK: Hauptmenü

    static func main(slideshow: ArtworkSlideshowView) -> MenuScreen {
        let screen = MenuScreen(title: L("Menü"), sidePanel: slideshow, toolbar: false) {
            var items: [MenuItem] = []
            switch Library.status {
            case .denied, .restricted:
                items.append(MenuItem(L("Zugriff erlauben")).onSelect { _ in Library.openAppSettings() })
            case .notDetermined:
                items.append(MenuItem(L("Zugriff erlauben")).onSelect { host in
                    Library.requestAccess { _ in host.libraryAccessChanged() }
                })
            default:
                break
            }
            items += [
                MenuItem(L("Wiedergabelisten")).onSelect { $0.push(playlists()) },
                MenuItem(L("Interpreten")).onSelect { $0.push(artists()) },
                MenuItem(L("Alben")).onSelect { $0.push(albums()) },
                MenuItem(L("Titel")).onSelect { $0.push(songs(title: L("Titel")) { Library.songs() }) },
                MenuItem(L("Zuletzt hinzugefügt")).onSelect { $0.push(recentlyAdded()) },
                MenuItem(L("Genres")).onSelect { $0.push(genres()) },
                MenuItem(L("Radio")).onSelect { $0.push(radio()) },
                MenuItem(L("Podcasts")).onSelect { $0.push(podcasts()) },
                MenuItem(L("Hörbücher")).onSelect { $0.push(audiobooks()) },
                MenuItem(L("Extras")).onSelect { $0.push(extras()) },
                MenuItem(L("Einstellungen")).onSelect { $0.push(settings()) },
                MenuItem(L("Titel mischen")).onSelect { host in
                    Player.shared.shuffleAll()
                    host.showNowPlaying()
                }
            ]
            if Player.shared.nowPlayingItem != nil || RadioPlayer.shared.isActive {
                items.append(MenuItem(L("Wird wiedergegeben")).onSelect { $0.showNowPlaying() })
            }
            return items
        }
        screen.reloadsOnAppear = true
        return screen
    }

    /// "Musik" auf dem nano-Startbildschirm: die Mediathek-Einträge des classic-Hauptmenüs.
    static func music() -> MenuScreen {
        let screen = MenuScreen(title: L("Musik")) {
            var items: [MenuItem] = []
            if !Library.isAuthorized {
                items.append(MenuItem(L("Zugriff erlauben")).onSelect { host in
                    if Library.status == .notDetermined {
                        Library.requestAccess { _ in host.libraryAccessChanged() }
                    } else {
                        Library.openAppSettings()
                    }
                })
            }
            items += [
                MenuItem(L("Wiedergabelisten")).onSelect { $0.push(playlists()) },
                MenuItem(L("Interpreten")).onSelect { $0.push(artists()) },
                MenuItem(L("Alben")).onSelect { $0.push(albums()) },
                MenuItem(L("Titel")).onSelect { $0.push(songs(title: L("Titel")) { Library.songs() }) },
                MenuItem(L("Zuletzt hinzugefügt")).onSelect { $0.push(recentlyAdded()) },
                MenuItem(L("Genres")).onSelect { $0.push(genres()) },
                MenuItem(L("Titel mischen")).onSelect { host in
                    Player.shared.shuffleAll()
                    host.showNowPlaying()
                }
            ]
            if Player.shared.nowPlayingItem != nil {
                items.append(MenuItem(L("Wird wiedergegeben")).onSelect { $0.showNowPlaying() })
            }
            return items
        }
        screen.reloadsOnAppear = true
        return screen
    }

    // MARK: Als Nächstes spielen

    /// Titel hinter den aktuellen Titel hängen und kurz bestätigen.
    static func queueNext(_ items: [MPMediaItem], _ host: IPodViewController) {
        guard !items.isEmpty else { return }
        let wasPlaying = Player.shared.nowPlayingItem != nil
        Player.shared.playNext(items)
        host.showToast(wasPlaying ? L("Spielt als Nächstes") : L("Wird wiedergegeben"))
    }

    // MARK: Mediathek

    /// Wiedergabelisten mit Umschalter oben in der Leiste (Noten-Symbol):
    /// **Apple Music** = Listen der Mediathek, **Eigene Listen** = Neue Liste, On-The-Go, eigene + intelligente Listen.
    static func playlists() -> MenuScreen {
        let showLibrary = Settings.playlistsLibrary
        let toggle = ActionButton(image: Icons.noteImage)
        toggle.isActive = showLibrary
        toggle.handler = { [weak toggle] in
            Settings.playlistsLibrary.toggle()
            guard let screen = toggle?.superview?.superview as? ScreenView, let host = screen.host else { return }
            host.replaceTop(with: playlists())
            host.showToast(Settings.playlistsLibrary ? "Apple Music" : L("Eigene Listen"))
        }
        let title = showLibrary ? "Apple Music" : L("Eigene Listen")
        let screen = MenuScreen(title: title, thumbnails: true, sortable: showLibrary, extraButtons: [toggle]) {
            if showLibrary {
                return Library.playlists().map { (list: MPMediaPlaylist) -> MenuItem in
                    let name = list.name ?? L("Wiedergabeliste")
                    let count = Library.visibleItems(list).count
                    return MenuItem(name)
                        .withArtwork(list.representativeItem)
                        .withDetail { Library.titleCount(count) }
                        .onSelect { $0.push(songs(title: name) { Library.visibleItems(list) }) }
                        .onHold { $0.push(actions(title: name) { Library.visibleItems(list) }) }
                }
            }
            var items: [MenuItem] = [
                MenuItem(L("Neue Wiedergabeliste…"))
                    .withIcon(Icons.settingsIcon(Icons.plus))
                    .withAccessory(.none)
                    .asPinned()
                    .onSelect { host in
                        host.askForText(title: L("Neue Wiedergabeliste"), initial: "", action: L("Erstellen")) { name in
                            CustomPlaylists.create(name: name)
                            (host.topScreen as? MenuScreen)?.reload()
                            host.showToast(L("Erstellt"))
                        }
                    }
            ]
            items += CustomPlaylists.all.map(customPlaylistItem)
            items += [
                smartList(L("Zuletzt hinzugefügt"), icon: Icons.clock) { Library.recentlyAdded() },
                smartList(L("Meistgespielt"), icon: Icons.star) { Library.mostPlayed() },
                smartList(L("Zuletzt gespielt"), icon: Icons.clock) { Library.recentlyPlayed() }
            ]
            return items
        }
        // Nach Anlegen/Löschen/Hinzufügen aktuelle Zahlen zeigen.
        screen.reloadsOnAppear = true
        return screen
    }
    /// Intelligente Liste (bleibt oben, Reihenfolge fest vorgegeben).
    private static func smartList(_ name: String, icon: @escaping (CGRect) -> UIBezierPath,
                                  _ load: @escaping () -> [MPMediaItem]) -> MenuItem {
        return MenuItem(name)
            .withIcon(Icons.settingsIcon(icon))
            .asPinned()
            .onSelect { $0.push(songs(title: name, sortable: false, load)) }
    }

    /// Zuletzt hinzugefügt: neueste Alben/Singles zuerst, rechts das Datum, an dem sie in die Mediathek kamen.
    static func recentlyAdded() -> MenuScreen {
        let screen = MenuScreen(title: L("Zuletzt hinzugefügt"), thumbnails: true, sortable: false) {
            let groups = Library.recentlyAddedGroups()
            guard !groups.isEmpty else { return [] }
            var items = [MenuItem(L("Alle Titel")).withIcon(Icons.noteImage).asPinned()
                .onSelect { $0.push(songs(title: L("Zuletzt hinzugefügt"), sortable: false) { Library.recentlyAdded(limit: 300) }) }
                .onHold { $0.push(actions(title: L("Zuletzt hinzugefügt")) { Library.recentlyAdded(limit: 300) }) }]
            items += groups.map { (g: Library.AddedGroup) -> MenuItem in
                let first = g.items.first
                let name = first?.albumTitle.flatMap { $0.isEmpty ? nil : $0 } ?? first?.title ?? L("Unbekanntes Album")
                let artist = first?.albumArtist ?? first?.artist
                let date = Library.addedText(g.date)
                let subtitle = [artist, date].compactMap { $0 }.joined(separator: " · ")
                return MenuItem(name)
                    .withSubtitle(subtitle)
                    .withArtwork(first)
                    .withDetail { Library.titleCount(g.items.count) }
                    .onSelect { $0.push(songs(title: name, sortable: false) { g.items }) }
                    .onHold { $0.push(actions(title: name) { g.items }) }
            }
            return items
        }
        screen.reloadsOnAppear = true
        return screen
    }

    static func artists() -> MenuScreen {
        return MenuScreen(title: L("Interpreten"), thumbnails: true, sortable: true) {
            var items: [MenuItem] = []
            let comps = Library.compilations()
            if !comps.isEmpty {
                items.append(MenuItem(L("Compilations"))
                    .withArtwork(comps.first?.representativeItem)
                    .onSelect { $0.push(albumList(title: L("Compilations"), albums: { Library.compilations() },
                                                  allSongs: { Library.compilations().flatMap { $0.items } })) })
            }
            items += Library.artists().map { (col: MPMediaItemCollection) -> MenuItem in
                let name = col.representativeItem?.artist ?? L("Unbekannter Interpret")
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
        return MenuScreen(title: L("Genres"), thumbnails: true, sortable: true) {
            Library.genres().map { (col: MPMediaItemCollection) -> MenuItem in
                let name = col.representativeItem?.genre ?? L("Unbekanntes Genre")
                let filter = Library.genreFilter(col.representativeItem?.genrePersistentID ?? 0)
                return MenuItem(name)
                    .withArtwork(col.representativeItem)
                    .onSelect { $0.push(albumList(title: name, albums: { Library.albums(filter: filter) },
                                                  allSongs: { Library.songs(filter: filter) })) }
            }
        }
    }

    static func podcasts() -> MenuScreen {
        return MenuScreen(title: L("Podcasts"), thumbnails: true, sortable: true) {
            Library.podcasts().map { (col: MPMediaItemCollection) -> MenuItem in
                let item = col.representativeItem
                let name = item?.podcastTitle ?? item?.albumTitle ?? L("Podcast")
                return MenuItem(name)
                    .withSubtitle(item?.artist)
                    .withArtwork(item)
                    .withDetail { Library.titleCount(col.count) }
                    .onSelect { $0.push(songs(title: name, sortable: false) { col.items }) }
                    .onHold { $0.push(actions(title: name) { col.items }) }
            }
        }
    }

    static func audiobooks() -> MenuScreen {
        return MenuScreen(title: L("Hörbücher"), thumbnails: true, sortable: true) {
            Library.audiobooks().map { (col: MPMediaItemCollection) -> MenuItem in
                let item = col.representativeItem
                let name = item?.albumTitle ?? item?.title ?? L("Hörbuch")
                return MenuItem(name)
                    .withSubtitle(item?.albumArtist ?? item?.artist)
                    .withArtwork(item)
                    .withDetail { Library.titleCount(col.count) }
                    .onSelect { $0.push(songs(title: name, sortable: false) { col.items }) }
                    .onHold { $0.push(actions(title: name) { col.items }) }
            }
        }
    }

    /// "Alle Titel" + Alben (für Interpret, Genre, Compilations).
    static func albumList(title: String,
                          albums: @escaping () -> [MPMediaItemCollection],
                          allSongs: @escaping () -> [MPMediaItem]) -> MenuScreen {
        return MenuScreen(title: title, thumbnails: true, sortable: true) {
            var items = [MenuItem(L("Alle Titel")).withIcon(Icons.noteImage).asPinned()
                .onSelect { $0.push(songs(title: title, allSongs)) }
                .onHold { $0.push(actions(title: L("Alle Titel"), allSongs)) }]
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
            return CoverFlowScreen(albums: Library.albums(), extraButtons: [toggle])
        }
        return MenuScreen(title: L("Alben"), thumbnails: true, sortable: true, extraButtons: [toggle]) {
            Library.albums().map(albumItem)
        }
    }

    private static func albumItem(_ col: MPMediaItemCollection) -> MenuItem {
        let item = col.representativeItem
        let name = item?.albumTitle ?? L("Unbekanntes Album")
        return MenuItem(name)
            .withSubtitle(item?.albumArtist ?? item?.artist)
            .withArtwork(item)
            .withDetail { Library.titleCount(col.count) }
            .onSelect { $0.push(albumSongs(col)) }
            .onHold { $0.push(actions(title: name) { col.items }) }
    }

    static func albumSongs(_ col: MPMediaItemCollection) -> MenuScreen {
        return songs(title: col.representativeItem?.albumTitle ?? L("Album")) { col.items }
    }

    /// Titelliste. `sortable: false` für Listen mit fester Reihenfolge (intelligente Listen, Podcasts, Hörbücher).
    /// `playlistID`: eigene Liste → Optionen enthalten "Aus Wiedergabeliste entfernen", Liste lädt bei Rückkehr neu.
    static func songs(title: String, sortable: Bool = true, playlistID: String? = nil,
                      _ load: @escaping () -> [MPMediaItem]) -> MenuScreen {
        let screen = MenuScreen(title: title, thumbnails: true, sortable: sortable) {
            let list = load()
            guard !list.isEmpty else { return [] }
            var items: [MenuItem] = []
            if list.count > 1 {
                items.append(MenuItem(L("Zufällig wiedergeben"))
                    .withIcon(Icons.shuffleSmall)
                    .withAccessory(.none)
                    .asPinned()
                    .onSelect { host in
                        Player.shared.play(list, startAt: nil, shuffle: true)
                        host.showNowPlaying()
                    })
            }
            for (i, song) in list.enumerated() {
                let artist = song.artist ?? L("Unbekannter Interpret")
                let sub = song.albumTitle.map { "\(artist) — \($0)" } ?? artist
                items.append(MenuItem(song.title ?? L("Unbekannter Titel"))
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
                    }
                    .onHold { $0.push(actions(title: song.title ?? L("Unbekannter Titel"), playlistID: playlistID,
                                              songID: song.persistentID) { return [song] }) })
            }
            return items
        }
        screen.reloadsOnAppear = playlistID != nil
        return screen
    }

    // MARK: Extras

    static func extras() -> MenuScreen {
        return MenuScreen(title: L("Extras")) {
            [
                MenuItem(L("Wetter"))
                    .withIcon(Icons.settingsIcon(Icons.weather))
                    .onSelect { $0.push(WeatherScreen()) },
                MenuItem(L("Uhr"))
                    .withIcon(Icons.settingsIcon(Icons.clock))
                    .onSelect { $0.push(ClockScreen()) },
                MenuItem(L("Stoppuhr"))
                    .withIcon(Icons.settingsIcon(Icons.stopwatch))
                    .onSelect { $0.push(StopwatchScreen()) },
                MenuItem(L("Blöcke"))
                    .withIcon(Icons.settingsIcon(Icons.game))
                    .onSelect { $0.push(BlocksGameScreen()) }
            ]
        }
    }

    // MARK: Einstellungen

    static func settings() -> MenuScreen {
        var cacheCleared = false
        let screen = MenuScreen(title: L("Einstellungen")) {
            [
                MenuItem(L("Musikquelle"))
                    .withIcon(Icons.settingsIcon(Icons.database))
                    .withDetail { L("Mediathek") }
                    .withAccessory(.none),
                MenuItem(L("Cloud-Titel ausblenden"))
                    .withIcon(Icons.settingsIcon(Icons.cloud))
                    .withAccessory(.toggle({ Settings.hideCloud }))
                    .onSelect { host in
                        Settings.hideCloud.toggle()
                        host.libraryAccessChanged()
                    },
                MenuItem(L("Verhalten"))
                    .withIcon(Icons.settingsIcon(Icons.sliders))
                    .onSelect { $0.push(behavior()) },
                MenuItem(L("Darstellung"))
                    .withIcon(Icons.settingsIcon(Icons.palette))
                    .onSelect { $0.push(appearance()) },
                MenuItem("Raspberry Pi")
                    .withIcon(Icons.settingsIcon(Icons.radio))
                    .withDetail { PiRadio.hostName }
                    .onSelect { $0.push(piSettings()) },
                MenuItem(L("Wetter"))
                    .withIcon(Icons.settingsIcon(Icons.weather))
                    .onSelect { $0.push(weatherSettings()) },
                MenuItem(L("Sprache"))
                    .withIcon(Icons.settingsIcon(Icons.globe))
                    .withDetail { Settings.language.name }
                    .onSelect { $0.push(language()) },
                MenuItem(L("Einstellungen zurücksetzen"))
                    .withIcon(Icons.settingsIcon(Icons.reset))
                    .onSelect { $0.push(resetConfirm()) },
                MenuItem(L("Cache leeren"))
                    .withIcon(Icons.settingsIcon(Icons.trash))
                    .withDetail { cacheCleared ? L("Geleert") : nil }
                    .withAccessory(.none)
                    .onSelect { _ in
                        ArtworkCache.clear()
                        LyricsService.clearCache()
                        PiRadio.clearDownloads()
                        cacheCleared = true
                    },
                MenuItem(L("Version"))
                    .withIcon(Icons.settingsIcon(Icons.info))
                    .withDetail { Settings.version }
                    .withAccessory(.none),
                MenuItem(L("Codename"))
                    .withIcon(Icons.settingsIcon(Icons.info))
                    .withDetail { Settings.codename }
                    .withAccessory(.none)
            ]
        }
        screen.reloadsOnAppear = true
        return screen
    }

    static func behavior() -> MenuScreen {
        let p = Player.shared
        return MenuScreen(title: L("Verhalten")) {
            [
                MenuItem(L("Zufällig")).withDetail { p.shuffleText }.withAccessory(.none).onSelect { _ in p.cycleShuffle() },
                MenuItem(L("Wiederholen")).withDetail { p.repeatText }.withAccessory(.none).onSelect { _ in p.cycleRepeat() },
                MenuItem(L("Klickgeräusch")).withAccessory(.toggle({ Settings.clickSound })).onSelect { _ in Settings.clickSound.toggle() },
                MenuItem(L("Vibration")).withAccessory(.toggle({ Settings.haptics })).onSelect { _ in Settings.haptics.toggle() },
                MenuItem(L("Liedtext aus dem Internet")).withAccessory(.toggle({ Settings.onlineLyrics }))
                    .onSelect { _ in Settings.onlineLyrics.toggle() },
                MenuItem(L("Bildschirm anlassen")).withAccessory(.toggle({ Settings.keepScreenOn }))
                    .onSelect { _ in Settings.keepScreenOn.toggle() },
                MenuItem(L("Tastensperre")).withDetail { L("MENU halten") }.withAccessory(.none).onSelect { $0.toggleLock() }
            ]
        }
    }

    static func appearance() -> MenuScreen {
        let screen = MenuScreen(title: L("Darstellung")) { () -> [MenuItem] in
            var items: [MenuItem] = [
                MenuItem(L("Modell"))
                    .withIcon(Icons.settingsIcon(Icons.device))
                    .withDetail { Settings.deviceModel.name }
                    .onSelect { $0.push(choice(title: L("Modell"), options: DeviceModel.allCases, name: { $0.name },
                                               get: { Settings.deviceModel }, set: { Settings.deviceModel = $0 })) },
                MenuItem(L("Stil"))
                    .withIcon(Icons.settingsIcon(Icons.screen))
                    .withDetail { Settings.deviceStyle.name }
                    .onSelect { $0.push(choice(title: L("Stil"), options: DeviceStyle.allCases, name: { $0.name },
                                               get: { Settings.deviceStyle }, set: { Settings.deviceStyle = $0 })) }
            ]
            if Settings.deviceStyle == .holo {
                items += [
                    MenuItem(L("Holo-Hintergrund"))
                        .withIcon(Icons.settingsIcon(Icons.palette))
                        .withDetail { Settings.holoBackground.name }
                        .onSelect { $0.push(choice(title: L("Holo-Hintergrund"), options: HoloBackground.allCases,
                                                   name: { $0.name },
                                                   get: { Settings.holoBackground }, set: { Settings.holoBackground = $0 })) },
                    MenuItem(L("Holo-Farbe"))
                        .withIcon(Icons.settingsIcon(Icons.sun))
                        .withDetail { Settings.holoBeam.name }
                        .onSelect { $0.push(choice(title: L("Holo-Farbe"), options: HoloBeam.allCases, name: { $0.name },
                                                   get: { Settings.holoBeam }, set: { Settings.holoBeam = $0 })) },
                    MenuItem(L("Holo-Strahlen"))
                        .withIcon(Icons.settingsIcon(Icons.sun))
                        .withAccessory(.toggle({ Settings.holoBeams }))
                        .onSelect { host in
                            Settings.holoBeams.toggle()
                            host.applyTheme()
                        },
                    MenuItem(L("Holo-Animation"))
                        .withIcon(Icons.settingsIcon(Icons.sun))
                        .withAccessory(.toggle({ Settings.holoAnimation }))
                        .onSelect { host in
                            Settings.holoAnimation.toggle()
                            host.applyTheme()
                        }
                ]
            }
            items += [
                MenuItem(L("Gerätefarbe"))
                    .withIcon(Icons.settingsIcon(Icons.device))
                    .withDetail { Settings.deviceColor.name }
                    .onSelect { $0.push(choice(title: L("Gerätefarbe"), options: DeviceColor.allCases, name: { $0.name },
                                               get: { Settings.deviceColor }, set: { Settings.deviceColor = $0 })) },
                MenuItem(L("Radfarbe"))
                    .withIcon(Icons.settingsIcon(Icons.wheel))
                    .withDetail { Settings.wheelColor.name }
                    .onSelect { $0.push(choice(title: L("Radfarbe"), options: WheelColor.allCases, name: { $0.name },
                                               get: { Settings.wheelColor }, set: { Settings.wheelColor = $0 })) },
                MenuItem(L("Systemfarbe"))
                    .withIcon(Icons.settingsIcon(Icons.drop))
                    .withDetail { Settings.accentColor.name }
                    .onSelect { $0.push(choice(title: L("Systemfarbe"), options: AccentColor.allCases, name: { $0.name },
                                               get: { Settings.accentColor }, set: { Settings.accentColor = $0 })) },
                MenuItem(L("Gehäuse"))
                    .withIcon(Icons.settingsIcon(Icons.device))
                    .withDetail { Settings.caseFinish.name }
                    .onSelect { $0.push(choice(title: L("Gehäuse"), options: CaseFinish.allCases, name: { $0.name },
                                               get: { Settings.caseFinish }, set: { Settings.caseFinish = $0 })) },
                MenuItem(L("Lichteffekt"))
                    .withIcon(Icons.settingsIcon(Icons.sun))
                    .withDetail { lightSummary() }
                    .onSelect { $0.push(lightSettings()) },
                MenuItem(L("Kantenglättung"))
                    .withIcon(Icons.settingsIcon(Icons.coverFlow))
                    .withAccessory(.toggle({ Settings.edgeSmoothing }))
                    .onSelect { host in
                        Settings.edgeSmoothing.toggle()
                        host.applyTheme()
                    },
                MenuItem(L("Bildschirm"))
                    .withIcon(Icons.settingsIcon(Icons.screen))
                    .withDetail { Settings.screenStyle.name }
                    .onSelect { $0.push(choice(title: L("Bildschirm"), options: ScreenStyle.allCases, name: { $0.name },
                                               get: { Settings.screenStyle }, set: { Settings.screenStyle = $0 })) },
                MenuItem(L("Akku in Statusleiste"))
                    .withIcon(Icons.settingsIcon(Icons.battery))
                    .withDetail { Settings.batteryStyle.name }
                    .onSelect { $0.push(choice(title: L("Akku in Statusleiste"), options: BatteryStyle.allCases,
                                               name: { $0.name },
                                               get: { Settings.batteryStyle }, set: { Settings.batteryStyle = $0 })) },
                MenuItem(L("Alben anzeigen als"))
                    .withIcon(Icons.settingsIcon(Icons.coverFlow))
                    .withDetail { Settings.albumsCoverFlow ? L("Cover Flow") : L("Liste") }
                    .withAccessory(.none)
                    .onSelect { _ in Settings.albumsCoverFlow.toggle() }
            ]
            // Der nano hat kein Click Wheel.
            if Settings.deviceModel == .nano {
                items.removeAll { $0.title == L("Radfarbe") }
            }
            return items
        }
        screen.reloadsOnAppear = true
        return screen
    }

    /// Lichteffekt / 3D je Teil des Geräts + Bewegungssensor. Änderungen sind sofort sichtbar.
    static func lightSettings() -> MenuScreen {
        return MenuScreen(title: L("Lichteffekt")) {
            [
                lightToggle(L("Bewegungssensor"), icon: Icons.sun, get: { Settings.motionLight }, set: { Settings.motionLight = $0 }),
                lightToggle(L("Gehäuse"), icon: Icons.device, get: { Settings.lightCase }, set: { Settings.lightCase = $0 }),
                lightToggle(L("Bildschirm"), icon: Icons.screen, get: { Settings.lightScreen }, set: { Settings.lightScreen = $0 }),
                lightToggle(L("Rad"), icon: Icons.wheel, get: { Settings.lightWheel }, set: { Settings.lightWheel = $0 })
            ]
        }
    }

    private static func lightToggle(_ title: String, icon: @escaping (CGRect) -> UIBezierPath,
                                    get: @escaping () -> Bool, set: @escaping (Bool) -> Void) -> MenuItem {
        return MenuItem(title)
            .withIcon(Icons.settingsIcon(icon))
            .withAccessory(.toggle(get))
            .onSelect { host in
                set(!get())
                host.applyTheme()
            }
    }

    /// Kurzinfo rechts neben "Lichteffekt": Aus / Fest / Bewegung.
    private static func lightSummary() -> String {
        guard Settings.lightCase || Settings.lightScreen || Settings.lightWheel else { return L("Aus") }
        return Settings.motionLight ? L("Bewegung") : L("Fest")
    }

    /// Sprachauswahl. Nach dem Wechsel wird die Navigation in der neuen Sprache neu aufgebaut.
    static func language() -> MenuScreen {
        return MenuScreen(title: L("Sprache")) {
            Language.allCases.map { (lang: Language) -> MenuItem in
                MenuItem(lang.name)
                    .withAccessory(.check({ Settings.language == lang }))
                    .onSelect { host in
                        guard Settings.language != lang else { return }
                        Settings.language = lang
                        host.rebuild(path: [settings(), language()])
                    }
            }
        }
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
        return MenuScreen(title: L("Zurücksetzen?")) {
            [
                MenuItem(L("Abbrechen")).withAccessory(.none).onSelect { $0.pop() },
                MenuItem(L("Einstellungen zurücksetzen")).withAccessory(.none).onSelect { host in
                    Settings.reset()
                    ArtworkCache.clear()
                    host.libraryAccessChanged()
                    // Neu aufbauen, falls sich die Sprache geändert hat.
                    host.rebuild(path: [settings()])
                }
            ]
        }
    }
}
