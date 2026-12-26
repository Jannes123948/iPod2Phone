import UIKit
import AVFoundation
import MediaPlayer

// MARK: - Sender

/// Ein Internetradio-Sender (Stream-Adresse, z. B. MP3/AAC über HTTP(S)).
struct RadioStation: Codable, Equatable {
    let id: String
    var name: String
    var url: String
    var region: String?
    /// nil = Internetradio; `pi-dab` / `pi-ukw` = über den Raspberry Pi mit SDR-Stick (siehe `PiRadio`).
    var source: String? = nil
    /// DAB+: Kanal (z. B. "9D") und Sender-ID (z. B. "0x14e6"); UKW: Frequenz in MHz.
    var kanal: String? = nil
    var sid: String? = nil
    var mhz: Double? = nil
    /// Name, wie ihn die SDR-Zentrale kennt (DAB+-Label).
    var dabName: String? = nil
    /// Kurzwelle und Amateurfunk: Betriebsart (am, usb, lsb, cw, nfm); Frequenz steht in `mhz`.
    var mode: String? = nil
}

/// Feste Sender + eigene (UserDefaults `radioStations`). Eigene Sender können auch ein Stream aus dem
/// lokalen Netz sein (z. B. ein Raspberry Pi mit SDR-Stick, der UKW als MP3-Stream weitergibt).
enum RadioStations {
    static let builtIn: [RadioStation] = [
        RadioStation(id: "ndr1wellenord-luebeck", name: "NDR 1 Welle Nord",
                     url: "https://icecast.ndr.de/ndr/ndr1wellenord/luebeck/mp3/128/stream.mp3", region: "Lübeck · Internet"),
        RadioStation(id: "ostseewelle", name: "Ostseewelle",
                     url: "https://addrad.io/4454pjf", region: "Internet"),
        RadioStation(id: "ndr903", name: "NDR 90,3",
                     url: "https://icecast.ndr.de/ndr/ndr903/hamburg/mp3/128/stream.mp3", region: "Hamburg · Internet")
    ]

    private static let key = "radioStations"

    static var custom: [RadioStation] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let list = try? JSONDecoder().decode([RadioStation].self, from: data) else { return [] }
            return list
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            }
        }
    }

    /// Internetsender: feste + eigene.
    static var all: [RadioStation] { return builtIn + custom }

    /// Liste, in der ⏮/⏭ blättern: die des laufenden Senders (Internet, DAB+ oder UKW).
    static func neighbours(of s: RadioStation?) -> [RadioStation] {
        guard let s = s, s.isPi else { return all }
        if s.source == RadioStation.piWelt {
            let list = PiRadio.lastStations?.welt ?? []
            let art = list.first { $0.station.id == s.id }?.art ?? "rundfunk"
            return list.filter { $0.art == art }.map { $0.station }
        }
        if s.source == RadioStation.piUKW {
            return PiRadio.lastStations?.fm.map { $0.station } ?? [s]
        }
        let dab = PiRadio.lastStations?.dabByStrength.map { $0.station } ?? []
        return dab.isEmpty ? PiRadio.stations : dab
    }

    static func isCustom(_ s: RadioStation) -> Bool {
        return custom.contains { $0.id == s.id }
    }

    /// Fügt einen Sender hinzu; ohne "http(s)://" wird "http://" ergänzt (z. B. "192.168.0.20:8000/radio").
    @discardableResult
    static func add(name: String, url: String) -> RadioStation? {
        var address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.lowercased().hasPrefix("http://") && !address.lowercased().hasPrefix("https://") {
            address = "http://" + address
        }
        guard URL(string: address)?.host != nil else { return nil }
        let station = RadioStation(id: UUID().uuidString, name: name, url: address, region: nil)
        custom = custom + [station]
        return station
    }

    static func remove(_ s: RadioStation) {
        custom = custom.filter { $0.id != s.id }
    }
}

extension Notification.Name {
    /// Radio: Sender, Zustand oder Titel geändert.
    static let radioChanged = Notification.Name("iPod2PhoneRadioChanged")
}

// MARK: - Wiedergabe

/// Spielt Internetradio über `AVPlayer`. Musik (Mediathek) und Radio schließen sich gegenseitig aus:
/// Radio starten pausiert die Musik, Musik starten beendet das Radio (`Player.play` → `stop()`).
final class RadioPlayer: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    static let shared = RadioPlayer()

    enum State { case stopped, connecting, playing, paused, failed }

    /// Zuletzt gewählter Sender (nil = Radio aus; dann steuern Rad und Kontrollzentrum wieder die Musik).
    private(set) var station: RadioStation?
    private(set) var state: State = .stopped
    /// Aktueller Titel aus dem Stream (ICY "StreamTitle") bzw. Lauftext/Radiotext vom Pi.
    private(set) var streamTitle: String?
    /// Fehlermeldung, wenn `state == .failed` (z. B. "Falsche PIN").
    private(set) var errorText: String?
    /// Pi-Sender: Signalstärke live (alle 3 s von der SDR-Zentrale).
    private(set) var signal: PiRadio.Signal?
    /// Pi-Sender: letzter Zustand vom Server (Zuhörer, Aufnahme).
    private(set) var info: PiRadio.Status?
    /// Der Stick am Pi ist gerade für uns auf Radio geschaltet (beim Beenden zurückgeben).
    private var holdsPiStick = false
    private var infoTimer: Timer?
    private var playToken = 0

    private var player: AVPlayer?
    private var statusObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

    /// Aufnahme: Position und Länge in Sekunden.
    var recordingPosition: (current: Double, duration: Double)? {
        guard station?.isRecording == true, let p = player, let item = p.currentItem else { return nil }
        let d = item.duration.seconds, t = p.currentTime().seconds
        return (t.isFinite ? max(0, t) : 0, d.isFinite ? max(0, d) : 0)
    }

    var isActive: Bool { return station != nil }
    var isPlaying: Bool { return state == .playing || state == .connecting }

    private override init() {
        super.init()
        setupRemoteCommands()
    }

    func play(_ s: RadioStation) {
        guard s.isPi || URL(string: s.url) != nil else { return }
        Player.shared.mp.pause()
        // Kurzwelle: Liegt die neue Frequenz dicht daneben, stellt der Server ohne Pause um – Ton so lange weiterlaufen lassen.
        let keep = s.source == RadioStation.piWelt && station?.source == RadioStation.piWelt && player != nil && state == .playing
        if !keep {
            teardown()
            info = nil
        }
        if holdsPiStick && !s.isPi {
            PiRadio.release()
            holdsPiStick = false
        }
        station = s
        streamTitle = nil
        errorText = nil
        signal = nil
        if !keep { state = .connecting }
        playToken += 1
        let token = playToken

        guard s.isPi else {
            startStream(URL(string: s.url)!)
            return
        }
        changed()
        tunePi(s, token: token, keep: keep, retries: 2)
    }

    /// Pi: erst Stick umschalten und Sender einstellen, dann den Stream abspielen.
    private func tunePi(_ s: RadioStation, token: Int, keep: Bool, retries: Int) {
        PiRadio.tune(s) { [weak self] result in
            guard let self = self else { return }
            if case .success = result { self.holdsPiStick = true }   // Stick gehört uns – auch wenn inzwischen abgebrochen
            guard self.playToken == token, self.station?.id == s.id else { return }
            switch result {
            case .success(let tuned):
                if !keep || !tuned.seamless || self.player == nil {
                    self.teardown()
                    self.state = .connecting
                    self.startStream(tuned.url)
                }
                self.startInfoPolling()
            case .failure(let f):
                if f.code == 429 && retries > 0 {
                    // Der Weltempfänger lässt nur alle 4 s umschalten: kurz warten, außer es wurde schon weitergedreht.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { [weak self] in
                        guard let self = self, self.playToken == token else { return }
                        self.tunePi(s, token: token, keep: keep, retries: retries - 1)
                    }
                    return
                }
                self.teardown()
                self.state = .failed
                self.errorText = f.message
                self.changed()
            }
        }
    }

    private func startStream(_ url: URL) {
        // Weltempfänger mit PIN: die Anmeldung (Cookie) muss auch beim Stream dabei sein.
        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        let asset = AVURLAsset(url: url, options: cookies.isEmpty ? nil : [AVURLAssetHTTPCookiesKey: cookies])
        let item = AVPlayerItem(asset: asset)
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(self, queue: .main)
        item.add(output)
        itemObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self, item === self.player?.currentItem, item.status == .failed else { return }
                self.state = .failed
                self.changed()
            }
        }
        let p = AVPlayer(playerItem: item)
        statusObservation = p.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            DispatchQueue.main.async {
                guard let self = self, p === self.player, self.state != .failed else { return }
                switch p.timeControlStatus {
                case .playing: self.state = .playing
                case .waitingToPlayAtSpecifiedRate: self.state = .connecting
                default: break
                }
                self.changed()
            }
        }
        player = p
        if station?.isRecording == true {
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item,
                                                                 queue: .main) { [weak self] _ in
                guard let self = self else { return }
                self.player?.pause()
                self.player?.seek(to: .zero)
                self.state = .paused
                self.changed()
            }
        }
        try? AVAudioSession.sharedInstance().setActive(true, options: [])
        p.play()
        changed()
    }

    /// Anhalten/Fortsetzen. Fortsetzen verbindet neu – bei Live-Radio gibt es nichts nachzuholen.
    func togglePlay() {
        guard let s = station else { return }
        if s.isRecording, let p = player, state != .failed {
            // Aufnahme: an derselben Stelle weiter.
            if isPlaying {
                p.pause()
                state = .paused
            } else {
                Player.shared.mp.pause()
                p.play()
                state = .playing
            }
            changed()
            return
        }
        if isPlaying {
            playToken += 1
            teardown()
            state = .paused
            changed()
        } else {
            play(s)
        }
    }

    /// Radio ganz beenden (z. B. weil Musik gestartet wird).
    func stop() {
        guard station != nil || player != nil else { return }
        playToken += 1
        teardown()
        if holdsPiStick {
            PiRadio.release()
            holdsPiStick = false
        }
        station = nil
        info = nil
        signal = nil
        errorText = nil
        streamTitle = nil
        state = .stopped
        changed()
    }

    /// Nächster / vorheriger Sender (⏭ / ⏮ während Radio läuft).
    func step(_ delta: Int) {
        if station?.isRecording == true {
            // Aufnahme: 15 Sekunden vor oder zurück.
            guard let pos = recordingPosition, pos.duration > 0 else { return }
            let target = max(0, min(pos.duration - 1, pos.current + Double(delta) * 15))
            player?.seek(to: CMTime(seconds: target, preferredTimescale: 600)) { [weak self] _ in
                DispatchQueue.main.async { self?.changed() }
            }
            return
        }
        let list = RadioStations.neighbours(of: station)
        guard !list.isEmpty else { return }
        let i = station.flatMap { s in list.firstIndex { $0.id == s.id } } ?? 0
        play(list[(i + delta + list.count) % list.count])
    }

    private func teardown() {
        infoTimer?.invalidate()
        infoTimer = nil
        statusObservation = nil
        itemObservation = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    /// Pi: Signal und Lauftext regelmäßig abfragen.
    private func startInfoPolling() {
        infoTimer?.invalidate()
        pollInfo()
        infoTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.pollInfo() }
    }

    private func pollInfo() {
        let token = playToken
        PiRadio.status { [weak self] info in
            guard let self = self, self.playToken == token, self.station?.isPi == true, self.state != .paused,
                  let info = info else { return }
            self.info = info
            if !info.radio {
                // Jemand anderes hat den Stick übernommen (Weboberfläche, andere Betriebsart) oder der Empfang brach ab.
                self.signal = nil
                self.errorText = info.error.isEmpty ? L("Stick wird anders genutzt") : info.error
                self.state = .failed
                self.teardown()
                self.changed()
                return
            }
            self.signal = info.signal
            // Kurzwelle/Amateurfunk: Text ist nur der Hinweis der Rauschsperre und verschwindet wieder.
            if info.text != nil || self.station?.source == RadioStation.piWelt { self.streamTitle = info.text }
            self.changed()
        }
    }

    /// Weltempfänger: Aufnahme starten oder beenden. `completion` bekommt den Text für die Einblendung.
    func toggleRecording(_ completion: @escaping (String) -> Void) {
        let start = info?.recordingSince == nil
        PiRadio.record(start) { [weak self] result in
            switch result {
            case .failure(let f):
                completion(f.message)
            case .success(let file):
                if start {
                    completion(L("Aufnahme läuft, 15 Sekunden rückwirkend"))
                } else {
                    completion(file.isEmpty ? L("Aufnahme beendet") : L("Gespeichert") + ": " + file)
                }
            }
            self?.pollInfo()
        }
    }

    private func changed() {
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .radioChanged, object: self)
    }

    // MARK: Titel aus dem Stream

    func metadataOutput(_ output: AVPlayerItemMetadataOutput,
                        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        for group in groups {
            for item in group.items {
                let isTitle = item.identifier == AVMetadataIdentifier.icyMetadataStreamTitle
                    || item.commonKey == AVMetadataKey.commonKeyTitle
                guard isTitle, let text = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !text.isEmpty else { continue }
                streamTitle = text
            }
        }
        changed()
    }

    // MARK: Kontrollzentrum / Sperrbildschirm

    private func updateNowPlayingInfo() {
        guard let s = station else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: streamTitle ?? s.name,
            MPMediaItemPropertyArtist: s.name,
            MPNowPlayingInfoPropertyIsLiveStream: !s.isRecording,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let region = s.region { info[MPMediaItemPropertyAlbumTitle] = region }
        if let pos = recordingPosition {
            info[MPMediaItemPropertyPlaybackDuration] = pos.duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = pos.current
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Tasten im Kontrollzentrum/Kopfhörer: bei aktivem Radio für das Radio, sonst für die Musik.
    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.togglePlayPauseCommand.addTarget { _ in
            if RadioPlayer.shared.isActive { RadioPlayer.shared.togglePlay() } else { Player.shared.togglePlay() }
            return .success
        }
        c.playCommand.addTarget { _ in
            let radio = RadioPlayer.shared
            if radio.isActive {
                if !radio.isPlaying { radio.togglePlay() }
            } else if !Player.shared.isPlaying {
                Player.shared.togglePlay()
            }
            return .success
        }
        c.pauseCommand.addTarget { _ in
            let radio = RadioPlayer.shared
            if radio.isActive {
                if radio.isPlaying { radio.togglePlay() }
            } else if Player.shared.isPlaying {
                Player.shared.togglePlay()
            }
            return .success
        }
        c.nextTrackCommand.addTarget { _ in
            if RadioPlayer.shared.isActive { RadioPlayer.shared.step(1) } else { Player.shared.next() }
            return .success
        }
        c.previousTrackCommand.addTarget { _ in
            if RadioPlayer.shared.isActive { RadioPlayer.shared.step(-1) } else { Player.shared.previous() }
            return .success
        }
    }
}

// MARK: - Bildschirm

/// Radio-Wiedergabe: Senderlogo, Name, laufender Titel, Status. Rad = Lautstärke, Mitte = Start/Stopp,
/// ⏮/⏭ = Sender wechseln. Dieselben Funktionen auch als Tasten zum Antippen.
final class RadioScreen: ScreenView {
    private let volume: VolumeController
    private let background = CAGradientLayer()
    private let badge = CAGradientLayer()
    private let badgeIcon = UIImageView(image: Icons.image(size: CGSize(width: 64, height: 64), stroke: 3, Icons.radio))
    private let nameLabel = UILabel()
    private let regionLabel = UILabel()
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let liveDot = CALayer()
    /// Pi-Sender: Empfang als Balken + dB.
    private let bars = SignalBarsView()
    private let signalLabel = UILabel()
    private let prevButton = ActionButton(image: Icons.image(size: CGSize(width: 30, height: 22), Icons.previous))
    private let playButton = ActionButton(image: RadioScreen.playImage)
    private let nextButton = ActionButton(image: Icons.image(size: CGSize(width: 30, height: 22), Icons.next))
    private let slider = LineSliderView()
    private let speakerLow = UIImageView(image: Icons.image(size: CGSize(width: 12, height: 12), Icons.speaker))
    private let speakerHigh = UIImageView(image: Icons.image(size: CGSize(width: 16, height: 12), Icons.speakerLoud))
    private var timer: Timer?
    /// Weltempfänger: Aufnehmen und Frequenz von Hand (oben in der Leiste).
    private let recordButton = ActionButton(image: Icons.recordImage)
    private let tuneButton = ActionButton(image: Icons.slidersImage)
    private var toolbarKey = ""
    private var knownRecordingID: Int?
    private var ticks = 0

    private static let playImage = Icons.image(size: CGSize(width: 30, height: 30), Icons.play)
    private static let stopImage = Icons.image(size: CGSize(width: 30, height: 30)) { r in
        UIBezierPath(roundedRect: r.insetBy(dx: r.width * 0.15, dy: r.height * 0.15), cornerRadius: 3)
    }

    init(volume: VolumeController) {
        self.volume = volume
        super.init(frame: .zero)
        layer.insertSublayer(background, at: 0)
        badge.startPoint = CGPoint(x: 0, y: 0)
        badge.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(badge)
        badgeIcon.contentMode = .scaleAspectFit
        badgeIcon.tintColor = .white
        nameLabel.textAlignment = .center
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.6
        regionLabel.textAlignment = .center
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        statusLabel.textAlignment = .center
        liveDot.backgroundColor = UIColor(red: 0.95, green: 0.2, blue: 0.2, alpha: 1).cgColor
        [speakerLow, speakerHigh].forEach { $0.contentMode = .scaleAspectFit }
        signalLabel.textAlignment = .left
        [badgeIcon, nameLabel, regionLabel, bars, signalLabel, titleLabel, statusLabel, prevButton, playButton,
         nextButton, slider, speakerLow, speakerHigh].forEach(addSubview)
        layer.addSublayer(liveDot)

        prevButton.handler = { RadioPlayer.shared.step(-1) }
        nextButton.handler = { RadioPlayer.shared.step(1) }
        playButton.handler = { RadioPlayer.shared.togglePlay() }
        recordButton.activeColor = UIColor(red: 0.95, green: 0.2, blue: 0.2, alpha: 1)
        recordButton.handler = { [weak self] in self?.toggleRecording() }
        tuneButton.handler = { [weak self] in
            self?.host?.push(TunerScreen(fm: RadioPlayer.shared.station?.source == RadioStation.piUKW))
        }
        slider.showsKnob = true
        slider.showsFill = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(sliderTouched(_:)))
        slider.addGestureRecognizer(pan)
        slider.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(sliderTouched(_:))))

        showsToolbar = true
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .radioChanged, object: nil)
        applyPalette()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        timer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    override var title: String { return L("Radio") }

    override func willAppear() {
        refresh()
        timer?.invalidate()
        // Lautstärketasten am iPhone mitverfolgen.
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.slider.value = CGFloat(self.volume.volume)
            // Laufzeit der Aufnahme mitzählen.
            self.ticks += 1
            let radio = RadioPlayer.shared
            if self.ticks % 3 == 0 && (radio.station?.isRecording == true || radio.info?.recordingSince != nil) { self.refresh() }
        }
    }

    override func didDisappear() {
        timer?.invalidate()
        timer = nil
    }

    override func applyPalette() {
        super.applyPalette()
        let p = ScreenPalette.current
        let a = Palette.accent
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.colors = [p.nowPlayingTop.cgColor, p.nowPlayingBottom.cgColor]
        badge.colors = [a.adjusted(0.12).cgColor, a.adjusted(-0.18).cgColor]
        CATransaction.commit()
        nameLabel.textColor = p.text
        regionLabel.textColor = p.secondaryText
        titleLabel.textColor = p.text
        statusLabel.textColor = p.secondaryText
        signalLabel.textColor = p.secondaryText
        bars.color = p.text
        [prevButton, playButton, nextButton].forEach { $0.idleColor = p.text }
        speakerLow.tintColor = p.text
        speakerHigh.tintColor = p.text
        slider.palette = p
    }

    @objc private func refresh() {
        let radio = RadioPlayer.shared
        let s = radio.station
        nameLabel.text = s?.name ?? L("Radio")
        regionLabel.text = s?.region
        titleLabel.text = radio.streamTitle
        switch radio.state {
        case .connecting: statusLabel.text = L("Verbinde…")
        case .playing: statusLabel.text = liveText
        case .paused: statusLabel.text = L("Angehalten")
        case .failed: statusLabel.text = radio.errorText ?? L("Sender nicht erreichbar")
        case .stopped: statusLabel.text = L("Kein Sender gewählt")
        }
        if let pos = radio.recordingPosition, radio.state == .playing || radio.state == .paused {
            statusLabel.text = "\(Stopwatch.short(pos.current)) / \(Stopwatch.short(pos.duration))"
        }
        liveDot.isHidden = radio.state != .playing || s?.isRecording == true
        refreshToolbar()
        if let sig = radio.signal {
            bars.bars = sig.bars
            signalLabel.text = "\(sig.label) \(PiRadio.format(sig.db)) dB"
        } else {
            signalLabel.text = nil
        }
        let showSignal = s?.isPi == true && radio.signal != nil
        bars.isHidden = !showSignal
        signalLabel.isHidden = !showSignal
        playButton.setIcon(radio.isPlaying ? RadioScreen.stopImage : RadioScreen.playImage)
        slider.value = CGFloat(volume.volume)
        setNeedsLayout()
    }

    /// "Live", bei mehreren mit Zuhörerzahl (ein Umschalten gilt für alle), beim Aufnehmen mit Laufzeit.
    private var liveText: String {
        guard let info = RadioPlayer.shared.info else { return L("Live") }
        if let since = info.recordingSince {
            return L("Aufnahme") + " " + Stopwatch.short(max(0, Date().timeIntervalSince(since)))
        }
        return info.listeners > 1 ? "\(L("Live")) · \(info.listeners) \(L("Zuhörer"))" : L("Live")
    }

    private func refreshToolbar() {
        let radio = RadioPlayer.shared
        let pi = radio.station?.isPi == true
        let info = pi ? radio.info : nil
        let canRecord = info?.canRecord == true && radio.isPlaying
        let canTune = pi && PiRadio.isWelt && radio.station?.source != RadioStation.piDAB
        recordButton.isActive = info?.recordingSince != nil
        let key = "\(canRecord)-\(canTune)"
        if key != toolbarKey {
            toolbarKey = key
            toolbar.setButtons(right: (canTune ? [tuneButton] : []) + (canRecord ? [recordButton] : []))
        }
        // Von selbst beendet (Speicher voll, umgeschaltet, 3 Stunden): Grund einmal anzeigen.
        if let i = info {
            if let known = knownRecordingID, known != i.lastRecordingID, !i.lastRecordingReason.isEmpty {
                host?.showToast(i.lastRecordingReason)
            }
            knownRecordingID = i.lastRecordingID
        }
    }

    private func toggleRecording() {
        RadioPlayer.shared.toggleRecording { [weak self] text in self?.host?.showToast(text) }
    }

    /// Mitte halten = Aufnahme starten / beenden (Weltradio).
    override func centerHeld() {
        guard RadioPlayer.shared.info?.canRecord == true, RadioPlayer.shared.isPlaying else { return }
        toggleRecording()
    }

    @objc private func sliderTouched(_ g: UIGestureRecognizer) {
        guard slider.bounds.width > 0 else { return }
        let x = g.location(in: slider).x
        volume.volume = Float(max(0, min(1, x / slider.bounds.width)))
        slider.value = CGFloat(volume.volume)
    }

    // MARK: Click Wheel

    override func wheelRotated(_ delta: Int) -> Bool {
        let before = volume.volume
        volume.change(by: delta)
        slider.value = CGFloat(volume.volume)
        return volume.volume != before
    }

    override func centerPressed() {
        RadioPlayer.shared.togglePlay()
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        let W = c.width, H = c.height
        let pad = round(W * 0.06)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.frame = bounds
        CATransaction.commit()

        // Unten: Lautstärke, darüber die Tasten.
        let rowH = max(26, round(H * 0.1))
        let rowY = c.maxY - rowH - round(H * 0.03)
        let iconH = rowH * 0.45
        speakerLow.frame = CGRect(x: pad, y: rowY + (rowH - iconH) / 2, width: iconH, height: iconH)
        speakerHigh.frame = CGRect(x: W - pad - iconH * 1.3, y: rowY + (rowH - iconH) / 2, width: iconH * 1.3, height: iconH)
        slider.frame = CGRect(x: speakerLow.frame.maxX + 10, y: rowY,
                              width: speakerHigh.frame.minX - speakerLow.frame.maxX - 20, height: rowH)
        let btn = max(36, min(round(H * 0.13), round(W * 0.2)))   // nano: ⏮/⏭ bleiben im Bild
        let btnY = rowY - btn - round(H * 0.02)
        playButton.frame = CGRect(x: round((W - btn) / 2), y: btnY, width: btn, height: btn)
        prevButton.frame = CGRect(x: playButton.frame.minX - btn * 1.6, y: btnY, width: btn, height: btn)
        nextButton.frame = CGRect(x: playButton.frame.maxX + btn * 0.6, y: btnY, width: btn, height: btn)

        // Oben: Senderlogo, Name, Region, Titel, Status.
        nameLabel.font = UIFont.systemFont(ofSize: max(16, round(H * 0.075)), weight: .bold)
        regionLabel.font = UIFont.systemFont(ofSize: max(12, round(H * 0.045)), weight: .regular)
        titleLabel.font = UIFont.systemFont(ofSize: max(13, round(H * 0.05)), weight: .medium)
        statusLabel.font = UIFont.systemFont(ofSize: max(11, round(H * 0.04)), weight: .semibold)
        let nameH = ceil(nameLabel.font.lineHeight)
        let regionH = regionLabel.text == nil ? 0 : ceil(regionLabel.font.lineHeight)
        signalLabel.font = UIFont.systemFont(ofSize: max(11, round(H * 0.04)), weight: .semibold)
        let signalH = bars.isHidden ? 0 : ceil(signalLabel.font.lineHeight) + 4
        let titleH = titleLabel.text == nil ? 0 : ceil(titleLabel.font.lineHeight * 2.1)
        let statusH = ceil(statusLabel.font.lineHeight)
        let gap = round(H * 0.02)
        let room = btnY - c.minY - gap
        let side = max(40, min(round(W * 0.42), room - nameH - regionH - signalH - titleH - statusH - gap * 4))
        let total = side + gap + nameH + regionH + signalH + gap + titleH + gap + statusH
        var y = c.minY + max(gap, round((room - total) / 2))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        badge.frame = CGRect(x: round((W - side) / 2), y: y, width: side, height: side)
        badge.cornerRadius = round(side * 0.22)
        CATransaction.commit()
        badgeIcon.frame = badge.frame.insetBy(dx: side * 0.2, dy: side * 0.2)
        y += side + gap
        nameLabel.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: nameH); y += nameH
        regionLabel.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: regionH); y += regionH
        if signalH > 0 {
            // Balken + "SNR 13 dB" mittig in einer Zeile.
            let bh = round(signalLabel.font.lineHeight * 0.8), bw = round(bh * 1.4)
            let lw = ceil(signalLabel.sizeThatFits(CGSize(width: W, height: signalH)).width)
            let x0 = round((W - bw - 6 - lw) / 2)
            bars.frame = CGRect(x: x0, y: y + 4 + round((signalH - 4 - bh) / 2), width: bw, height: bh)
            signalLabel.frame = CGRect(x: x0 + bw + 6, y: y + 4, width: lw, height: signalH - 4)
            y += signalH
        }
        y += gap
        titleLabel.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: titleH); y += titleH + gap
        let statusW = min(W - 2 * pad, ceil(statusLabel.sizeThatFits(CGSize(width: W, height: statusH)).width))
        let dot: CGFloat = liveDot.isHidden ? 0 : 8
        let sx = round((W - statusW - dot - (dot > 0 ? 6 : 0)) / 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        liveDot.frame = CGRect(x: sx, y: y + (statusH - 8) / 2, width: 8, height: 8)
        liveDot.cornerRadius = 4
        CATransaction.commit()
        statusLabel.frame = CGRect(x: sx + dot + (dot > 0 ? 6 : 0), y: y, width: statusW, height: statusH)
    }
}

// MARK: - Menü

extension Menus {
    /// Radio: Internetradio, DAB+ und UKW (über den Raspberry Pi), Einstellungen des Pi.
    /// Antwortet der Pi nicht (unterwegs), ist alles ausgegraut, was ihn braucht. „Raspberry Pi“ bleibt wählbar,
    /// sonst käme man bei einem ausgeschalteten Pi nicht mehr auf den anderen.
    static func radio() -> MenuScreen {
        func atHome(_ address: String, _ item: MenuItem) -> MenuItem {
            return PiRadio.isReachable(address) ? item
                : item.withSubtitle(L("Nicht erreichbar, geht nur im Heimnetz")).asDisabled()
        }
        weak var weakScreen: MenuScreen?
        var checking = false
        /// Prüft alle 5 s, solange das Menü zu sehen ist.
        func check() {
            checking = true
            let addresses: Set<String> = [PiRadio.weltAddress, PiRadio.address]
            let before = addresses.map { PiRadio.isReachable($0) }
            PiRadio.probe(addresses) {
                guard let screen = weakScreen, screen.window != nil else {
                    checking = false
                    return
                }
                if addresses.map({ PiRadio.isReachable($0) }) != before { screen.reload() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    if weakScreen?.window != nil { check() } else { checking = false }
                }
            }
        }
        let screen = MenuScreen(title: L("Radio")) {
            var items: [MenuItem] = []
            if let current = RadioPlayer.shared.station {
                items.append(MenuItem(L("Wird gespielt"))
                    .withSubtitle(current.name)
                    .withIcon(Icons.settingsIcon(Icons.speakerLoud))
                    .onSelect { $0.showRadio() })
            }
            items += [
                MenuItem(L("Internetradio"))
                    .withSubtitle(L("Über das Internet, überall"))
                    .withIcon(Icons.settingsIcon(Icons.globe))
                    .onSelect { $0.push(internetRadio()) },
                atHome(PiRadio.weltAddress, MenuItem("Weltradio")
                    .withSubtitle(L("DAB+, UKW, Kurzwelle, Amateurfunk, Aufnahmen"))
                    .withIcon(Icons.settingsIcon(Icons.globe))
                    .withDetail { PiRadio.isWelt ? "✓" : nil }
                    .onSelect { $0.push(weltRadio()) }),
                atHome(PiRadio.address, MenuItem("DAB+")
                    .withSubtitle(L("Digitalradio über den") + " " + PiRadio.hostName)
                    .withIcon(Icons.settingsIcon(Icons.radio))
                    .onSelect { $0.push(dabRadio()) }),
                atHome(PiRadio.address, MenuItem(L("UKW"))
                    .withSubtitle(L("FM über den") + " " + PiRadio.hostName)
                    .withIcon(Icons.settingsIcon(Icons.radio))
                    .onSelect { $0.push(fmRadio()) }),
                MenuItem("Raspberry Pi")
                    .withSubtitle(L("Pi wählen, Adresse, PIN"))
                    .withIcon(Icons.settingsIcon(Icons.sliders))
                    .withDetail { PiRadio.hostName }
                    .onSelect { $0.push(piSettings()) }
            ]
            return items
        }
        weakScreen = screen
        screen.reloadsOnAppear = true
        screen.onAppear = { if !checking { check() } }
        return screen
    }

    /// Internetsender. Antippen/Mitte = Sender spielen, Mitte halten (eigene Sender) = Löschen.
    static func internetRadio() -> MenuScreen {
        let screen = MenuScreen(title: L("Internetradio")) {
            var items: [MenuItem] = []
            items += RadioStations.all.map { (s: RadioStation) -> MenuItem in
                var item = MenuItem(s.name)
                    .withSubtitle(s.region ?? (RadioStations.isCustom(s) ? L("Eigener Sender") : nil))
                    .withIcon(Icons.settingsIcon(Icons.radio))
                    .withDetail {
                        guard RadioPlayer.shared.station?.id == s.id else { return nil }
                        return RadioPlayer.shared.isPlaying ? L("Läuft") : L("Angehalten")
                    }
                    .onSelect { host in
                        if RadioPlayer.shared.station?.id != s.id || !RadioPlayer.shared.isPlaying {
                            RadioPlayer.shared.play(s)
                        }
                        host.showRadio()
                    }
                if RadioStations.isCustom(s) {
                    item = item.onHold { $0.push(stationOptions(s)) }
                }
                return item
            }
            items.append(MenuItem(L("Sender hinzufügen…"))
                .withIcon(Icons.settingsIcon(Icons.plus))
                .withAccessory(.none)
                .onSelect { host in
                    host.askForStation { name, url in
                        if RadioStations.add(name: name, url: url) != nil {
                            (host.topScreen as? MenuScreen)?.reload()
                            host.showToast(L("Hinzugefügt"))
                        } else {
                            host.showToast(L("Ungültige Adresse"))
                        }
                    }
                })
            return items
        }
        screen.reloadsOnAppear = true
        return screen
    }

    private static func stationOptions(_ s: RadioStation) -> MenuScreen {
        return MenuScreen(title: s.name) {
            [
                MenuItem(L("Abspielen")).withAccessory(.none).onSelect { host in
                    RadioPlayer.shared.play(s)
                    host.pop()
                    host.showRadio()
                },
                MenuItem(L("Sender löschen")).withAccessory(.none).onSelect { host in
                    if RadioPlayer.shared.station?.id == s.id { RadioPlayer.shared.stop() }
                    RadioStations.remove(s)
                    host.pop()
                    host.showToast(L("Gelöscht"))
                }
            ]
        }
    }
}

extension IPodViewController {
    /// Name + Stream-Adresse für einen eigenen Sender abfragen.
    func askForStation(completion: @escaping (String, String) -> Void) {
        let alert = UIAlertController(title: L("Sender hinzufügen"),
                                      message: L("Adresse eines MP3/AAC-Streams, z. B. vom eigenen Raspberry Pi."),
                                      preferredStyle: .alert)
        alert.addTextField { f in
            f.placeholder = L("Name")
            f.autocapitalizationType = .words
        }
        alert.addTextField { f in
            f.placeholder = "http://…"
            f.keyboardType = .URL
            f.autocapitalizationType = .none
            f.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: L("Abbrechen"), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: L("Hinzufügen"), style: .default, handler: { [weak alert] _ in
            let name = (alert?.textFields?[0].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let url = (alert?.textFields?[1].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty else { return }
            completion(name.isEmpty ? url : name, url)
        }))
        present(alert, animated: true, completion: nil)
    }
}
