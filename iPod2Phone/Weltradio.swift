import UIKit

// MARK: - Weltradio (Server „Weltempfänger“, Port 8120)

/// Zusätze des Weltempfängers gegenüber der SDR-Zentrale: Kurzwelle & AM, Amateurfunk, Frequenz von Hand mit Spektrum,
/// Aufnahmen, PIN oder Passwort. Server und Webseite: `server/weltempfaenger/`.
extension PiRadio {
    // MARK: Sender aus einer Frequenz

    /// "6070 kHz" unter 30 MHz, sonst "145,5 MHz".
    static func freqText(_ mhz: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: Language.effective == .en ? "en_US" : "de_DE")
        f.usesGroupingSeparator = false
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = mhz < 30 ? 2 : 4
        let value = mhz < 30 ? mhz * 1000 : mhz
        return (f.string(from: NSNumber(value: value)) ?? "\(value)") + (mhz < 30 ? " kHz" : " MHz")
    }

    static func modeName(_ mode: String) -> String {
        return mode == "nfm" ? "FM" : mode.uppercased()
    }

    static func weltStation(mhz: Double, mode: String, name: String? = nil, group: String? = nil) -> RadioStation {
        let freq = freqText(mhz)
        let band = (group ?? bandName(mhz)).replacingOccurrences(of: "Amateurfunk ", with: "")
        var title = (name ?? "").trimmingCharacters(in: .whitespaces)
        // Ohne eigenen Namen (nur Frequenz oder „Bandmitte“) zählt die Frequenz.
        if title.isEmpty || title == "Bandmitte" || title.hasSuffix(" kHz") || title.hasSuffix(" MHz") { title = freq }
        let parts = [band, title == freq ? "" : freq, modeName(mode)].filter { !$0.isEmpty }
        return RadioStation(id: String(format: "pi-welt-%.5f-", mhz) + mode, name: title, url: "",
                            region: parts.joined(separator: " · "), source: RadioStation.piWelt, kanal: nil, sid: nil,
                            mhz: mhz, dabName: nil, mode: mode)
    }

    static func fmStation(mhz: Double) -> RadioStation {
        if let known = lastStations?.fm.first(where: { abs(($0.station.mhz ?? 0) - mhz) < 0.03 }) { return known.station }
        let freq = "\(format(mhz)) MHz"
        return RadioStation(id: String(format: "pi-fm-%.2f", mhz), name: "UKW \(freq)", url: "", region: "UKW \(freq)",
                            source: RadioStation.piUKW, kanal: nil, sid: nil, mhz: mhz, dabName: nil)
    }

    private static let bands: [(name: String, from: Double, to: Double)] = [
        ("Langwelle", 0.148, 0.284), ("Mittelwelle", 0.526, 1.607), ("160 m", 1.81, 2.0), ("80 m", 3.5, 3.8),
        ("75-m-Band", 3.9, 4.0), ("60-m-Band", 4.75, 5.06), ("60 m", 5.351, 5.367), ("49-m-Band", 5.9, 6.2),
        ("40 m", 7.0, 7.2), ("41-m-Band", 7.2, 7.45), ("31-m-Band", 9.4, 9.9), ("30 m", 10.1, 10.15),
        ("25-m-Band", 11.6, 12.1), ("22-m-Band", 13.57, 13.87), ("20 m", 14.0, 14.35), ("19-m-Band", 15.1, 15.83),
        ("16-m-Band", 17.48, 17.9), ("17 m", 18.068, 18.168), ("15-m-Band", 18.9, 19.02), ("15 m", 21.0, 21.45),
        ("13-m-Band", 21.45, 21.85), ("12 m", 24.89, 24.99), ("11-m-Band", 25.67, 26.1), ("10 m", 28.0, 29.7),
        ("6 m", 50.0, 52.0), ("2 m", 144.0, 146.0), ("70 cm", 430.0, 440.0), ("23 cm", 1240.0, 1300.0)
    ]

    static func bandName(_ mhz: Double) -> String {
        return bands.first { mhz >= $0.from && mhz <= $0.to }?.name ?? ""
    }

    // MARK: Spektrum

    struct Spectrum {
        /// Mitte und Breite in MHz.
        let center: Double
        let width: Double
        let db: [Double]
    }

    static func spectrum(_ completion: @escaping (Spectrum?) -> Void) {
        request("GET", "/api/spektrum", body: nil, auth: false) { r in
            guard case .success(let j) = r, let raw = j["db"] as? [Any], raw.count > 2,
                  let center = (j["mitte"] as? NSNumber)?.doubleValue,
                  let width = (j["breite"] as? NSNumber)?.doubleValue, width > 0 else { return completion(nil) }
            completion(Spectrum(center: center, width: width, db: raw.map { ($0 as? NSNumber)?.doubleValue ?? 0 }))
        }
    }

    // MARK: Aufnahmen

    struct Recording {
        let file: String
        let bytes: Int
        let date: Date

        var name: String { return file.hasSuffix(".mp3") ? String(file.dropLast(4)) : file }
    }

    private static var recordingCache: [String: [Recording]] = [:]
    static var recordings: [Recording]? { return recordingCache[address] }

    /// Aufnahme auf dem Server starten oder beenden. Beim Beenden kommt der Dateiname zurück (leer = nichts gespeichert).
    static func record(_ on: Bool, completion: @escaping (Result<String, Failure>) -> Void) {
        request("POST", "/api/aufnahme", body: ["an": on], auth: true) { r in
            switch r {
            case .success(let j): completion(.success(j["datei"] as? String ?? ""))
            case .failure(let f): completion(.failure(f))
            }
        }
    }

    static func loadRecordings(_ completion: @escaping (Failure?) -> Void) {
        let forAddress = address
        request("GET", "/api/aufnahmen", body: nil, auth: true) { r in
            switch r {
            case .failure(let f):
                completion(f)
            case .success(let j):
                recordingCache[forAddress] = ((j["aufnahmen"] as? [[String: Any]]) ?? []).compactMap { d -> Recording? in
                    guard let file = d["datei"] as? String, !file.contains("/"), !file.hasPrefix(".") else { return nil }
                    return Recording(file: file, bytes: (d["bytes"] as? NSNumber)?.intValue ?? 0,
                                     date: Date(timeIntervalSince1970: (d["zeit"] as? NSNumber)?.doubleValue ?? 0))
                }
                completion(nil)
            }
        }
    }

    static func deleteRecording(_ rec: Recording, completion: @escaping (Failure?) -> Void) {
        let forAddress = address
        request("POST", "/api/aufnahmen/loeschen", body: ["datei": rec.file], auth: true) { r in
            if case .failure(let f) = r { return completion(f) }
            recordingCache[forAddress]?.removeAll { $0.file == rec.file }
            if let url = localURL(rec) { try? FileManager.default.removeItem(at: url) }
            completion(nil)
        }
    }

    private static var downloadFolder: URL? {
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Weltradio", isDirectory: true)
    }

    private static func localURL(_ rec: Recording) -> URL? {
        return downloadFolder?.appendingPathComponent(rec.file)
    }

    static func clearDownloads() {
        if RadioPlayer.shared.station?.isRecording == true { RadioPlayer.shared.stop() }
        if let folder = downloadFolder { try? FileManager.default.removeItem(at: folder) }
    }

    /// Lädt die Aufnahme aufs iPhone (AVPlayer braucht Teilabrufe, die der kleine Server nicht kann) – einmal, dann aus dem Cache.
    static func download(_ rec: Recording, completion: @escaping (Result<URL, Failure>) -> Void) {
        func done(_ r: Result<URL, Failure>) { DispatchQueue.main.async { completion(r) } }
        guard let base = baseURL, let folder = downloadFolder, let target = localURL(rec),
              let name = rec.file.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: base.absoluteString + "/aufnahmen/" + name) else {
            return done(.failure(Failure(message: L("Pi-Adresse ungültig"))))
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: target.path))?[.size] as? NSNumber
        if let size = size, size.intValue == rec.bytes { return done(.success(target)) }
        session.downloadTask(with: url) { temp, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let temp = temp, code == 200 else {
                let text = code == 401 ? L("Bitte bei Weltradio anmelden") : L("Aufnahme konnte nicht geladen werden")
                return done(.failure(Failure(message: text, code: code)))
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: temp, to: target)
                done(.success(target))
            } catch {
                done(.failure(Failure(message: L("Aufnahme konnte nicht geladen werden"))))
            }
        }.resume()
    }

    // MARK: Anmelden

    /// Mit der gespeicherten PIN bzw. dem Passwort anmelden.
    static func login(_ completion: @escaping (Failure?) -> Void) {
        request("POST", "/api/login", body: ["pin": pin ?? ""], auth: false) { r in
            if case .failure(let f) = r { return completion(f) }
            completion(nil)
        }
    }
}

extension Stopwatch {
    /// "1:23" bzw. "1:02:03".
    static func short(_ t: TimeInterval) -> String {
        let s = Int(max(0, t.isFinite ? t : 0))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Menüs

extension Menus {
    /// Weltradio: DAB+, UKW, Kurzwelle, Amateurfunk, Frequenz von Hand, Aufnahmen. Wählt den Server als aktuellen Pi.
    static func weltRadio() -> MenuScreen {
        PiRadio.address = PiRadio.weltAddress
        var status: PiRadio.Status?
        var failed = false
        weak var weakScreen: MenuScreen?
        func refresh() {
            PiRadio.loadStations { _ in
                PiRadio.status { s in
                    status = s
                    failed = s == nil
                    weakScreen?.reload()
                }
            }
        }
        let screen = MenuScreen(title: "Weltradio") { () -> [MenuItem] in
            var items: [MenuItem] = []
            if failed {
                items.append(MenuItem(L("Raspberry Pi nicht erreichbar")).asDisabled())
            } else if let s = status {
                if s.locked {
                    items.append(MenuItem(L("Anmelden…"))
                        .withSubtitle(L("Mit PIN oder Passwort geschützt"))
                        .withIcon(Icons.settingsIcon(Icons.lock))
                        .withAccessory(.none)
                        .onSelect { host in host.askForWeltLogin { refresh() } })
                } else if let since = s.recordingSince {
                    items.append(MenuItem(L("Aufnahme beenden"))
                        .withSubtitle(L("Aufnahme läuft") + " · " + Stopwatch.short(Date().timeIntervalSince(since)))
                        .withIcon(Icons.recordImage)
                        .withAccessory(.none)
                        .onSelect { host in
                            PiRadio.record(false) { r in
                                switch r {
                                case .success(let file):
                                    host.showToast(file.isEmpty ? L("Aufnahme beendet") : L("Gespeichert") + ": " + file)
                                case .failure(let f):
                                    host.showToast(f.message)
                                }
                                refresh()
                            }
                        })
                } else if !s.stick {
                    items.append(MenuItem(L("Kein Empfänger angeschlossen")).asDisabled())
                } else if !s.radio && !s.otherMode.isEmpty {
                    items.append(MenuItem(L("Stick belegt") + " (" + s.otherMode + ")").asDisabled())
                }
            }
            items += [
                MenuItem("DAB+")
                    .withSubtitle(L("Digitalradio"))
                    .withIcon(Icons.settingsIcon(Icons.radio))
                    .onSelect { $0.push(dabRadio()) },
                MenuItem(L("UKW"))
                    .withSubtitle(L("Senderliste und Frequenz von Hand"))
                    .withIcon(Icons.settingsIcon(Icons.radio))
                    .onSelect { $0.push(fmRadio()) },
                MenuItem(L("Kurzwelle & AM"))
                    .withSubtitle(L("Lang-, Mittel- und Kurzwelle"))
                    .withIcon(Icons.settingsIcon(Icons.globe))
                    .onSelect { $0.push(weltBand(art: "rundfunk")) },
                MenuItem(L("Amateurfunk"))
                    .withSubtitle(L("160 m bis 23 cm, Sprechfunk und Morsen"))
                    .withIcon(Icons.settingsIcon(Icons.antenna))
                    .onSelect { $0.push(weltBand(art: "funk")) },
                MenuItem(L("Frequenz von Hand"))
                    .withSubtitle(L("150 kHz bis 30 MHz, mit Spektrum"))
                    .withIcon(Icons.settingsIcon(Icons.sliders))
                    .onSelect { $0.push(TunerScreen(fm: false)) },
                MenuItem(L("Aufnahmen"))
                    .withIcon(Icons.recordImage)
                    .withDetail { PiRadio.recordings.map { "\($0.count)" } }
                    .onSelect { $0.push(weltRecordings()) },
                MenuItem(L("Webseite öffnen"))
                    .withSubtitle(PiRadio.address.replacingOccurrences(of: "http://", with: ""))
                    .withIcon(Icons.settingsIcon(Icons.globe))
                    .withAccessory(.none)
                    .onSelect { _ in
                        if let url = PiRadio.baseURL { UIApplication.shared.open(url, options: [:], completionHandler: nil) }
                    }
            ]
            return items
        }
        weakScreen = screen
        screen.reloadsOnAppear = true
        screen.onAppear = { refresh() }
        return screen
    }

    /// Kurzwelle & AM (`rundfunk`) bzw. Amateurfunk (`funk`), nach Bändern in der Reihenfolge des Servers.
    static func weltBand(art: String) -> MenuScreen {
        let broadcast = art == "rundfunk"
        let screen = MenuScreen(title: broadcast ? L("Kurzwelle & AM") : L("Amateurfunk")) { () -> [MenuItem] in
            var items: [MenuItem] = broadcast ? [scanItem(band: "welt")] : []
            items.append(MenuItem(L("Frequenz von Hand"))
                .withSubtitle(L("Mit Spektrum"))
                .withIcon(Icons.settingsIcon(Icons.sliders))
                .asPinned()
                .onSelect { $0.push(TunerScreen(fm: false)) })
            guard let list = PiRadio.lastStations else {
                items.append(loadingItem())
                return items
            }
            let entries = list.welt.filter { $0.art == art }
            if entries.isEmpty {
                items.append(MenuItem(L("Dieser Server kann keine Kurzwelle")).asDisabled())
            }
            for e in entries {
                items.append(piItem(e.station, signal: e.signal, icon: broadcast ? Icons.radio : Icons.antenna))
            }
            return items
        }
        screen.reloadsOnAppear = true
        PiRadio.loadStations { [weak screen] _ in screen?.reload() }
        return screen
    }

    /// Aufnahmen auf dem Server: auswählen = laden und abspielen, halten = teilen oder löschen.
    static func weltRecordings() -> MenuScreen {
        var failure: String?
        let df = DateFormatter()
        df.locale = Language.effective.locale
        df.dateStyle = .medium
        df.timeStyle = .short
        let screen = MenuScreen(title: L("Aufnahmen")) { () -> [MenuItem] in
            if let f = failure { return [MenuItem(f).asDisabled()] }
            guard let list = PiRadio.recordings else { return [MenuItem(L("Aufnahmen werden geladen…")).asDisabled()] }
            if list.isEmpty { return [MenuItem(L("Noch keine Aufnahmen")).asDisabled()] }
            return list.map { (rec: PiRadio.Recording) -> MenuItem in
                MenuItem(rec.name)
                    .withSubtitle(df.string(from: rec.date) + " · " + PiRadio.format(Double(rec.bytes) / 1_000_000) + " MB")
                    .withIcon(Icons.settingsIcon(Icons.play))
                    .withAccessory(.none)
                    .onSelect { host in host.playRecording(rec) }
                    .onHold { host in host.push(recordingOptions(rec)) }
            }
        }
        screen.reloadsOnAppear = true
        screen.onAppear = { [weak screen] in
            PiRadio.loadRecordings { f in
                failure = PiRadio.recordings == nil ? f?.message : nil
                screen?.reload()
            }
        }
        return screen
    }

    private static func recordingOptions(_ rec: PiRadio.Recording) -> MenuScreen {
        return MenuScreen(title: rec.name) { () -> [MenuItem] in
            [
                MenuItem(L("Abspielen")).withAccessory(.none).onSelect { host in host.playRecording(rec) },
                MenuItem(L("Teilen oder sichern…")).withAccessory(.none).onSelect { host in host.shareRecording(rec) },
                MenuItem(L("Aufnahme löschen")).withAccessory(.none).onSelect { host in host.deleteRecording(rec) }
            ]
        }
    }
}

extension IPodViewController {
    func playRecording(_ rec: PiRadio.Recording) {
        showToast(L("Aufnahme wird geladen…"))
        let before = topScreen
        PiRadio.download(rec) { [weak self] r in
            guard let self = self else { return }
            switch r {
            case .failure(let f):
                self.showToast(f.message)
            case .success(let url):
                // Inzwischen woanders hingegangen: nicht mehr dazwischenfunken.
                guard self.topScreen === before else { return }
                RadioPlayer.shared.play(RadioStation(id: "aufnahme-" + rec.file, name: rec.name, url: url.absoluteString,
                                                     region: L("Aufnahme"), source: RadioStation.recording))
                self.showRadio()
            }
        }
    }

    func shareRecording(_ rec: PiRadio.Recording) {
        showToast(L("Aufnahme wird geladen…"))
        PiRadio.download(rec) { [weak self] r in
            switch r {
            case .failure(let f):
                self?.showToast(f.message)
            case .success(let url):
                self?.present(UIActivityViewController(activityItems: [url], applicationActivities: nil),
                              animated: true, completion: nil)
            }
        }
    }

    /// Löscht auf dem Server, deshalb vorher nachfragen.
    func deleteRecording(_ rec: PiRadio.Recording) {
        let alert = UIAlertController(title: L("Aufnahme löschen?"), message: rec.name, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Abbrechen"), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: L("Löschen"), style: .destructive, handler: { [weak self] _ in
            if RadioPlayer.shared.station?.id == "aufnahme-" + rec.file { RadioPlayer.shared.stop() }
            PiRadio.deleteRecording(rec) { failure in
                guard let self = self else { return }
                if let f = failure {
                    self.showToast(f.message)
                } else {
                    self.pop()
                    self.showToast(L("Gelöscht"))
                }
            }
        }))
        present(alert, animated: true, completion: nil)
    }

    /// PIN (4 oder 6 Ziffern) oder Passwort des Weltempfängers abfragen, speichern und anmelden.
    func askForWeltLogin(completion: @escaping () -> Void) {
        let alert = UIAlertController(title: L("Weltradio anmelden"), message: L("PIN oder Passwort wie auf der Webseite."),
                                      preferredStyle: .alert)
        alert.addTextField { f in
            f.isSecureTextEntry = true
            f.placeholder = L("PIN oder Passwort")
            f.autocapitalizationType = .none
            f.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: L("Abbrechen"), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: L("Anmelden"), style: .default, handler: { [weak self, weak alert] _ in
            let word = alert?.textFields?.first?.text ?? ""
            guard !word.isEmpty else { return }
            PiRadio.pin = word
            PiRadio.login { failure in
                self?.showToast(failure?.message ?? L("Angemeldet"))
                completion()
            }
        }))
        present(alert, animated: true, completion: nil)
    }
}

// MARK: - Frequenz von Hand

/// Drehen = Frequenz, Mitte = Schrittweite, Mitte halten = eintippen; alles auch als Tasten zum Antippen.
/// Kurzwelle/Amateurfunk zeigt dazu das Spektrum: Antippen einer Spitze stellt sie ein.
final class TunerScreen: ScreenView {
    private let fm: Bool
    /// Frequenz in Hz (ganzzahlig, damit sich beim Drehen keine Rundungsfehler sammeln).
    private var hz: Int
    private var mode: String
    private var step: Int

    private static let modes = ["am", "usb", "lsb", "cw", "nfm"]
    /// Was der Weltempfänger einstellen kann (Rundfunk, Kurzwelle, Amateurfunk).
    private static let weltRanges: [ClosedRange<Int>] = [148_000...30_000_000, 50_000_000...52_000_000,
                                                         144_000_000...146_000_000, 430_000_000...440_000_000,
                                                         1_240_000_000...1_300_000_000]
    private static let fmRanges: [ClosedRange<Int>] = [87_500_000...108_000_000]
    private var ranges: [ClosedRange<Int>] { return fm ? TunerScreen.fmRanges : TunerScreen.weltRanges }
    private var steps: [Int] { return fm ? [100_000, 1_000_000] : [100, 1_000, 5_000, 9_000, 12_500, 100_000, 1_000_000] }

    private let background = CAGradientLayer()
    private let freqLabel = UILabel()
    private let infoLabel = UILabel()
    private let statusLabel = UILabel()
    private let bars = SignalBarsView()
    private let spectrumView = SpectrumView()
    private let hintLabel = UILabel()
    private var buttons: [PillButton] = []
    private let modeButton = PillButton()
    private let stepButton = PillButton()
    private var tuneWork: DispatchWorkItem?
    private var spectrumTimer: Timer?
    private var spectrumBusy = false
    private let recordButton = ActionButton(image: Icons.recordImage)
    private var showsRecord = false

    init(fm: Bool) {
        self.fm = fm
        let d = UserDefaults.standard
        let current = RadioPlayer.shared.station
        // Mit dem laufenden Sender anfangen, sonst mit der zuletzt eingestellten Frequenz.
        var startHz = fm ? 100_000_000 : 6_070_000
        var startMode = fm ? "fm" : "am"
        if let stored = d.object(forKey: fm ? "tunerFM" : "tunerWelt") as? Int { startHz = stored }
        if !fm, let stored = d.string(forKey: "tunerMode") { startMode = stored }
        if let c = current, c.source == (fm ? RadioStation.piUKW : RadioStation.piWelt), let mhz = c.mhz {
            startHz = Int((mhz * 1_000_000).rounded())
            if !fm { startMode = c.mode ?? "am" }
        }
        hz = startHz
        mode = startMode
        step = fm ? 100_000 : TunerScreen.defaultStep(hz: startHz, mode: startMode)
        super.init(frame: .zero)
        layer.insertSublayer(background, at: 0)
        [freqLabel, infoLabel, statusLabel, hintLabel].forEach {
            $0.textAlignment = .center
            $0.adjustsFontSizeToFitWidth = true
            $0.minimumScaleFactor = 0.5
        }
        statusLabel.textAlignment = .left
        freqLabel.isUserInteractionEnabled = true
        freqLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(enterFrequency)))
        hintLabel.text = Settings.deviceModel == .nano
            ? (fm ? L("Frequenz antippen zum Eintippen") : L("Tippe auf eine Spitze, um sie zu hören"))
            : L("Rad: Frequenz · Mitte: Schritt · Halten: eintippen")

        let minus = PillButton(), plus = PillButton(), type = PillButton()
        minus.setTitle("−", for: .normal)
        plus.setTitle("+", for: .normal)
        type.setTitle("123", for: .normal)
        minus.handler = { [weak self] in _ = self?.turn(-1) }
        plus.handler = { [weak self] in _ = self?.turn(1) }
        type.handler = { [weak self] in self?.enterFrequency() }
        modeButton.handler = { [weak self] in self?.nextMode() }
        stepButton.handler = { [weak self] in self?.nextStep() }
        buttons = fm ? [minus, stepButton, type, plus] : [minus, modeButton, stepButton, type, plus]
        recordButton.activeColor = UIColor(red: 0.95, green: 0.2, blue: 0.2, alpha: 1)
        recordButton.handler = { [weak self] in
            RadioPlayer.shared.toggleRecording { text in self?.host?.showToast(text) }
        }
        spectrumView.isHidden = fm
        spectrumView.onTap = { [weak self] mhz in self?.tapped(mhz) }
        [freqLabel, infoLabel, statusLabel, bars, spectrumView, hintLabel].forEach(addSubview)
        buttons.forEach(addSubview)
        showsToolbar = true
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .radioChanged, object: nil)
        applyPalette()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        spectrumTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    override var title: String { return fm ? L("UKW") : L("Frequenz") }

    override func willAppear() {
        refresh()
        guard !fm else { return }
        spectrumTimer?.invalidate()
        spectrumTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in self?.loadSpectrum() }
    }

    override func didDisappear() {
        spectrumTimer?.invalidate()
        spectrumTimer = nil
    }

    override func applyPalette() {
        super.applyPalette()
        let p = ScreenPalette.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.colors = [p.nowPlayingTop.cgColor, p.nowPlayingBottom.cgColor]
        CATransaction.commit()
        freqLabel.textColor = p.text
        infoLabel.textColor = p.secondaryText
        statusLabel.textColor = p.secondaryText
        hintLabel.textColor = p.secondaryText
        bars.color = p.text
        spectrumView.applyPalette(p)
        buttons.forEach { $0.applyPalette(p) }
    }

    // MARK: Einstellen

    /// Übliches Raster: Mittelwelle 9 kHz, Kurzwelle 5 kHz, Sprechfunk 1 kHz, Morsen 100 Hz, FM-Funk 12,5 kHz.
    private static func defaultStep(hz: Int, mode: String) -> Int {
        switch mode {
        case "am": return hz < 1_700_000 ? 9_000 : 5_000
        case "nfm": return 12_500
        case "cw": return 100
        default: return 1_000
        }
    }

    private var mhz: Double { return Double(hz) / 1_000_000 }

    /// Einen Schritt weiter, eingerastet auf das Raster; am Ende eines Bereichs geht es im nächsten weiter.
    private func turn(_ delta: Int) -> Bool {
        guard delta != 0 else { return false }
        let base = delta > 0 ? hz / step : (hz + step - 1) / step
        let target = (base + delta) * step
        var new = target
        if !ranges.contains(where: { $0.contains(target) }) {
            if delta > 0 {
                new = ranges.first { $0.lowerBound > hz }?.lowerBound ?? ranges[ranges.count - 1].upperBound
                if let r = ranges.first(where: { $0.contains(hz) }), hz < r.upperBound { new = r.upperBound }
            } else {
                new = ranges.last { $0.upperBound < hz }?.upperBound ?? ranges[0].lowerBound
                if let r = ranges.first(where: { $0.contains(hz) }), hz > r.lowerBound { new = r.lowerBound }
            }
        }
        guard new != hz else { return false }
        change(to: new, delay: 0.6)
        return true
    }

    private func change(to new: Int, delay: TimeInterval) {
        hz = new
        refresh()
        tuneWork?.cancel()
        // Mehrere Schritte zu einem Umschalten zusammenfassen.
        let work = DispatchWorkItem { [weak self] in self?.tune() }
        tuneWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func tune() {
        let d = UserDefaults.standard
        let s: RadioStation
        if fm {
            d.set(hz, forKey: "tunerFM")
            s = PiRadio.fmStation(mhz: (mhz * 10).rounded() / 10)
        } else {
            d.set(hz, forKey: "tunerWelt")
            d.set(mode, forKey: "tunerMode")
            s = PiRadio.weltStation(mhz: mhz, mode: mode)
        }
        let radio = RadioPlayer.shared
        guard radio.station?.id != s.id || !radio.isPlaying else { return }
        radio.play(s)
    }

    private func tapped(_ mhz: Double) {
        Feedback.press()
        // Rundfunk rastet auf 5 kHz bzw. 9 kHz ein, Sprechfunk und Morsen auf 100 Hz.
        let grid = mode == "am" || mode == "nfm" ? TunerScreen.defaultStep(hz: hz, mode: mode) : 100
        let new = Int((mhz * 1_000_000 / Double(grid)).rounded()) * grid
        guard ranges.contains(where: { $0.contains(new) }) else { return }
        change(to: new, delay: 0)
    }

    private func nextMode() {
        let i = TunerScreen.modes.firstIndex(of: mode) ?? 0
        mode = TunerScreen.modes[(i + 1) % TunerScreen.modes.count]
        step = TunerScreen.defaultStep(hz: hz, mode: mode)
        change(to: hz, delay: 0.6)
    }

    private func nextStep() {
        let i = steps.firstIndex(of: step) ?? 0
        step = steps[(i + 1) % steps.count]
        refresh()
    }

    @objc private func enterFrequency() {
        host?.askForFrequency(fm: fm) { [weak self] value in
            guard let self = self else { return }
            // UKW in MHz (auch kHz getippt), sonst in kHz.
            var new = Int((value * (self.fm ? 1_000_000 : 1_000)).rounded())
            if self.fm && value >= 87_500 && value <= 108_000 { new = Int((value * 1_000).rounded()) }
            guard self.ranges.contains(where: { $0.contains(new) }) else {
                self.host?.showToast(self.fm ? L("87,5 bis 108 MHz")
                                             : L("Geht von 148 kHz bis 30 MHz und in den Amateurfunkbändern 6 m, 2 m, 70 cm und 23 cm"))
                return
            }
            self.change(to: new, delay: 0)
        }
    }

    // MARK: Click Wheel

    override func wheelRotated(_ delta: Int) -> Bool { return turn(delta) }
    override func centerPressed() { nextStep() }
    override func centerHeld() { enterFrequency() }

    // MARK: Anzeige

    private func stepText(_ s: Int) -> String {
        if s >= 1_000_000 { return "\(s / 1_000_000) MHz" }
        if s < 1_000 { return "\(s) Hz" }
        return PiRadio.format(Double(s) / 1000) + " kHz"
    }

    /// Läuft gerade das, was hier eingestellt ist?
    private var isLive: Bool {
        guard let s = RadioPlayer.shared.station, let m = s.mhz else { return false }
        return s.source == (fm ? RadioStation.piUKW : RadioStation.piWelt) && abs(m - mhz) < (fm ? 0.03 : 0.000_01)
    }

    @objc private func refresh() {
        freqLabel.text = fm ? PiRadio.format((mhz * 10).rounded() / 10) + " MHz" : PiRadio.freqText(mhz)
        let radio = RadioPlayer.shared
        let live = isLive
        let name = live ? radio.station?.name : nil
        let band = fm ? L("UKW") : PiRadio.bandName(mhz)
        let named = name.map { !$0.hasSuffix("Hz") } ?? false
        infoLabel.text = [band, fm ? "" : PiRadio.modeName(mode), named ? name ?? "" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        modeButton.setTitle(PiRadio.modeName(mode), for: .normal)
        stepButton.setTitle(stepText(step), for: .normal)

        var status = L("Drehen oder antippen zum Hören")
        if live {
            switch radio.state {
            case .connecting: status = L("Verbinde…")
            case .playing: status = radio.streamTitle ?? L("Live")
            case .paused: status = L("Angehalten")
            case .failed: status = radio.errorText ?? L("Sender nicht erreichbar")
            case .stopped: break
            }
        }
        let signal = live && radio.state == .playing ? radio.signal : nil
        bars.isHidden = signal == nil
        if let s = signal {
            bars.bars = s.bars
            status = "\(PiRadio.format(s.db)) dB · " + status
        }
        statusLabel.text = status
        recordButton.isActive = radio.info?.recordingSince != nil
        let canRecord = live && radio.isPlaying && radio.info?.canRecord == true
        if canRecord != showsRecord {
            showsRecord = canRecord
            toolbar.setButtons(right: canRecord ? [recordButton] : [])
        }
        if !fm { spectrumView.marker = mhz }
        setNeedsLayout()
    }

    private func loadSpectrum() {
        let radio = RadioPlayer.shared
        guard !spectrumBusy, radio.station?.source == RadioStation.piWelt, radio.isPlaying else {
            if radio.station?.source != RadioStation.piWelt || !radio.isPlaying { spectrumView.spectrum = nil }
            return
        }
        spectrumBusy = true
        PiRadio.spectrum { [weak self] s in
            guard let self = self else { return }
            self.spectrumBusy = false
            if let s = s { self.spectrumView.spectrum = s }
        }
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        let W = c.width, H = c.height
        guard W > 0, H > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.frame = bounds
        CATransaction.commit()
        // Schrift nach der Breite (nano: hoher, schmaler Bildschirm).
        let unit = min(H, W * 0.95)
        let pad = round(W * 0.05), gap = round(unit * 0.03)
        freqLabel.font = UIFont.monospacedDigitSystemFont(ofSize: max(24, round(unit * 0.16)), weight: .light)
        infoLabel.font = UIFont.systemFont(ofSize: max(12, round(unit * 0.05)), weight: .medium)
        statusLabel.font = UIFont.systemFont(ofSize: max(11, round(unit * 0.045)))
        hintLabel.font = UIFont.systemFont(ofSize: max(10, round(unit * 0.036)))
        let fh = ceil(freqLabel.font.lineHeight), ih = ceil(infoLabel.font.lineHeight)
        let sh = ceil(statusLabel.font.lineHeight), hh = ceil(hintLabel.font.lineHeight)
        let bh = max(32, min(46, round(H * 0.12)))
        hintLabel.frame = CGRect(x: pad, y: c.maxY - hh - gap, width: W - 2 * pad, height: hh)
        let by = hintLabel.frame.minY - gap - bh
        let bg: CGFloat = 6
        let bw = (W - 2 * pad - bg * CGFloat(buttons.count - 1)) / CGFloat(buttons.count)
        for (i, b) in buttons.enumerated() {
            b.frame = CGRect(x: pad + CGFloat(i) * (bw + bg), y: by, width: bw, height: bh)
            b.titleLabel?.font = UIFont.systemFont(ofSize: max(13, round(unit * 0.05)), weight: .semibold)
        }
        // UKW ohne Spektrum: Anzeige mittig in den freien Platz.
        let head = fh + ih + 4 + sh
        var y = fm ? c.minY + max(gap, (by - c.minY - head) / 2) : c.minY + gap
        freqLabel.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: fh); y += fh
        infoLabel.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: ih); y += ih + 4
        let barsW: CGFloat = bars.isHidden ? 0 : round(sh * 1.3)
        let space: CGFloat = barsW > 0 ? 6 : 0
        let textW = min(W - 2 * pad - barsW - space, ceil(statusLabel.sizeThatFits(CGSize(width: W, height: sh)).width))
        let x = round((W - textW - barsW - space) / 2)
        bars.frame = CGRect(x: x, y: y + round(sh * 0.1), width: barsW, height: round(sh * 0.8))
        statusLabel.frame = CGRect(x: x + barsW + space, y: y, width: textW, height: sh); y += sh + gap
        spectrumView.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: max(0, by - gap - y))
    }
}

extension IPodViewController {
    func askForFrequency(fm: Bool, completion: @escaping (Double) -> Void) {
        let alert = UIAlertController(title: L("Frequenz eintippen"), message: fm ? L("In MHz, zum Beispiel 101,5")
                                                                                 : L("In kHz, zum Beispiel 6070"),
                                      preferredStyle: .alert)
        alert.addTextField { f in
            f.keyboardType = .decimalPad
            f.placeholder = fm ? "MHz" : "kHz"
        }
        alert.addAction(UIAlertAction(title: L("Abbrechen"), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: L("Einstellen"), style: .default, handler: { [weak self, weak alert] _ in
            let text = (alert?.textFields?.first?.text ?? "").replacingOccurrences(of: ",", with: ".")
            // Obergrenze: schützt vor Überlauf bei Tippfehlern.
            guard let value = Double(text), value > 0, value < 10_000_000 else {
                self?.showToast(L("Ungültige Frequenz"))
                return
            }
            completion(value)
        }))
        present(alert, animated: true, completion: nil)
    }
}

/// Kleine Taste mit Text (Schritt, Betriebsart …).
final class PillButton: UIButton {
    var handler: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 8
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.minimumScaleFactor = 0.6
        contentEdgeInsets = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        addTarget(self, action: #selector(fire), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyPalette(_ p: ScreenPalette) {
        backgroundColor = p.text.withAlphaComponent(0.12)
        setTitleColor(p.text, for: .normal)
    }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }

    @objc private func fire() {
        Feedback.press()
        handler?()
    }
}

/// Spektrum rund um die Empfangsfrequenz mit Markierung und kHz-Beschriftung.
final class SpectrumView: UIView {
    var onTap: ((Double) -> Void)?
    var spectrum: PiRadio.Spectrum? { didSet { setNeedsLayout() } }
    var marker: Double = 0 { didSet { setNeedsLayout() } }

    private let line = CAShapeLayer()
    private let mark = CALayer()
    private let labels = (0..<3).map { _ in UILabel() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerRadius = 6
        line.fillColor = nil
        line.lineWidth = 1.5
        line.lineJoin = .round
        mark.backgroundColor = UIColor(red: 1, green: 0.7, blue: 0.33, alpha: 0.85).cgColor
        layer.addSublayer(mark)
        layer.addSublayer(line)
        labels.forEach {
            $0.textAlignment = .center
            $0.font = UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
            addSubview($0)
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyPalette(_ p: ScreenPalette) {
        backgroundColor = p.text.withAlphaComponent(0.07)
        line.strokeColor = Palette.accent.cgColor
        labels.forEach { $0.textColor = p.secondaryText }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let s = spectrum, bounds.width > 0 else { return }
        let x = Double(g.location(in: self).x / bounds.width) - 0.5
        // Bis 70 kHz neben der Mitte geht es ohne Pause.
        onTap?(s.center + max(-0.0699, min(0.0699, x * s.width)))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let W = bounds.width, textH: CGFloat = 14, H = bounds.height - textH
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        line.frame = bounds
        guard let s = spectrum, s.db.count > 1, W > 0, H > 10 else {
            line.path = nil
            mark.isHidden = true
            labels.forEach { $0.isHidden = true }
            return
        }
        let path = UIBezierPath()
        let n = CGFloat(s.db.count)
        for (i, d) in s.db.enumerated() {
            let level = CGFloat(max(0, min(60, d.isFinite ? d : 0)) / 60)
            let pt = CGPoint(x: (CGFloat(i) + 0.5) * W / n, y: H - 3 - level * (H - 6))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        line.path = path.cgPath
        let mx = CGFloat((marker - s.center) / s.width + 0.5) * W
        mark.isHidden = mx < 0 || mx > W
        mark.frame = CGRect(x: mx - 1, y: 0, width: 2, height: H)
        for (i, l) in labels.enumerated() {
            let rel = CGFloat(i + 1) / 4
            l.isHidden = false
            l.text = String(format: "%.0f", (s.center + (Double(rel) - 0.5) * s.width) * 1000)
            l.frame = CGRect(x: rel * W - 30, y: H, width: 60, height: textH)
        }
    }
}
