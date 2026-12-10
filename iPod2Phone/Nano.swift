import UIKit

// MARK: - Startbildschirm (iPod nano, 7. Generation)

/// Startbildschirm im nano-Stil: runde Symbole mit Namen, seitenweise wischen, Seitenpunkte unten.
/// Antippen öffnet die App; die Home-Taste unter dem Bildschirm führt immer hierher zurück.
final class NanoHomeScreen: ScreenView, UIScrollViewDelegate {
    private struct App {
        let name: String
        let colors: (UIColor, UIColor)
        let glyph: UIImage
        let action: (IPodViewController) -> Void
    }

    private let wallpaper = CAGradientLayer()
    private let scroll = UIScrollView()
    private let dots = PageDotsView()
    private var apps: [App] = []
    private var icons: [NanoIconView] = []
    private var page = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.insertSublayer(wallpaper, at: 0)
        scroll.isPagingEnabled = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.delegate = self
        addSubview(scroll)
        addSubview(dots)
        applyPalette()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return "iPod" }

    /// Wischen blättert hier die Seiten – nicht zurück (es gibt kein Zurück).
    override var allowsSwipeBack: Bool { return false }

    override func willAppear() {
        reload()
    }

    override func applyPalette() {
        super.applyPalette()
        let p = ScreenPalette.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if p.isDark {
            wallpaper.colors = [UIColor(r: 0.17, g: 0.19, b: 0.25).cgColor, UIColor(r: 0.03, g: 0.03, b: 0.05).cgColor]
        } else {
            wallpaper.colors = [UIColor(r: 0.97, g: 0.97, b: 0.99).cgColor, UIColor(r: 0.80, g: 0.83, b: 0.88).cgColor]
        }
        CATransaction.commit()
        dots.palette = p
        icons.forEach { $0.labelColor = p.isDark ? .white : UIColor(white: 0.1, alpha: 1) }
    }

    /// Symbole neu aufbauen ("Wiedergabe" erscheint nur, wenn Musik oder Radio läuft).
    func reload() {
        apps = NanoHomeScreen.makeApps()
        icons.forEach { $0.removeFromSuperview() }
        icons = apps.indices.map { (i: Int) -> NanoIconView in
            let app = apps[i]
            let v = NanoIconView(name: app.name, colors: app.colors, glyph: app.glyph)
            v.onTap = { [weak self] in
                guard let self = self, let host = self.host, !host.locked else { return }
                Feedback.press()
                self.apps[i].action(host)
            }
            scroll.addSubview(v)
            return v
        }
        applyPalette()
        setNeedsLayout()
    }

    private static func makeApps() -> [App] {
        func glyph(_ build: (CGRect) -> UIBezierPath, stroke: CGFloat? = 2.4) -> UIImage {
            return Icons.image(size: CGSize(width: 34, height: 34), stroke: stroke, build)
        }
        var list: [App] = []
        let radio = RadioPlayer.shared
        if Player.shared.nowPlayingItem != nil || radio.isActive {
            list.append(App(name: L("Wiedergabe"), colors: (Palette.accent.adjusted(0.12), Palette.accent.adjusted(-0.2)),
                            glyph: glyph(Icons.playPause, stroke: nil), action: { $0.showNowPlaying() }))
        }
        list += [
            App(name: L("Musik"), colors: (UIColor(r: 1.0, g: 0.55, b: 0.25), UIColor(r: 0.93, g: 0.18, b: 0.28)),
                glyph: glyph(Icons.note, stroke: nil), action: { $0.push(Menus.music()) }),
            App(name: L("Radio"), colors: (UIColor(r: 0.98, g: 0.33, b: 0.42), UIColor(r: 0.74, g: 0.06, b: 0.2)),
                glyph: glyph(Icons.radio), action: { $0.push(Menus.radio()) }),
            App(name: L("Podcasts"), colors: (UIColor(r: 0.75, g: 0.45, b: 0.98), UIColor(r: 0.48, g: 0.18, b: 0.82)),
                glyph: glyph(Icons.podcast), action: { $0.push(Menus.podcasts()) }),
            App(name: L("Hörbücher"), colors: (UIColor(r: 1.0, g: 0.72, b: 0.3), UIColor(r: 0.9, g: 0.45, b: 0.08)),
                glyph: glyph(Icons.book), action: { $0.push(Menus.audiobooks()) }),
            App(name: L("Wetter"), colors: (UIColor(r: 0.36, g: 0.68, b: 1.0), UIColor(r: 0.12, g: 0.38, b: 0.85)),
                glyph: glyph(Icons.weather), action: { $0.push(WeatherScreen()) }),
            App(name: L("Uhr"), colors: (UIColor(white: 0.32, alpha: 1), UIColor(white: 0.08, alpha: 1)),
                glyph: glyph(Icons.clock), action: { $0.push(ClockScreen()) }),
            App(name: L("Stoppuhr"), colors: (UIColor(r: 0.42, g: 0.75, b: 1.0), UIColor(r: 0.1, g: 0.42, b: 0.85)),
                glyph: glyph(Icons.stopwatch), action: { $0.push(StopwatchScreen()) }),
            App(name: L("Blöcke"), colors: (UIColor(r: 0.45, g: 0.9, b: 0.45), UIColor(r: 0.1, g: 0.6, b: 0.25)),
                glyph: glyph(Icons.game), action: { $0.push(BlocksGameScreen()) }),
            App(name: L("Einstellungen"), colors: (UIColor(white: 0.72, alpha: 1), UIColor(white: 0.45, alpha: 1)),
                glyph: glyph(Icons.gear, stroke: 2), action: { $0.push(Menus.settings()) })
        ]
        return list
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wallpaper.frame = bounds
        CATransaction.commit()
        let dotsH: CGFloat = 22
        dots.frame = CGRect(x: 0, y: c.maxY - dotsH - 4, width: c.width, height: dotsH)
        scroll.frame = CGRect(x: c.minX, y: c.minY, width: c.width, height: dots.frame.minY - c.minY)
        let W = scroll.bounds.width, H = scroll.bounds.height
        guard W > 0, H > 0 else { return }

        // Zwei Spalten; bei hohem Bildschirm vier Reihen, sonst drei.
        let cols = 2
        let rows = H / W > 1.45 ? 4 : 3
        let perPage = cols * rows
        let pages = max(1, Int(ceil(Double(icons.count) / Double(perPage))))
        let cellW = W / CGFloat(cols), cellH = H / CGFloat(rows)
        let side = floor(min(cellW * 0.62, cellH * 0.66))
        for (i, v) in icons.enumerated() {
            let pg = i / perPage, idx = i % perPage
            let col = idx % cols, row = idx / cols
            let cx = CGFloat(pg) * W + cellW * (CGFloat(col) + 0.5)
            let cy = cellH * (CGFloat(row) + 0.47)
            v.frame = CGRect(x: round(cx - cellW / 2), y: round(cy - side / 2 - 2), width: round(cellW), height: round(side + 26))
            v.iconSide = side
        }
        scroll.contentSize = CGSize(width: W * CGFloat(pages), height: H)
        dots.isHidden = pages < 2
        if dots.count != pages { dots.count = pages }
        page = min(page, pages - 1)
        scroll.contentOffset = CGPoint(x: CGFloat(page) * W, y: 0)
        dots.current = page
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let w = scrollView.bounds.width
        guard w > 0 else { return }
        let p = Int((scrollView.contentOffset.x / w).rounded())
        if p != page, p >= 0, p < dots.count {
            page = p
            dots.current = p
        }
    }

    // Falls doch ein Rad bedient wird: seitenweise blättern.
    override func wheelRotated(_ delta: Int) -> Bool {
        let target = max(0, min(dots.count - 1, page + (delta > 0 ? 1 : -1)))
        guard target != page else { return false }
        page = target
        dots.current = page
        scroll.setContentOffset(CGPoint(x: CGFloat(page) * scroll.bounds.width, y: 0), animated: true)
        return true
    }
}

/// Rundes App-Symbol mit Verlauf, weißem Zeichen und Namen darunter.
final class NanoIconView: UIControl {
    var onTap: (() -> Void)?
    var iconSide: CGFloat = 60 { didSet { setNeedsLayout() } }
    var labelColor: UIColor = .white { didSet { label.textColor = labelColor } }

    private let circle = CAGradientLayer()
    private let gloss = CAGradientLayer()
    private let glyphView = UIImageView()
    private let label = UILabel()

    init(name: String, colors: (UIColor, UIColor), glyph: UIImage) {
        super.init(frame: .zero)
        circle.colors = [colors.0.cgColor, colors.1.cgColor]
        circle.startPoint = CGPoint(x: 0.5, y: 0)
        circle.endPoint = CGPoint(x: 0.5, y: 1)
        circle.shadowColor = UIColor.black.cgColor
        circle.shadowOpacity = 0.3
        circle.shadowRadius = 3
        circle.shadowOffset = CGSize(width: 0, height: 2)
        gloss.colors = [UIColor(white: 1, alpha: 0.35).cgColor, UIColor(white: 1, alpha: 0).cgColor]
        gloss.startPoint = CGPoint(x: 0.5, y: 0)
        gloss.endPoint = CGPoint(x: 0.5, y: 0.55)
        circle.addSublayer(gloss)
        layer.addSublayer(circle)
        glyphView.image = glyph
        glyphView.tintColor = .white
        glyphView.contentMode = .scaleAspectFit
        glyphView.isUserInteractionEnabled = false
        addSubview(glyphView)
        label.text = name
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        label.isUserInteractionEnabled = false
        addSubview(label)
        addTarget(self, action: #selector(fire), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            let s: CGFloat = isHighlighted ? 0.9 : 1
            UIView.animate(withDuration: 0.12) {
                self.glyphView.transform = CGAffineTransform(scaleX: s, y: s)
            }
            circle.opacity = isHighlighted ? 0.75 : 1
        }
    }

    @objc private func fire() { onTap?() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = iconSide
        let r = CGRect(x: round((bounds.width - side) / 2), y: 0, width: side, height: side)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        circle.frame = r
        circle.cornerRadius = side / 2
        circle.shadowPath = UIBezierPath(ovalIn: CGRect(origin: .zero, size: r.size)).cgPath
        gloss.frame = CGRect(origin: .zero, size: r.size)
        gloss.cornerRadius = side / 2
        CATransaction.commit()
        glyphView.transform = .identity
        glyphView.frame = r.insetBy(dx: side * 0.27, dy: side * 0.27)
        label.font = UIFont.systemFont(ofSize: max(11, round(side * 0.16)), weight: .medium)
        label.frame = CGRect(x: 2, y: r.maxY + 4, width: bounds.width - 4, height: ceil(label.font.lineHeight))
    }
}

// MARK: - Home-Taste

/// Runde Taste unter dem Bildschirm mit abgerundetem Quadrat. Drücken = Startbildschirm,
/// 1 s halten = Tastensperre (wie MENU halten beim classic).
final class NanoHomeButton: UIControl {
    var onPress: (() -> Void)?
    var onHold: (() -> Void)?

    private let face = CAShapeLayer()
    private let mark = CAShapeLayer()
    private var holdTimer: Timer?
    private var held = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        face.lineWidth = 1
        mark.fillColor = UIColor.clear.cgColor
        mark.lineWidth = 1.5
        layer.addSublayer(face)
        layer.addSublayer(mark)
        isExclusiveTouch = true
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Holo: durchsichtige Taste mit leuchtendem Rand in der Holo-Farbe.
    func setHologram(_ c: UIColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.fillColor = c.withAlphaComponent(0.12).cgColor
        face.strokeColor = c.withAlphaComponent(0.85).cgColor
        face.lineWidth = 1.5
        face.shadowColor = c.cgColor
        face.shadowOpacity = 0.8
        face.shadowRadius = 8
        face.shadowOffset = .zero
        mark.strokeColor = c.adjusted(0.25).cgColor
        CATransaction.commit()
        glowing = true
        setNeedsLayout()
    }

    private var glowing = false

    /// Farben passend zur Vorderseite (weiß oder schwarz).
    func setColors(front: UIColor) {
        let darkFront = front.luminance < 0.5
        glowing = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.lineWidth = 1
        face.shadowOpacity = 0
        face.fillColor = front.adjusted(darkFront ? 0.04 : -0.03).cgColor
        face.strokeColor = UIColor(white: darkFront ? 1 : 0, alpha: 0.14).cgColor
        mark.strokeColor = UIColor(white: darkFront ? 1 : 0, alpha: darkFront ? 0.45 : 0.3).cgColor
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let d = min(bounds.width, bounds.height)
        let r = CGRect(x: (bounds.width - d) / 2, y: (bounds.height - d) / 2, width: d, height: d)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.frame = bounds
        face.path = UIBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).cgPath
        // Holo: nur der Rand leuchtet (ein voller Schatten schiene durch die durchsichtige Fläche).
        let band = UIBezierPath(ovalIn: r)
        band.append(UIBezierPath(ovalIn: r.insetBy(dx: 3, dy: 3)).reversing())
        face.shadowPath = glowing ? band.cgPath : nil
        mark.frame = bounds
        let m = d * 0.3
        mark.path = UIBezierPath(roundedRect: r.insetBy(dx: m, dy: m), cornerRadius: d * 0.1).cgPath
        CATransaction.commit()
    }

    override var isHighlighted: Bool {
        didSet { face.opacity = isHighlighted ? 0.7 : 1 }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        held = false
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.held = true
            self.onHold?()
        }
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        holdTimer?.invalidate()
        holdTimer = nil
        if !held, let t = touch, bounds.insetBy(dx: -20, dy: -20).contains(t.location(in: self)) {
            onPress?()
        }
    }

    override func cancelTracking(with event: UIEvent?) {
        holdTimer?.invalidate()
        holdTimer = nil
    }
}
