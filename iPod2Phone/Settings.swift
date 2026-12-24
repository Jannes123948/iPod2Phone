import UIKit
import AudioToolbox

enum ScreenStyle: String, CaseIterable {
    case auto, light, dark

    var name: String {
        switch self {
        case .auto: return L("Automatisch")
        case .light: return L("Hell")
        case .dark: return L("Dunkel")
        }
    }
}

/// Akku-Anzeige in der Statusleiste.
enum BatteryStyle: String, CaseIterable {
    case icon, iconPercent, percent, hidden

    var name: String {
        switch self {
        case .icon: return L("Symbol")
        case .iconPercent: return L("Symbol + Prozent")
        case .percent: return L("Prozent")
        case .hidden: return L("Aus")
        }
    }

    var showsIcon: Bool { return self == .icon || self == .iconPercent }
    var showsPercent: Bool { return self == .percent || self == .iconPercent }
}

enum Settings {
    private static let defaults = UserDefaults.standard
    private static let keys = ["clickSound", "haptics", "deviceColor", "wheelColor", "accentColor",
                               "caseFinish", "screenStyle", "hideCloud", "albumsCoverFlow", "motionLight", "language", "batteryStyle", "edgeSmoothing", "playlistsLibrary", "lightCase", "lightScreen", "lightWheel",
                               "onlineLyrics", "deviceStyle", "holoBackground", "holoBeam", "holoAnimation", "keepScreenOn", "deviceModel", "holoBeams", "clockStyle"]

    static func registerDefaults() {
        defaults.register(defaults: [
            "clickSound": true,
            "haptics": true,
            "deviceColor": DeviceColor.black.rawValue,
            "wheelColor": WheelColor.auto.rawValue,
            "accentColor": AccentColor.blue.rawValue,
            "caseFinish": CaseFinish.classic.rawValue,
            "screenStyle": ScreenStyle.auto.rawValue,
            "hideCloud": false,
            "albumsCoverFlow": true,
            "motionLight": true,
            "language": Language.auto.rawValue,
            "batteryStyle": BatteryStyle.icon.rawValue,
            "edgeSmoothing": true,
            "playlistsLibrary": true,
            "lightCase": true,
            "lightScreen": true,
            "lightWheel": true,
            "onlineLyrics": true,
            "keepScreenOn": false,
            "deviceStyle": DeviceStyle.classic.rawValue,
            "deviceModel": DeviceModel.classic.rawValue,
            "holoBackground": HoloBackground.black.rawValue,
            "holoBeam": HoloBeam.cyan.rawValue,
            "holoAnimation": true,
            "holoBeams": true
        ])
    }

    static func reset() {
        keys.forEach { defaults.removeObject(forKey: $0) }
    }

    private static func bool(_ key: String) -> Bool { return defaults.bool(forKey: key) }

    private static func value<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
        return T(rawValue: defaults.string(forKey: key) ?? "") ?? fallback
    }

    static var clickSound: Bool {
        get { return bool("clickSound") }
        set { defaults.set(newValue, forKey: "clickSound") }
    }

    static var haptics: Bool {
        get { return bool("haptics") }
        set { defaults.set(newValue, forKey: "haptics") }
    }

    static var hideCloud: Bool {
        get { return bool("hideCloud") }
        set { defaults.set(newValue, forKey: "hideCloud") }
    }

    static var albumsCoverFlow: Bool {
        get { return bool("albumsCoverFlow") }
        set { defaults.set(newValue, forKey: "albumsCoverFlow") }
    }

    /// 3D-/Lichteffekt je Teil des Geräts.
    static var lightCase: Bool {
        get { return bool("lightCase") }
        set { defaults.set(newValue, forKey: "lightCase") }
    }

    static var lightScreen: Bool {
        get { return bool("lightScreen") }
        set { defaults.set(newValue, forKey: "lightScreen") }
    }

    static var lightWheel: Bool {
        get { return bool("lightWheel") }
        set { defaults.set(newValue, forKey: "lightWheel") }
    }

    /// Bewegungssensor: Glanz und Schatten wandern mit der Neigung des iPhones (sonst Ruhelage).
    static var motionLight: Bool {
        get { return bool("motionLight") }
        set { defaults.set(newValue, forKey: "motionLight") }
    }

    /// Wiedergabelisten: `true` = Apple-Music-Listen der Mediathek, `false` = eigene Listen (On-The-Go …).
    static var playlistsLibrary: Bool {
        get { return bool("playlistsLibrary") }
        set { defaults.set(newValue, forKey: "playlistsLibrary") }
    }

    /// Kantenglättung für gekippte Cover (Wiedergabe, Cover Flow).
    static var edgeSmoothing: Bool {
        get { return bool("edgeSmoothing") }
        set { defaults.set(newValue, forKey: "edgeSmoothing") }
    }

    /// Liedtext aus dem Internet (LRCLIB), wenn der Titel selbst keinen mitbringt.
    static var onlineLyrics: Bool {
        get { return bool("onlineLyrics") }
        set { defaults.set(newValue, forKey: "onlineLyrics") }
    }

    /// Bildschirm bleibt an (keine automatische Sperre), solange die App offen ist.
    static var keepScreenOn: Bool {
        get { return bool("keepScreenOn") }
        set {
            defaults.set(newValue, forKey: "keepScreenOn")
            applyKeepScreenOn()
        }
    }

    static func applyKeepScreenOn() {
        UIApplication.shared.isIdleTimerDisabled = keepScreenOn
    }

    /// Klassisch oder "Holo" (derselbe iPod als durchsichtiges 2D-Hologramm).
    static var deviceStyle: DeviceStyle {
        get { return value("deviceStyle", DeviceStyle.classic) }
        set { defaults.set(newValue.rawValue, forKey: "deviceStyle") }
    }

    /// iPod classic oder iPod nano (7. Generation).
    static var deviceModel: DeviceModel {
        get { return value("deviceModel", DeviceModel.classic) }
        set { defaults.set(newValue.rawValue, forKey: "deviceModel") }
    }

    static var holoBackground: HoloBackground {
        get { return value("holoBackground", HoloBackground.black) }
        set { defaults.set(newValue.rawValue, forKey: "holoBackground") }
    }

    static var holoBeam: HoloBeam {
        get { return value("holoBeam", HoloBeam.cyan) }
        set { defaults.set(newValue.rawValue, forKey: "holoBeam") }
    }

    /// Holo: Lichtkegel mit Strahlen aus der Unterkante.
    static var holoBeams: Bool {
        get { return bool("holoBeams") }
        set { defaults.set(newValue, forKey: "holoBeams") }
    }

    /// Schweben, Flackern und Abtastlinie der Projektion.
    static var holoAnimation: Bool {
        get { return bool("holoAnimation") }
        set { defaults.set(newValue, forKey: "holoAnimation") }
    }

    static var batteryStyle: BatteryStyle {
        get { return value("batteryStyle", BatteryStyle.icon) }
        set { defaults.set(newValue.rawValue, forKey: "batteryStyle") }
    }

    static var language: Language {
        get { return value("language", Language.auto) }
        set { defaults.set(newValue.rawValue, forKey: "language") }
    }

    static var deviceColor: DeviceColor {
        get { return value("deviceColor", DeviceColor.black) }
        set { defaults.set(newValue.rawValue, forKey: "deviceColor") }
    }

    static var wheelColor: WheelColor {
        get { return value("wheelColor", WheelColor.auto) }
        set { defaults.set(newValue.rawValue, forKey: "wheelColor") }
    }

    static var accentColor: AccentColor {
        get { return value("accentColor", AccentColor.blue) }
        set { defaults.set(newValue.rawValue, forKey: "accentColor") }
    }

    static var caseFinish: CaseFinish {
        get { return value("caseFinish", CaseFinish.classic) }
        set { defaults.set(newValue.rawValue, forKey: "caseFinish") }
    }

    static var screenStyle: ScreenStyle {
        get { return value("screenStyle", ScreenStyle.auto) }
        set { defaults.set(newValue.rawValue, forKey: "screenStyle") }
    }

    static var version: String {
        return Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    /// Codename des Releases (Einstellungen → Codename). Der Workflow liest ihn von hier für den Release-Titel.
    static let codename = "Polarstern"
}

/// Klick-Geräusch + Vibration für das Click Wheel.
/// Taptic Engine gibt es erst ab iPhone 7 – ältere Geräte bekommen einen Fallback.
enum Feedback {
    private enum Engine { case taptic, peekPop, legacy }

    private static let selection = UISelectionFeedbackGenerator()
    private static let impact = UIImpactFeedbackGenerator(style: .medium)

    static let modelIdentifier: String = {
        var info = utsname()
        uname(&info)
        return withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }()

    private static let engine: Engine = {
        let id = modelIdentifier
        guard id.hasPrefix("iPhone"),
              let majorText = id.dropFirst("iPhone".count).split(separator: ",").first,
              let major = Int(majorText) else { return .taptic }
        if major >= 9 { return .taptic }                              // iPhone 7 und neuer
        if id == "iPhone8,1" || id == "iPhone8,2" { return .peekPop }  // iPhone 6s / 6s Plus
        return .legacy                                                 // iPhone 6, SE, 5s …
    }()

    /// Ein Rad-Schritt. `haptic: false` = nur Klickgeräusch (z. B. Cover Flow, wie beim iPod).
    static func tick(haptic: Bool = true) {
        if haptic && Settings.haptics {
            switch engine {
            case .taptic:
                selection.selectionChanged()
                selection.prepare()
            case .peekPop:
                AudioServicesPlaySystemSound(1519)
            case .legacy:
                break // normale Vibration ist für jeden Rad-Schritt zu lang
            }
        }
        if Settings.clickSound { AudioServicesPlaySystemSound(1104) }
    }

    static func press() {
        if Settings.haptics {
            switch engine {
            case .taptic:
                impact.impactOccurred()
                impact.prepare()
            case .peekPop:
                AudioServicesPlaySystemSound(1520)
            case .legacy:
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            }
        }
        if Settings.clickSound { AudioServicesPlaySystemSound(1104) }
    }
}
