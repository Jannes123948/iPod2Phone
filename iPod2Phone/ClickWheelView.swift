import UIKit

/// Das Click Wheel: Drehen zum Scrollen, Tippen auf MENU / ⏮ / ⏭ / ⏯ / Mitte.
/// ⏮ / ⏭ gedrückt halten = spulen.
final class ClickWheelView: UIView {
    enum Button { case menu, next, previous, playPause, center }

    var onRotate: ((Int) -> Void)?
    var onPress: ((Button) -> Void)?
    var onHoldBegan: ((Button) -> Void)?
    var onHoldEnded: ((Button) -> Void)?

    var theme: Theme = .silver { didSet { applyTheme() } }
    /// Stil "Holo": Rad als leuchtende, durchscheinende Projektion in dieser Farbe (nil = normales Rad).
    var hologram: UIColor? {
        didSet {
            applyTheme()
            setNeedsLayout()
        }
    }

    private let ring = CAShapeLayer()
    /// Lichtreflex und Schatten auf dem Rad (wandern mit der Neigung).
    private let glow = CAGradientLayer()
    private let glowMask = CAShapeLayer()
    private let shade = CAGradientLayer()
    private let shadeMask = CAShapeLayer()
    private var light = CGPoint.zero
    private var lightStrength: CGFloat = 0
    private let centerButton = CAGradientLayer()
    private let centerMask = CAShapeLayer()
    private let centerRim = CAShapeLayer()
    private let centerPressOverlay = CAShapeLayer()
    private let menuLabel = UILabel()
    private let nextIcon = CAShapeLayer()
    private let prevIcon = CAShapeLayer()
    private let playIcon = CAShapeLayer()

    /// Winkel pro Scroll-Schritt (≈ 20 Klicks pro Umdrehung).
    private let stepAngle: CGFloat = .pi / 10
    private var lastAngle: CGFloat = 0
    private var accumulated: CGFloat = 0
    private var travelled: CGFloat = 0
    private var activeButton: Button?
    private var holdTimer: Timer?
    private var holding = false
    private var touchInCenter = false
    /// Beginn der Berührung: Tasten am Rad zählen nur bei kurzem Antippen
    /// (Finger auflegen, warten, loslassen startete sonst ungewollt die Wiedergabe).
    private var touchStart: CFTimeInterval = 0
    /// Letzte Fingerposition und zurückgelegter Weg in Punkten (Wischen ≠ Tastendruck).
    private var lastPoint = CGPoint.zero
    private var moved: CGFloat = 0
    /// Finger ist auf dem Ring (nur dort zählt Drehen).
    private var onRing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false

        ring.shadowColor = UIColor.black.cgColor
        ring.shadowOffset = CGSize(width: 0, height: 2)
        ring.shadowRadius = 6
        layer.addSublayer(ring)
        for (g, m) in [(glow, glowMask), (shade, shadeMask)] {
            g.type = .radial
            g.mask = m
            g.isHidden = true
            layer.addSublayer(g)
        }

        centerButton.mask = centerMask
        layer.addSublayer(centerButton)
        centerRim.fillColor = UIColor.clear.cgColor
        centerRim.lineWidth = 1
        layer.addSublayer(centerRim)
        centerPressOverlay.fillColor = UIColor(white: 0, alpha: 0.12).cgColor
        centerPressOverlay.opacity = 0
        layer.addSublayer(centerPressOverlay)

        menuLabel.text = "MENU"
        menuLabel.textAlignment = .center
        addSubview(menuLabel)
        [nextIcon, prevIcon, playIcon].forEach { layer.addSublayer($0) }
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError() }

    private var radius: CGFloat { return min(bounds.width, bounds.height) / 2 }
    private var centerRadius: CGFloat { return radius * 0.35 }
    private var mid: CGPoint { return CGPoint(x: bounds.midX, y: bounds.midY) }

    private func applyTheme() {
        if let c = hologram {
            let label = c.adjusted(0.25)
            ring.fillColor = c.withAlphaComponent(0.12).cgColor
            ring.strokeColor = c.withAlphaComponent(0.85).cgColor
            ring.lineWidth = 1.5
            ring.shadowColor = c.cgColor
            ring.shadowOpacity = 0.8
            ring.shadowRadius = 12
            ring.shadowOffset = .zero
            centerButton.colors = [c.withAlphaComponent(0.22).cgColor, c.withAlphaComponent(0.08).cgColor]
            centerRim.strokeColor = c.withAlphaComponent(0.85).cgColor
            centerRim.lineWidth = 1.5
            menuLabel.textColor = label
            [nextIcon, prevIcon, playIcon].forEach { $0.fillColor = label.cgColor }
        } else {
            ring.fillColor = theme.wheel.cgColor
            ring.strokeColor = nil
            ring.lineWidth = 0
            ring.shadowColor = UIColor.black.cgColor
            ring.shadowOpacity = theme.wheelShadowOpacity
            ring.shadowRadius = 6
            ring.shadowOffset = CGSize(width: 0, height: 2)
            centerButton.colors = [theme.centerTop.cgColor, theme.centerBottom.cgColor]
            centerRim.strokeColor = theme.centerRim.cgColor
            centerRim.lineWidth = 1
            menuLabel.textColor = theme.wheelLabel
            [nextIcon, prevIcon, playIcon].forEach { $0.fillColor = theme.wheelLabel.cgColor }
        }
        applyLight()
    }

    /// Lichtrichtung setzen (x/y je -1 … 1); `strength` 0 schaltet den Effekt aus.
    func setLight(x: CGFloat, y: CGFloat, strength: CGFloat) {
        light = CGPoint(x: x, y: y)
        lightStrength = strength
        applyLight()
    }

    private func applyLight() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let on = lightStrength > 0
        glow.isHidden = !on
        shade.isHidden = !on
        // Ruhelage: Licht kommt von oben links.
        let lx = -0.12 - light.x * 0.32, ly = -0.22 - light.y * 0.32
        let dark = theme.wheel.luminance < 0.5
        let glowAlpha = min(0.5, (dark ? 0.16 : 0.10) * lightStrength)
        let shadeAlpha = min(0.4, (dark ? 0.18 : 0.10) * lightStrength)
        glow.colors = [UIColor(white: 1, alpha: glowAlpha).cgColor, UIColor(white: 1, alpha: 0).cgColor]
        glow.startPoint = CGPoint(x: 0.5 + lx, y: 0.5 + ly)
        glow.endPoint = CGPoint(x: glow.startPoint.x + 0.6, y: glow.startPoint.y + 0.6)
        shade.colors = [UIColor(white: 0, alpha: shadeAlpha).cgColor, UIColor(white: 0, alpha: 0).cgColor]
        shade.startPoint = CGPoint(x: 0.5 - lx * 1.4, y: 0.5 - ly * 1.4)
        shade.endPoint = CGPoint(x: shade.startPoint.x + 0.75, y: shade.startPoint.y + 0.75)
        // Mitteltaste: Verlauf dreht sich leicht mit.
        let tilt = on ? light.x * 0.35 : 0
        centerButton.startPoint = CGPoint(x: 0.5 + tilt, y: 0)
        centerButton.endPoint = CGPoint(x: 0.5 - tilt, y: 1)
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let r = radius
        let c = mid
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let ringRect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        ring.frame = bounds
        ring.path = UIBezierPath(ovalIn: ringRect).cgPath
        if hologram != nil {
            // Nur der Rand leuchtet – ein voller Schatten schiene durch die durchsichtige Fläche.
            let band = UIBezierPath(ovalIn: ringRect)
            band.append(UIBezierPath(ovalIn: ringRect.insetBy(dx: 3, dy: 3)).reversing())
            ring.shadowPath = band.cgPath
        } else {
            ring.shadowPath = ring.path
        }
        for (g, m) in [(glow, glowMask), (shade, shadeMask)] {
            g.frame = bounds
            m.frame = bounds
            m.path = ring.path
        }

        let cr = centerRadius
        let centerRect = CGRect(x: c.x - cr, y: c.y - cr, width: 2 * cr, height: 2 * cr)
        centerButton.frame = centerRect
        centerMask.frame = centerButton.bounds
        centerMask.path = UIBezierPath(ovalIn: centerButton.bounds).cgPath
        centerRim.frame = bounds
        centerRim.path = UIBezierPath(ovalIn: centerRect.insetBy(dx: 0.5, dy: 0.5)).cgPath
        centerPressOverlay.frame = bounds
        centerPressOverlay.path = UIBezierPath(ovalIn: centerRect).cgPath

        let iconW = r * 0.21, iconH = r * 0.105
        let iconRect = CGRect(x: 0, y: 0, width: iconW, height: iconH)
        for (shape, path, pos) in [
            (nextIcon, Icons.next(in: iconRect), CGPoint(x: c.x + r * 0.77, y: c.y)),
            (prevIcon, Icons.previous(in: iconRect), CGPoint(x: c.x - r * 0.77, y: c.y)),
            (playIcon, Icons.playPause(in: iconRect), CGPoint(x: c.x, y: c.y + r * 0.77))
        ] {
            shape.bounds = iconRect
            shape.position = pos
            shape.path = path.cgPath
        }
        CATransaction.commit()

        menuLabel.font = UIFont.systemFont(ofSize: round(r * 0.135), weight: .bold)
        menuLabel.sizeToFit()
        menuLabel.center = CGPoint(x: c.x, y: c.y - r * 0.75)
    }

    // MARK: Touch-Handling

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return distance(point) <= radius
    }

    private func distance(_ p: CGPoint) -> CGFloat {
        return hypot(p.x - mid.x, p.y - mid.y)
    }

    private func angle(_ p: CGPoint) -> CGFloat {
        return atan2(p.y - mid.y, p.x - mid.x)
    }

    private func button(at p: CGPoint) -> Button {
        let deg = angle(p) * 180 / .pi
        switch deg {
        case -135 ..< -45: return .menu
        case -45 ..< 45: return .next
        case 45 ..< 135: return .playPause
        default: return .previous
        }
    }

    private func setCenterPressed(_ pressed: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        centerPressOverlay.opacity = pressed ? 1 : 0
        CATransaction.commit()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        travelled = 0
        accumulated = 0
        holding = false
        touchStart = CACurrentMediaTime()
        lastPoint = p
        moved = 0
        onRing = distance(p) > centerRadius * 1.05
        holdTimer?.invalidate()

        if distance(p) <= centerRadius {
            touchInCenter = true
            activeButton = .center
            setCenterPressed(true)
            scheduleHold(after: 0.6)
            return
        }
        touchInCenter = false
        lastAngle = angle(p)
        let b = button(at: p)
        activeButton = b
        switch b {
        case .next, .previous: scheduleHold(after: 0.6)
        case .menu: scheduleHold(after: 1.0)   // MENU halten = Tastensperre
        default: break
        }
    }

    private func scheduleHold(after delay: TimeInterval) {
        holdTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self = self, let b = self.activeButton else { return }
            self.holding = true
            self.onHoldBegan?(b)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !touchInCenter, !holding, let t = touches.first else { return }
        let p = t.location(in: self)
        let dx = p.x - lastPoint.x, dy = p.y - lastPoint.y
        lastPoint = p
        moved += hypot(dx, dy)
        if moved > 10 {
            holdTimer?.invalidate()
            holdTimer = nil
        }
        let a = angle(p)
        var delta = a - lastAngle
        if delta > .pi { delta -= 2 * .pi } else if delta < -.pi { delta += 2 * .pi }
        lastAngle = a

        // Nur Kreisbewegung auf dem Ring zählt – nicht über die Mitte wischen.
        let dist = distance(p)
        guard dist > centerRadius * 1.05 else {
            onRing = false
            return
        }
        if !onRing {
            // Gerade (wieder) auf den Ring gekommen: diesen Sprung nicht mitzählen.
            onRing = true
            return
        }
        // Bewegung in Richtung Mitte / nach außen (gerades Wischen) zählt nicht als Drehen.
        let rx = (p.x - mid.x) / dist, ry = (p.y - mid.y) / dist
        let radial = abs(dx * rx + dy * ry)
        let tangential = abs(dx * ry - dy * rx)
        guard tangential >= radial * 0.7 else { return }
        // Ausreißer begrenzen: pro Bewegung höchstens zwei Schritte.
        delta = max(-stepAngle * 2, min(stepAngle * 2, delta))
        travelled += abs(delta)
        accumulated += delta
        var steps = 0
        while accumulated >= stepAngle { steps += 1; accumulated -= stepAngle }
        while accumulated <= -stepAngle { steps -= 1; accumulated += stepAngle }
        if steps != 0 { onRotate?(steps) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        holdTimer?.invalidate()
        holdTimer = nil
        setCenterPressed(false)
        if holding {
            if let b = activeButton { onHoldEnded?(b) }
        } else if touchInCenter {
            if let t = touches.first, distance(t.location(in: self)) <= centerRadius * 1.3 {
                onPress?(.center)
            }
        } else if travelled < 0.12, moved < 12, CACurrentMediaTime() - touchStart < 0.45, let b = activeButton {
            onPress?(b)
        }
        reset()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        holdTimer?.invalidate()
        holdTimer = nil
        if holding, let b = activeButton { onHoldEnded?(b) }
        setCenterPressed(false)
        reset()
    }

    private func reset() {
        activeButton = nil
        holding = false
        touchInCenter = false
        travelled = 0
        accumulated = 0
        moved = 0
    }
}
