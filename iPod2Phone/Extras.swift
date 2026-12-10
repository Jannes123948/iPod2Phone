import UIKit

// MARK: - Uhr

/// Große Uhr mit Datum.
/// Uhr-Ansicht: Analog, Digital oder beides (wird in der Uhr umgeschaltet).
enum ClockStyle: String, CaseIterable {
    case analog, digital, both

    var name: String {
        switch self {
        case .analog: return L("Analog")
        case .digital: return L("Digital")
        case .both: return L("Analog + Digital")
        }
    }

    static var current: ClockStyle {
        get { return ClockStyle(rawValue: UserDefaults.standard.string(forKey: "clockStyle") ?? "") ?? .digital }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "clockStyle") }
    }
}

/// Zifferblatt mit Stunden-, Minuten- und (fließendem) Sekundenzeiger – nur CALayer.
final class AnalogClockView: UIView {
    private let face = CAShapeLayer()
    private let minuteTicks = CAShapeLayer()
    private let hourTicks = CAShapeLayer()
    private let hourHand = CALayer()
    private let minuteHand = CALayer()
    private let secondHand = CALayer()
    private let secondTail = CALayer()
    private let hub = CALayer()
    private let hubInner = CALayer()
    private var numbers: [CATextLayer] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        face.lineWidth = 2
        minuteTicks.fillColor = nil
        hourTicks.fillColor = nil
        hourTicks.lineCap = .round
        [face, minuteTicks, hourTicks].forEach { layer.addSublayer($0) }
        numbers = (1...12).map { n in
            let t = CATextLayer()
            t.string = "\(n)"
            t.alignmentMode = .center
            t.contentsScale = UIScreen.main.scale
            layer.addSublayer(t)
            return t
        }
        for hand in [hourHand, minuteHand, secondHand, secondTail] {
            hand.anchorPoint = CGPoint(x: 0.5, y: 1)
            hand.actions = ["transform": NSNull(), "position": NSNull(), "bounds": NSNull()]
        }
        [hourHand, minuteHand, secondTail, secondHand, hub, hubInner].forEach { layer.addSublayer($0) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyPalette(_ p: ScreenPalette) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.strokeColor = p.text.withAlphaComponent(0.85).cgColor
        face.fillColor = p.text.withAlphaComponent(0.04).cgColor
        minuteTicks.strokeColor = p.secondaryText.cgColor
        hourTicks.strokeColor = p.text.cgColor
        numbers.forEach { $0.foregroundColor = p.text.cgColor }
        hourHand.backgroundColor = p.text.cgColor
        minuteHand.backgroundColor = p.text.cgColor
        let accent = Palette.accent.cgColor
        secondHand.backgroundColor = accent
        secondTail.backgroundColor = accent
        hub.backgroundColor = p.text.cgColor
        hubInner.backgroundColor = accent
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        let r = side / 2
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.lineWidth = max(1.5, side * 0.012)
        face.path = UIBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: side, height: side)
            .insetBy(dx: face.lineWidth / 2, dy: face.lineWidth / 2)).cgPath
        let minor = UIBezierPath(), major = UIBezierPath()
        for i in 0..<60 {
            let a = CGFloat(i) / 60 * 2 * .pi
            let isHour = i % 5 == 0
            let outer = r * 0.93, inner = r * (isHour ? 0.80 : 0.88)
            let path = isHour ? major : minor
            path.move(to: CGPoint(x: c.x + sin(a) * inner, y: c.y - cos(a) * inner))
            path.addLine(to: CGPoint(x: c.x + sin(a) * outer, y: c.y - cos(a) * outer))
        }
        minuteTicks.path = minor.cgPath
        minuteTicks.lineWidth = max(1, side * 0.006)
        hourTicks.path = major.cgPath
        hourTicks.lineWidth = max(2, side * 0.018)
        let fontSize = max(9, round(side * 0.085))
        let font = UIFont.systemFont(ofSize: fontSize, weight: .medium)
        for (i, t) in numbers.enumerated() {
            let a = CGFloat(i + 1) / 12 * 2 * .pi
            let d = r * 0.66
            let h = ceil(font.lineHeight)
            t.font = font
            t.fontSize = fontSize
            t.frame = CGRect(x: c.x + sin(a) * d - fontSize, y: c.y - cos(a) * d - h / 2, width: fontSize * 2, height: h)
        }
        func place(_ hand: CALayer, length: CGFloat, width: CGFloat) {
            hand.transform = CATransform3DIdentity
            hand.bounds = CGRect(x: 0, y: 0, width: width, height: length)
            hand.position = c
            hand.cornerRadius = width / 2
        }
        place(hourHand, length: r * 0.5, width: max(3, side * 0.035))
        place(minuteHand, length: r * 0.75, width: max(2, side * 0.022))
        place(secondHand, length: r * 0.85, width: max(1, side * 0.008))
        place(secondTail, length: r * 0.18, width: max(1.5, side * 0.012))
        let hs = max(6, side * 0.05)
        hub.frame = CGRect(x: c.x - hs / 2, y: c.y - hs / 2, width: hs, height: hs)
        hub.cornerRadius = hs / 2
        let hi = hs * 0.5
        hubInner.frame = CGRect(x: c.x - hi / 2, y: c.y - hi / 2, width: hi, height: hi)
        hubInner.cornerRadius = hi / 2
        CATransaction.commit()
        update(Date())
    }

    /// Zeiger stellen (Sekundenzeiger fließend).
    func update(_ date: Date) {
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let sec = Double(comps.second ?? 0) + Double(comps.nanosecond ?? 0) / 1e9
        let min = Double(comps.minute ?? 0) + sec / 60
        let hour = Double((comps.hour ?? 0) % 12) + min / 60
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hourHand.transform = CATransform3DMakeRotation(CGFloat(hour / 12 * 2 * .pi), 0, 0, 1)
        minuteHand.transform = CATransform3DMakeRotation(CGFloat(min / 60 * 2 * .pi), 0, 0, 1)
        let s = CGFloat(sec / 60 * 2 * .pi)
        secondHand.transform = CATransform3DMakeRotation(s, 0, 0, 1)
        secondTail.transform = CATransform3DMakeRotation(s + .pi, 0, 0, 1)
        CATransaction.commit()
    }
}

/// Uhr: Analog, Digital oder beides. Mitte drücken bzw. Antippen wechselt die Ansicht.
final class ClockScreen: ScreenView {
    private let analog = AnalogClockView()
    private let timeLabel = UILabel()
    private let dateLabel = UILabel()
    private let hintLabel = UILabel()
    private var timer: Timer?
    private var link: CADisplayLink?
    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
    private let dateFormatter = DateFormatter()
    private var style = ClockStyle.current

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsToolbar = true
        addSubview(analog)
        for label in [timeLabel, dateLabel, hintLabel] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.5
            addSubview(label)
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        applyPalette()
        tick()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return L("Uhr") }

    override func willAppear() {
        style = ClockStyle.current
        applyStyle()
        tick()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        startHands()
    }

    override func didDisappear() {
        timer?.invalidate()
        timer = nil
        link?.invalidate()
        link = nil
    }

    deinit {
        timer?.invalidate()
        link?.invalidate()
    }

    override func applyPalette() {
        super.applyPalette()
        let p = ScreenPalette.current
        backgroundColor = p.background
        timeLabel.textColor = p.text
        dateLabel.textColor = p.secondaryText
        hintLabel.textColor = p.secondaryText
        analog.applyPalette(p)
    }

    // MARK: Ansicht wechseln

    override func centerPressed() {
        nextStyle()
    }

    @objc private func tapped() {
        nextStyle()
    }

    private func nextStyle() {
        let all = ClockStyle.allCases
        style = all[((all.firstIndex(of: style) ?? 0) + 1) % all.count]
        ClockStyle.current = style
        host?.showToast(style.name)
        UIView.transition(with: self, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction],
                          animations: { self.applyStyle() }, completion: nil)
    }

    private func applyStyle() {
        analog.isHidden = style == .digital
        timeLabel.isHidden = style == .analog
        hintLabel.text = Settings.deviceModel == .nano ? L("Antippen: Analog / Digital") : L("Mitte: Analog / Digital")
        startHands()
        setNeedsLayout()
        layoutIfNeeded()
    }

    /// Fließender Sekundenzeiger nur, solange die Analog-Uhr zu sehen ist.
    private func startHands() {
        link?.invalidate()
        link = nil
        guard style != .digital, window != nil || timer != nil else { return }
        let l = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.step))
        l.preferredFramesPerSecond = 30
        l.add(to: .main, forMode: .common)
        link = l
    }

    fileprivate func stepHands() {
        analog.update(Date())
    }

    private func tick() {
        let now = Date()
        timeLabel.text = timeFormatter.string(from: now)
        dateFormatter.locale = Language.effective.locale
        dateFormatter.dateStyle = .full
        dateFormatter.timeStyle = .none
        dateLabel.text = dateFormatter.string(from: now)
        if link == nil { analog.update(now) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        hintLabel.font = UIFont.systemFont(ofSize: max(10, round(c.height * 0.035)))
        let hh = ceil(hintLabel.font.lineHeight)
        hintLabel.frame = CGRect(x: c.minX + 10, y: c.maxY - hh - round(c.height * 0.03), width: c.width - 20, height: hh)
        let area = CGRect(x: c.minX, y: c.minY, width: c.width, height: hintLabel.frame.minY - c.minY)

        let size: CGFloat
        switch style {
        case .digital: size = max(24, round(c.height * 0.24))
        case .both: size = max(18, round(c.height * 0.11))
        case .analog: size = 0
        }
        timeLabel.font = UIFont.monospacedDigitSystemFont(ofSize: max(12, size), weight: .light)
        dateLabel.font = UIFont.systemFont(ofSize: max(12, round(c.height * (style == .digital ? 0.072 : 0.05))))
        let th = style == .analog ? 0 : ceil(timeLabel.font.lineHeight)
        let dh = ceil(dateLabel.font.lineHeight)
        let gap = round(c.height * 0.03)
        let dial = style == .digital ? 0 : max(60, min(area.width * 0.8, area.height - th - dh - gap * 3))
        let total = dial + (dial > 0 ? gap : 0) + th + dh
        var y = area.minY + max(gap, (area.height - total) / 2)
        if dial > 0 {
            analog.frame = CGRect(x: round(c.midX - dial / 2), y: round(y), width: dial, height: dial)
            y += dial + gap
        }
        timeLabel.frame = CGRect(x: c.minX + 10, y: y, width: c.width - 20, height: th); y += th
        dateLabel.frame = CGRect(x: c.minX + 10, y: y, width: c.width - 20, height: dh)
    }
}

/// Hält den Bildschirm nicht fest (CADisplayLink hält sein Ziel stark).
private final class DisplayLinkProxy: NSObject {
    weak var target: ClockScreen?
    init(_ target: ClockScreen) { self.target = target }
    @objc func step() { target?.stepHands() }
}

// MARK: - Stoppuhr

/// Läuft weiter, auch wenn man den Bildschirm verlässt.
final class Stopwatch {
    static let shared = Stopwatch()

    private var startedAt: Date?
    private var stored: TimeInterval = 0
    private(set) var laps: [TimeInterval] = []

    var isRunning: Bool { return startedAt != nil }

    var elapsed: TimeInterval {
        guard let s = startedAt else { return stored }
        return stored + Date().timeIntervalSince(s)
    }

    func toggle() {
        if let s = startedAt {
            stored += Date().timeIntervalSince(s)
            startedAt = nil
        } else {
            startedAt = Date()
        }
    }

    func lap() {
        guard isRunning else { return }
        laps.insert(elapsed, at: 0)
    }

    func reset() {
        startedAt = nil
        stored = 0
        laps = []
    }

    /// "01:23,45" bzw. "1:01:23,45" (Englisch mit Punkt).
    static func format(_ t: TimeInterval) -> String {
        let cs = Int((max(0, t) * 100).rounded(.down))
        let h = cs / 360_000, m = (cs / 6000) % 60, s = (cs / 100) % 60, c = cs % 100
        let sep = Language.effective == .en ? "." : ","
        let main = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        return main + sep + String(format: "%02d", c)
    }
}

final class StopwatchScreen: ScreenView {
    private let touchArea = UIView()
    private let timeLabel = UILabel()
    private let lapsLabel = UILabel()
    private let hintLabel = UILabel()
    private var timer: Timer?
    private let watch = Stopwatch.shared

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsToolbar = true
        addSubview(touchArea)
        timeLabel.textAlignment = .center
        timeLabel.adjustsFontSizeToFitWidth = true
        timeLabel.minimumScaleFactor = 0.5
        lapsLabel.numberOfLines = 0
        lapsLabel.textAlignment = .center
        hintLabel.textAlignment = .center
        hintLabel.adjustsFontSizeToFitWidth = true
        hintLabel.minimumScaleFactor = 0.6
        [timeLabel, lapsLabel, hintLabel].forEach(addSubview)

        touchArea.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        touchArea.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(held(_:))))
        applyPalette()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return L("Stoppuhr") }

    override func willAppear() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
            self?.refreshTime()
        }
    }

    override func didDisappear() {
        timer?.invalidate()
        timer = nil
    }

    deinit { timer?.invalidate() }

    override func applyPalette() {
        super.applyPalette()
        let p = ScreenPalette.current
        backgroundColor = p.background
        timeLabel.textColor = p.text
        lapsLabel.textColor = p.secondaryText
        hintLabel.textColor = p.secondaryText
    }

    /// Mitte = Start/Stopp.
    override func centerPressed() {
        watch.toggle()
        refresh()
    }

    /// Mitte halten = Runde (läuft) bzw. Zurücksetzen (gestoppt).
    override func centerHeld() {
        if watch.isRunning { watch.lap() } else { watch.reset() }
        refresh()
    }

    @objc private func tapped() {
        Feedback.press()
        centerPressed()
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        Feedback.press()
        centerHeld()
    }

    private func refresh() {
        refreshTime()
        if watch.isRunning {
            hintLabel.text = L("Mitte: Stopp · Halten: Runde")
        } else if watch.elapsed > 0 {
            hintLabel.text = L("Mitte: Weiter · Halten: Zurücksetzen")
        } else {
            hintLabel.text = L("Mitte: Start")
        }
        var lines: [String] = []
        let total = watch.laps.count
        for (i, t) in watch.laps.prefix(4).enumerated() {
            lines.append("\(L("Runde")) \(total - i)   \(Stopwatch.format(t))")
        }
        lapsLabel.text = lines.joined(separator: "\n")
    }

    private func refreshTime() {
        timeLabel.text = Stopwatch.format(watch.elapsed)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        touchArea.frame = c
        let size = max(24, round(c.height * 0.24))
        timeLabel.font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .light)
        lapsLabel.font = UIFont.monospacedDigitSystemFont(ofSize: max(11, round(size * 0.3)), weight: .regular)
        hintLabel.font = UIFont.systemFont(ofSize: max(11, round(size * 0.28)))
        let th = ceil(timeLabel.font.lineHeight)
        let hh = ceil(hintLabel.font.lineHeight)
        timeLabel.frame = CGRect(x: c.minX + 8, y: c.minY + round(c.height * 0.1), width: c.width - 16, height: th)
        hintLabel.frame = CGRect(x: c.minX + 8, y: c.maxY - hh - 8, width: c.width - 16, height: hh)
        lapsLabel.frame = CGRect(x: c.minX + 8, y: timeLabel.frame.maxY + 4, width: c.width - 16,
                                 height: max(0, hintLabel.frame.minY - timeLabel.frame.maxY - 8))
    }
}

// MARK: - Spiel "Blöcke"

/// Ball-und-Schläger-Spiel: Rad bewegt den Schläger, Mitte startet / pausiert.
final class BlocksGameScreen: ScreenView {
    private enum State { case ready, playing, paused, over, won }

    private struct Brick {
        let rect: CGRect
        var alive: Bool
        let layer: CALayer
    }

    private static let rowColors: [UIColor] = [
        UIColor(r: 0.92, g: 0.30, b: 0.28), UIColor(r: 0.96, g: 0.58, b: 0.20),
        UIColor(r: 0.95, g: 0.82, b: 0.25), UIColor(r: 0.36, g: 0.76, b: 0.38),
        UIColor(r: 0.30, g: 0.58, b: 0.92)
    ]
    private let columns = 8

    private let touchArea = UIView()
    private let paddle = CALayer()
    private let ball = CALayer()
    private let hud = UILabel()
    private let message = UILabel()
    private var bricks: [Brick] = []
    private var state: State = .ready
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    private var field = CGRect.zero
    private var paddleX: CGFloat = 0
    private var ballPos = CGPoint.zero
    private var velocity = CGVector.zero
    private var speed: CGFloat = 0
    private var score = 0
    private var lives = 3

    private var best: Int {
        get { return UserDefaults.standard.integer(forKey: "blocksBest") }
        set { UserDefaults.standard.set(newValue, forKey: "blocksBest") }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsToolbar = true
        addSubview(touchArea)
        layer.addSublayer(paddle)
        layer.addSublayer(ball)
        hud.textAlignment = .center
        hud.adjustsFontSizeToFitWidth = true
        hud.minimumScaleFactor = 0.6
        message.textAlignment = .center
        message.numberOfLines = 0
        [hud, message].forEach(addSubview)
        touchArea.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        // Ohne Click Wheel (nano): Schläger mit dem Finger ziehen.
        touchArea.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))
        applyPalette()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return L("Blöcke") }

    override func applyPalette() {
        super.applyPalette()
        let p = ScreenPalette.current
        backgroundColor = p.background
        hud.textColor = p.secondaryText
        message.textColor = p.text
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        paddle.backgroundColor = p.text.cgColor
        ball.backgroundColor = Palette.accent.cgColor
        CATransaction.commit()
    }

    override func didDisappear() {
        if state == .playing { state = .paused }
        stopLink()
        updateHUD()
    }

    // MARK: Geometrie

    private var paddleSize: CGSize {
        return CGSize(width: round(field.width * 0.22), height: max(5, round(field.height * 0.035)))
    }

    private var paddleY: CGFloat { return field.maxY - paddleSize.height - 6 }

    private var ballRadius: CGFloat { return max(3.5, round(field.width * 0.016)) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect.insetBy(dx: 6, dy: 4)
        touchArea.frame = contentRect
        let hudH = max(16, round(c.height * 0.09))
        hud.font = UIFont.monospacedDigitSystemFont(ofSize: round(hudH * 0.72), weight: .medium)
        hud.frame = CGRect(x: c.minX, y: c.minY, width: c.width, height: hudH)
        message.font = UIFont.systemFont(ofSize: max(14, round(c.height * 0.065)), weight: .semibold)
        message.frame = CGRect(x: c.minX + 10, y: c.minY + c.height * 0.45, width: c.width - 20, height: c.height * 0.3)
        let f = CGRect(x: c.minX, y: c.minY + hudH, width: c.width, height: c.height - hudH)
        if f.width > 0, f.height > 0, f != field {
            field = f
            newGame()
        }
    }

    // MARK: Spielablauf

    private func newGame() {
        stopLink()
        score = 0
        lives = 3
        buildBricks()
        resetBall()
        state = .ready
        updateHUD()
    }

    private func buildBricks() {
        bricks.forEach { $0.layer.removeFromSuperlayer() }
        bricks = []
        let gap: CGFloat = 3
        let w = (field.width - gap * CGFloat(columns + 1)) / CGFloat(columns)
        let h = max(8, round(field.height * 0.055))
        let top = field.minY + round(field.height * 0.06)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (row, color) in BlocksGameScreen.rowColors.enumerated() {
            for col in 0..<columns {
                let rect = CGRect(x: field.minX + gap + CGFloat(col) * (w + gap),
                                  y: top + CGFloat(row) * (h + gap), width: w, height: h)
                let l = CALayer()
                l.frame = rect
                l.cornerRadius = 2
                l.backgroundColor = color.cgColor
                layer.insertSublayer(l, below: paddle)
                bricks.append(Brick(rect: rect, alive: true, layer: l))
            }
        }
        CATransaction.commit()
    }

    private func resetBall() {
        paddleX = field.midX
        speed = field.height * 0.85
        velocity = .zero
        placeBallOnPaddle()
        render()
    }

    private func placeBallOnPaddle() {
        ballPos = CGPoint(x: paddleX, y: paddleY - ballRadius - 1)
    }

    private func launch() {
        let angle = CGFloat.random(in: -0.5...0.5)
        velocity = CGVector(dx: sin(angle) * speed, dy: -cos(angle) * speed)
        state = .playing
        startLink()
    }

    private func finish(won: Bool) {
        state = won ? .won : .over
        velocity = .zero
        stopLink()
        if score > best { best = score }
    }

    private func updateHUD() {
        hud.text = "\(L("Punkte")) \(score)    \(L("Leben")) \(max(0, lives))    \(L("Rekord")) \(max(best, score))"
        switch state {
        case .ready: message.text = L("Mitte drücken zum Starten")
        case .playing: message.text = nil
        case .paused: message.text = L("Pause")
        case .over: message.text = L("Spiel vorbei") + "\n" + L("Mitte drücken für neues Spiel")
        case .won: message.text = L("Gewonnen!") + "\n" + L("Mitte drücken für neues Spiel")
        }
    }

    // MARK: Bedienung

    override func wheelRotated(_ delta: Int) -> Bool {
        guard state == .ready || state == .playing, field.width > 0 else { return false }
        let half = paddleSize.width / 2
        let before = paddleX
        paddleX = max(field.minX + half, min(field.maxX - half, paddleX + CGFloat(delta) * field.width * 0.045))
        if state == .ready { placeBallOnPaddle() }
        render()
        return paddleX != before
    }

    override func centerPressed() {
        switch state {
        case .ready: launch()
        case .playing:
            state = .paused
            stopLink()
        case .paused:
            state = .playing
            startLink()
        case .over, .won:
            newGame()
        }
        updateHUD()
    }

    @objc private func tapped() {
        Feedback.press()
        centerPressed()
    }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        guard state == .ready || state == .playing, field.width > 0 else { return }
        let half = paddleSize.width / 2
        paddleX = max(field.minX + half, min(field.maxX - half, g.location(in: self).x))
        if state == .ready { placeBallOnPaddle() }
        render()
    }

    // MARK: Animation

    private func startLink() {
        stopLink()
        lastTime = 0
        let l = CADisplayLink(target: self, selector: #selector(step(_:)))
        l.preferMaxFrameRate()
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ l: CADisplayLink) {
        if lastTime == 0 {
            lastTime = l.timestamp
            return
        }
        let dt = CGFloat(min(1.0 / 30, l.timestamp - lastTime))
        lastTime = l.timestamp
        guard state == .playing else { return }
        // Teilschritte, damit der Ball nicht durch Blöcke "tunnelt".
        for _ in 0..<3 {
            advance(dt / 3)
            if state != .playing { break }
        }
        render()
        updateHUD()
    }

    private func advance(_ dt: CGFloat) {
        let r = ballRadius
        ballPos.x += velocity.dx * dt
        ballPos.y += velocity.dy * dt

        // Wände
        if ballPos.x - r < field.minX {
            ballPos.x = field.minX + r
            velocity.dx = abs(velocity.dx)
        }
        if ballPos.x + r > field.maxX {
            ballPos.x = field.maxX - r
            velocity.dx = -abs(velocity.dx)
        }
        if ballPos.y - r < field.minY {
            ballPos.y = field.minY + r
            velocity.dy = abs(velocity.dy)
        }

        // Schläger: Abprallwinkel hängt von der Trefferstelle ab.
        let ps = paddleSize
        let paddleRect = CGRect(x: paddleX - ps.width / 2, y: paddleY, width: ps.width, height: ps.height)
        let ballRect = CGRect(x: ballPos.x - r, y: ballPos.y - r, width: 2 * r, height: 2 * r)
        if velocity.dy > 0, ballRect.intersects(paddleRect), ballPos.y < paddleRect.midY {
            let offset = max(-1, min(1, (ballPos.x - paddleX) / (ps.width / 2)))
            let angle = offset * 1.05
            velocity = CGVector(dx: sin(angle) * speed, dy: -cos(angle) * speed)
            ballPos.y = paddleRect.minY - r
            Feedback.tick()
        }

        // Blöcke
        if let i = bricks.firstIndex(where: { $0.alive && $0.rect.intersects(ballRect) }) {
            let b = bricks[i].rect
            let overlapX = min(ballRect.maxX - b.minX, b.maxX - ballRect.minX)
            let overlapY = min(ballRect.maxY - b.minY, b.maxY - ballRect.minY)
            if overlapX < overlapY { velocity.dx = -velocity.dx } else { velocity.dy = -velocity.dy }
            bricks[i].alive = false
            bricks[i].layer.isHidden = true
            score += 10
            speed = min(field.height * 1.6, speed * 1.012)
            let len = hypot(velocity.dx, velocity.dy)
            if len > 0 {
                velocity.dx *= speed / len
                velocity.dy *= speed / len
            }
            Feedback.tick()
            if !bricks.contains(where: { $0.alive }) {
                finish(won: true)
                return
            }
        }

        // Ball verloren
        if ballPos.y - r > field.maxY {
            lives -= 1
            if lives <= 0 {
                finish(won: false)
            } else {
                state = .ready
                velocity = .zero
                stopLink()
                placeBallOnPaddle()
            }
        }
    }

    private func render() {
        guard field.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ps = paddleSize
        paddle.frame = CGRect(x: paddleX - ps.width / 2, y: paddleY, width: ps.width, height: ps.height)
        paddle.cornerRadius = ps.height / 2
        let r = ballRadius
        ball.frame = CGRect(x: ballPos.x - r, y: ballPos.y - r, width: 2 * r, height: 2 * r)
        ball.cornerRadius = r
        CATransaction.commit()
    }
}
