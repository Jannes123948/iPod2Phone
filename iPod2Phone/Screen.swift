import UIKit

/// Basisklasse für alles, was im iPod-Bildschirm angezeigt wird.
class ScreenView: UIView {
    weak var host: IPodViewController?
    var title: String { return "" }

    let toolbar = ToolbarView()
    var showsToolbar = false {
        didSet {
            toolbar.isHidden = !showsToolbar
            setNeedsLayout()
        }
    }

    var toolbarHeight: CGFloat { return showsToolbar ? round(max(34, bounds.height * 0.135)) : 0 }

    /// Bereich unterhalb der Toolbar.
    var contentRect: CGRect {
        let t = toolbarHeight
        return CGRect(x: 0, y: t, width: bounds.width, height: max(0, bounds.height - t))
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        toolbar.isHidden = true
        toolbar.onBack = { [weak self] in self?.host?.back() }
        addSubview(toolbar)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        toolbar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: toolbarHeight)
        bringSubviewToFront(toolbar)
    }

    /// Rad gedreht. Rückgabe: ob sich etwas bewegt hat – nur dann klickt/vibriert das Rad
    /// (am Listenende also nicht mehr).
    func wheelRotated(_ delta: Int) -> Bool { return false }
    func centerPressed() {}
    /// Mitte gedrückt gehalten (z. B. "Als Nächstes spielen").
    func centerHeld() {}

    /// MENU / Zurück: `true` = selbst erledigt (z. B. Cover zurückdrehen), sonst geht es eine Ebene zurück.
    func menuPressed() -> Bool { return false }

    /// Darf "nach rechts wischen" zurückgehen? (Cover Flow: nein, dort blättert Wischen.)
    var allowsSwipeBack: Bool { return true }

    /// Vibration beim Drehen (das Klickgeräusch bleibt). Cover Flow: aus, wie beim iPod.
    var wheelHaptics: Bool { return true }
    func willAppear() {}
    func didDisappear() {}

    /// Farben neu anwenden (Bildschirm hell/dunkel, Systemfarbe).
    func applyPalette() {
        toolbar.applyPalette()
    }
}

/// Button mit Closure statt Target/Action.
final class ActionButton: UIButton {
    var handler: (() -> Void)?
    var isActive = false { didSet { applyTint() } }
    var idleColor: UIColor = .gray { didSet { applyTint() } }

    init(image: UIImage, handler: (() -> Void)? = nil) {
        self.handler = handler
        super.init(frame: .zero)
        setImage(image, for: .normal)
        imageView?.contentMode = .scaleAspectFit
        addTarget(self, action: #selector(fire), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setIcon(_ image: UIImage) {
        setImage(image, for: .normal)
    }

    private func applyTint() {
        tintColor = isActive ? Palette.accent : idleColor
    }

    @objc private func fire() {
        Feedback.press()
        handler?()
    }
}

/// Leiste unter der Statusleiste: Zurück-Pfeil links, Aktionen rechts.
final class ToolbarView: UIView {
    var onBack: (() -> Void)?

    private let gradient = CAGradientLayer()
    private let separator = CALayer()
    private lazy var backButton = ActionButton(image: Icons.backImage) { [weak self] in self?.onBack?() }
    private var leftButtons: [ActionButton] = []
    private var rightButtons: [ActionButton] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(gradient)
        layer.addSublayer(separator)
        addSubview(backButton)
        applyPalette()
    }

    required init?(coder: NSCoder) { fatalError() }

    func setButtons(left: [ActionButton] = [], right: [ActionButton] = []) {
        (leftButtons + rightButtons).forEach { $0.removeFromSuperview() }
        leftButtons = left
        rightButtons = right
        (left + right).forEach(addSubview)
        applyPalette()
        setNeedsLayout()
    }

    func applyPalette() {
        let p = ScreenPalette.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = [p.toolbarTop.cgColor, p.toolbarBottom.cgColor]
        separator.backgroundColor = p.separator.withAlphaComponent(0.6).cgColor
        CATransaction.commit()
        ([backButton] + leftButtons + rightButtons).forEach { $0.idleColor = p.toolbarIcon }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        separator.frame = CGRect(x: 0, y: h - 0.5, width: bounds.width, height: 0.5)
        CATransaction.commit()

        let size = round(h * 0.62)
        let pad = round(h * 0.35)
        let y = (h - size) / 2
        backButton.frame = CGRect(x: pad, y: y, width: size, height: size)
        var x = backButton.frame.maxX + pad
        for b in leftButtons {
            b.frame = CGRect(x: x, y: y, width: size, height: size)
            x += size + pad
        }
        x = bounds.width - pad - size
        for b in rightButtons.reversed() {
            b.frame = CGRect(x: x, y: y, width: size, height: size)
            x -= size + pad
        }
    }
}

extension CADisplayLink {
    /// Volle Bildrate: bis 120 Hz auf ProMotion-iPhones (braucht `CADisableMinimumFrameDurationOnPhone` in der Info.plist).
    func preferMaxFrameRate() {
        if #available(iOS 15.0, *) {
            let fps = Float(max(60, UIScreen.main.maximumFramesPerSecond))
            preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: fps, preferred: fps)
        } else {
            preferredFramesPerSecond = 0
        }
    }
}
