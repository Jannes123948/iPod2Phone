import UIKit
import MediaPlayer

/// Die iPod-Statusleiste: Titel links, Uhrzeit in der Mitte, Lautsprecher/Wiedergabe/Akku rechts.
final class StatusBarView: UIView {
    var title: String = "" { didSet { titleLabel.text = title } }
    /// Schloss-Symbol bei aktiver Tastensperre.
    var locked = false {
        didSet {
            lockView.isHidden = !locked
            setNeedsLayout()
        }
    }
    private let lockView = UIImageView(image: Icons.image(size: CGSize(width: 10, height: 13), Icons.lock))

    private let titleLabel = UILabel()
    private let timeLabel = UILabel()
    private let speakerView = UIImageView()
    private let stateView = UIImageView()
    private let battery = BatteryView()
    private let percentLabel = UILabel()
    private let gradient = CAGradientLayer()
    private let separator = CALayer()
    private var timer: Timer?
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let playImage = Icons.image(size: CGSize(width: 10, height: 12), Icons.play)
    private static let pauseImage = Icons.image(size: CGSize(width: 10, height: 12), Icons.pause)
    private static let speakerImage = Icons.image(size: CGSize(width: 12, height: 12), Icons.speaker)

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(gradient)
        layer.addSublayer(separator)
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.65
        timeLabel.textAlignment = .center
        speakerView.image = StatusBarView.speakerImage
        stateView.contentMode = .scaleAspectFit
        speakerView.contentMode = .scaleAspectFit
        lockView.contentMode = .scaleAspectFit
        lockView.isHidden = true
        percentLabel.textAlignment = .right
        [titleLabel, timeLabel, speakerView, stateView, battery, percentLabel, lockView].forEach(addSubview)

        UIDevice.current.isBatteryMonitoringEnabled = true
        NotificationCenter.default.addObserver(self, selector: #selector(updateBattery),
                                               name: UIDevice.batteryLevelDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateBattery),
                                               name: UIDevice.batteryStateDidChangeNotification, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.updateTime()
        }
        applyPalette()
        updateTime()
        updateBattery()
        updatePlaybackState()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { timer?.invalidate() }

    func applyPalette() {
        let p = ScreenPalette.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = [p.statusTop.cgColor, p.statusBottom.cgColor]
        separator.backgroundColor = p.separator.cgColor
        CATransaction.commit()
        titleLabel.textColor = p.statusText
        timeLabel.textColor = p.statusText
        speakerView.tintColor = p.statusText
        stateView.tintColor = p.statusText
        lockView.tintColor = p.statusText
        battery.color = p.statusText
        percentLabel.textColor = p.statusText
        // Einstellung "Akku in Statusleiste" kann sich geändert haben.
        updateBattery()
        setNeedsLayout()
    }

    func updatePlaybackState() {
        let radio = RadioPlayer.shared
        if radio.isActive {
            stateView.image = radio.isPlaying ? StatusBarView.playImage : StatusBarView.pauseImage
            stateView.isHidden = false
            return
        }
        switch Player.shared.mp.playbackState {
        case .playing, .seekingForward, .seekingBackward:
            stateView.image = StatusBarView.playImage
            stateView.isHidden = false
        case .paused, .interrupted:
            stateView.image = StatusBarView.pauseImage
            stateView.isHidden = false
        default:
            stateView.isHidden = true
        }
    }

    private func updateTime() {
        timeLabel.text = formatter.string(from: Date())
    }

    @objc private func updateBattery() {
        let level = UIDevice.current.batteryLevel
        battery.level = level < 0 ? 1 : CGFloat(level)
        // Blitz beim Laden (auch wenn voll und noch am Kabel).
        battery.charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
        let percent = level < 0 ? 100 : Int((level * 100).rounded())
        percentLabel.text = Language.effective == .en ? "\(percent)%" : "\(percent) %"
        let style = Settings.batteryStyle
        battery.isHidden = !style.showsIcon
        percentLabel.isHidden = !style.showsPercent
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        let w = bounds.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        separator.frame = CGRect(x: 0, y: h - 0.5, width: w, height: 0.5)
        CATransaction.commit()

        titleLabel.font = UIFont.systemFont(ofSize: round(h * 0.62), weight: .regular)
        timeLabel.font = UIFont.monospacedDigitSystemFont(ofSize: round(h * 0.62), weight: .regular)

        let pad = round(h * 0.45)
        let timeW = h * 2.6
        timeLabel.frame = CGRect(x: (w - timeW) / 2, y: 0, width: timeW, height: h)
        titleLabel.frame = CGRect(x: pad, y: 0, width: timeLabel.frame.minX - pad - 4, height: h)

        // Von rechts nach links: Akku-Symbol, Prozent, Play/Pause, Lautsprecher, Schloss.
        var right = w - pad
        let bw = h * 1.1, bh = h * 0.48
        if !battery.isHidden {
            battery.frame = CGRect(x: right - bw, y: (h - bh) / 2, width: bw, height: bh)
            right = battery.frame.minX - h * 0.25
        }
        if !percentLabel.isHidden {
            percentLabel.font = UIFont.monospacedDigitSystemFont(ofSize: round(h * 0.52), weight: .regular)
            let pw = ceil(percentLabel.sizeThatFits(CGSize(width: w, height: h)).width)
            percentLabel.frame = CGRect(x: right - pw, y: 0, width: pw, height: h)
            right = percentLabel.frame.minX - h * 0.25
        }
        let icon = h * 0.45
        stateView.frame = CGRect(x: right - icon - h * 0.2, y: (h - icon) / 2, width: icon, height: icon)
        speakerView.frame = CGRect(x: stateView.frame.minX - icon - h * 0.4, y: (h - icon) / 2, width: icon, height: icon)
        let lockH = h * 0.55
        lockView.frame = CGRect(x: speakerView.frame.minX - lockH * 0.8 - h * 0.4, y: (h - lockH) / 2,
                                width: lockH * 0.8, height: lockH)
    }
}

final class BatteryView: UIView {
    var level: CGFloat = 1 { didSet { setNeedsDisplay() } }
    var charging = false { didSet { setNeedsDisplay() } }
    var color: UIColor = .black { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        let nubW = bounds.width * 0.08
        let body = CGRect(x: 0.75, y: 0.75, width: bounds.width - nubW - 1.5, height: bounds.height - 1.5)
        let outline = UIBezierPath(roundedRect: body, cornerRadius: bounds.height * 0.2)
        outline.lineWidth = 1.5
        color.setStroke()
        outline.stroke()

        color.setFill()
        UIBezierPath(roundedRect: CGRect(x: body.maxX + 0.5, y: bounds.height * 0.3, width: nubW, height: bounds.height * 0.4),
                     cornerRadius: 1).fill()

        let inner = body.insetBy(dx: 2.5, dy: 2.5)
        let fill = CGRect(x: inner.minX, y: inner.minY, width: inner.width * max(0.05, min(1, level)), height: inner.height)
        let fillColor: UIColor = charging ? UIColor(red: 0.2, green: 0.75, blue: 0.25, alpha: 1)
            : (level < 0.2 ? UIColor(red: 0.9, green: 0.2, blue: 0.15, alpha: 1) : color)
        fillColor.setFill()
        UIBezierPath(roundedRect: fill, cornerRadius: 1).fill()

        if charging {
            // Lade-Blitz in der Mitte, weiß mit dunklem Rand (auf hellem und dunklem Bildschirm sichtbar).
            let bh = body.height * 0.95, bw = bh * 0.6
            let cx = body.midX, cy = body.midY
            let bolt = UIBezierPath()
            bolt.move(to: CGPoint(x: cx + bw * 0.12, y: cy - bh / 2))
            bolt.addLine(to: CGPoint(x: cx - bw * 0.5, y: cy + bh * 0.08))
            bolt.addLine(to: CGPoint(x: cx - bw * 0.04, y: cy + bh * 0.08))
            bolt.addLine(to: CGPoint(x: cx - bw * 0.12, y: cy + bh / 2))
            bolt.addLine(to: CGPoint(x: cx + bw * 0.5, y: cy - bh * 0.08))
            bolt.addLine(to: CGPoint(x: cx + bw * 0.04, y: cy - bh * 0.08))
            bolt.close()
            bolt.lineWidth = 1
            bolt.lineJoinStyle = .round
            UIColor(white: 0, alpha: 0.55).setStroke()
            bolt.stroke()
            UIColor.white.setFill()
            bolt.fill()
        }
    }
}
