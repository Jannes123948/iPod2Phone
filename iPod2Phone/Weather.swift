import UIKit
import CoreLocation

// MARK: - Quellen

/// Woher ein Messwert kommt: eigene Wetterstation (Wittboy WS90 über die SDR-Zentrale) oder DWD.
enum WeatherSource: String {
    case station, dwd

    var name: String { return self == .station ? "Wittboy" : "DWD" }
}

/// Einzeln umstellbare Werte (Einstellungen → Wetter). Vorhersage und Radar kommen immer vom DWD.
enum WeatherField: String, CaseIterable {
    case temperature, feelsLike, wind, gust, humidity, dewPoint, pressure, rain

    var name: String {
        switch self {
        case .temperature: return L("Temperatur")
        case .feelsLike: return L("Gefühlt")
        case .wind: return L("Wind")
        case .gust: return L("Böen")
        case .humidity: return L("Luftfeuchtigkeit")
        case .dewPoint: return L("Taupunkt")
        case .pressure: return L("Luftdruck")
        case .rain: return L("Niederschlag")
        }
    }

    var source: WeatherSource {
        get { return WeatherSource(rawValue: UserDefaults.standard.string(forKey: "weatherSource." + rawValue) ?? "") ?? .station }
        nonmutating set { UserDefaults.standard.set(newValue.rawValue, forKey: "weatherSource." + rawValue) }
    }
}

// MARK: - Daten

struct WeatherHour {
    let date: Date
    let temp: Double?
    let icon: String
    let precip: Double?
    let probability: Int?
}

struct WeatherDay {
    let date: Date
    let min: Double
    let max: Double
    let icon: String
    let precip: Double
    let probability: Int?
}

/// Aktuelle Werte vom DWD (Bright Sky `current_weather`, Stationsbeobachtungen).
struct DWDNow {
    var temp: Double?
    var icon = "cloudy"
    var wind: Double?        // km/h
    var windDir: Double?
    var gust: Double?        // km/h
    var humidity: Double?
    var pressure: Double?
    var dewPoint: Double?
    var precip60: Double?
    var visibility: Double?  // m
    var station = ""
}

/// Wittboy WS90 über die SDR-Zentrale (`/api/wetter/jetzt`).
struct StationNow {
    var temp: Double?
    var feels: Double?
    var wind: Double?        // km/h
    var windDir: Double?
    var gust: Double?        // km/h (aktuelle Böe)
    var gustDay: Double?
    var humidity: Double?
    var pressure: Double?
    var trend = ""
    var dewPoint: Double?
    var rainRate: Double?
    var rainDay: Double?
    var uv: Double?
    var solar: Double?
    var sunrise: Date?
    var sunset: Date?
    var forecastText = ""
    var age: Double = 0
}

struct WeatherData {
    var place = ""
    var dwd: DWDNow?
    var station: StationNow?
    var hours: [WeatherHour] = []
    var days: [WeatherDay] = []
    /// Niederschlag heute bisher (DWD, Summe der vergangenen Stunden).
    var dwdRainToday: Double?
    var updated = Date()
}

struct RadarFrame {
    let date: Date
    let image: UIImage
    let forecast: Bool
}

struct RadarData {
    var frames: [RadarFrame] = []
    var base: UIImage?
    /// Position des Orts im Bild (0…1).
    var position = CGPoint(x: 0.5, y: 0.5)
}

// MARK: - Dienst

final class WeatherService {
    static let shared = WeatherService()

    private(set) var data: WeatherData?
    private(set) var radar: RadarData?
    private(set) var loading = false
    private var radarLoaded = Date.distantPast
    private let work = DispatchQueue(label: "weather", qos: .userInitiated)
    private let iso: ISO8601DateFormatter = ISO8601DateFormatter()
    private let geocoder = CLGeocoder()

    /// Fallback, wenn der Pi seinen Standort nicht liefert: Lübeck.
    private var coordinate: CLLocationCoordinate2D {
        let d = UserDefaults.standard
        if d.object(forKey: "weatherLat") != nil {
            return CLLocationCoordinate2D(latitude: d.double(forKey: "weatherLat"), longitude: d.double(forKey: "weatherLon"))
        }
        return CLLocationCoordinate2D(latitude: 53.866, longitude: 10.687)
    }

    var isStale: Bool { return data.map { Date().timeIntervalSince($0.updated) > 600 } ?? true }

    /// Alles neu laden (Standort → DWD + Station parallel). `completion` auf dem Main-Thread.
    func refresh(_ completion: @escaping () -> Void) {
        guard !loading else { return }
        loading = true
        fetchPi("api/standort") { [weak self] json, reached in
            guard let self = self else { return }
            if let lat = (json?["lat"] as? NSNumber)?.doubleValue, let lon = (json?["lon"] as? NSNumber)?.doubleValue {
                UserDefaults.standard.set(lat, forKey: "weatherLat")
                UserDefaults.standard.set(lon, forKey: "weatherLon")
            }
            self.loadAll(atHome: reached, completion)
        }
    }

    /// Nur die Station (alle 30 s, solange die Wetter-App offen ist). Antwortet sie nicht mehr (Haus verlassen),
    /// gelten sofort die DWD-Werte statt der letzten von zu Hause.
    func refreshStation(_ completion: @escaping () -> Void) {
        fetchPi("api/wetter/jetzt") { [weak self] json, _ in
            guard let self = self, var d = self.data else { return }
            d.station = json.flatMap { self.parseStation($0) }
            self.data = d
            completion()
        }
    }

    /// `atHome: false` = der Pi antwortet nicht, dann gar nicht erst nach der Station fragen.
    private func loadAll(atHome: Bool, _ completion: @escaping () -> Void) {
        let c = coordinate
        let group = DispatchGroup()
        var result = data ?? WeatherData()
        let ll = String(format: "lat=%.4f&lon=%.4f", c.latitude, c.longitude)

        group.enter()
        fetchJSON(URL(string: "https://api.brightsky.dev/current_weather?\(ll)&tz=Europe/Berlin")) { [weak self] json in
            if let j = json, let n = self?.parseCurrent(j) { result.dwd = n }
            group.leave()
        }

        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Europe/Berlin")
        let today = Calendar.current.startOfDay(for: Date())
        let last = Calendar.current.date(byAdding: .day, value: 10, to: today) ?? today
        group.enter()
        fetchJSON(URL(string: "https://api.brightsky.dev/weather?\(ll)&date=\(f.string(from: today))&last_date=\(f.string(from: last))&tz=Europe/Berlin")) { [weak self] json in
            if let j = json, let self = self { self.parseForecast(j, into: &result) }
            group.leave()
        }

        result.station = nil
        if atHome {
            group.enter()
            fetchPi("api/wetter/jetzt") { [weak self] json, _ in
                if let s = json.flatMap({ self?.parseStation($0) }) { result.station = s }
                group.leave()
            }
        }

        group.enter()
        geocoder.reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)) { marks, _ in
            if let name = marks?.first?.locality ?? marks?.first?.name { result.place = name }
            group.leave()
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            result.updated = Date()
            if result.place.isEmpty { result.place = result.dwd?.station ?? L("Wetter") }
            self.data = result
            self.loading = false
            completion()
        }
    }

    // MARK: Radar (DWD-Radarverbund über Bright Sky, Karte vom DWD-Geoserver)

    func loadRadar(force: Bool = false, _ completion: @escaping () -> Void) {
        if !force, radar != nil, Date().timeIntervalSince(radarLoaded) < 300 { return completion() }
        let c = coordinate
        let url = URL(string: String(format: "https://api.brightsky.dev/radar?lat=%.4f&lon=%.4f&distance=60000&format=plain&tz=Europe/Berlin",
                                     c.latitude, c.longitude))!
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self, let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                return DispatchQueue.main.async(execute: completion)
            }
            self.work.async {
                var r = RadarData()
                let now = Date()
                for f in (json["radar"] as? [[String: Any]]) ?? [] {
                    guard let ts = f["timestamp"] as? String, let date = self.iso.date(from: ts),
                          let grid = f["precipitation_5"] as? [[NSNumber]],
                          let img = WeatherService.radarImage(grid) else { continue }
                    r.frames.append(RadarFrame(date: date, image: img, forecast: date > now))
                }
                if let pos = json["latlon_position"] as? [String: Any],
                   let x = (pos["x"] as? NSNumber)?.doubleValue, let y = (pos["y"] as? NSNumber)?.doubleValue,
                   let n = ((json["radar"] as? [[String: Any]])?.first?["precipitation_5"] as? [[Any]])?.count, n > 0 {
                    r.position = CGPoint(x: x / Double(n), y: y / Double(n))
                }
                // Grundkarte: Kreise + Küste, gleiche Ausdehnung wie das Radarbild.
                let corners = ((json["geometry"] as? [String: Any])?["coordinates"] as? [[NSNumber]]) ?? []
                let lons = corners.compactMap { $0.first?.doubleValue }, lats = corners.compactMap { $0.last?.doubleValue }
                if let w = lons.min(), let e = lons.max(), let s = lats.min(), let n = lats.max(),
                   let map = URL(string: String(format: "https://maps.dwd.de/geoserver/dwd/wms?service=WMS&version=1.1.1&request=GetMap&layers=dwd:Warngebiete_Kreise&styles=&srs=EPSG:4326&bbox=%.5f,%.5f,%.5f,%.5f&width=480&height=480&format=image/png", w, s, e, n)),
                   let mapData = try? Data(contentsOf: map) {
                    r.base = UIImage(data: mapData)
                }
                DispatchQueue.main.async {
                    if !r.frames.isEmpty {
                        self.radar = r
                        self.radarLoaded = Date()
                    }
                    completion()
                }
            }
        }.resume()
    }

    /// Radarraster (0,01 mm je 5 min, erste Zeile = Norden) → Bild mit Farbskala wie in Wetter-Apps.
    private static func radarImage(_ grid: [[NSNumber]]) -> UIImage? {
        let h = grid.count
        guard h > 0, let w = grid.first?.count, w > 0 else { return nil }
        var pixels = [UInt32](repeating: 0, count: w * h)
        for y in 0..<h {
            let row = grid[y]
            for x in 0..<min(w, row.count) {
                let mmh = row[x].doubleValue * 0.12
                pixels[y * w + x] = radarColor(mmh)
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let image: CGImage? = pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space, bitmapInfo: info) else { return nil }
            return ctx.makeImage()
        }
        return image.map { UIImage(cgImage: $0) }
    }

    /// RGBA (vormultipliziert, Big Endian) je Regenstärke in mm/h.
    private static func radarColor(_ mmh: Double) -> UInt32 {
        let c: (r: Double, g: Double, b: Double, a: Double)
        switch mmh {
        case ..<0.1: return 0
        case ..<0.5: c = (0.55, 0.78, 1.0, 0.55)
        case ..<1.5: c = (0.25, 0.55, 1.0, 0.7)
        case ..<3: c = (0.1, 0.75, 0.35, 0.78)
        case ..<6: c = (0.95, 0.85, 0.1, 0.82)
        case ..<12: c = (1.0, 0.55, 0.05, 0.85)
        case ..<25: c = (0.95, 0.15, 0.1, 0.88)
        default: c = (0.85, 0.2, 0.85, 0.9)
        }
        let r = UInt32(c.r * c.a * 255), g = UInt32(c.g * c.a * 255), b = UInt32(c.b * c.a * 255), a = UInt32(c.a * 255)
        // Speicherreihenfolge R G B A → als UInt32 (Little Endian) umgekehrt zusammensetzen.
        return (a << 24) | (b << 16) | (g << 8) | r
    }

    // MARK: Parsen

    private func parseCurrent(_ j: [String: Any]) -> DWDNow? {
        guard let w = j["weather"] as? [String: Any] else { return nil }
        func num(_ k: String) -> Double? { return (w[k] as? NSNumber)?.doubleValue }
        var n = DWDNow()
        n.temp = num("temperature")
        n.icon = w["icon"] as? String ?? "cloudy"
        n.wind = num("wind_speed_10") ?? num("wind_speed_30")
        n.windDir = num("wind_direction_10") ?? num("wind_direction_30")
        n.gust = num("wind_gust_speed_10") ?? num("wind_gust_speed_30")
        n.humidity = num("relative_humidity")
        n.pressure = num("pressure_msl")
        n.dewPoint = num("dew_point")
        n.precip60 = num("precipitation_60")
        n.visibility = num("visibility")
        n.station = ((j["sources"] as? [[String: Any]])?.first?["station_name"] as? String)?.capitalized ?? ""
        return n
    }

    private func parseForecast(_ j: [String: Any], into result: inout WeatherData) {
        let now = Date()
        var all: [(date: Date, temp: Double?, icon: String, precip: Double?, prob: Int?)] = []
        for w in (j["weather"] as? [[String: Any]]) ?? [] {
            guard let ts = w["timestamp"] as? String, let date = iso.date(from: ts) else { continue }
            let prob = (w["precipitation_probability"] as? NSNumber)?.intValue
            all.append((date, (w["temperature"] as? NSNumber)?.doubleValue, w["icon"] as? String ?? "cloudy",
                        (w["precipitation"] as? NSNumber)?.doubleValue, prob))
        }
        guard !all.isEmpty else { return }
        let hourStart = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        result.hours = all.filter { $0.date >= hourStart }.prefix(25).map {
            WeatherHour(date: $0.date, temp: $0.temp, icon: $0.icon, precip: $0.precip, probability: $0.prob)
        }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        result.dwdRainToday = all.filter { $0.date >= todayStart && $0.date <= now }.compactMap { $0.precip }.reduce(0, +)
        var days: [WeatherDay] = []
        let grouped = Dictionary(grouping: all) { cal.startOfDay(for: $0.date) }
        for day in grouped.keys.sorted() where day >= todayStart {
            let hours = grouped[day] ?? []
            let temps = hours.compactMap { $0.temp }
            guard temps.count >= 12, let lo = temps.min(), let hi = temps.max() else { continue }
            let precip = hours.compactMap { $0.precip }.reduce(0, +)
            let prob = hours.compactMap { $0.prob }.max()
            days.append(WeatherDay(date: day, min: lo, max: hi, icon: WeatherService.dayIcon(hours.map { ($0.date, $0.icon) }, precip: precip),
                                   precip: precip, probability: prob))
        }
        result.days = days
    }

    /// Tagessymbol: Gewitter/Schnee/Regen, wenn tagsüber vorhanden, sonst das häufigste Tagsymbol.
    private static func dayIcon(_ hours: [(Date, String)], precip: Double) -> String {
        let day = hours.filter { (8...19).contains(Calendar.current.component(.hour, from: $0.0)) }.map { $0.1 }
        let list = day.isEmpty ? hours.map { $0.1 } : day
        for strong in ["thunderstorm", "hail", "snow", "sleet"] where list.filter({ $0 == strong }).count >= 2 { return strong }
        if precip >= 1 && list.filter({ $0 == "rain" }).count >= 2 { return "rain" }
        let counts = Dictionary(grouping: list.filter { $0 != "rain" || precip >= 1 }) { $0 }.mapValues { $0.count }
        let best = counts.max { $0.value < $1.value }?.key ?? "cloudy"
        return best.replacingOccurrences(of: "-night", with: "-day")
    }

    private func parseStation(_ j: [String: Any]) -> StationNow? {
        guard j["da"] as? Bool == true, let w = j["werte"] as? [String: Any] else { return nil }
        let a = j["abgeleitet"] as? [String: Any] ?? [:]
        func num(_ d: [String: Any], _ k: String) -> Double? { return (d[k] as? NSNumber)?.doubleValue }
        var s = StationNow()
        s.temp = num(w, "temperature_C")
        s.feels = num(a, "gefuehlt")
        s.wind = num(w, "wind_avg_m_s").map { $0 * 3.6 }
        s.windDir = num(w, "wind_dir_10m_deg") ?? num(w, "wind_dir_deg")
        s.gust = num(w, "wind_max_m_s").map { $0 * 3.6 }
        s.gustDay = num(w, "gust_day_m_s").map { $0 * 3.6 }
        s.humidity = num(w, "humidity")
        s.pressure = num(w, "pressure_rel_hPa")
        s.trend = a["druck_tendenz"] as? String ?? ""
        s.dewPoint = num(a, "taupunkt")
        s.rainRate = num(w, "rain_rate_mm_h")
        s.rainDay = num(w, "rain_day_mm")
        s.uv = num(w, "uv")
        s.solar = num(w, "solar_wm2")
        s.forecastText = (a["zambretti"] as? [String: Any])?["text"] as? String ?? ""
        s.age = num(j, "alter_s") ?? 0
        if let sun = j["sonne"] as? [String: Any] {
            s.sunrise = num(sun, "auf").map { Date(timeIntervalSince1970: $0) }
            s.sunset = num(sun, "unter").map { Date(timeIntervalSince1970: $0) }
        }
        return s
    }

    private func fetchJSON(_ url: URL?, _ completion: @escaping ([String: Any]?) -> Void) {
        guard let url = url else { return DispatchQueue.main.async { completion(nil) } }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let ok = ((response as? HTTPURLResponse)?.statusCode ?? 0) == 200
            let json = ok ? data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } : nil
            DispatchQueue.main.async { completion(json) }
        }.resume()
    }

    /// Anfrage an den Pi im Heimnetz, mit kurzer Wartezeit. `reached` = es kam überhaupt eine Antwort.
    private func fetchPi(_ path: String, _ completion: @escaping (_ json: [String: Any]?, _ reached: Bool) -> Void) {
        guard let url = PiRadio.hubURL?.appendingPathComponent(path) else {
            return DispatchQueue.main.async { completion(nil, false) }
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = code == 200 ? data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } : nil
            DispatchQueue.main.async { completion(json, code != 0) }
        }.resume()
    }

    // MARK: Werte je Quelle

    /// Wert für ein Feld laut Einstellung; ohne Stationsdaten automatisch DWD.
    func value(_ field: WeatherField) -> (value: Double?, source: WeatherSource) {
        let d = data
        let st = d?.station, dwd = d?.dwd
        let useStation = field.source == .station && st != nil
        switch field {
        case .temperature: return useStation ? (st?.temp, .station) : (dwd?.temp, .dwd)
        case .feelsLike:
            if useStation, let f = st?.feels { return (f, .station) }
            return (WeatherService.feelsLike(t: dwd?.temp, windKmh: dwd?.wind, humidity: dwd?.humidity), .dwd)
        case .wind: return useStation ? (st?.wind, .station) : (dwd?.wind, .dwd)
        case .gust: return useStation ? (st?.gust, .station) : (dwd?.gust, .dwd)
        case .humidity: return useStation ? (st?.humidity, .station) : (dwd?.humidity, .dwd)
        case .dewPoint: return useStation ? (st?.dewPoint, .station) : (dwd?.dewPoint, .dwd)
        case .pressure: return useStation ? (st?.pressure, .station) : (dwd?.pressure, .dwd)
        case .rain: return useStation ? (st?.rainDay, .station) : (d?.dwdRainToday, .dwd)
        }
    }

    func windDirection(_ source: WeatherSource) -> Double? {
        return source == .station && data?.station != nil ? data?.station?.windDir : data?.dwd?.windDir
    }

    /// Aktuelles Symbol: DWD; regnet es laut eigener Station, wird daraus „Regen“.
    var currentIcon: String {
        var icon = data?.dwd?.icon ?? data?.hours.first?.icon ?? "cloudy"
        if WeatherField.rain.source == .station, let rate = data?.station?.rainRate, rate >= 0.1,
           !["rain", "sleet", "snow", "hail", "thunderstorm"].contains(icon) {
            icon = "rain"
        }
        return icon
    }

    /// Windchill (≤ 10 °C, Wind > 4,8 km/h) bzw. Hitzeindex (≥ 27 °C), sonst Lufttemperatur.
    static func feelsLike(t: Double?, windKmh: Double?, humidity: Double?) -> Double? {
        guard let t = t else { return nil }
        if t <= 10, let v = windKmh, v > 4.8 {
            let p = pow(v, 0.16)
            return 13.12 + 0.6215 * t - 11.37 * p + 0.3965 * t * p
        }
        if t >= 27, let rh = humidity {
            let tf = t * 9 / 5 + 32
            let hi = -42.379 + 2.04901523 * tf + 10.14333127 * rh - 0.22475541 * tf * rh - 0.00683783 * tf * tf
                - 0.05481717 * rh * rh + 0.00122874 * tf * tf * rh + 0.00085282 * tf * rh * rh - 0.00000199 * tf * tf * rh * rh
            return (hi - 32) * 5 / 9
        }
        return t
    }

    static func conditionText(_ icon: String) -> String {
        switch icon {
        case "clear-day": return L("Sonnig")
        case "clear-night": return L("Klar")
        case "partly-cloudy-day", "partly-cloudy-night": return L("Teilweise bewölkt")
        case "cloudy": return L("Bewölkt")
        case "fog": return L("Nebel")
        case "wind": return L("Windig")
        case "rain": return L("Regen")
        case "sleet": return L("Schneeregen")
        case "snow": return L("Schnee")
        case "hail": return L("Hagel")
        case "thunderstorm": return L("Gewitter")
        default: return L("Bewölkt")
        }
    }

    static func compass(_ deg: Double) -> String {
        let names = Language.effective == .en ? ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
                                               : ["N", "NO", "O", "SO", "S", "SW", "W", "NW"]
        return names[Int((deg / 45).rounded()) % 8]
    }
}

// MARK: - Farbige Wettersymbole

enum WeatherIcons {
    private static var cache: [String: UIImage] = [:]

    static func image(_ icon: String, size: CGFloat) -> UIImage {
        let key = "\(icon)-\(Int(size))"
        if let img = cache[key] { return img }
        let img = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
            draw(icon, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        cache[key] = img
        return img
    }

    private static let sunColor = UIColor(red: 1.0, green: 0.8, blue: 0.15, alpha: 1)
    private static let moonColor = UIColor(white: 0.95, alpha: 1)
    private static let cloudColor = UIColor(white: 1, alpha: 0.95)
    private static let darkCloud = UIColor(white: 0.78, alpha: 1)
    private static let dropColor = UIColor(red: 0.35, green: 0.72, blue: 1.0, alpha: 1)

    private static func draw(_ icon: String, in r: CGRect) {
        switch icon {
        case "clear-day": sun(in: r.insetBy(dx: r.width * 0.08, dy: r.height * 0.08))
        case "clear-night": moon(in: r.insetBy(dx: r.width * 0.16, dy: r.height * 0.16))
        case "partly-cloudy-day":
            sun(in: CGRect(x: r.minX + r.width * 0.02, y: r.minY + r.height * 0.04, width: r.width * 0.6, height: r.height * 0.6))
            cloud(in: CGRect(x: r.minX + r.width * 0.22, y: r.minY + r.height * 0.3, width: r.width * 0.76, height: r.height * 0.6), color: cloudColor)
        case "partly-cloudy-night":
            moon(in: CGRect(x: r.minX + r.width * 0.08, y: r.minY + r.height * 0.06, width: r.width * 0.46, height: r.height * 0.46))
            cloud(in: CGRect(x: r.minX + r.width * 0.22, y: r.minY + r.height * 0.3, width: r.width * 0.76, height: r.height * 0.6), color: cloudColor)
        case "fog":
            cloud(in: CGRect(x: r.minX + r.width * 0.08, y: r.minY + r.height * 0.06, width: r.width * 0.84, height: r.height * 0.6), color: darkCloud)
            let p = UIBezierPath()
            for (i, y) in [0.74, 0.88].enumerated() {
                let inset = CGFloat(i) * r.width * 0.12
                p.move(to: CGPoint(x: r.minX + r.width * 0.14 + inset, y: r.minY + r.height * CGFloat(y)))
                p.addLine(to: CGPoint(x: r.maxX - r.width * 0.14 - inset, y: r.minY + r.height * CGFloat(y)))
            }
            p.lineWidth = max(1.5, r.width * 0.07)
            p.lineCapStyle = .round
            UIColor(white: 0.85, alpha: 1).setStroke()
            p.stroke()
        case "wind":
            let p = UIBezierPath()
            for (i, len) in [0.7, 0.85, 0.55].enumerated() {
                let y = r.minY + r.height * (0.32 + CGFloat(i) * 0.18)
                p.move(to: CGPoint(x: r.minX + r.width * 0.1, y: y))
                p.addLine(to: CGPoint(x: r.minX + r.width * CGFloat(len), y: y))
                p.addArc(withCenter: CGPoint(x: r.minX + r.width * CGFloat(len), y: y - r.height * 0.07),
                         radius: r.height * 0.07, startAngle: .pi / 2, endAngle: -.pi / 2 * 1.6, clockwise: false)
            }
            p.lineWidth = max(1.5, r.width * 0.07)
            p.lineCapStyle = .round
            cloudColor.setStroke()
            p.stroke()
        case "rain", "sleet", "snow", "hail", "thunderstorm":
            let dark = icon == "thunderstorm"
            cloud(in: CGRect(x: r.minX + r.width * 0.06, y: r.minY + r.height * 0.02, width: r.width * 0.88, height: r.height * 0.62),
                  color: dark ? UIColor(white: 0.6, alpha: 1) : darkCloud)
            if icon == "thunderstorm" {
                let b = UIBezierPath()
                b.move(to: CGPoint(x: r.minX + r.width * 0.56, y: r.minY + r.height * 0.5))
                b.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.minY + r.height * 0.76))
                b.addLine(to: CGPoint(x: r.minX + r.width * 0.52, y: r.minY + r.height * 0.76))
                b.addLine(to: CGPoint(x: r.minX + r.width * 0.42, y: r.maxY - r.height * 0.02))
                b.addLine(to: CGPoint(x: r.minX + r.width * 0.68, y: r.minY + r.height * 0.68))
                b.addLine(to: CGPoint(x: r.minX + r.width * 0.54, y: r.minY + r.height * 0.68))
                b.close()
                sunColor.setFill()
                b.fill()
                return
            }
            for i in 0..<3 {
                let x = r.minX + r.width * (0.3 + CGFloat(i) * 0.2)
                let y = r.minY + r.height * (i == 1 ? 0.76 : 0.72)
                let flake = icon == "snow" || (icon == "sleet" && i == 1)
                if flake || icon == "hail" {
                    let d = r.width * (icon == "hail" ? 0.11 : 0.1)
                    UIColor.white.setFill()
                    UIBezierPath(ovalIn: CGRect(x: x - d / 2, y: y + r.height * 0.06, width: d, height: d)).fill()
                } else {
                    let p = UIBezierPath()
                    p.move(to: CGPoint(x: x + r.width * 0.04, y: y))
                    p.addLine(to: CGPoint(x: x - r.width * 0.04, y: y + r.height * 0.2))
                    p.lineWidth = max(1.5, r.width * 0.07)
                    p.lineCapStyle = .round
                    dropColor.setStroke()
                    p.stroke()
                }
            }
        default:
            cloud(in: CGRect(x: r.minX + r.width * 0.04, y: r.minY + r.height * 0.16, width: r.width * 0.92, height: r.height * 0.66), color: cloudColor)
        }
    }

    private static func sun(in r: CGRect) {
        let c = CGPoint(x: r.midX, y: r.midY)
        let core = r.width * 0.26
        sunColor.setFill()
        UIBezierPath(ovalIn: CGRect(x: c.x - core, y: c.y - core, width: core * 2, height: core * 2)).fill()
        let rays = UIBezierPath()
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4
            rays.move(to: CGPoint(x: c.x + cos(a) * r.width * 0.36, y: c.y + sin(a) * r.width * 0.36))
            rays.addLine(to: CGPoint(x: c.x + cos(a) * r.width * 0.48, y: c.y + sin(a) * r.width * 0.48))
        }
        rays.lineWidth = max(1.2, r.width * 0.07)
        rays.lineCapStyle = .round
        sunColor.setStroke()
        rays.stroke()
    }

    private static func moon(in r: CGRect) {
        let p = UIBezierPath(ovalIn: r)
        p.append(UIBezierPath(ovalIn: r.offsetBy(dx: r.width * 0.32, dy: -r.height * 0.18)))
        p.usesEvenOddFillRule = true
        moonColor.setFill()
        p.addClip()
        UIBezierPath(ovalIn: r).fill()
        UIGraphicsGetCurrentContext()?.resetClip()
    }

    private static func cloud(in r: CGRect, color: UIColor) {
        color.setFill()
        UIBezierPath(ovalIn: CGRect(x: r.minX + r.width * 0.08, y: r.minY + r.height * 0.36, width: r.width * 0.4, height: r.height * 0.5)).fill()
        UIBezierPath(ovalIn: CGRect(x: r.minX + r.width * 0.28, y: r.minY + r.height * 0.1, width: r.width * 0.48, height: r.height * 0.66)).fill()
        UIBezierPath(ovalIn: CGRect(x: r.minX + r.width * 0.56, y: r.minY + r.height * 0.36, width: r.width * 0.36, height: r.height * 0.46)).fill()
        UIBezierPath(roundedRect: CGRect(x: r.minX + r.width * 0.12, y: r.minY + r.height * 0.56, width: r.width * 0.76, height: r.height * 0.3),
                     cornerRadius: r.height * 0.15).fill()
    }
}

// MARK: - Radaransicht

/// Karte + animiertes Niederschlagsradar (letzte Stunde + Vorhersage), Ort als Punkt.
final class RadarView: UIView {
    private let base = UIImageView()
    private let rain = UIImageView()
    private let dot = CALayer()
    private let ring = CALayer()
    private let timeLabel = UILabel()
    private let timeline = CALayer()
    private let marker = CALayer()
    private let nowMark = CALayer()
    private let empty = UILabel()
    private var timer: Timer?
    private(set) var index = 0
    var playing = true { didSet { schedule() } }
    private let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = UIColor(red: 0.62, green: 0.75, blue: 0.55, alpha: 1)
        base.contentMode = .scaleToFill
        base.alpha = 0.85
        rain.contentMode = .scaleToFill
        rain.layer.magnificationFilter = .linear
        [base, rain].forEach(addSubview)
        ring.backgroundColor = UIColor.white.cgColor
        dot.backgroundColor = UIColor(red: 0.15, green: 0.5, blue: 1, alpha: 1).cgColor
        layer.addSublayer(ring)
        layer.addSublayer(dot)
        timeLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        timeLabel.textColor = .white
        timeLabel.textAlignment = .center
        timeLabel.backgroundColor = UIColor(white: 0, alpha: 0.45)
        timeLabel.layer.cornerRadius = 8
        timeLabel.clipsToBounds = true
        addSubview(timeLabel)
        timeline.backgroundColor = UIColor(white: 0, alpha: 0.35).cgColor
        marker.backgroundColor = UIColor.white.cgColor
        nowMark.backgroundColor = UIColor(white: 1, alpha: 0.6).cgColor
        [timeline, nowMark, marker].forEach { layer.addSublayer($0) }
        empty.text = L("Radar wird geladen…")
        empty.textColor = .white
        empty.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        empty.textAlignment = .center
        addSubview(empty)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { timer?.invalidate() }

    var frames: [RadarFrame] { return WeatherService.shared.radar?.frames ?? [] }

    func reload() {
        let r = WeatherService.shared.radar
        base.image = r?.base
        empty.isHidden = !(r?.frames.isEmpty ?? true)
        if let now = frames.lastIndex(where: { !$0.forecast }), index == 0 { index = now }
        show()
        schedule()
        setNeedsLayout()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func step(_ delta: Int) {
        guard !frames.isEmpty else { return }
        index = max(0, min(frames.count - 1, index + delta))
        show()
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard playing, frames.count > 1, window != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.index = (self.index + 1) % self.frames.count
            self.show()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else { schedule() }
    }

    private func show() {
        guard index < frames.count else { return }
        let f = frames[index]
        rain.image = f.image
        let now = frames.lastIndex(where: { !$0.forecast }).map { frames[$0].date }
        if let n = now, abs(f.date.timeIntervalSince(n)) < 60 {
            timeLabel.text = "  " + L("Jetzt") + " · " + fmt.string(from: f.date) + "  "
        } else {
            timeLabel.text = "  " + fmt.string(from: f.date) + (f.forecast ? " · " + L("Vorhersage") : "") + "  "
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        base.frame = bounds
        rain.frame = bounds
        empty.frame = bounds
        let p = WeatherService.shared.radar?.position ?? CGPoint(x: 0.5, y: 0.5)
        let c = CGPoint(x: bounds.width * p.x, y: bounds.height * p.y)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)
        ring.cornerRadius = 7
        dot.frame = CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)
        dot.cornerRadius = 5
        let tlY = bounds.height - 10
        timeline.frame = CGRect(x: 12, y: tlY, width: bounds.width - 24, height: 4)
        timeline.cornerRadius = 2
        let n = max(1, frames.count - 1)
        let x = 12 + (bounds.width - 24) * CGFloat(index) / CGFloat(n)
        marker.frame = CGRect(x: x - 5, y: tlY - 3, width: 10, height: 10)
        marker.cornerRadius = 5
        if let now = frames.lastIndex(where: { !$0.forecast }) {
            let nx = 12 + (bounds.width - 24) * CGFloat(now) / CGFloat(n)
            nowMark.frame = CGRect(x: nx - 1, y: tlY - 4, width: 2, height: 12)
        }
        CATransaction.commit()
        let tw = ceil(timeLabel.sizeThatFits(CGSize(width: bounds.width, height: 20)).width)
        timeLabel.frame = CGRect(x: (bounds.width - tw) / 2, y: 8, width: tw, height: 20)
        marker.isHidden = frames.isEmpty
        timeline.isHidden = frames.isEmpty
        nowMark.isHidden = frames.isEmpty
        timeLabel.isHidden = frames.isEmpty
    }
}

/// Großes Radar: Rad/Wischen spult, Mitte = Abspielen/Anhalten.
final class RadarScreen: ScreenView {
    private let radar = RadarView()
    private let legend = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsToolbar = true
        backgroundColor = .black
        addSubview(radar)
        legend.font = UIFont.systemFont(ofSize: 11)
        legend.textColor = UIColor(white: 1, alpha: 0.75)
        legend.textAlignment = .center
        legend.numberOfLines = 2
        legend.text = L("DWD-Niederschlagsradar · letzte Stunde und Vorhersage") + "\n"
            + (Settings.deviceModel == .nano ? L("Antippen: Abspielen / Anhalten") : L("Rad: spulen · Mitte: Abspielen / Anhalten"))
        addSubview(legend)
        radar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(toggle)))
        radar.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(scrub(_:))))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return L("Radar") }
    override var slimToolbar: Bool { return true }
    override var allowsSwipeBack: Bool { return false }

    override func willAppear() {
        radar.reload()
        WeatherService.shared.loadRadar { [weak self] in self?.radar.reload() }
    }

    override func didDisappear() { radar.stop() }

    override func wheelRotated(_ delta: Int) -> Bool {
        radar.playing = false
        let before = radar.index
        radar.step(delta)
        return radar.index != before
    }

    override func centerPressed() { toggle() }

    @objc private func toggle() { radar.playing.toggle() }

    @objc private func scrub(_ g: UIPanGestureRecognizer) {
        radar.playing = false
        let n = radar.frames.count
        guard n > 1, radar.bounds.width > 0 else { return }
        let x = max(0, min(1, g.location(in: radar).x / radar.bounds.width))
        radar.step(Int((x * CGFloat(n - 1)).rounded()) - radar.index)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        let lh: CGFloat = 32
        let side = min(c.width, c.height - lh - 8)
        radar.frame = CGRect(x: c.minX + (c.width - side) / 2, y: c.minY + 4, width: side, height: side)
        legend.frame = CGRect(x: c.minX + 8, y: radar.frame.maxY + 4, width: c.width - 16, height: lh)
    }
}

// MARK: - Wetter-Bildschirm (Aufbau wie die Wetter-App von iOS)

final class WeatherScreen: ScreenView, UIScrollViewDelegate {
    private let background = CAGradientLayer()
    private let scroll = UIScrollView()
    private var hourScroll: UIScrollView?
    private let radar = RadarView()
    private var stationTimer: Timer?
    private var built = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsToolbar = true
        layer.insertSublayer(background, at: 0)
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        addSubview(scroll)
        radar.playing = true
        radar.isUserInteractionEnabled = false
        applyBackground()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { stationTimer?.invalidate() }

    override var title: String { return L("Wetter") }
    override var slimToolbar: Bool { return true }

    override func willAppear() {
        let s = WeatherService.shared
        if s.data == nil || s.isStale {
            s.refresh { [weak self] in self?.rebuild() }
        } else {
            // Daten sind noch frisch, aber vielleicht sind wir inzwischen nicht mehr zu Hause.
            s.refreshStation { [weak self] in self?.rebuild() }
        }
        s.loadRadar { [weak self] in self?.radar.reload() }
        rebuild()
        stationTimer?.invalidate()
        stationTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            WeatherService.shared.refreshStation { self?.rebuild() }
        }
    }

    override func didDisappear() {
        stationTimer?.invalidate()
        stationTimer = nil
        radar.stop()
    }

    // MARK: Bedienung

    override func wheelRotated(_ delta: Int) -> Bool {
        let maxY = max(0, scroll.contentSize.height - scroll.bounds.height)
        let y = max(0, min(maxY, scroll.contentOffset.y + CGFloat(delta) * 34))
        guard y != scroll.contentOffset.y else { return false }
        scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        return true
    }

    /// Mitte: neu laden.
    override func centerPressed() {
        host?.showToast(L("Aktualisiere…"))
        WeatherService.shared.refresh { [weak self] in
            self?.rebuild()
            self?.host?.showToast(L("Aktualisiert"))
        }
        WeatherService.shared.loadRadar(force: true) { [weak self] in self?.radar.reload() }
    }

    @objc private func openRadar() {
        host?.push(RadarScreen())
    }

    // MARK: Aufbau

    private func applyBackground() {
        let icon = WeatherService.shared.currentIcon
        let night = icon.hasSuffix("-night") || isNight
        let colors: [UIColor]
        switch (icon, night) {
        case ("clear-day", _), ("partly-cloudy-day", false):
            colors = [UIColor(red: 0.2, green: 0.47, blue: 0.85, alpha: 1), UIColor(red: 0.45, green: 0.7, blue: 0.95, alpha: 1)]
        case (_, true) where ["clear-night", "partly-cloudy-night"].contains(icon):
            colors = [UIColor(red: 0.04, green: 0.08, blue: 0.2, alpha: 1), UIColor(red: 0.16, green: 0.23, blue: 0.4, alpha: 1)]
        case (_, true):
            colors = [UIColor(red: 0.12, green: 0.15, blue: 0.2, alpha: 1), UIColor(red: 0.25, green: 0.3, blue: 0.37, alpha: 1)]
        default:
            colors = [UIColor(red: 0.36, green: 0.43, blue: 0.51, alpha: 1), UIColor(red: 0.56, green: 0.64, blue: 0.72, alpha: 1)]
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.colors = colors.map { $0.cgColor }
        CATransaction.commit()
    }

    private var isNight: Bool {
        if let st = WeatherService.shared.data?.station, let up = st.sunrise, let down = st.sunset {
            let now = Date()
            return now < up || now > down
        }
        let h = Calendar.current.component(.hour, from: Date())
        return h < 7 || h >= 17
    }

    private func rebuild() {
        let keepY = scroll.contentOffset.y
        let keepX = hourScroll?.contentOffset.x ?? 0
        scroll.subviews.forEach { $0.removeFromSuperview() }
        applyBackground()
        let W = bounds.width
        guard W > 0 else { return }
        built = true
        let s = WeatherService.shared
        let pad = round(W * 0.04)
        let cardW = W - 2 * pad
        var y: CGFloat = round(W * 0.03)

        guard let d = s.data else {
            let l = label(s.loading ? L("Wetter wird geladen…") : L("Keine Wetterdaten"), size: 15, weight: .medium)
            l.frame = CGRect(x: pad, y: 40, width: cardW, height: 22)
            l.textAlignment = .center
            scroll.addSubview(l)
            return
        }

        // Kopf: Ort, Temperatur, Wetterlage, Höchst/Tiefst
        let temp = s.value(.temperature)
        let today = d.days.first
        let place = label(d.place, size: round(W * 0.075), weight: .regular)
        let big = label(temp.value.map { "\(Int($0.rounded()))°" } ?? "–", size: round(W * 0.2), weight: .thin)
        let cond = label(WeatherService.conditionText(s.currentIcon), size: round(W * 0.05), weight: .medium)
        let hl = label(today.map { "H: \(Int($0.max.rounded()))°  T: \(Int($0.min.rounded()))°" } ?? "", size: round(W * 0.05), weight: .medium)
        for l in [place, big, cond, hl] {
            l.textAlignment = .center
            let h = ceil(l.font.lineHeight)
            l.frame = CGRect(x: pad, y: y, width: cardW, height: h)
            scroll.addSubview(l)
            y += h - (l === big ? round(W * 0.03) : 0)
        }
        y += round(W * 0.04)

        // Stündlich
        var card = makeCard(L("Stündliche Vorhersage"), x: pad, y: y, width: cardW)
        let hourH = round(W * 0.27)
        let hs = UIScrollView(frame: CGRect(x: 0, y: card.contentTop, width: cardW, height: hourH))
        hs.showsHorizontalScrollIndicator = false
        let colW = round(cardW / 6)
        let hf = DateFormatter()
        hf.dateFormat = "HH"
        for (i, h) in d.hours.enumerated() {
            let x = CGFloat(i) * colW
            let t = label(i == 0 ? L("Jetzt") : hf.string(from: h.date) + (Language.effective == .en ? "" : " " + L("Uhr")),
                          size: round(W * 0.038), weight: .semibold)
            t.textAlignment = .center
            t.frame = CGRect(x: x, y: 4, width: colW, height: ceil(t.font.lineHeight))
            let iconSide = round(colW * 0.62)
            let iv = UIImageView(image: WeatherIcons.image(i == 0 ? s.currentIcon : h.icon, size: iconSide))
            iv.frame = CGRect(x: x + (colW - iconSide) / 2, y: t.frame.maxY + 4, width: iconSide, height: iconSide)
            hs.addSubview(t)
            hs.addSubview(iv)
            if let p = h.probability, p >= 20 {
                let pl = label("\(p) %", size: round(W * 0.03), weight: .bold)
                pl.textColor = UIColor(red: 0.55, green: 0.82, blue: 1, alpha: 1)
                pl.textAlignment = .center
                pl.frame = CGRect(x: x, y: iv.frame.maxY - 2, width: colW, height: ceil(pl.font.lineHeight))
                hs.addSubview(pl)
            }
            let tv = i == 0 ? temp.value : h.temp
            let tl = label(tv.map { "\(Int($0.rounded()))°" } ?? "–", size: round(W * 0.045), weight: .semibold)
            tl.textAlignment = .center
            tl.frame = CGRect(x: x, y: hourH - ceil(tl.font.lineHeight) - 2, width: colW, height: ceil(tl.font.lineHeight))
            hs.addSubview(tl)
        }
        hs.contentSize = CGSize(width: CGFloat(d.hours.count) * colW, height: hourH)
        hs.contentOffset = CGPoint(x: min(keepX, max(0, hs.contentSize.width - cardW)), y: 0)
        card.view.addSubview(hs)
        hourScroll = hs
        y = finish(&card, height: hourH + 6) + pad

        // 10-Tage-Vorhersage
        card = makeCard(String(format: L("%d-Tage-Vorhersage"), d.days.count), x: pad, y: y, width: cardW)
        let rowH = round(W * 0.115)
        let lo = d.days.map { $0.min }.min() ?? 0, hi = d.days.map { $0.max }.max() ?? 1
        let wf = DateFormatter()
        wf.locale = Language.effective.locale
        wf.dateFormat = "EE"
        var ry = card.contentTop
        for (i, day) in d.days.enumerated() {
            if i > 0 {
                let sep = UIView(frame: CGRect(x: 10, y: ry, width: cardW - 20, height: 0.5))
                sep.backgroundColor = UIColor(white: 1, alpha: 0.2)
                card.view.addSubview(sep)
            }
            let name = label(i == 0 ? L("Heute") : wf.string(from: day.date).replacingOccurrences(of: ".", with: ""),
                             size: round(W * 0.045), weight: .semibold)
            name.frame = CGRect(x: 10, y: ry, width: cardW * 0.2, height: rowH)
            card.view.addSubview(name)
            let iconSide = round(rowH * 0.62)
            let iv = UIImageView(image: WeatherIcons.image(day.icon, size: iconSide))
            let ix = 10 + cardW * 0.2
            iv.frame = CGRect(x: ix, y: ry + (rowH - iconSide) / 2 - ((day.probability ?? 0) >= 20 ? 5 : 0), width: iconSide, height: iconSide)
            card.view.addSubview(iv)
            if let p = day.probability, p >= 20 {
                let pl = label("\(p) %", size: round(W * 0.026), weight: .bold)
                pl.textColor = UIColor(red: 0.55, green: 0.82, blue: 1, alpha: 1)
                pl.textAlignment = .center
                pl.frame = CGRect(x: ix - 6, y: iv.frame.maxY - 3, width: iconSide + 12, height: ceil(pl.font.lineHeight))
                card.view.addSubview(pl)
            }
            let tW = round(cardW * 0.12)
            let barX = ix + iconSide + 8 + tW, barW = cardW - barX - tW - 14
            let minL = label("\(Int(day.min.rounded()))°", size: round(W * 0.045), weight: .semibold)
            minL.textColor = UIColor(white: 1, alpha: 0.6)
            minL.textAlignment = .right
            minL.frame = CGRect(x: barX - tW - 4, y: ry, width: tW, height: rowH)
            let maxL = label("\(Int(day.max.rounded()))°", size: round(W * 0.045), weight: .semibold)
            maxL.textAlignment = .right
            maxL.frame = CGRect(x: barX + barW + 2, y: ry, width: tW, height: rowH)
            card.view.addSubview(minL)
            card.view.addSubview(maxL)
            card.view.addSubview(rangeBar(frame: CGRect(x: barX, y: ry + rowH / 2 - 2.5, width: barW, height: 5),
                                          lo: lo, hi: hi, from: day.min, to: day.max,
                                          now: i == 0 ? temp.value : nil))
            ry += rowH
        }
        y = finish(&card, height: ry - card.contentTop + 4) + pad

        // Radar
        card = makeCard(L("Niederschlagsradar"), x: pad, y: y, width: cardW)
        let rh = round(cardW * 0.75)
        radar.frame = CGRect(x: 0, y: card.contentTop, width: cardW, height: rh)
        card.view.addSubview(radar)
        let tap = UIButton(type: .custom)
        tap.frame = radar.frame
        tap.addTarget(self, action: #selector(openRadar), for: .touchUpInside)
        card.view.addSubview(tap)
        radar.reload()
        y = finish(&card, height: rh) + pad

        // Kacheln
        let tileW = (cardW - pad) / 2, tileH = round(tileW * 0.82)
        let tiles = makeTiles(d)
        for (i, t) in tiles.enumerated() {
            let tx = pad + CGFloat(i % 2) * (tileW + pad)
            let ty = y + CGFloat(i / 2) * (tileH + pad)
            scroll.addSubview(tile(t, frame: CGRect(x: tx, y: ty, width: tileW, height: tileH), W: W))
        }
        y += CGFloat((tiles.count + 1) / 2) * (tileH + pad)

        // Quellen
        let tf = DateFormatter()
        tf.dateFormat = "HH:mm"
        var foot = L("Vorhersage, Radar: Deutscher Wetterdienst") + "\n"
        if let st = d.station {
            foot += L("Wetterstation: Wittboy WS90") + " (\(PiRadio.hubName)) · " + L("vor") + " \(Int(st.age)) s\n"
        } else {
            foot += L("Wittboy nicht erreichbar – Werte vom DWD") + "\n"
        }
        if let st = d.dwd?.station, !st.isEmpty { foot += L("DWD-Station") + ": \(st) · " }
        foot += L("Aktualisiert") + " " + tf.string(from: d.updated)
        let fl = label(foot, size: round(W * 0.03), weight: .regular)
        fl.textColor = UIColor(white: 1, alpha: 0.65)
        fl.numberOfLines = 0
        fl.textAlignment = .center
        let fh = ceil(fl.sizeThatFits(CGSize(width: cardW, height: 400)).height)
        fl.frame = CGRect(x: pad, y: y, width: cardW, height: fh)
        scroll.addSubview(fl)
        y += fh + pad * 2

        scroll.contentSize = CGSize(width: W, height: y)
        scroll.contentOffset = CGPoint(x: 0, y: min(keepY, max(0, y - scroll.bounds.height)))
    }

    private struct Tile {
        let title: String
        let source: WeatherSource?
        let value: String
        let text: String
        var compass: Double? = nil
    }

    private func makeTiles(_ d: WeatherData) -> [Tile] {
        let s = WeatherService.shared
        func f(_ v: Double?, _ digits: Int = 0) -> String {
            guard let v = v else { return "–" }
            return digits == 0 ? "\(Int(v.rounded()))" : PiRadio.format((v * pow(10, Double(digits))).rounded() / pow(10, Double(digits)))
        }
        var tiles: [Tile] = []
        let t = s.value(.temperature), feel = s.value(.feelsLike)
        var feelText = L("Ähnlich wie die tatsächliche Temperatur.")
        if let a = feel.value, let b = t.value {
            if a < b - 1.5 { feelText = L("Der Wind lässt es kälter wirken.") }
            if a > b + 1.5 { feelText = L("Die Luftfeuchtigkeit lässt es wärmer wirken.") }
        }
        tiles.append(Tile(title: L("Gefühlt"), source: feel.source, value: f(feel.value) + "°", text: feelText))
        let wind = s.value(.wind), gust = s.value(.gust)
        let dir = s.windDirection(wind.source)
        tiles.append(Tile(title: L("Wind"), source: wind.source, value: f(wind.value) + " km/h",
                          text: (dir.map { WeatherService.compass($0) + " · " } ?? "") + L("Böen") + " " + f(gust.value) + " km/h"
                            + (gust.source != wind.source ? " (\(gust.source.name))" : ""),
                          compass: dir))
        let rain = s.value(.rain)
        var rainText = L("Heute bisher.")
        if rain.source == .station, let rate = d.station?.rainRate, rate > 0 {
            rainText = L("Gerade") + " " + f(rate, 1) + " mm/h."
        } else if let p = d.days.first?.precip {
            rainText = L("Heute erwartet") + ": " + f(p, 1) + " mm."
        }
        tiles.append(Tile(title: L("Niederschlag"), source: rain.source, value: f(rain.value, 1) + " mm", text: rainText))
        let hum = s.value(.humidity), dew = s.value(.dewPoint)
        tiles.append(Tile(title: L("Luftfeuchtigkeit"), source: hum.source, value: f(hum.value) + " %",
                          text: L("Taupunkt") + " " + f(dew.value) + "°" + (dew.source != hum.source ? " (\(dew.source.name))" : "")))
        let pr = s.value(.pressure)
        let trend = pr.source == .station ? (d.station?.trend ?? "") : ""
        tiles.append(Tile(title: L("Luftdruck"), source: pr.source, value: f(pr.value) + " hPa",
                          text: trend.isEmpty ? L("Auf Meereshöhe.") : trend.prefix(1).uppercased() + trend.dropFirst() + "."))
        if let st = d.station {
            let tf = DateFormatter()
            tf.dateFormat = "HH:mm"
            if let up = st.sunrise, let down = st.sunset {
                tiles.append(Tile(title: L("Sonne"), source: .station, value: tf.string(from: Date() < up ? up : down),
                                  text: (Date() < up ? L("Aufgang") : L("Untergang")) + " · "
                                    + (Date() < up ? L("Untergang") + " " + tf.string(from: down) : L("Aufgang") + " " + tf.string(from: up))))
            }
            if let uv = st.uv {
                let level = uv < 3 ? L("Niedrig") : uv < 6 ? L("Mäßig") : uv < 8 ? L("Hoch") : L("Sehr hoch")
                tiles.append(Tile(title: L("UV-Index"), source: .station, value: f(uv), text: level + (st.solar.map { " · \(Int($0)) W/m²" } ?? "")))
            }
            if !st.forecastText.isEmpty {
                tiles.append(Tile(title: L("Tendenz"), source: .station, value: "", text: st.forecastText + "."))
            }
        }
        if let v = d.dwd?.visibility {
            tiles.append(Tile(title: L("Sichtweite"), source: .dwd, value: f(v / 1000) + " km",
                              text: v >= 10000 ? L("Klare Sicht.") : v >= 2000 ? L("Leicht diesig.") : L("Schlechte Sicht.")))
        }
        return tiles
    }

    private func tile(_ t: Tile, frame: CGRect, W: CGFloat) -> UIView {
        let v = cardView(frame: frame)
        let head = label((t.title + (t.source.map { " · " + $0.name } ?? "")).uppercased(), size: round(W * 0.028), weight: .semibold)
        head.textColor = UIColor(white: 1, alpha: 0.6)
        head.frame = CGRect(x: 10, y: 8, width: frame.width - 20, height: ceil(head.font.lineHeight))
        v.addSubview(head)
        var top = head.frame.maxY + 4
        if !t.value.isEmpty {
            let val = label(t.value, size: round(W * 0.07), weight: .regular)
            val.adjustsFontSizeToFitWidth = true
            val.minimumScaleFactor = 0.6
            let vw = t.compass == nil ? frame.width - 20 : frame.width * 0.55
            val.frame = CGRect(x: 10, y: top, width: vw, height: ceil(val.font.lineHeight))
            v.addSubview(val)
            top = val.frame.maxY + 2
        }
        if let deg = t.compass {
            let side = min(frame.width * 0.36, frame.height * 0.45)
            v.addSubview(compassView(CGRect(x: frame.width - side - 10, y: head.frame.maxY + 4, width: side, height: side), deg: deg))
        }
        let txt = label(t.text, size: round(W * 0.032), weight: .regular)
        txt.numberOfLines = 0
        let th = min(frame.height - top - 6, ceil(txt.sizeThatFits(CGSize(width: frame.width - 20, height: 400)).height))
        txt.frame = CGRect(x: 10, y: max(top, frame.height - 8 - th), width: frame.width - 20, height: th)
        v.addSubview(txt)
        return v
    }

    /// Kompass mit Pfeil in Windrichtung (Pfeil zeigt, wohin der Wind weht).
    private func compassView(_ frame: CGRect, deg: Double) -> UIView {
        let v = UIView(frame: frame)
        let ring = CAShapeLayer()
        ring.path = UIBezierPath(ovalIn: v.bounds.insetBy(dx: 1, dy: 1)).cgPath
        ring.fillColor = nil
        ring.strokeColor = UIColor(white: 1, alpha: 0.4).cgColor
        ring.lineWidth = 1.5
        v.layer.addSublayer(ring)
        let n = label("N", size: max(8, frame.width * 0.2), weight: .bold)
        n.textAlignment = .center
        n.frame = CGRect(x: 0, y: 2, width: frame.width, height: ceil(n.font.lineHeight))
        n.textColor = UIColor(white: 1, alpha: 0.7)
        v.addSubview(n)
        let arrow = CAShapeLayer()
        let p = UIBezierPath()
        let c = CGPoint(x: frame.width / 2, y: frame.height / 2), r = frame.width * 0.38
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addLine(to: CGPoint(x: c.x - r * 0.28, y: c.y + r * 0.1))
        p.addLine(to: CGPoint(x: c.x, y: c.y - r * 0.05))
        p.addLine(to: CGPoint(x: c.x + r * 0.28, y: c.y + r * 0.1))
        p.close()
        p.move(to: CGPoint(x: c.x, y: c.y))
        p.addLine(to: CGPoint(x: c.x, y: c.y + r))
        arrow.path = p.cgPath
        arrow.fillColor = UIColor.white.cgColor
        arrow.strokeColor = UIColor.white.cgColor
        arrow.lineWidth = 2
        arrow.frame = v.bounds
        // Windrichtung = woher; Pfeil zeigt wohin (+180°).
        arrow.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat((deg + 180) * .pi / 180)))
        v.layer.addSublayer(arrow)
        return v
    }

    private func rangeBar(frame: CGRect, lo: Double, hi: Double, from: Double, to: Double, now: Double?) -> UIView {
        let v = UIView(frame: frame)
        v.backgroundColor = UIColor(white: 0, alpha: 0.2)
        v.layer.cornerRadius = frame.height / 2
        let span = max(1, hi - lo)
        let x0 = frame.width * CGFloat((from - lo) / span), x1 = frame.width * CGFloat((to - lo) / span)
        let g = CAGradientLayer()
        g.frame = CGRect(x: x0, y: 0, width: max(frame.height, x1 - x0), height: frame.height)
        g.cornerRadius = frame.height / 2
        g.startPoint = CGPoint(x: 0, y: 0.5)
        g.endPoint = CGPoint(x: 1, y: 0.5)
        g.colors = [tempColor(from).cgColor, tempColor(to).cgColor]
        v.layer.addSublayer(g)
        if let n = now {
            let d = frame.height + 3
            let x = frame.width * CGFloat((min(max(n, lo), hi) - lo) / span)
            let dot = CALayer()
            dot.frame = CGRect(x: x - d / 2, y: (frame.height - d) / 2, width: d, height: d)
            dot.cornerRadius = d / 2
            dot.backgroundColor = UIColor.white.cgColor
            dot.borderColor = UIColor(white: 0, alpha: 0.3).cgColor
            dot.borderWidth = 1
            v.layer.addSublayer(dot)
        }
        return v
    }

    private func tempColor(_ t: Double) -> UIColor {
        switch t {
        case ..<0: return UIColor(red: 0.45, green: 0.65, blue: 1, alpha: 1)
        case ..<8: return UIColor(red: 0.35, green: 0.85, blue: 0.9, alpha: 1)
        case ..<16: return UIColor(red: 0.55, green: 0.9, blue: 0.45, alpha: 1)
        case ..<24: return UIColor(red: 1, green: 0.82, blue: 0.25, alpha: 1)
        case ..<30: return UIColor(red: 1, green: 0.58, blue: 0.2, alpha: 1)
        default: return UIColor(red: 1, green: 0.3, blue: 0.25, alpha: 1)
        }
    }

    // MARK: Bausteine

    private struct Card {
        let view: UIView
        let contentTop: CGFloat
    }

    private func makeCard(_ title: String, x: CGFloat, y: CGFloat, width: CGFloat) -> Card {
        let v = cardView(frame: CGRect(x: x, y: y, width: width, height: 10))
        let W = bounds.width
        let head = label(title.uppercased(), size: round(W * 0.03), weight: .semibold)
        head.textColor = UIColor(white: 1, alpha: 0.6)
        head.frame = CGRect(x: 10, y: 8, width: width - 20, height: ceil(head.font.lineHeight))
        v.addSubview(head)
        let sep = UIView(frame: CGRect(x: 10, y: head.frame.maxY + 6, width: width - 20, height: 0.5))
        sep.backgroundColor = UIColor(white: 1, alpha: 0.25)
        v.addSubview(sep)
        scroll.addSubview(v)
        return Card(view: v, contentTop: sep.frame.maxY + 2)
    }

    /// Kartenhöhe festlegen, liefert die Unterkante.
    private func finish(_ card: inout Card, height: CGFloat) -> CGFloat {
        card.view.frame.size.height = card.contentTop + height
        return card.view.frame.maxY
    }

    private func cardView(frame: CGRect) -> UIView {
        let v = UIView(frame: frame)
        v.backgroundColor = UIColor(white: 0, alpha: 0.16)
        v.layer.cornerRadius = 12
        v.clipsToBounds = true
        scroll.addSubview(v)
        return v
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = UIFont.systemFont(ofSize: max(9, size), weight: weight)
        l.textColor = .white
        return l
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.frame = bounds
        CATransaction.commit()
        let c = contentRect
        let changed = scroll.frame.size.width != c.width
        scroll.frame = c
        if changed || !built { rebuild() }
    }
}

// MARK: - Einstellungen

extension Menus {
    /// Je Wert wählbar: Wittboy (eigene Station) oder DWD.
    static func weatherSettings() -> MenuScreen {
        return MenuScreen(title: L("Wetter")) {
            var items = WeatherField.allCases.map { (f: WeatherField) -> MenuItem in
                MenuItem(f.name)
                    .withDetail { f.source.name }
                    .withAccessory(.none)
                    .onSelect { host in
                        f.source = f.source == .station ? .dwd : .station
                        (host.topScreen as? MenuScreen)?.reload()
                    }
            }
            items.append(MenuItem(L("Alle von Wittboy"))
                .withIcon(Icons.settingsIcon(Icons.reset))
                .withAccessory(.none)
                .onSelect { host in
                    WeatherField.allCases.forEach { $0.source = .station }
                    (host.topScreen as? MenuScreen)?.reload()
                })
            items.append(MenuItem(L("Alle vom DWD"))
                .withIcon(Icons.settingsIcon(Icons.reset))
                .withAccessory(.none)
                .onSelect { host in
                    WeatherField.allCases.forEach { $0.source = .dwd }
                    (host.topScreen as? MenuScreen)?.reload()
                })
            items.append(MenuItem(L("Wetterstation"))
                .withSubtitle(L("Nur im Heimnetz, unterwegs automatisch DWD"))
                .withDetail { PiRadio.hubName }
                .withAccessory(.none)
                .asDisabled())
            return items
        }
    }
}
