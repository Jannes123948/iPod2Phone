import UIKit

// MARK: - Auswahlmöglichkeiten (Einstellungen → Darstellung)

/// Klassisch = normales Gerät. Holo = dasselbe Gerät flach in 2D als durchsichtiges, leuchtendes Hologramm
/// mit Lichtkegel von unten. Gilt für beide Modelle.
enum DeviceStyle: String, CaseIterable {
    case classic, holo

    var name: String {
        switch self {
        case .classic: return L("Klassisch")
        case .holo: return "Holo"
        }
    }
}

/// iPod classic (Click Wheel, Menüs) oder iPod nano 7. Generation (Touchscreen, Home-Taste, Symbole).
enum DeviceModel: String, CaseIterable {
    case classic, nano

    var name: String {
        switch self {
        case .classic: return "iPod classic"
        case .nano: return "iPod nano"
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
/// Von der Unterkante des iPhones steigt ein Lichtkegel mit einzelnen Strahlen auf (scheint durch das Gehäuse).
/// Nur `CALayer` – Berührungen gehen ungestört an Bildschirm und Rad.
final class HoloStage {
    private let backdrop = CAGradientLayer()
    private let halo = CAGradientLayer()
    /// Lichtkegel von unten (hinter dem iPod), einzelne Strahlen und Leuchtpunkt an der Quelle.
    private let beam = CAGradientLayer()
    private let beamMask = CAShapeLayer()
    private let rays = CAShapeLayer()
    private let raysMask = CAGradientLayer()
    private let source = CAGradientLayer()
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
    /// Weitere Teile, die mit dem Bildschirm schweben (Click Wheel, Home-Taste).
    private var parts: [UIView] = []
    private(set) var isActive = false
    private var overlaySize = CGSize.zero

    private var all: [CALayer] { return [backdrop, halo, beam, rays, source, caseFill, caseEdge, caseInner, overlay] }
    /// Alles, was zum iPod gehört, schwebt gemeinsam.
    private var floating: [CALayer] {
        let own: [CALayer] = [caseFill, caseEdge, caseInner, overlay]
        let views: [UIView] = (bezel.map { [$0] } ?? []) + parts
        return own + views.map { $0.layer }
    }

    init() {
        for g in [halo, source] {
            g.type = .radial
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
        }
        beam.mask = beamMask
        rays.fillColor = UIColor.clear.cgColor
        rays.lineCap = .round
        rays.mask = raysMask
        raysMask.colors = [UIColor(white: 0, alpha: 0).cgColor, UIColor.black.cgColor]
        caseFill.masksToBounds = true
        caseEdge.fillColor = UIColor.clear.cgColor
        caseEdge.shadowOffset = .zero
        caseInner.fillColor = UIColor.clear.cgColor
        overlay.masksToBounds = true
        [tint, scanlines, sweep].forEach(overlay.addSublayer)
        all.forEach { $0.isHidden = true }
    }

    /// Ebenen einhängen: Hintergrund + Gehäuse unter Bildschirm und Rad, Überlagerung ganz oben.
    func install(in view: UIView, bezel: UIView, parts: [UIView]) {
        self.bezel = bezel
        self.parts = parts
        view.layer.insertSublayer(backdrop, at: 0)
        view.layer.insertSublayer(halo, above: backdrop)
        view.layer.insertSublayer(beam, above: halo)
        view.layer.insertSublayer(rays, above: beam)
        view.layer.insertSublayer(source, above: rays)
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
        // Lichtstrahlen von unten abschaltbar (Darstellung → Holo-Strahlen).
        [beam, rays, source].forEach { $0.isHidden = !active || !Settings.holoBeams }
        backdrop.colors = [bg.adjusted(0.07).cgColor, bg.cgColor, bg.adjusted(-0.03).cgColor]
        backdrop.locations = [0, 0.6, 1]
        halo.colors = [c.withAlphaComponent(lightBackground ? 0.22 : 0.20).cgColor, c.withAlphaComponent(0).cgColor]
        beam.colors = [c.withAlphaComponent(0).cgColor, c.withAlphaComponent(lightBackground ? 0.30 : 0.22).cgColor,
                       c.withAlphaComponent(lightBackground ? 0.60 : 0.50).cgColor]
        beam.locations = [0, 0.6, 1]
        rays.strokeColor = c.withAlphaComponent(lightBackground ? 0.75 : 0.55).cgColor
        rays.lineWidth = 1
        source.colors = [UIColor.white.cgColor, c.withAlphaComponent(0.85).cgColor, c.withAlphaComponent(0).cgColor]
        source.locations = [0, 0.3, 1]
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

    /// `device` = Umriss des iPods (View-Koordinaten), `radius` = Eckenradius des Gehäuses,
    /// `emitter` = Quelle des Lichtkegels (Mitte der Unterkante).
    func layout(bounds: CGRect, device: CGRect, radius: CGFloat, emitter e: CGPoint) {
        guard isActive else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.frame = bounds
        halo.frame = device.insetBy(dx: -device.width * 0.25, dy: -device.height * 0.12)

        // Lichtkegel: schmal an der Quelle, öffnet sich bis über die untere Hälfte des iPods (dahinter, scheint durch).
        let ew = round(bounds.width * 0.16)
        let topY = device.minY + device.height * 0.35
        let cone = UIBezierPath()
        cone.move(to: CGPoint(x: e.x - ew / 2, y: e.y))
        cone.addLine(to: CGPoint(x: e.x + ew / 2, y: e.y))
        cone.addLine(to: CGPoint(x: device.maxX - 2, y: topY))
        cone.addLine(to: CGPoint(x: device.minX + 2, y: topY))
        cone.close()
        beam.frame = bounds
        beamMask.frame = bounds
        beamMask.path = cone.cgPath
        let h = max(1, bounds.height)
        beam.startPoint = CGPoint(x: 0.5, y: topY / h)
        beam.endPoint = CGPoint(x: 0.5, y: e.y / h)

        // Einzelne Strahlen fächerförmig von der Quelle bis zur Unterkante des iPods.
        let fan = UIBezierPath()
        let count = 9
        for i in 0..<count {
            let t = CGFloat(i) / CGFloat(count - 1)
            let from = CGPoint(x: e.x - ew * 0.35 + ew * 0.7 * t, y: e.y)
            let to = CGPoint(x: device.minX + 8 + (device.width - 16) * t, y: device.maxY - radius * 0.3)
            fan.move(to: from)
            fan.addLine(to: to)
        }
        rays.frame = bounds
        rays.path = fan.cgPath
        raysMask.frame = bounds
        raysMask.startPoint = CGPoint(x: 0.5, y: (device.maxY - radius) / h)
        raysMask.endPoint = CGPoint(x: 0.5, y: e.y / h)
        let glowW = ew + 40, glowH: CGFloat = 26
        source.frame = CGRect(x: e.x - glowW / 2, y: e.y - glowH / 2, width: glowW, height: glowH)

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
        beam.removeAnimation(forKey: "holoPulse")
        rays.removeAnimation(forKey: "holoPulse")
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

        // Lichtkegel pulsiert leicht, die Strahlen etwas versetzt.
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1
        pulse.toValue = 0.65
        pulse.duration = 2.1
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = ease
        pulse.isRemovedOnCompletion = false
        beam.add(pulse, forKey: "holoPulse")
        let rayPulse = pulse.copy() as! CABasicAnimation
        rayPulse.duration = 1.4
        rayPulse.toValue = 0.4
        rays.add(rayPulse, forKey: "holoPulse")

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
