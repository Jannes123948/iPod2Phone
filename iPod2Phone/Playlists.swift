import UIKit
import MediaPlayer

// MARK: - Eigene Wiedergabelisten

/// Eine Wiedergabeliste der App (inkl. "On-The-Go" wie beim iPod).
/// Gespeichert werden nur die Persistent-IDs der Titel (UserDefaults, Schlüssel `customPlaylists`).
struct CustomPlaylist: Codable {
    var id: String
    var name: String
    var songIDs: [UInt64]
}

enum CustomPlaylists {
    static let onTheGoID = "on-the-go"
    private static let key = "customPlaylists"

    /// Alle Listen; "On-The-Go" ist immer vorhanden und steht vorne.
    static var all: [CustomPlaylist] {
        get {
            var lists: [CustomPlaylist] = []
            if let data = UserDefaults.standard.data(forKey: key),
               let decoded = try? JSONDecoder().decode([CustomPlaylist].self, from: data) {
                lists = decoded
            }
            if !lists.contains(where: { $0.id == onTheGoID }) {
                lists.insert(CustomPlaylist(id: onTheGoID, name: "On-The-Go", songIDs: []), at: 0)
            }
            return lists
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            }
        }
    }

    static func playlist(_ id: String) -> CustomPlaylist? {
        return all.first(where: { $0.id == id })
    }

    private static func update(_ id: String, _ change: (inout CustomPlaylist) -> Void) {
        var lists = all
        guard let i = lists.firstIndex(where: { $0.id == id }) else { return }
        change(&lists[i])
        all = lists
    }

    @discardableResult
    static func create(name: String) -> CustomPlaylist {
        let list = CustomPlaylist(id: UUID().uuidString, name: name, songIDs: [])
        var lists = all
        lists.append(list)
        all = lists
        return list
    }

    static func add(_ items: [MPMediaItem], to id: String) {
        let ids = items.map { $0.persistentID }
        update(id) { $0.songIDs += ids }
    }

    static func remove(songID: UInt64, from id: String) {
        update(id) { list in
            if let i = list.songIDs.firstIndex(of: songID) { list.songIDs.remove(at: i) }
        }
    }

    static func clear(_ id: String) {
        update(id) { $0.songIDs = [] }
    }

    static func rename(_ id: String, to name: String) {
        update(id) { $0.name = name }
    }

    /// "On-The-Go" lässt sich nicht löschen (wird leer neu angelegt).
    static func delete(_ id: String) {
        all = all.filter { $0.id != id }
    }

    /// Titel der Liste aus der Mediathek holen (gelöschte Titel fallen weg, Cloud-Titel je nach Einstellung).
    static func items(of list: CustomPlaylist) -> [MPMediaItem] {
        guard Library.isAuthorized, !list.songIDs.isEmpty else { return [] }
        var found: [UInt64: MPMediaItem] = [:]
        var result: [MPMediaItem] = []
        for id in list.songIDs {
            guard let item = found[id] ?? lookup(id) else { continue }
            found[id] = item
            if Settings.hideCloud && item.isCloudItem { continue }
            result.append(item)
        }
        return result
    }

    static func items(ofID id: String) -> [MPMediaItem] {
        guard let list = playlist(id) else { return [] }
        return items(of: list)
    }

    private static func lookup(_ id: UInt64) -> MPMediaItem? {
        let q = MPMediaQuery()
        q.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: id),
                                                      forProperty: MPMediaItemPropertyPersistentID))
        return q.items?.first
    }
}

// MARK: - Menüs: Optionen (Mitte halten) und Wiedergabelisten verwalten

extension Menus {
    /// Optionen beim Halten der Mitte (wie beim iPod classic).
    /// Mit `playlistID` + `songID` gibt es zusätzlich "Aus Wiedergabeliste entfernen".
    static func actions(title: String, playlistID: String? = nil, songID: UInt64? = nil,
                        _ load: @escaping () -> [MPMediaItem]) -> MenuScreen {
        return MenuScreen(title: title) {
            var items: [MenuItem] = [
                MenuItem(L("Als Nächstes spielen"))
                    .withAccessory(.none)
                    .onSelect { host in
                        host.pop()
                        queueNext(load(), host)
                    },
                MenuItem(L("Zu On-The-Go hinzufügen"))
                    .withAccessory(.none)
                    .onSelect { host in
                        CustomPlaylists.add(load(), to: CustomPlaylists.onTheGoID)
                        host.pop()
                        host.showToast(L("Hinzugefügt zu") + " On-The-Go")
                    },
                MenuItem(L("Zu Wiedergabeliste hinzufügen"))
                    .onSelect { $0.push(addToPlaylist(load)) }
            ]
            if let pid = playlistID, let sid = songID {
                items.append(MenuItem(L("Aus Wiedergabeliste entfernen"))
                    .withAccessory(.none)
                    .onSelect { host in
                        CustomPlaylists.remove(songID: sid, from: pid)
                        host.pop()
                        host.showToast(L("Entfernt"))
                    })
            }
            return items
        }
    }

    /// Ziel-Liste wählen oder neu anlegen; danach zurück dorthin, wo "Mitte halten" gedrückt wurde.
    static func addToPlaylist(_ load: @escaping () -> [MPMediaItem]) -> MenuScreen {
        return MenuScreen(title: L("Zu Wiedergabeliste hinzufügen")) {
            var items: [MenuItem] = [
                MenuItem(L("Neue Wiedergabeliste…"))
                    .withIcon(Icons.settingsIcon(Icons.plus))
                    .withAccessory(.none)
                    .onSelect { host in
                        host.askForText(title: L("Neue Wiedergabeliste"), initial: "", action: L("Erstellen")) { name in
                            let list = CustomPlaylists.create(name: name)
                            CustomPlaylists.add(load(), to: list.id)
                            host.pop()
                            host.pop()
                            host.showToast(L("Hinzugefügt zu") + " " + name)
                        }
                    }
            ]
            items += CustomPlaylists.all.map { (list: CustomPlaylist) -> MenuItem in
                MenuItem(list.name)
                    .withIcon(Icons.settingsIcon(Icons.list))
                    .withDetail { Library.titleCount(list.songIDs.count) }
                    .withAccessory(.none)
                    .onSelect { host in
                        CustomPlaylists.add(load(), to: list.id)
                        host.pop()
                        host.pop()
                        host.showToast(L("Hinzugefügt zu") + " " + list.name)
                    }
            }
            return items
        }
    }

    /// Eintrag einer eigenen Liste in "Wiedergabelisten" (Mitte halten = Liste verwalten).
    static func customPlaylistItem(_ list: CustomPlaylist) -> MenuItem {
        let id = list.id
        return MenuItem(list.name)
            .withIcon(Icons.settingsIcon(Icons.list))
            .withDetail { Library.titleCount(list.songIDs.count) }
            .asPinned()
            .onSelect { $0.push(songs(title: list.name, sortable: false, playlistID: id) { CustomPlaylists.items(ofID: id) }) }
            .onHold { $0.push(playlistOptions(id)) }
    }

    /// Verwalten: als Nächstes spielen, umbenennen, leeren, löschen.
    static func playlistOptions(_ id: String) -> MenuScreen {
        return MenuScreen(title: CustomPlaylists.playlist(id)?.name ?? L("Wiedergabeliste")) {
            guard let list = CustomPlaylists.playlist(id) else { return [] }
            var items: [MenuItem] = [
                MenuItem(L("Als Nächstes spielen"))
                    .withAccessory(.none)
                    .onSelect { host in
                        host.pop()
                        queueNext(CustomPlaylists.items(ofID: id), host)
                    }
            ]
            if id != CustomPlaylists.onTheGoID {
                items.append(MenuItem(L("Umbenennen"))
                    .withAccessory(.none)
                    .onSelect { host in
                        host.askForText(title: L("Umbenennen"), initial: list.name, action: L("Speichern")) { name in
                            CustomPlaylists.rename(id, to: name)
                            host.pop()
                        }
                    })
            }
            items.append(MenuItem(L("Liste leeren"))
                .withAccessory(.none)
                .onSelect { host in
                    CustomPlaylists.clear(id)
                    host.pop()
                    host.showToast(L("Geleert"))
                })
            if id != CustomPlaylists.onTheGoID {
                items.append(MenuItem(L("Wiedergabeliste löschen"))
                    .withAccessory(.none)
                    .onSelect { host in
                        CustomPlaylists.delete(id)
                        host.pop()
                        host.showToast(L("Gelöscht"))
                    })
            }
            return items
        }
    }
}
