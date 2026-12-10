import MediaPlayer
import AVFoundation

/// Steuert die Wiedergabe über den app-eigenen Player (`applicationQueuePlayer`): spielt im Hintergrund weiter
/// (Hintergrundmodus "audio") und erscheint im Kontrollzentrum, endet aber, sobald die App beendet wird
/// (aus dem App-Umschalter gewischt). Der System-Musikplayer lief dagegen in der Musik-App einfach weiter.
final class Player {
    static let shared = Player()

    let mp = MPMusicPlayerController.applicationQueuePlayer
    /// Länge der zuletzt von uns gesetzten Warteschlange (0 = unbekannt).
    private(set) var queueCount = 0
    /// Zufall wurde nur für eine "Zufällig wiedergeben"-Aktion eingeschaltet (nicht vom Nutzer).
    private var temporaryShuffle = false

    private init() {
        // Kategorie nur setzen – aktiviert wird erst beim Abspielen (unterbricht andere Apps nicht beim Start).
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        mp.beginGeneratingPlaybackNotifications()
    }

    private func activateSession() {
        try? AVAudioSession.sharedInstance().setActive(true, options: [])
    }

    /// App wird beendet: Musik anhalten.
    func stop() {
        RadioPlayer.shared.stop()
        mp.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: [])
    }

    var nowPlayingItem: MPMediaItem? { return mp.nowPlayingItem }
    var isPlaying: Bool { return mp.playbackState == .playing }

    func play(_ items: [MPMediaItem], startAt index: Int?, shuffle: Bool = false) {
        guard !items.isEmpty else { return }
        if shuffle {
            if mp.shuffleMode == .off { temporaryShuffle = true }
            mp.shuffleMode = .songs
        } else if temporaryShuffle {
            // Nach "Zufällig wiedergeben" wieder normal abspielen; vom Nutzer gewählter Zufall bleibt.
            mp.shuffleMode = .off
            temporaryShuffle = false
        }
        RadioPlayer.shared.stop()   // Musik und Radio laufen nie gleichzeitig
        mp.setQueue(with: MPMediaItemCollection(items: items))
        queueCount = items.count
        if let i = index, items.indices.contains(i) {
            mp.nowPlayingItem = items[i]
        } else if shuffle, let random = items.randomElement() {
            mp.nowPlayingItem = random
        }
        activateSession()
        mp.play()
    }

    /// Hängt Titel direkt hinter den aktuellen Titel ("Als Nächstes spielen").
    /// Läuft nichts, werden sie sofort abgespielt.
    func playNext(_ items: [MPMediaItem]) {
        guard !items.isEmpty else { return }
        guard nowPlayingItem != nil else {
            play(items, startAt: 0)
            return
        }
        let descriptor = MPMusicPlayerMediaItemQueueDescriptor(itemCollection: MPMediaItemCollection(items: items))
        mp.prepend(descriptor)
        if queueCount > 0 { queueCount += items.count }
    }

    func shuffleAll() {
        play(Library.songs(), startAt: nil, shuffle: true)
    }

    func togglePlay() {
        if isPlaying {
            mp.pause()
        } else {
            RadioPlayer.shared.stop()
            activateSession()
            mp.play()
        }
    }

    func next() { mp.skipToNextItem() }

    func previous() {
        if mp.currentPlaybackTime > 3 {
            mp.skipToBeginning()
        } else {
            mp.skipToPreviousItem()
        }
    }

    var currentTime: TimeInterval {
        get {
            let t = mp.currentPlaybackTime
            return t.isNaN ? 0 : t
        }
        set { mp.currentPlaybackTime = newValue }
    }

    var duration: TimeInterval { return nowPlayingItem?.playbackDuration ?? 0 }

    /// "3 von 12" – nur wenn bekannt.
    var positionText: String? {
        let idx = mp.indexOfNowPlayingItem
        guard nowPlayingItem != nil, idx != NSNotFound, queueCount > 0, idx < queueCount else { return nil }
        return "\(idx + 1) / \(queueCount)"
    }

    // MARK: Zufall / Wiederholen

    var shuffleText: String {
        switch mp.shuffleMode {
        case .songs: return L("Titel")
        case .albums: return L("Alben")
        default: return L("Aus")
        }
    }

    func toggleShuffle() {
        temporaryShuffle = false
        mp.shuffleMode = (mp.shuffleMode == .songs || mp.shuffleMode == .albums) ? .off : .songs
    }

    func cycleShuffle() {
        temporaryShuffle = false
        switch mp.shuffleMode {
        case .songs: mp.shuffleMode = .albums
        case .albums: mp.shuffleMode = .off
        default: mp.shuffleMode = .songs
        }
    }

    var repeatText: String {
        switch mp.repeatMode {
        case .one: return L("Eins")
        case .all: return L("Alle")
        default: return L("Aus")
        }
    }

    func cycleRepeat() {
        switch mp.repeatMode {
        case .one: mp.repeatMode = .all
        case .all: mp.repeatMode = .none
        default: mp.repeatMode = .one
        }
    }
}

/// Lautstärke über einen versteckten MPVolumeView-Slider (unterdrückt auch das System-HUD).
final class VolumeController {
    let volumeView = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 120, height: 40))

    init() {
        volumeView.alpha = 0.01
        volumeView.isUserInteractionEnabled = false
        volumeView.showsRouteButton = false
    }

    private var slider: UISlider? {
        return volumeView.subviews.compactMap { $0 as? UISlider }.first
    }

    var volume: Float {
        get { return slider?.value ?? AVAudioSession.sharedInstance().outputVolume }
        set {
            guard let s = slider else { return }
            s.value = max(0, min(1, newValue))
            s.sendActions(for: .valueChanged)
        }
    }

    func change(by steps: Int) {
        volume += Float(steps) / 32
    }
}
