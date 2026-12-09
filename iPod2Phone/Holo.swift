import UIKit

// MARK: - Auswahlmöglichkeiten (Einstellungen → Darstellung)

/// Klassisch = iPod mit Bildschirm im Gehäuse. Holo = iPod ohne Display unten, der Bildschirm
/// wird als Hologramm darüber projiziert.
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

/// Farbe des Lichtstrahls und des Leuchtens.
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

// MARK: - Projektion

/// Alle Ebenen des Holo-Stils: Hintergrund, Lichtkegel vom Sender oben auf dem Gerät zum Bildschirm,
/// Leuchten um den Bildschirm und eine Überlagerung (Farbschimmer, Zeilenraster, Abtastlinie).
/// Nur `CALayer` – Berührungen gehen ungestört an Bildschirm und Rad.
final class HoloStage {
    private let backdrop = CAGradientLayer()
    private let halo = CAGradientLayer()
    private let beam = CAGradientLayer()
    private let beamMask = CAShapeLayer()
    private let emitter = CAGradientLayer()
    private let overlay = CALayer()
    private let tint = CALayer()
    private let scanlines = CALayer()
    private let sweep = CAGradientLayer()
    private weak var bezel: UIView?
    private(set) var isActive = false
    private var overlaySize = CGSize.zero

    init() {
        for g in [halo, emitter] {
            g.type = .radial
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
        }
        beam.mask = beamMask
        overlay.masksToBounds = true
        overlay.cornerRadius = 3
        [tint, scanlines, sweep].forEach(overlay.addSublayer)
        [backdrop, halo, beam, emitter, overlay].forEach { $0.isHidden = true }
    }

    /// Ebenen einhängen: Hintergrund ganz unten, Strahl unter dem Bildschirmrahmen, Überlagerung im Rahmen.
    func install(in view: UIView, bezel: UIView) {
        self.bezel = bezel
        view.layer.insertSublayer(backdrop, at: 0)
        view.layer.insertSublayer(halo, above: backdrop)
        view.layer.insertSublayer(beam, below: bezel.layer)
        view.layer.insertSublayer(emitter, below: bezel.layer)
        bezel.layer.addSublayer(overlay)
    }

    func apply(active: Bool) {
        isActive = active
        let bg = Settings.holoBackground.color
        let c = Settings.holoBeam.color
        let lightBackground = bg.luminance > 0.6
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        [backdrop, halo, beam, emitter, overlay].forEach { $0.isHidden = !active }
        backdrop.colors = [bg.adjusted(0.07).cgColor, bg.cgColor, bg.adjusted(-0.03).cgColor]
        backdrop.locations = [0, 0.6, 1]
        halo.colors = [c.withAlphaComponent(lightBackground ? 0.30 : 0.34).cgColor, c.withAlphaComponent(0).cgColor]
        beam.colors = [c.withAlphaComponent(lightBackground ? 0.18 : 0.10).cgColor,
                       c.withAlphaComponent(lightBackground ? 0.55 : 0.50).cgColor]
        emitter.colors = [UIColor.white.cgColor, c.withAlphaComponent(0.85).cgColor, c.withAlphaComponent(0).cgColor]
        emitter.locations = [0, 0.3, 1]
        tint.backgroundColor = c.withAlphaComponent(0.07).cgColor
        scanlines.backgroundColor = HoloStage.scanlinePattern(c).cgColor
        sweep.colors = [c.withAlphaComponent(0).cgColor, c.withAlphaComponent(0.14).cgColor, c.withAlphaComponent(0).cgColor]
        CATransaction.commit()
        updateAnimations()
    }

    /// `base`: Gerät unten (View-Koordinaten), `bezelFrame`: projizierter Bildschirm (View-Koordinaten),
    /// `screenFrame`: Bildschirm im Rahmen (Rahmen-Koordinaten).
    func layout(bounds: CGRect, base: CGRect, bezelFrame: CGRect, screenFrame: CGRect) {
        guard isActive else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.frame = bounds
        halo.frame = bezelFrame.insetBy(dx: -bezelFrame.width * 0.3, dy: -bezelFrame.height * 0.22)

        // Lichtkegel: schmal am Sender, so breit wie der Bildschirm oben (reicht etwas hinter den Rahmen,
        // damit beim Schweben keine Lücke entsteht).
        let ew = round(base.width * 0.3)
        let mid = base.midX
        let topY = bezelFrame.maxY - 16
        let path = UIBezierPath()
        path.move(to: CGPoint(x: mid - ew / 2, y: base.minY + 2))
        path.addLine(to: CGPoint(x: mid + ew / 2, y: base.minY + 2))
        path.addLine(to: CGPoint(x: bezelFrame.maxX - 4, y: topY))
        path.addLine(to: CGPoint(x: bezelFrame.minX + 4, y: topY))
        path.close()
        beam.frame = bounds
        beamMask.frame = bounds
        beamMask.path = path.cgPath
        let h = max(1, bounds.height)
        beam.startPoint = CGPoint(x: 0.5, y: topY / h)
        beam.endPoint = CGPoint(x: 0.5, y: base.minY / h)
        emitter.frame = CGRect(x: mid - ew / 2 - 12, y: base.minY - 7, width: ew + 24, height: 14)

        overlay.frame = screenFrame
        tint.frame = overlay.bounds
        scanlines.frame = overlay.bounds
        let band = round(screenFrame.height * 0.3)
        sweep.frame = CGRect(x: 0, y: -band, width: screenFrame.width, height: band)
        CATransaction.commit()

        if overlaySize != screenFrame.size {
            overlaySize = screenFrame.size
            updateAnimations()
        }
    }

    /// Schweben, leichtes Flackern, pulsierender Strahl und Abtastlinie. Aus bei "Bewegung reduzieren".
    func updateAnimations() {
        guard let bezel = bezel else { return }
        for key in ["holoFloat", "holoFlicker"] { bezel.layer.removeAnimation(forKey: key) }
        beam.removeAnimation(forKey: "holoPulse")
        sweep.removeAnimation(forKey: "holoSweep")
        guard isActive, Settings.holoAnimation, !UIAccessibility.isReduceMotionEnabled else { return }
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)

        let float = CAKeyframeAnimation(keyPath: "transform.translation.y")
        float.values = [0, -4, 0]
        float.keyTimes = [0, 0.5, 1]
        float.timingFunctions = [ease, ease]
        float.duration = 4.2
        float.repeatCount = .infinity
        float.isAdditive = true
        float.isRemovedOnCompletion = false
        bezel.layer.add(float, forKey: "holoFloat")

        let flicker = CAKeyframeAnimation(keyPath: "opacity")
        flicker.values = [1, 1, 0.84, 1, 0.93, 1, 1]
        flicker.keyTimes = [0, 0.46, 0.47, 0.49, 0.51, 0.53, 1]
        flicker.duration = 6.5
        flicker.repeatCount = .infinity
        flicker.isRemovedOnCompletion = false
        bezel.layer.add(flicker, forKey: "holoFlicker")

        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1
        pulse.toValue = 0.72
        pulse.duration = 2.1
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = ease
        pulse.isRemovedOnCompletion = false
        beam.add(pulse, forKey: "holoPulse")

        let h = overlay.bounds.height, band = sweep.bounds.height
        if h > 0 {
            let move = CABasicAnimation(keyPath: "position.y")
            move.fromValue = -band / 2
            move.toValue = h + band / 2
            move.duration = 3.2
            let group = CAAnimationGroup()
            group.animations = [move]
            group.duration = 5.5
            group.repeatCount = .infinity
            group.isRemovedOnCompletion = false
            sweep.add(group, forKey: "holoSweep")
        }
    }

    /// Feines Zeilenraster wie bei einer Projektion.
    private static func scanlinePattern(_ c: UIColor) -> UIColor {
        let size = CGSize(width: 4, height: 3)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor(white: 0, alpha: 0.16).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 1))
            c.withAlphaComponent(0.05).setFill()
            ctx.fill(CGRect(x: 0, y: 1, width: 4, height: 1))
        }
        return UIColor(patternImage: image)
    }
}
