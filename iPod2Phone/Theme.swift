import UIKit
import CoreMotion

extension UIColor {
    convenience init(r: CGFloat, g: CGFloat, b: CGFloat) {
        self.init(red: r, green: g, blue: b, alpha: 1)
    }

    var luminance: CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            return 0.299 * r + 0.587 * g + 0.114 * b
        }
        var w: CGFloat = 0
        getWhite(&w, alpha: &a)
        return w
    }

    /// Helligkeit verschieben (-1 … 1).
    func adjusted(_ delta: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if getHue(&h, saturation: &s, brightness: &b, alpha: &a) {
            return UIColor(hue: h, saturation: s, brightness: max(0, min(1, b + delta)), alpha: a)
        }
        var w: CGFloat = 0
        getWhite(&w, alpha: &a)
        return UIColor(white: max(0, min(1, w + delta)), alpha: a)
    }
}

// MARK: - Auswahlmöglichkeiten unter Einstellungen → Darstellung

enum DeviceColor: String, CaseIterable {
    case silver, black, spaceGray, red, blue, green, gold, rose, purple

    var name: String {
        switch self {
        case .silver: return L("Silber")
        case .black: return L("Schwarz")
        case .spaceGray: return L("Space Grau")
        case .red: return L("Rot")
        case .blue: return L("Blau")
        case .green: return L("Grün")
        case .gold: return L("Gold")
        case .rose: return L("Rosé")
        case .purple: return L("Lila")
        }
    }

    var base: UIColor {
        switch self {
        case .silver: return UIColor(r: 0.86, g: 0.86, b: 0.87)
        case .black: return UIColor(r: 0.15, g: 0.15, b: 0.16)
        case .spaceGray: return UIColor(r: 0.38, g: 0.39, b: 0.41)
        case .red: return UIColor(r: 0.72, g: 0.09, b: 0.13)
        case .blue: return UIColor(r: 0.14, g: 0.36, b: 0.70)
        case .green: return UIColor(r: 0.30, g: 0.60, b: 0.32)
        case .gold: return UIColor(r: 0.86, g: 0.75, b: 0.54)
        case .rose: return UIColor(r: 0.93, g: 0.71, b: 0.71)
        case .purple: return UIColor(r: 0.45, g: 0.30, b: 0.66)
        }
    }

    var isDark: Bool { return base.luminance < 0.45 }
}

enum WheelColor: String, CaseIterable {
    case auto, white, black, gray

    var name: String {
        switch self {
        case .auto: return L("Automatisch")
        case .white: return L("Weiß")
        case .black: return L("Schwarz")
        case .gray: return L("Grau")
        }
    }
}

enum AccentColor: String, CaseIterable {
    case blue, green, orange, red, pink, purple, graphite

    var name: String {
        switch self {
        case .blue: return L("Blau")
        case .green: return L("Grün")
        case .orange: return L("Orange")
        case .red: return L("Rot")
        case .pink: return L("Pink")
        case .purple: return L("Lila")
        case .graphite: return L("Graphit")
        }
    }

    var color: UIColor {
        switch self {
        case .blue: return UIColor(r: 0.30, g: 0.58, b: 0.92)
        case .green: return UIColor(r: 0.28, g: 0.70, b: 0.34)
        case .orange: return UIColor(r: 0.97, g: 0.56, b: 0.14)
        case .red: return UIColor(r: 0.90, g: 0.24, b: 0.24)
        case .pink: return UIColor(r: 0.94, g: 0.34, b: 0.58)
        case .purple: return UIColor(r: 0.58, g: 0.38, b: 0.88)
        case .graphite: return UIColor(r: 0.50, g: 0.51, b: 0.55)
        }
    }
}

enum CaseFinish: String, CaseIterable {
    case classic, matte, glossy

    var name: String {
        switch self {
        case .classic: return L("Klassisch")
        case .matte: return L("Matt")
        case .glossy: return L("Glänzend")
        }
    }

    var amplitude: CGFloat {
        switch self {
        case .classic: return 0.10
        case .matte: return 0.03
        case .glossy: return 0.20
        }
    }

    /// Stärke des Lichteffekts (Glanz/Schatten beim Bewegen).
    var shine: CGFloat {
        switch self {
        case .classic: return 1.0
        case .matte: return 0.5
        case .glossy: return 1.7
        }
    }
}

// MARK: - Lichteffekt (Bewegungssensor)

/// Liest die Neigung des iPhones und meldet einen geglätteten Lichtversatz (-1 … 1).
/// x > 0: rechts nach unten gekippt, y > 0: flacher gehalten als normal.
final class MotionLight {
    var onChange: ((CGFloat, CGFloat) -> Void)?
    private let manager = CMMotionManager()
    private(set) var x: CGFloat = 0
    private(set) var y: CGFloat = 0

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self = self, let g = motion?.gravity else { return }
            // Normale Haltung: leicht nach hinten geneigt (gravity.y ≈ -0,7).
            let tx = max(-1, min(1, CGFloat(g.x) * 1.6))
            let ty = max(-1, min(1, CGFloat(g.y + 0.7) * 1.6))
            self.x += (tx - self.x) * 0.18
            self.y += (ty - self.y) * 0.18
            self.onChange?(self.x, self.y)
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }

    func reset() {
        x = 0
        y = 0
    }
}

// MARK: - Gehäuse + Rad

struct Theme {
    let bodyColors: [UIColor]
    let bodyLocations: [NSNumber]
    let bezel: UIColor
    let wheel: UIColor
    let wheelLabel: UIColor
    let centerTop: UIColor
    let centerBottom: UIColor
    let centerRim: UIColor
    let wheelShadowOpacity: Float

    static var current: Theme {
        let device = Settings.deviceColor
        let base = device.base
        let amp = Settings.caseFinish.amplitude
        let body = [base.adjusted(-amp * 0.6), base.adjusted(amp), base.adjusted(amp * 0.25), base.adjusted(-amp * 3)]

        let wheel: UIColor
        switch Settings.wheelColor {
        case .auto: wheel = device.isDark ? UIColor(white: 0.11, alpha: 1) : .white
        case .white: wheel = .white
        case .black: wheel = UIColor(white: 0.11, alpha: 1)
        case .gray: wheel = UIColor(white: 0.55, alpha: 1)
        }
        let lum = wheel.luminance
        let label: UIColor, top: UIColor, bottom: UIColor, rim: UIColor
        if lum < 0.3 {
            label = UIColor(white: 0.62, alpha: 1)
            top = UIColor(white: 0.17, alpha: 1); bottom = UIColor(white: 0.30, alpha: 1); rim = UIColor(white: 0.20, alpha: 1)
        } else if lum < 0.8 {
            label = UIColor(white: 0.92, alpha: 1)
            top = UIColor(white: 0.42, alpha: 1); bottom = UIColor(white: 0.62, alpha: 1); rim = UIColor(white: 0.48, alpha: 1)
        } else {
            label = UIColor(white: 0.40, alpha: 1)
            top = UIColor(white: 0.70, alpha: 1); bottom = UIColor(white: 0.90, alpha: 1); rim = UIColor(white: 0.80, alpha: 1)
        }
        return Theme(bodyColors: body,
                     bodyLocations: [0, 0.1, 0.55, 1],
                     bezel: device.isDark ? UIColor(white: 0.07, alpha: 1) : UIColor(white: 0.17, alpha: 1),
                     wheel: wheel,
                     wheelLabel: label,
                     centerTop: top,
                     centerBottom: bottom,
                     centerRim: rim,
                     wheelShadowOpacity: device.isDark ? 0.55 : 0.25)
    }

    static let silver: Theme = {
        Theme(bodyColors: [.lightGray, .white, .lightGray, .gray], bodyLocations: [0, 0.1, 0.55, 1],
              bezel: .darkGray, wheel: .white, wheelLabel: .gray, centerTop: .lightGray,
              centerBottom: .white, centerRim: .lightGray, wheelShadowOpacity: 0.25)
    }()
}

// MARK: - Bildschirm

struct ScreenPalette {
    let background: UIColor
    let rowEven: UIColor
    let rowOdd: UIColor
    let text: UIColor
    let secondaryText: UIColor
    let chevron: UIColor
    let statusTop: UIColor
    let statusBottom: UIColor
    let statusText: UIColor
    let separator: UIColor
    let toolbarTop: UIColor
    let toolbarBottom: UIColor
    let toolbarIcon: UIColor
    let thumbBackground: UIColor
    let thumbIcon: UIColor
    let nowPlayingTop: UIColor
    let nowPlayingBottom: UIColor
    let track: UIColor
    let switchOff: UIColor
    let isDark: Bool

    static let light = ScreenPalette(
        background: .white,
        rowEven: .white,
        rowOdd: UIColor(white: 0.925, alpha: 1),
        text: UIColor(white: 0.05, alpha: 1),
        secondaryText: UIColor(white: 0.42, alpha: 1),
        chevron: UIColor(white: 0.72, alpha: 1),
        statusTop: UIColor(white: 0.97, alpha: 1),
        statusBottom: UIColor(white: 0.84, alpha: 1),
        statusText: UIColor(white: 0.05, alpha: 1),
        separator: UIColor(white: 0.55, alpha: 1),
        toolbarTop: UIColor(white: 0.96, alpha: 1),
        toolbarBottom: UIColor(white: 0.86, alpha: 1),
        toolbarIcon: UIColor(white: 0.42, alpha: 1),
        thumbBackground: UIColor(white: 0.85, alpha: 1),
        thumbIcon: UIColor(white: 0.55, alpha: 1),
        nowPlayingTop: .white,
        nowPlayingBottom: UIColor(white: 0.86, alpha: 1),
        track: UIColor(white: 0.72, alpha: 1),
        switchOff: UIColor(white: 0.80, alpha: 1),
        isDark: false)

    static let dark = ScreenPalette(
        background: UIColor(white: 0.11, alpha: 1),
        rowEven: UIColor(white: 0.135, alpha: 1),
        rowOdd: UIColor(white: 0.11, alpha: 1),
        text: UIColor(white: 0.97, alpha: 1),
        secondaryText: UIColor(white: 0.58, alpha: 1),
        chevron: UIColor(white: 0.36, alpha: 1),
        statusTop: UIColor(white: 0.16, alpha: 1),
        statusBottom: UIColor(white: 0.12, alpha: 1),
        statusText: UIColor(white: 0.97, alpha: 1),
        separator: UIColor(white: 0.06, alpha: 1),
        toolbarTop: UIColor(white: 0.17, alpha: 1),
        toolbarBottom: UIColor(white: 0.11, alpha: 1),
        toolbarIcon: UIColor(white: 0.58, alpha: 1),
        thumbBackground: UIColor(white: 0.20, alpha: 1),
        thumbIcon: UIColor(white: 0.50, alpha: 1),
        nowPlayingTop: UIColor(white: 0.15, alpha: 1),
        nowPlayingBottom: UIColor(white: 0.07, alpha: 1),
        track: UIColor(white: 0.30, alpha: 1),
        switchOff: UIColor(white: 0.24, alpha: 1),
        isDark: true)

    static var current: ScreenPalette {
        switch Settings.screenStyle {
        case .light: return .light
        case .dark: return .dark
        case .auto: return Settings.deviceColor.isDark ? .dark : .light
        }
    }
}

/// Systemfarbe (Auswahlbalken, Fortschritt, aktive Symbole).
enum Palette {
    static var accent: UIColor { return Settings.accentColor.color }
    static var selectionTop: UIColor { return accent.adjusted(0.06) }
    static var selectionBottom: UIColor { return accent.adjusted(-0.22) }
}
