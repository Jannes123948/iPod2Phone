import UIKit

// MARK: - Auswahlmöglichkeiten (Einstellungen → Darstellung)

/// Klassisch = iPod mit Gehäuse. Holo = derselbe iPod flach in 2D als durchsichtiges, leuchtendes Hologramm.
enum DeviceStyle: String, CaseIterable {
    case classic, holo

    var name: String {
        switch self {
        case .classic: return L("Klassisch")
        case .holo: return "Holo"
        }
    }
}

/// Hintergrund hinter der Projektion.
enum HoloBackground: String, CaseIterable {
    case black, midnight, purple, teal, wine, forest, gray, white

    var name: String {
        switch self {
        case .black: return L("Schwarz")
        case .midnight: return L("Mitternacht")
        case .purple: return L("Lila")
        case .teal: return L("Petrol")
        case .wine: return L("Bordeaux")
        case .forest: return L("Waldgrün")
        case .gray: return L("Grau")
        case .white: return L("Weiß")
        }
    }

    var color: UIColor {
        switch self {
        case .black: return UIColor(r: 0.02, g: 0.02, b: 0.03)
        case .midnight: return UIColor(r: 0.03, g: 0.06, b: 0.17)
        case .purple: return UIColor(r: 0.13, g: 0.04, b: 0.22)
        case .teal: return UIColor(r: 0.01, g: 0.15, b: 0.17)
        case .wine: return UIColor(r: 0.20, g: 0.03, b: 0.08)
        case .forest: return UIColor(r: 0.03, g: 0.14, b: 0.07)
        case .gray: return UIColor(r: 0.23, g: 0.24, b: 0.26)
        case .white: return UIColor(r: 0.92, g: 0.93, b: 0.95)
        }
    }
}

/// Farbe des Hologramms (Umriss, Leuchten, Rad).
enum HoloBeam: String, CaseIterable {
    case cyan, blue, green, purple, pink, gold, white, accent

    var name: String {
        switch self {
        case .cyan: return L("Cyan")
        case .blue: return L("Blau")
        case .green: return L("Grün")
        case .purple: return L("Lila")
        case .pink: return L("Pink")
        case .gold: return L("Gold")
        case .white: return L("Weiß")
        case .accent: return L("Systemfarbe")
        }
    }

    var color: UIColor {
        switch self {
        case .cyan: return UIColor(r: 0.25, g: 0.88, b: 1.0)
        case .blue: return UIColor(r: 0.32, g: 0.56, b: 1.0)
        case .green: return UIColor(r: 0.30, g: 1.0, b: 0.56)
        case .purple: return UIColor(r: 0.72, g: 0.46, b: 1.0)
        case .pink: return UIColor(r: 1.0, g: 0.42, b: 0.76)
        case .gold: return UIColor(r: 1.0, g: 0.80, b: 0.36)
        case .white: return UIColor(r: 0.92, g: 0.96, b: 1.0)
        case .accent: return Palette.accent
        }
    }
}

// MARK: - Hologramm

/// Stil "Holo": der normale iPod (Gehäuse, Bildschirm, Click Wheel) flach in 2D als durchsichtiges, leuchtendes
/// Hologramm. Gehäuse = leuchtender Umriss mit Glaskante, darüber Farbschimmer, Zeilenraster und Abtastlinie.
/// Nur `CALayer` – Berührungen gehen ungestört an Bildschirm und Rad.
final class HoloStage {
    private let backdrop = CAGradientLayer()
    private let halo = CAGradientLayer()
    /// Gehäuse: Fläche (leicht getönt) + leuchtender Rand + innere Glaskante.
    private let caseFill = CAGradientLayer()
    private let caseEdge = CAShapeLayer()
    private let caseInner = CAShapeLayer()
    /// Über allem (Gehäuse, Bildschirm, Rad): Farbschimmer, Raster, Abtastlinie.
    private let overlay = CALayer()
    private let tint = CALayer()
    private let scanlines = CALayer()
    private let sweep = CAGradientLayer()
    private weak var bezel: UIView?
    private weak var wheel: UIView?
    private(set) var isActive = false
    private var overlaySize = CGSize.zero

    private var all: [CALayer] { return [backdrop, halo, caseFill, caseEdge, caseInner, overlay] }
    /// Alles, was zum iPod gehört, schwebt gemeinsam.
    private var floating: [CALayer] {
        return [caseFill, caseEdge, caseInner, overlay] + [bezel?.layer, wheel?.layer].compactMap { $0 }
    }

    init() {
        halo.type = .radial
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        caseFill.masksToBounds = true
        caseEdge.fillColor = UIColor.clear.cgColor
        caseEdge.shadowOffset = .zero
        caseInner.fillColor = UIColor.clear.cgColor
        overlay.masksToBounds = true
        [tint, scanlines, sweep].forEach(overlay.addSublayer)
        all.forEach { $0.isHidden = true }
    }

    /// Ebenen einhängen: Hintergrund + Gehäuse unter Bildschirm und Rad, Überlagerung ganz oben.
    func install(in view: UIView, bezel: UIView, wheel: UIView) {
        self.bezel = bezel
        self.wheel = wheel
        view.layer.insertSublayer(backdrop, at: 0)
        view.layer.insertSublayer(halo, above: backdrop)
        for layer in [caseFill, caseEdge, caseInner] {
            view.layer.insertSublayer(layer, below: bezel.layer)
        }
        view.layer.addSublayer(overlay)
    }

    func apply(active: Bool) {
        isActive = active
        let bg = Settings.holoBackground.color
        let c = Settings.holoBeam.color
        let lightBackground = bg.luminance > 0.6
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        all.forEach { $0.isHidden = !active }
        backdrop.colors = [bg.adjusted(0.07).cgColor, bg.cgColor, bg.adjusted(-0.03).cgColor]
        backdrop.locations = [0, 0.6, 1]
        halo.colors = [c.withAlphaComponent(lightBackground ? 0.22 : 0.20).cgColor, c.withAlphaComponent(0).cgColor]
        caseFill.colors = [c.withAlphaComponent(lightBackground ? 0.20 : 0.13).cgColor,
                           c.withAlphaComponent(lightBackground ? 0.10 : 0.05).cgColor]
        caseEdge.strokeColor = c.withAlphaComponent(0.85).cgColor
        caseEdge.lineWidth = 1.5
        caseEdge.shadowColor = c.cgColor
        caseEdge.shadowOpacity = 0.9
        caseEdge.shadowRadius = 10
        caseInner.strokeColor = c.withAlphaComponent(0.3).cgColor
        caseInner.lineWidth = 1
        tint.backgroundColor = c.withAlphaComponent(0.05).cgColor
        scanlines.backgroundColor = HoloStage.scanlinePattern(c).cgColor
        sweep.colors = [c.withAlphaComponent(0).cgColor, c.withAlphaComponent(0.12).cgColor, c.withAlphaComponent(0).cgColor]
        CATransaction.commit()
        updateAnimations()
    }

    /// `device` = Umriss des iPods (View-Koordinaten), `radius` = Eckenradius des Gehäuses.
    func layout(bounds: CGRect, device: CGRect, radius: CGFloat) {
        guard isActive else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.frame = bounds
        halo.frame = device.insetBy(dx: -device.width * 0.25, dy: -device.height * 0.12)

        caseFill.frame = device
        caseFill.cornerRadius = radius
        let outline = UIBezierPath(roundedRect: device, cornerRadius: radius)
        caseEdge.frame = bounds
        caseEdge.path = outline.cgPath
        // Nur der Rand leuchtet – ein voller Schatten schiene durch die durchsichtige Fläche.
        let band = UIBezierPath(roundedRect: device, cornerRadius: radius)
        band.append(UIBezierPath(roundedRect: device.insetBy(dx: 3, dy: 3), cornerRadius: max(0, radius - 3)).reversing())
        caseEdge.shadowPath = band.cgPath
        caseInner.frame = bounds
        caseInner.path = UIBezierPath(roundedRect: device.insetBy(dx: 5, dy: 5), cornerRadius: max(0, radius - 5)).cgPath

        overlay.frame = device
        overlay.cornerRadius = radius
        tint.frame = overlay.bounds
        scanlines.frame = overlay.bounds
        let bandH = round(device.height * 0.22)
        sweep.frame = CGRect(x: 0, y: -bandH, width: device.width, height: bandH)
        CATransaction.commit()

        if overlaySize != device.size {
            overlaySize = device.size
            updateAnimations()
        }
    }

    /// Schweben, leichtes Flackern und Abtastlinie. Aus bei "Bewegung reduzieren".
    func updateAnimations() {
        let parts = floating
        for layer in parts {
            layer.removeAnimation(forKey: "holoFloat")
            layer.removeAnimation(forKey: "holoFlicker")
        }
        sweep.removeAnimation(forKey: "holoSweep")
        guard isActive, Settings.holoAnimation, !UIAccessibility.isReduceMotionEnabled else { return }
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)
        let now = CACurrentMediaTime()

        // Ganzer iPod schwebt gemeinsam (gleiche Startzeit → alles bleibt deckungsgleich).
        let float = CAKeyframeAnimation(keyPath: "transform.translation.y")
        float.values = [0, -4, 0]
        float.keyTimes = [0, 0.5, 1]
        float.timingFunctions = [ease, ease]
        float.duration = 4.2
        float.repeatCount = .infinity
        float.isAdditive = true
        float.isRemovedOnCompletion = false
        float.beginTime = now

        let flicker = CAKeyframeAnimation(keyPath: "opacity")
        flicker.values = [1, 1, 0.84, 1, 0.93, 1, 1]
        flicker.keyTimes = [0, 0.46, 0.47, 0.49, 0.51, 0.53, 1]
        flicker.duration = 6.5
        flicker.repeatCount = .infinity
        flicker.isRemovedOnCompletion = false
        flicker.beginTime = now

        for layer in parts {
            layer.add(float, forKey: "holoFloat")
            layer.add(flicker, forKey: "holoFlicker")
        }

        let h = overlay.bounds.height, band = sweep.bounds.height
        if h > 0 {
            let move = CABasicAnimation(keyPath: "position.y")
            move.fromValue = -band / 2
            move.toValue = h + band / 2
            move.duration = 3.6
            let group = CAAnimationGroup()
            group.animations = [move]
            group.duration = 6
            group.repeatCount = .infinity
            group.isRemovedOnCompletion = false
            sweep.add(group, forKey: "holoSweep")
        }
    }

    /// Feines Zeilenraster wie bei einer Projektion.
    private static func scanlinePattern(_ c: UIColor) -> UIColor {
        let size = CGSize(width: 4, height: 3)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor(white: 0, alpha: 0.14).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 1))
            c.withAlphaComponent(0.05).setFill()
            ctx.fill(CGRect(x: 0, y: 1, width: 4, height: 1))
        }
        return UIColor(patternImage: image)
    }
}
