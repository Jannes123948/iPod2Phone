import UIKit
import MediaPlayer

/// "Wird wiedergegeben": Cover mit Spiegelung, Titelinfos, Fortschritt.
/// Rad drehen = Lautstärke, Mitte drücken = Spulmodus (Rad springt in 5-s-Schritten).
final class NowPlayingScreen: ScreenView {
    private enum Mode { case progress, volume, scrub }

    private let volume: VolumeController
    private var mode: Mode = .progress
    private let background = CAGradientLayer()
    private let indexLabel = UILabel()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let albumLabel = UILabel()
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()
    private let artwork = UIImageView()
    private let placeholder = UILabel()
    private let reflectionContainer = UIView()
    private let reflection = UIImageView()
    private let reflectionMask = CAGradientLayer()
    private let bar = ProgressBarView()
    private let speakerLow = UIImageView(image: Icons.image(size: CGSize(width: 12, height: 12), Icons.speaker))
    private let speakerHigh = UIImageView(image: Icons.image(size: CGSize(width: 16, height: 12), Icons.speakerLoud))
    private var timer: Timer?
    private var resetWork: DispatchWorkItem?
    private var currentItemID: MPMediaEntityPersistentID?

    init(volume: VolumeController) {
        self.volume = volume
        super.init(frame: .zero)
        clipsToBounds = true
        background.colors = [UIColor.white.cgColor, UIColor(white: 0.87, alpha: 1).cgColor]
        layer.addSublayer(background)

        indexLabel.textColor = Palette.secondaryText
        titleLabel.textColor = Palette.text
        titleLabel.numberOfLines = 2
        artistLabel.textColor = Palette.text
        albumLabel.textColor = Palette.secondaryText
        elapsedLabel.textColor = Palette.text
        remainingLabel.textColor = Palette.text
        remainingLabel.textAlignment = .right

        artwork.contentMode = .scaleAspectFill
        artwork.clipsToBounds = true
        artwork.backgroundColor = UIColor(white: 0.25, alpha: 1)
        placeholder.text = "♫"
        placeholder.textAlignment = .center
        placeholder.textColor = UIColor(white: 0.6, alpha: 1)
        artwork.addSubview(placeholder)

        reflection.contentMode = .scaleAspectFill
        reflection.clipsToBounds = true
        reflection.transform = CGAffineTransform(scaleX: 1, y: -1)
        reflectionContainer.clipsToBounds = true
        reflectionContainer.addSubview(reflection)
        reflectionMask.colors = [UIColor(white: 0, alpha: 0.35).cgColor, UIColor.clear.cgColor]
        reflectionContainer.layer.mask = reflectionMask

        [speakerLow, speakerHigh].forEach {
            $0.tintColor = Palette.text
            $0.contentMode = .scaleAspectFit
        }

        [indexLabel, artwork, reflectionContainer, titleLabel, artistLabel, albumLabel,
         bar, elapsedLabel, remainingLabel, speakerLow, speakerHigh].forEach(addSubview)
        applyMode()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return "Wird wiedergegeben" }

    override func willAppear() {
        refreshItem()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.refreshTime()
        }
    }

    override func didDisappear() {
        timer?.invalidate()
        timer = nil
    }

    deinit { timer?.invalidate() }

    // MARK: Inhalt

    func refreshItem() {
        let player = Player.shared
        indexLabel.text = player.positionText
        guard let item = player.nowPlayingItem else {
            titleLabel.text = "Keine Wiedergabe"
            artistLabel.text = "Wähle Musik im Menü"
            albumLabel.text = nil
            setArtwork(nil)
            currentItemID = nil
            refreshTime()
            setNeedsLayout()
            return
        }
        titleLabel.text = item.title ?? "Unbekannter Titel"
        artistLabel.text = item.artist ?? "Unbekannter Interpret"
        albumLabel.text = item.albumTitle
        if currentItemID != item.persistentID {
            currentItemID = item.persistentID
            setArtwork(item.artwork?.image(at: CGSize(width: 500, height: 500)))
        }
        refreshTime()
        setNeedsLayout()
    }

    private func setArtwork(_ image: UIImage?) {
        artwork.image = image
        reflection.image = image
        placeholder.isHidden = image != nil
        reflection.backgroundColor = image == nil ? artwork.backgroundColor : nil
    }

    private func refreshTime() {
        let player = Player.shared
        indexLabel.text = player.positionText
        let duration = player.duration
        let current = min(player.currentTime, duration)
        elapsedLabel.text = format(current)
        remainingLabel.text = "-" + format(max(0, duration - current))
        if mode != .volume {
            bar.progress = duration > 0 ? CGFloat(current / duration) : 0
        }
    }

    private func format(_ t: TimeInterval) -> String {
        guard t.isFinite else { return "0:00" }
        let s = Int(t.rounded(.down))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Click Wheel

    override func wheelRotated(_ delta: Int) {
        if mode == .scrub {
            let player = Player.shared
            guard player.duration > 0 else { return }
            player.currentTime = max(0, min(player.duration - 1, player.currentTime + Double(delta) * 5))
            refreshTime()
            scheduleReset(after: 4)
        } else {
            mode = .volume
            volume.change(by: delta)
            applyMode()
            scheduleReset(after: 2)
        }
    }

    override func centerPressed() {
        mode = (mode == .scrub) ? .progress : .scrub
        applyMode()
        if mode == .scrub { scheduleReset(after: 4) }
    }

    private func scheduleReset(after seconds: TimeInterval) {
        resetWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.mode = .progress
            self?.applyMode()
        }
        resetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func applyMode() {
        let isVolume = mode == .volume
        elapsedLabel.isHidden = isVolume
        remainingLabel.isHidden = isVolume
        speakerLow.isHidden = !isVolume
        speakerHigh.isHidden = !isVolume
        bar.showsKnob = mode == .scrub
        if isVolume {
            bar.progress = CGFloat(volume.volume)
        } else {
            refreshTime()
        }
        setNeedsLayout()
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let W = bounds.width, H = bounds.height
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.frame = bounds
        CATransaction.commit()

        let small = UIFont.systemFont(ofSize: max(11, round(H * 0.04)), weight: .regular)
        indexLabel.font = small
        indexLabel.frame = CGRect(x: W * 0.05, y: H * 0.03, width: W * 0.9, height: H * 0.08)

        let side = min(W * 0.42, H * 0.5)
        let artX = W * 0.06, artY = H * 0.14
        artwork.frame = CGRect(x: artX, y: artY, width: side, height: side)
        placeholder.frame = artwork.bounds
        placeholder.font = UIFont.systemFont(ofSize: side * 0.45)

        let reflH = min(side * 0.3, H * 0.8 - (artY + side) - 6)
        reflectionContainer.frame = CGRect(x: artX, y: artY + side + 1, width: side, height: max(0, reflH))
        reflection.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        reflection.center = CGPoint(x: side / 2, y: side / 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        reflectionMask.frame = reflectionContainer.bounds
        CATransaction.commit()

        let textX = artX + side + W * 0.05
        let textW = W - textX - W * 0.04
        titleLabel.font = UIFont.systemFont(ofSize: max(13, round(H * 0.052)), weight: .bold)
        artistLabel.font = UIFont.systemFont(ofSize: max(12, round(H * 0.045)), weight: .regular)
        albumLabel.font = artistLabel.font
        let fit = CGSize(width: textW, height: .greatestFiniteMagnitude)
        let th = min(titleLabel.sizeThatFits(fit).height, titleLabel.font.lineHeight * 2.2)
        let ah = artistLabel.font.lineHeight
        let gap = H * 0.015
        let total = th + gap + ah + gap + ah
        var y = artY + (side - total) / 2
        titleLabel.frame = CGRect(x: textX, y: y, width: textW, height: th)
        y += th + gap
        artistLabel.frame = CGRect(x: textX, y: y, width: textW, height: ah)
        y += ah + gap
        albumLabel.frame = CGRect(x: textX, y: y, width: textW, height: ah)

        let barH = max(9, round(H * 0.035))
        let barY = H * 0.8
        if mode == .volume {
            let iconH = barH * 1.4
            speakerLow.frame = CGRect(x: W * 0.05, y: barY + barH / 2 - iconH / 2, width: iconH, height: iconH)
            speakerHigh.frame = CGRect(x: W * 0.95 - iconH * 1.3, y: barY + barH / 2 - iconH / 2, width: iconH * 1.3, height: iconH)
            bar.frame = CGRect(x: speakerLow.frame.maxX + 8, y: barY, width: speakerHigh.frame.minX - speakerLow.frame.maxX - 16, height: barH)
        } else {
            bar.frame = CGRect(x: W * 0.05, y: barY, width: W * 0.9, height: barH)
        }
        elapsedLabel.font = UIFont.monospacedDigitSystemFont(ofSize: max(11, round(H * 0.042)), weight: .medium)
        remainingLabel.font = elapsedLabel.font
        let labelY = bar.frame.maxY + 3
        elapsedLabel.frame = CGRect(x: W * 0.05, y: labelY, width: W * 0.4, height: H - labelY - 2)
        remainingLabel.frame = CGRect(x: W * 0.55, y: labelY, width: W * 0.4, height: H - labelY - 2)
        elapsedLabel.frame.size.height = min(elapsedLabel.frame.height, elapsedLabel.font.lineHeight + 4)
        remainingLabel.frame.size.height = elapsedLabel.frame.height
    }
}

/// Glänzender iPod-Fortschrittsbalken.
final class ProgressBarView: UIView {
    var progress: CGFloat = 0 { didSet { setNeedsLayout() } }
    var showsKnob = false {
        didSet {
            knob.isHidden = !showsKnob
            setNeedsLayout()
        }
    }

    private let track = CAGradientLayer()
    private let fill = CAGradientLayer()
    private let knob = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        track.colors = [UIColor(white: 0.80, alpha: 1).cgColor, UIColor(white: 0.97, alpha: 1).cgColor]
        track.borderColor = UIColor(white: 0.55, alpha: 1).cgColor
        track.borderWidth = 0.5
        track.masksToBounds = true
        fill.colors = [Palette.selectionTop.cgColor, Palette.selectionBottom.cgColor]
        track.addSublayer(fill)
        layer.addSublayer(track)
        knob.fillColor = UIColor(white: 0.2, alpha: 1).cgColor
        knob.strokeColor = UIColor.white.cgColor
        knob.lineWidth = 1
        knob.isHidden = true
        layer.addSublayer(knob)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let p = max(0, min(1, progress.isFinite ? progress : 0))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = bounds
        track.cornerRadius = bounds.height / 2
        fill.frame = CGRect(x: 0, y: 0, width: bounds.width * p, height: bounds.height)
        let s = bounds.height * 0.95
        let x = bounds.width * p
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: bounds.midY - s))
        path.addLine(to: CGPoint(x: x + s * 0.7, y: bounds.midY))
        path.addLine(to: CGPoint(x: x, y: bounds.midY + s))
        path.addLine(to: CGPoint(x: x - s * 0.7, y: bounds.midY))
        path.close()
        knob.path = path.cgPath
        CATransaction.commit()
    }
}
