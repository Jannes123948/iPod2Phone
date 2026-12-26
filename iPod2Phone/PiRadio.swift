import UIKit
import Security

// MARK: - Raspberry Pi mit SDR-Stick (über die „SDR-Zentrale“)

/// Radio über den Raspberry Pi. Die SDR-Zentrale (Port 8090) hat dafür die Schnittstelle `/api/digitalradio/sdr`:
/// - `GET ?action=status` / `?action=stations` (ohne Anmeldung): Zustand, Suchlauf-Fortschritt, Signal, Senderlisten
/// - `POST ?action=enter` Stick auf Radio (die Zentrale merkt sich die vorige Betriebsart, prüft die ADS-B-Weiche),
///   `tune` Sender einstellen, `scan`/`scancancel` Suchlauf, `leave` vorige Betriebsart wieder
/// Ton: `/api/radio/dab.mp3` bzw. `/api/radio/stream.mp3`. POST braucht die PIN (`/api/login`, Cookie 30 Tage).
enum PiRadio {
    // MARK: Einstellungen

    /// Bekannte Pis mit SDR-Zentrale (Einstellungen → Raspberry Pi → Pi).
    struct Host {
        let name: String
        let address: String
    }

    static let hosts = [Host(name: "Jannes-Pi", address: "http://10.0.10.25:8090"),
                        Host(name: "Lars-Pi", address: "http://10.0.0.20:8090"),
                        Host(name: "Weltradio", address: "http://10.0.10.25:8120")]
    static let defaultAddress = hosts[0].address
    static let weltradio = hosts[2]

    /// Zuletzt benutzter Weltempfänger-Server (Radio → Weltradio). Eigene Server meldet `status` selbst
    /// (`"zentrale": "Weltempfänger"`), sonst gilt der auf dem Jannes-Pi.
    private(set) static var weltAddress: String {
        get { return UserDefaults.standard.string(forKey: "weltAddress") ?? weltradio.address }
        set { UserDefaults.standard.set(newValue, forKey: "weltAddress") }
    }

    /// Der gewählte Dienst ist ein Weltempfänger (Kurzwelle, Amateurfunk, Frequenz von Hand, Aufnahmen).
    static var isWelt: Bool { return address == weltAddress || address == weltradio.address }

    /// Die PIN der SDR-Zentrale wird nur bei Adressen mit Port 8090 verlangt.
    /// Bei allen anderen (z. B. Weltradio, Port 8120) ist sie optional (Knopf „PIN“ in den Pi-Einstellungen).
    static var needsPin: Bool {
        return baseURL?.port == 8090
    }
    private static let addressKey = "piAddress"

    static var address: String {
        get { return UserDefaults.standard.string(forKey: addressKey) ?? defaultAddress }
        set {
            guard newValue != address else { return }
            // Läuft gerade Radio über den bisherigen Pi, bekommt der seinen Stick zurück.
            if RadioPlayer.shared.station?.isPi == true { RadioPlayer.shared.stop() }
            if !isWelt { UserDefaults.standard.set(address, forKey: "hubAddress") }
            UserDefaults.standard.set(newValue, forKey: addressKey)
            lastError = nil
        }
    }

    /// Name des gewählten Pis ("Jannes-Pi", "Lars-Pi") bzw. die eigene Adresse.
    static var hostName: String { return name(of: address) }

    private static func name(of address: String) -> String {
        return hosts.first { $0.address == address }?.name ?? address.replacingOccurrences(of: "http://", with: "")
    }

    /// SDR-Zentrale mit der Wetterstation. Weltradio hat keine Wetterdaten: dann gilt der zuletzt gewählte Pi.
    private static var hubAddress: String {
        return isWelt ? UserDefaults.standard.string(forKey: "hubAddress") ?? defaultAddress : address
    }
    static var hubURL: URL? { return url(of: hubAddress) }
    static var hubName: String { return name(of: hubAddress) }

    /// PIN der SDR-Zentrale – je Pi eine eigene (im Schlüsselbund, nicht in den Einstellungen).
    static var pin: String? {
        get { return Keychain.get(pinKey) }
        set { Keychain.set(newValue, for: pinKey) }
    }

    /// SDR-Zentrale und Weltempfänger können auf demselben Pi laufen, haben aber jeder eine eigene PIN.
    private static var pinKey: String {
        let host = baseURL?.host ?? ""
        guard let port = baseURL?.port, port != 8090 else { return "sdrZentralePIN-" + host }
        return "sdrZentralePIN-\(host):\(port)"
    }

    static var baseURL: URL? { return url(of: address) }

    private static func url(of address: String) -> URL? {
        var a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.lowercased().hasPrefix("http") { a = "http://" + a }
        while a.hasSuffix("/") { a.removeLast() }
        return URL(string: a)
    }

    // MARK: Lieblingssender (DAB+ über den Pi)

    /// Lieblingssender nur beim Jannes-Pi (Lübecker DAB+-Sender); andere Pis haben nur ihren eigenen Suchlauf.
    static var stations: [RadioStation] {
        return hostName == "Jannes-Pi" ? jannesFavourites : []
    }

    private static let jannesFavourites: [RadioStation] = [
        RadioStation(id: "pi-dab-9A-0xd7e1", name: "NDR 1 Welle Nord HL", url: "", region: "DAB+ 9A",
                     source: RadioStation.piDAB, kanal: "9A", sid: "0xd7e1", mhz: nil, dabName: "NDR 1 SH HL"),
        RadioStation(id: "pi-dab-9D-0x14e6", name: "Ostseewelle HL", url: "", region: "DAB+ 9D",
                     source: RadioStation.piDAB, kanal: "9D", sid: "0x14e6", mhz: nil, dabName: "OSTSEEWELLE HL"),
        RadioStation(id: "pi-dab-10A-0xd451", name: "NDR 90,3", url: "", region: "DAB+ 10A",
                     source: RadioStation.piDAB, kanal: "10A", sid: "0xd451", mhz: nil, dabName: "NDR 90,3")
    ]

    // MARK: Signal

    /// Empfangsqualität: Wert in dB + 0–5 Balken (gleiche Schwellen wie die SDR-Zentrale).
    struct Signal {
        let db: Double
        let bars: Int
        /// "SNR" (DAB+) bzw. "Pilot" (UKW, 19-kHz-Pilotton über dem Rauschen).
        let label: String

        static func dab(_ snr: Double, bars: Int? = nil) -> Signal {
            return Signal(db: snr, bars: bars ?? [4.0, 7, 10, 14, 18].filter { snr >= $0 }.count, label: "SNR")
        }

        static func fm(_ db: Double, bars: Int? = nil) -> Signal {
            return Signal(db: db, bars: bars ?? [6.0, 12, 18, 24, 30].filter { db >= $0 }.count, label: "Pilot")
        }

        /// Kurzwelle und Amateurfunk (Schwellen wie beim Weltempfänger).
        static func welt(_ db: Double, bars: Int? = nil) -> Signal {
            return Signal(db: db, bars: bars ?? [10.0, 15, 20, 30, 40].filter { db >= $0 }.count, label: "Signal")
        }

        /// "▂▃▄ 13 dB" für Listen.
        var text: String {
            let glyphs = ["▂", "▃", "▄", "▅", "▆"]
            let filled = bars <= 0 ? "▁" : glyphs.prefix(min(5, bars)).joined()
            return "\(filled) \(PiRadio.format(db)) dB"
        }
    }

    static func format(_ value: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: Language.effective == .en ? "en_US" : "de_DE")
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 1
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    // MARK: Senderlisten (aus dem letzten Suchlauf der Zentrale)

    struct DABChannel {
        let channel: String
        let ensemble: String
        let signal: Signal?
        let services: [RadioStation]
    }

    struct Stations {
        var dab: [DABChannel] = []
        var fm: [(station: RadioStation, signal: Signal)] = []
        /// Weltempfänger: Lang-, Mittel- und Kurzwelle (`rundfunk`) und Amateurfunk (`funk`).
        var welt: [(station: RadioStation, signal: Signal?, art: String)] = []

        /// Alle DAB+-Sender einmal (gleicher Name in mehreren Kanälen → bestes Signal), bestes Signal zuerst.
        var dabByStrength: [(station: RadioStation, signal: Signal?)] {
            var best: [String: (station: RadioStation, signal: Signal?)] = [:]
            for c in dab {
                for s in c.services {
                    if let old = best[s.name], (old.signal?.db ?? -99) >= (c.signal?.db ?? -99) { continue }
                    best[s.name] = (s, c.signal)
                }
            }
            return best.values.sorted {
                let a = $0.signal?.db ?? -99, b = $1.signal?.db ?? -99
                return a != b ? a > b : $0.station.name.localizedCaseInsensitiveCompare($1.station.name) == .orderedAscending
            }
        }
    }

    /// Senderliste je Pi (Schlüssel = Adresse). Wird in UserDefaults gespeichert, damit jeder Pi seine eigenen
    /// Sender behält – auch wenn er gerade nicht erreichbar ist oder man zwischen den Pis wechselt.
    private static var cache: [String: Stations] = [:]
    private static func storeKey(_ address: String) -> String { return "piStations." + address }

    static var lastStations: Stations? {
        if let s = cache[address] { return s }
        guard let data = UserDefaults.standard.data(forKey: storeKey(address)),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let list = parseStations(json)
        cache[address] = list
        return list
    }

    private(set) static var lastError: String?

    static func loadStations(_ completion: @escaping (Stations?) -> Void) {
        let forAddress = address
        request("GET", "/api/digitalradio/sdr?action=stations", body: nil, auth: true) { result in
            switch result {
            case .failure(let f):
                lastError = f.message
                completion(lastStations)
            case .success(let json):
                let list = parseStations(json)
                cache[forAddress] = list
                if let data = try? JSONSerialization.data(withJSONObject: json) {
                    UserDefaults.standard.set(data, forKey: storeKey(forAddress))
                }
                lastError = nil
                completion(list)
            }
        }
    }

    private static func parseStations(_ json: [String: Any]) -> Stations {
                var list = Stations()
                for e in (json["dab"] as? [[String: Any]]) ?? [] {
                    let ch = (e["channel"] as? String ?? "").uppercased()
                    let snr = (e["snr"] as? NSNumber)?.doubleValue
                    let services = ((e["services"] as? [[String: Any]]) ?? []).compactMap { d -> RadioStation? in
                        guard let sid = d["sid"] as? String, let raw = d["name"] as? String else { return nil }
                        let name = raw.trimmingCharacters(in: .whitespaces)
                        return RadioStation(id: "pi-dab-\(ch)-\(sid.lowercased())", name: name, url: "",
                                            region: "DAB+ \(ch)", source: RadioStation.piDAB, kanal: ch, sid: sid,
                                            mhz: nil, dabName: name)
                    }
                    list.dab.append(DABChannel(channel: ch, ensemble: e["ensemble"] as? String ?? "",
                                               signal: snr.map { Signal.dab($0) }, services: services))
                }
                for u in (json["fm"] as? [[String: Any]]) ?? [] {
                    guard let mhz = (u["freq"] as? NSNumber)?.doubleValue else { continue }
                    let freq = "\(format(mhz)) MHz"
                    let rds = (u["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                    let s = RadioStation(id: String(format: "pi-fm-%.2f", mhz), name: rds.isEmpty ? "UKW \(freq)" : rds,
                                         url: "", region: "UKW \(freq)", source: RadioStation.piUKW, kanal: nil,
                                         sid: nil, mhz: mhz, dabName: nil)
                    list.fm.append((station: s, signal: Signal.fm((u["pilot"] as? NSNumber)?.doubleValue ?? 0)))
                }
                for w in (json["welt"] as? [[String: Any]]) ?? [] {
                    guard let mhz = (w["freq"] as? NSNumber)?.doubleValue, let mode = w["mode"] as? String else { continue }
                    let s = weltStation(mhz: mhz, mode: mode, name: w["name"] as? String, group: w["gruppe"] as? String)
                    let db = (w["db"] as? NSNumber)?.doubleValue
                    list.welt.append((station: s, signal: db.map { Signal.welt($0) }, art: w["art"] as? String ?? ""))
                }
                list.dab.sort { ($0.signal?.db ?? -99) > ($1.signal?.db ?? -99) }
                list.fm.sort { $0.signal.db > $1.signal.db }
                return list
    }

    /// Signal eines Pi-Senders laut letztem Suchlauf.
    static func listSignal(for s: RadioStation) -> Signal? {
        guard let list = lastStations else { return nil }
        if s.source == RadioStation.piDAB {
            return list.dab.first { $0.channel == s.kanal?.uppercased() }?.signal
        }
        let mhz = s.mhz ?? 0
        return list.fm.first { abs(($0.station.mhz ?? 0) - mhz) < 0.03 }?.signal
    }

    // MARK: Zustand

    struct Status {
        var radio = false
        var busy = false
        /// Betriebsart, die gerade den Stick hat (leer = Radio oder Aus).
        var otherMode = ""
        var scanRunning = false
        var scanPercent = 0
        var scanFound = 0
        var scanMessage = ""
        var signal: Signal?
        /// Lauftext (DAB+ DLS) bzw. Radiotext / „Interpret - Titel“ (UKW).
        var text: String?
        var listeners = 0
        // Nur Weltempfänger:
        /// PIN oder Passwort nötig, dieses iPhone ist noch nicht angemeldet.
        var locked = false
        var stick = true
        var error = ""
        var canRecord = false
        /// Beginn der laufenden Aufnahme (nil = es wird nichts aufgenommen).
        var recordingSince: Date?
        /// Zuletzt beendete Aufnahme und warum (leer = von Hand beendet).
        var lastRecordingID = 0
        var lastRecordingReason = ""
    }

    static func status(_ completion: @escaping (Status?) -> Void) {
        let forAddress = address
        request("GET", "/api/digitalradio/sdr?action=status", body: nil, auth: false) { result in
            guard case .success(let j) = result else { return completion(nil) }
            var s = Status()
            s.radio = j["radio"] as? Bool ?? false
            s.busy = j["busy"] as? Bool ?? false
            s.otherMode = j["betrieb"] as? String ?? ""
            s.listeners = (j["listeners"] as? NSNumber)?.intValue ?? 0
            if j["zentrale"] as? String == "Weltempfänger", weltAddress != forAddress { weltAddress = forAddress }
            s.locked = j["gesperrt"] as? Bool ?? false
            s.stick = j["stick"] as? Bool ?? true
            s.error = j["error"] as? String ?? ""
            s.canRecord = j["aufnahme_moeglich"] as? Bool ?? false
            if let rec = j["aufnahme"] as? [String: Any] {
                s.recordingSince = Date(timeIntervalSinceNow: -((rec["sekunden"] as? NSNumber)?.doubleValue ?? 0))
            }
            if let last = j["letzte_aufnahme"] as? [String: Any] {
                s.lastRecordingID = (last["id"] as? NSNumber)?.intValue ?? 0
                s.lastRecordingReason = last["grund"] as? String ?? ""
            }
            if let scan = j["scan"] as? [String: Any] {
                s.scanRunning = scan["running"] as? Bool ?? false
                s.scanPercent = (scan["pct"] as? NSNumber)?.intValue ?? 0
                s.scanFound = (scan["found"] as? NSNumber)?.intValue ?? 0
                s.scanMessage = scan["msg"] as? String ?? ""
            }
            if let now = j["now"] as? [String: Any] {
                let bars = (now["bars"] as? NSNumber)?.intValue
                if let db = (now["snr"] as? NSNumber)?.doubleValue {
                    switch now["snr_label"] as? String {
                    case "Pilot": s.signal = Signal.fm(db, bars: bars)
                    case "Signal": s.signal = Signal.welt(db, bars: bars)
                    default: s.signal = Signal.dab(db, bars: bars)
                    }
                }
                let t = (now["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                s.text = t.isEmpty ? nil : t
            }
            completion(s)
        }
    }

    // MARK: Schalten

    struct Failure: Error {
        let message: String
        /// HTTP-Status (429 = zu schnell umgeschaltet), 0 = keine Antwort.
        var code = 0
    }

    /// Eingestellter Sender: Stream und ob der Server ohne Unterbrechung umgestellt hat (Kurzwelle, bis 70 kHz daneben).
    struct Tuned {
        let url: URL
        let seamless: Bool
    }

    /// Kennung dieses iPhones beim Weltempfänger, damit ein Senderwechsel nicht als neuer Zuhörer zählt.
    private static let listenerID = "ipod2phone-" + UUID().uuidString.prefix(12).lowercased()

    /// Stick auf Radio schalten (vorige Betriebsart merkt sich die Zentrale) und Sender einstellen.
    static func tune(_ s: RadioStation, completion: @escaping (Result<Tuned, Failure>) -> Void) {
        guard let base = baseURL else { return completion(.failure(Failure(message: L("Pi-Adresse ungültig")))) }
        let dab = s.source == RadioStation.piDAB
        if isWelt { return tuneWelt(s, base: base, completion: completion) }
        let stream = base.appendingPathComponent(dab ? "api/radio/dab.mp3" : "api/radio/stream.mp3")
        enter { r in
            if case .failure(let f) = r { return completion(.failure(f)) }
            let body: [String: Any] = dab ? ["band": "dab", "channel": s.kanal ?? "", "sid": s.sid ?? ""]
                                          : ["band": "fm", "freq": s.mhz ?? 0]
            request("POST", "/api/digitalradio/sdr?action=tune", body: body, auth: true) { r in
                switch r {
                case .success:
                    // Ton nur auf dem iPhone: Der Lautsprecher am Pi folgt sonst jedem Senderwechsel mit.
                    request("POST", "/api/lautsprecher", body: ["quelle": ""], auth: true) { _ in
                        completion(.success(Tuned(url: stream, seamless: false)))
                    }
                case .failure(let f): completion(.failure(f))
                }
            }
        }
    }

    /// Weltempfänger: kein Umschalten der Betriebsart, ein Stream für alle Bänder.
    private static func tuneWelt(_ s: RadioStation, base: URL, completion: @escaping (Result<Tuned, Failure>) -> Void) {
        let body: [String: Any]
        switch s.source {
        case RadioStation.piDAB: body = ["band": "dab", "channel": s.kanal ?? "", "sid": s.sid ?? ""]
        case RadioStation.piWelt: body = ["band": "welt", "freq": s.mhz ?? 0, "mode": s.mode ?? "am"]
        default: body = ["band": "fm", "freq": s.mhz ?? 0]
        }
        guard let stream = URL(string: base.absoluteString + "/stream.mp3?h=" + listenerID) else {
            return completion(.failure(Failure(message: L("Pi-Adresse ungültig"))))
        }
        request("POST", "/api/tune", body: body, auth: true) { r in
            switch r {
            case .success(let j): completion(.success(Tuned(url: stream, seamless: j["nahtlos"] as? Bool ?? false)))
            case .failure(let f): completion(.failure(f))
            }
        }
    }

    /// Die App hat den Stick auf Radio geschaltet (dann gibt sie ihn beim Beenden auch zurück).
    /// War er schon auf Radio (z. B. über die Weboberfläche), bleibt er danach dort.
    private static var ownsStick = false

    /// Betriebsart Radio (nötig für Hören und Suchlauf).
    static func enter(_ completion: @escaping (Result<[String: Any], Failure>) -> Void) {
        request("GET", "/api/digitalradio/sdr?action=status", body: nil, auth: false) { r in
            switch r {
            case .failure(let f):
                completion(.failure(f))
            case .success(let s):
                if s["radio"] as? Bool == true { return completion(.success(s)) }
                request("POST", "/api/digitalradio/sdr?action=enter", body: [:], auth: true) { r in
                    if case .success = r { ownsStick = true }
                    completion(r)
                }
            }
        }
    }

    /// Radio am Pi beenden: vorige Betriebsart wieder (z. B. Flugfunk-Daten).
    static func release() {
        guard ownsStick else { return }
        ownsStick = false
        request("POST", "/api/digitalradio/sdr?action=leave", body: [:], auth: true) { _ in }
    }

    /// Suchlauf starten ("dab" läuft im Hintergrund mit Fortschritt, "fm" dauert ~30 s).
    static func scan(band: String, completion: @escaping (Failure?) -> Void) {
        if isWelt {
            // Der Weltempfänger sucht nur, wenn niemand zuhört: erst selbst aufhören, dann merkt er es nach ~1 s.
            let listening = RadioPlayer.shared.station?.isPi == true
            if listening { RadioPlayer.shared.stop() }
            DispatchQueue.main.asyncAfter(deadline: .now() + (listening ? 2.5 : 0)) {
                let body: [String: Any] = band == "welt" ? ["was": "welt"] : [:]
                request("POST", "/api/scan", body: body, auth: true) { r in
                    if case .failure(let f) = r { return completion(f) }
                    completion(nil)
                }
            }
            return
        }
        enter { r in
            if case .failure(let f) = r { return completion(f) }
            request("POST", "/api/digitalradio/sdr?action=scan", body: ["band": band], auth: true) { r in
                if case .failure(let f) = r { return completion(f) }
                completion(nil)
            }
        }
    }

    static func cancelScan() {
        request("POST", "/api/digitalradio/sdr?action=scancancel", body: [:], auth: true) { _ in }
    }

    // MARK: Erreichbar? (zu Hause oder unterwegs)

    /// Ergebnis der letzten Prüfung je Adresse; ungeprüft gilt als erreichbar.
    private static var reachability: [String: Bool] = [:]
    static func isReachable(_ address: String) -> Bool { return reachability[address] ?? true }

    private static let probeSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 4
        c.timeoutIntervalForResource = 4
        return URLSession(configuration: c)
    }()

    /// Fragt kurz nach, ob die Pis antworten. In fremden Netzen kann unter derselben Adresse etwas anderes antworten
    /// (Router, WLAN-Anmeldeseite), deshalb zählt nur der echte Status. `completion` auf dem Main-Thread.
    static func probe(_ addresses: Set<String>, completion: @escaping () -> Void) {
        let group = DispatchGroup()
        for a in addresses {
            guard let base = url(of: a), let u = URL(string: base.absoluteString + "/api/digitalradio/sdr?action=status") else {
                reachability[a] = false
                continue
            }
            group.enter()
            probeSession.dataTask(with: u) { data, _, _ in
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
                DispatchQueue.main.async {
                    reachability[a] = json?["radio"] != nil
                    group.leave()
                }
            }.resume()
        }
        group.notify(queue: .main, execute: completion)
    }

    // MARK: HTTP

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpCookieStorage = HTTPCookieStorage.shared
        c.httpShouldSetCookies = true
        c.timeoutIntervalForRequest = 45   // Umschalten des Sticks dauert ein paar Sekunden
        return URLSession(configuration: c)
    }()

    /// JSON-Anfrage; bei `auth` und 401 einmal mit der PIN anmelden und wiederholen. Antwort auf dem Main-Thread.
    static func request(_ method: String, _ path: String, body: [String: Any]?, auth: Bool, retried: Bool = false,
                                completion: @escaping (Result<[String: Any], Failure>) -> Void) {
        func done(_ r: Result<[String: Any], Failure>) {
            DispatchQueue.main.async { completion(r) }
        }
        guard let base = baseURL, let url = URL(string: base.absoluteString + path) else {
            return done(.failure(Failure(message: L("Pi-Adresse ungültig"))))
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let b = body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: b)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        session.dataTask(with: req) { data, response, error in
            if error != nil {
                return done(.failure(Failure(message: L("Raspberry Pi nicht erreichbar"))))
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            if code == 401 && auth && !retried {
                guard let pin = pin, !pin.isEmpty else {
                    return done(.failure(Failure(message: isWelt ? L("Bitte bei Weltradio anmelden")
                                                                 : L("PIN der SDR-Zentrale fehlt"), code: code)))
                }
                request("POST", "/api/login", body: ["pin": pin], auth: false) { r in
                    switch r {
                    case .success:
                        request(method, path, body: body, auth: auth, retried: true, completion: completion)
                    case .failure(let f):
                        completion(.failure(f))
                    }
                }
                return
            }
            guard (200..<300).contains(code) else {
                let detail = (json["error"] as? String) ?? (json["detail"] as? String)
                if path == "/api/login" && code == 403 {
                    // Weltempfänger sperrt nach 5 Fehlversuchen: eine falsche PIN nicht immer wieder schicken.
                    if isWelt { PiRadio.pin = nil }
                    return done(.failure(Failure(message: isWelt ? detail ?? L("Falsche PIN") : L("Falsche PIN"), code: code)))
                }
                return done(.failure(Failure(message: detail ?? "\(L("Fehler vom Pi")) (\(code))", code: code)))
            }
            done(.success(json))
        }.resume()
    }
}

// MARK: - Sender-Erweiterung

extension RadioStation {
    static let piDAB = "pi-dab"
    static let piUKW = "pi-ukw"
    /// Kurzwelle, AM und Amateurfunk über den Weltempfänger.
    static let piWelt = "pi-welt"
    /// Vom Weltempfänger geladene Aufnahme (Datei auf dem iPhone).
    static let recording = "aufnahme"

    var isPi: Bool {
        return source == RadioStation.piDAB || source == RadioStation.piUKW || source == RadioStation.piWelt
    }
    var isRecording: Bool { return source == RadioStation.recording }
}

// MARK: - Balkenanzeige

/// Fünf ansteigende Balken (gefüllt = Empfang), wie beim Handy.
final class SignalBarsView: UIView {
    var bars = 0 { didSet { setNeedsLayout() } }
    var color: UIColor = .white { didSet { setNeedsLayout() } }
    private var bar: [CALayer] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        bar = (0..<5).map { _ in CALayer() }
        bar.forEach(layer.addSublayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let gap = bounds.width < 20 ? 1 : max(1.5, bounds.width * 0.06)
        let w = (bounds.width - gap * 4) / 5
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, l) in bar.enumerated() {
            let h = bounds.height * CGFloat(i + 1) / 5
            l.frame = CGRect(x: CGFloat(i) * (w + gap), y: bounds.height - h, width: w, height: h)
            l.cornerRadius = min(1.5, w / 3)
            l.backgroundColor = (i < bars ? color : color.withAlphaComponent(0.22)).cgColor
        }
        CATransaction.commit()
    }
}

// MARK: - Suchlauf-Bildschirm

/// Suchlauf am Pi mit Fortschrittsbalken. MENU/Zurück bricht einen DAB+-Suchlauf ab.
final class PiScanScreen: ScreenView {
    private let band: String
    private let background = CAGradientLayer()
    private let icon = UIImageView(image: Icons.image(size: CGSize(width: 56, height: 56), stroke: 3, Icons.radio))
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let progress = LineSliderView()
    private let foundLabel = UILabel()
    private var timer: Timer?
    private var started = false
    private var finished = false
    private var sawRunning = false
    private var polls = 0

    init(band: String) {
        self.band = band
        super.init(frame: .zero)
        layer.insertSublayer(background, at: 0)
        icon.contentMode = .scaleAspectFit
        [titleLabel, messageLabel, foundLabel].forEach {
            $0.textAlignment = .center
            $0.numberOfLines = 2
        }
        progress.showsKnob = false
        progress.showsFill = true
        [icon, titleLabel, messageLabel, progress, foundLabel].forEach(addSubview)
        if PiRadio.isWelt {
            titleLabel.text = band == "welt" ? L("Suche auf Kurzwelle") : L("Sendersuche")
            messageLabel.text = L("Suche startet…")
        } else {
            titleLabel.text = band == "dab" ? L("DAB+-Suchlauf") : L("UKW-Suchlauf")
            messageLabel.text = L("Stick wird auf Radio geschaltet…")
        }
        showsToolbar = true
        applyPalette()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { timer?.invalidate() }

    override var title: String { return L("Suchlauf") }

    override func applyPalette() {
        super.applyPalette()
        let p = ScreenPalette.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.colors = [p.nowPlayingTop.cgColor, p.nowPlayingBottom.cgColor]
        CATransaction.commit()
        icon.tintColor = Palette.accent
        titleLabel.textColor = p.text
        messageLabel.textColor = p.secondaryText
        foundLabel.textColor = p.text
        progress.palette = p
    }

    override func willAppear() {
        guard !started else { return }
        started = true
        PiRadio.scan(band: band) { [weak self] failure in
            guard let self = self else { return }
            if let f = failure {
                self.finish(f.message)
                return
            }
            self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
        }
    }

    override func didDisappear() {
        timer?.invalidate()
        timer = nil
    }

    /// Zurück während eines DAB+-Suchlaufs bricht ihn ab.
    override func menuPressed() -> Bool {
        if !finished && (band == "dab" || PiRadio.isWelt) { PiRadio.cancelScan() }
        afterScan()
        return false
    }

    private func poll() {
        PiRadio.status { [weak self] s in
            guard let self = self, let s = s, !self.finished else { return }
            if !s.scanMessage.isEmpty { self.messageLabel.text = s.scanMessage }
            self.polls += 1
            if s.scanRunning {
                self.sawRunning = true
                // UKW meldet keinen Zwischenstand – dann gleichmäßig über ~30 s füllen.
                let pct = s.scanPercent > 0 ? CGFloat(s.scanPercent) / 100 : min(0.95, CGFloat(self.polls) / 32)
                self.progress.value = pct
            }
            self.foundLabel.text = s.scanFound > 0 ? "\(s.scanFound) \(L("Sender gefunden"))" : nil
            // Fertig: lief und läuft nicht mehr (oder nach 6 s nie gestartet).
            if !s.scanRunning && (self.sawRunning || self.polls > 6) {
                self.finish(s.scanMessage.isEmpty ? L("Fertig") : s.scanMessage)
            }
        }
    }

    private func finish(_ message: String) {
        finished = true
        timer?.invalidate()
        timer = nil
        messageLabel.text = message
        progress.value = 1
        afterScan()
        PiRadio.loadStations { _ in }
        // Kurz anzeigen, dann zurück zur (neu geladenen) Liste.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard let self = self, self.host?.topScreen === self else { return }
            self.host?.back()
        }
    }

    /// Hört gerade niemand über den Pi, bekommt die vorige Betriebsart den Stick zurück.
    private var released = false
    private func afterScan() {
        guard !released else { return }
        released = true
        if RadioPlayer.shared.station?.isPi != true { PiRadio.release() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        let W = c.width, H = c.height
        let pad = round(W * 0.08)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.frame = bounds
        CATransaction.commit()
        let side = round(min(W * 0.28, H * 0.22))
        var y = c.minY + round(H * 0.14)
        icon.frame = CGRect(x: round((W - side) / 2), y: y, width: side, height: side); y += side + round(H * 0.05)
        titleLabel.font = UIFont.systemFont(ofSize: max(16, round(H * 0.07)), weight: .bold)
        messageLabel.font = UIFont.systemFont(ofSize: max(12, round(H * 0.045)))
        foundLabel.font = UIFont.systemFont(ofSize: max(13, round(H * 0.05)), weight: .medium)
        let th = ceil(titleLabel.font.lineHeight), mh = ceil(messageLabel.font.lineHeight * 2.2)
        titleLabel.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: th); y += th + 6
        messageLabel.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: mh); y += mh + 10
        progress.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: 22); y += 30
        foundLabel.frame = CGRect(x: pad, y: y, width: W - 2 * pad, height: ceil(foundLabel.font.lineHeight))
    }
}

// MARK: - Menüs

extension Menus {
    /// DAB+: Suchlauf, alle Sender (bestes Signal zuerst), Kanäle (bestes Signal zuerst).
    static func dabRadio() -> MenuScreen {
        let screen = MenuScreen(title: "DAB+") {
            var items: [MenuItem] = [scanItem(band: "dab")]
            items += PiRadio.stations.map { (s: RadioStation) -> MenuItem in
                piItem(s, signal: PiRadio.listSignal(for: s), icon: Icons.star).asPinned()
            }
            guard let list = PiRadio.lastStations else {
                items.append(loadingItem())
                return items
            }
            if list.dab.isEmpty {
                items.append(MenuItem(L("Noch kein Suchlauf")).asDisabled())
                return items
            }
            let all = list.dabByStrength
            items.append(MenuItem(L("Alle Sender"))
                .withSubtitle(L("Bestes Signal zuerst"))
                .withIcon(Icons.settingsIcon(Icons.list))
                .withDetail { "\(all.count)" }
                .onSelect { $0.push(dabAll()) })
            items += list.dab.map { (c: PiRadio.DABChannel) -> MenuItem in
                let names = c.services.prefix(3).map { $0.name }.joined(separator: ", ")
                return MenuItem("\(L("Kanal")) \(c.channel)")
                    .withSubtitle(c.ensemble.isEmpty ? names : c.ensemble)
                    .withIcon(Icons.settingsIcon(Icons.radio))
                    .withSignal(c.signal)
                    .onSelect { $0.push(dabChannel(c)) }
            }
            return items
        }
        screen.reloadsOnAppear = true
        PiRadio.loadStations { [weak screen] _ in screen?.reload() }
        return screen
    }

    private static func dabAll() -> MenuScreen {
        return MenuScreen(title: L("Alle Sender")) {
            (PiRadio.lastStations?.dabByStrength ?? []).map { (e: (station: RadioStation, signal: PiRadio.Signal?)) -> MenuItem in
                piItem(e.station, signal: e.signal, icon: Icons.radio)
            }
        }
    }

    private static func dabChannel(_ c: PiRadio.DABChannel) -> MenuScreen {
        return MenuScreen(title: "\(L("Kanal")) \(c.channel)") {
            c.services.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                .map { (s: RadioStation) -> MenuItem in piItem(s, signal: c.signal, icon: Icons.radio) }
        }
    }

    /// UKW: Suchlauf und alle gefundenen Frequenzen, stärkste zuerst.
    static func fmRadio() -> MenuScreen {
        let screen = MenuScreen(title: L("UKW")) {
            var items: [MenuItem] = [scanItem(band: "fm")]
            if PiRadio.isWelt {
                items.append(MenuItem(L("Frequenz von Hand"))
                    .withSubtitle(L("87,5 bis 108 MHz"))
                    .withIcon(Icons.settingsIcon(Icons.sliders))
                    .asPinned()
                    .onSelect { $0.push(TunerScreen(fm: true)) })
            }
            guard let list = PiRadio.lastStations else {
                items.append(loadingItem())
                return items
            }
            if list.fm.isEmpty {
                items.append(MenuItem(L("Noch kein Suchlauf")).asDisabled())
            }
            items += list.fm.map { (e: (station: RadioStation, signal: PiRadio.Signal)) -> MenuItem in
                piItem(e.station, signal: e.signal, icon: Icons.radio)
            }
            return items
        }
        screen.reloadsOnAppear = true
        PiRadio.loadStations { [weak screen] _ in screen?.reload() }
        return screen
    }

    /// Adresse + PIN der SDR-Zentrale und wer den Stick gerade hat.
    static func piSettings() -> MenuScreen {
        var stick = "…"
        let screen = MenuScreen(title: "Raspberry Pi") {
            [
                MenuItem("Pi")
                    .withIcon(Icons.settingsIcon(Icons.device))
                    .withDetail { PiRadio.hostName }
                    .onSelect { $0.push(piChoice()) },
                MenuItem(L("Adresse"))
                    .withIcon(Icons.settingsIcon(Icons.globe))
                    .withDetail { PiRadio.address.replacingOccurrences(of: "http://", with: "") }
                    .withAccessory(.none)
                    .onSelect { host in
                        host.askForPiAddress { (host.topScreen as? MenuScreen)?.reload() }
                    },
                MenuItem(PiRadio.needsPin ? "PIN" : L("PIN (optional)"))
                    .withIcon(Icons.settingsIcon(Icons.lock))
                    .withDetail { (PiRadio.pin ?? "").isEmpty ? (PiRadio.needsPin ? L("Fehlt") : L("Aus")) : "••••" }
                    .withAccessory(.none)
                    .onSelect { host in
                        if PiRadio.isWelt {
                            host.askForWeltLogin { (host.topScreen as? MenuScreen)?.reload() }
                            return
                        }
                        host.askForPin { pin in
                            PiRadio.pin = pin
                            (host.topScreen as? MenuScreen)?.reload()
                        }
                    },
                MenuItem(L("Stick"))
                    .withIcon(Icons.settingsIcon(Icons.radio))
                    .withDetail { stick }
                    .withAccessory(.none)
                    .asDisabled()
            ]
        }
        PiRadio.status { [weak screen] s in
            if let s = s {
                stick = s.radio ? L("Radio") : (s.otherMode.isEmpty ? L("Aus") : s.otherMode)
            } else {
                stick = L("Nicht erreichbar")
            }
            screen?.reload()
        }
        return screen
    }

    /// Jannes-Pi / Lars-Pi / eigene Adresse.
    private static func piChoice() -> MenuScreen {
        return MenuScreen(title: "Pi") {
            var items = PiRadio.hosts.map { (h: PiRadio.Host) -> MenuItem in
                MenuItem(h.name)
                    .withSubtitle(h.address.replacingOccurrences(of: "http://", with: ""))
                    .withAccessory(.check({ PiRadio.address == h.address }))
                    .onSelect { host in
                        PiRadio.address = h.address
                        host.showToast(h.name)
                        host.pop()
                    }
            }
            items.append(MenuItem(L("Eigene Adresse…"))
                .withAccessory(.check({ !PiRadio.hosts.contains { $0.address == PiRadio.address } }))
                .onSelect { host in
                    // Adresse + (optional) PIN einspeichern; erst nach der PIN-Frage zurück
                    host.askForPiAddress { (host.topScreen as? MenuScreen)?.reload() }
                })
            return items
        }
    }

    static func scanItem(band: String) -> MenuItem {
        let hint: String
        if band == "welt" {
            hint = L("Lang-, Mittel- und Kurzwelle, abends am besten")
        } else if PiRadio.isWelt {
            hint = L("DAB+ und UKW, dauert einige Minuten")
        } else {
            hint = band == "dab" ? L("Alle DAB+-Kanäle, dauert einige Minuten") : L("UKW-Band, ca. 30 Sekunden")
        }
        return MenuItem(L("Suchlauf starten"))
            .withSubtitle(PiRadio.hostName + " · " + hint)
            .withIcon(Icons.settingsIcon(Icons.reset))
            .withAccessory(.none)
            .asPinned()
            .onSelect { host in
                host.withPin { host.push(PiScanScreen(band: band)) }
            }
    }

    static func loadingItem() -> MenuItem {
        if let e = PiRadio.lastError { return MenuItem(e).asDisabled() }
        return MenuItem(L("Senderliste wird geladen…")).asDisabled()
    }

    static func piItem(_ s: RadioStation, signal: PiRadio.Signal?,
                               icon: @escaping (CGRect) -> UIBezierPath) -> MenuItem {
        return MenuItem(s.name)
            .withSubtitle(s.region)
            .withIcon(Icons.settingsIcon(icon))
            .withSignal(signal)
            .onSelect { host in host.playRadio(s) }
    }
}

extension IPodViewController {
    /// Sender spielen und Radio-Bildschirm zeigen; Pi-Sender fragen vorher einmal nach der PIN.
    func playRadio(_ s: RadioStation) {
        let start = { [weak self] in
            let radio = RadioPlayer.shared
            if radio.station?.id != s.id || !radio.isPlaying {
                radio.play(s)
            }
            self?.showRadio()
        }
        if s.isPi { withPin(start) } else { start() }
    }

    /// Eigene Adresse eingeben und speichern; danach (ohne Zwang) gleich die PIN dazu einspeichern.
    /// Adresse bleibt gespeichert (`PiRadio.address`), die PIN im Schlüsselbund je Pi-Adresse.
    func askForPiAddress(completion: @escaping () -> Void) {
        askForText(title: L("Adresse der SDR-Zentrale"), initial: PiRadio.address, action: L("Sichern")) { [weak self] text in
            PiRadio.address = text
            completion()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self?.askForPin(optional: true) { pin in
                    PiRadio.pin = pin
                    completion()
                }
            }
        }
    }

    /// Führt `action` aus, sobald eine PIN für die SDR-Zentrale gespeichert ist (fragt sonst einmal nach).
    func withPin(_ action: @escaping () -> Void) {
        if !PiRadio.needsPin || !(PiRadio.pin ?? "").isEmpty { return action() }
        askForPin { pin in
            PiRadio.pin = pin
            action()
        }
    }

    /// PIN der SDR-Zentrale abfragen (verdeckte Eingabe, nur Ziffern).
    func askForPin(optional: Bool = false, completion: @escaping (String) -> Void) {
        let alert = UIAlertController(title: L("PIN der SDR-Zentrale"),
                                      message: optional ? L("Optional – mit „Abbrechen“ bleibt die Adresse ohne PIN.")
                                                        : L("Dieselbe PIN wie auf der Weboberfläche des Pi."),
                                      preferredStyle: .alert)
        alert.addTextField { f in
            f.isSecureTextEntry = true
            f.keyboardType = .numberPad
            f.placeholder = "PIN"
        }
        alert.addAction(UIAlertAction(title: L("Abbrechen"), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: L("Sichern"), style: .default, handler: { [weak alert] _ in
            let pin = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespaces)
            guard !pin.isEmpty else { return }
            completion(pin)
        }))
        present(alert, animated: true, completion: nil)
    }
}

// MARK: - Schlüsselbund

enum Keychain {
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?, for key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        guard let v = value, let data = v.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}
