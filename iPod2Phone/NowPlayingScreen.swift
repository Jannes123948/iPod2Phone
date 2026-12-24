import UIKit
import MediaPlayer

/// "Wird wiedergegeben": gekipptes Cover mit Spiegelung, Titelinfos, Fortschritt, Seitenpunkte.
/// Mitte drücken wechselt die Seite: Fortschritt → Spulen → Lautstärke → Liedtext.
final class NowPlayingScreen: ScreenView {
    private enum Page: Int, CaseIterable { case progress, scrub, volume, lyrics }

    private let volume: VolumeController
    private var page: Page = .progress
    private var temporaryVolume = false

    private let background = CAGradientLayer()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let albumLabel = UILabel()
    private let countLabel = UILabel()
    /// Bewertung (nur Anzeige, iOS erlaubt Apps nicht, sie zu ändern).
    private let ratingLabel = UILabel()
    private var hasRating = false
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()
    private let artStage = UIView()
    private let card = UIView()
    private let artwork = UIImageView()
    private let placeholder = UIImageView(image: Icons.noteLarge)
    private let reflectionContainer = UIView()
    private let reflection = UIImageView()
    private let reflectionMask = CAGradientLayer()
    private let slider = LineSliderView()
    private let speakerLow = UIImageView(image: Icons.image(size: CGSize(width: 12, height: 12), Icons.speaker))
    private let speakerHigh = UIImageView(image: Icons.image(size: CGSize(width: 16, height: 12), Icons.speakerLoud))
    private let dots = PageDotsView()
    private let lyricsView = UITextView()
    private let shuffleButton = ActionButton(image: Icons.shuffleImage)
    private let repeatButton = ActionButton(image: Icons.repeatImage)
    private let lyricsButton = ActionButton(image: Icons.quoteImage)
    /// nano (kein Click Wheel): Tasten zum Antippen.
    private let prevButton = ActionButton(image: Icons.image(size: CGSize(width: 30, height: 22), Icons.previous))
    private let playButton = ActionButton(image: NowPlayingScreen.playImage)
    private let nextButton = ActionButton(image: Icons.image(size: CGSize(width: 30, height: 22), Icons.next))
    private static let playImage = Icons.image(size: CGSize(width: 28, height: 28), Icons.play)
    private static let pauseImage = Icons.image(size: CGSize(width: 28, height: 28), Icons.pause)
    private var touchControls: Bool { return Settings.deviceModel == .nano }
    private var timer: Timer?
    private var resetWork: DispatchWorkItem?
    private var currentItemID: MPMediaEntityPersistentID?

    // Liedtext
    private enum LyricsContent {
        case message(String)
        case plain(String)
        case synced([LyricLine])
    }
    private var lyricsContent: LyricsContent = .message("")
    private var lyricsFont = UIFont.systemFont(ofSize: 15)
    private var lyricLineRanges: [NSRange] = []
    private var currentLyricLine = -1
    /// Nach Drehen/Wischen im Liedtext kurz nicht automatisch mitscrollen.
    private var manualLyricsScrollUntil: CFTimeInterval = 0
    /// Titel, dessen Liedtext geladen ist bzw. gerade lädt.
    private var lyricsItemID: MPMediaEntityPersistentID?

    init(volume: VolumeController) {
        self.volume = volume
        super.init(frame: .zero)
        layer.insertSublayer(background, at: 0)

        titleLabel.numberOfLines = 2
        countLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        remainingLabel.textAlignment = .right
        elapsedLabel.textAlignment = .left

        artwork.contentMode = .scaleAspectFill
        artwork.clipsToBounds = true
        placeholder.contentMode = .center
        reflection.contentMode = .scaleAspectFill
        reflection.clipsToBounds = true
        reflection.transform = CGAffineTransform(scaleX: 1, y: -1)
        reflectionContainer.clipsToBounds = true
        reflectionContainer.addSubview(reflection)
        reflectionMask.colors = [UIColor(white: 0, alpha: 0.35).cgColor, UIColor.clear.cgColor]
        reflectionContainer.layer.mask = reflectionMask
        [artwork, placeholder, reflectionContainer].forEach(card.addSubview)
        artStage.addSubview(card)

        lyricsView.isEditable = false
        lyricsView.isSelectable = false
        lyricsView.backgroundColor = .clear
        lyricsView.isHidden = true
        lyricsView.textContainerInset = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)

        [speakerLow, speakerHigh].forEach { $0.contentMode = .scaleAspectFit }
        dots.count = Page.allCases.count

        ratingLabel.isHidden = true
        [artStage, titleLabel, artistLabel, albumLabel, countLabel, ratingLabel, lyricsView,
         elapsedLabel, slider, remainingLabel, speakerLow, speakerHigh, dots].forEach(addSubview)

        showsToolbar = true
        lyricsButton.handler = { [weak self] in self?.setPage(.lyrics) }
        shuffleButton.handler = { [weak self] in
            Player.shared.toggleShuffle()
            self?.updateModeButtons()
        }
        repeatButton.handler = { [weak self] in
            Player.shared.cycleRepeat()
            self?.updateModeButtons()
        }
        toolbar.setButtons(left: [lyricsButton], right: [shuffleButton, repeatButton])

        [prevButton, playButton, nextButton].forEach(addSubview)
        prevButton.handler = { Player.shared.previous() }
        nextButton.handler = { Player.shared.next() }
        playButton.handler = { [weak self] in
            Player.shared.togglePlay()
            self?.refreshTime()
        }
        // Fortschritt bzw. Lautstärke mit dem Finger setzen; Cover antippen = nächste Seite (wie Mitte drücken).
        slider.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(sliderTouched(_:))))
        slider.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(sliderTouched(_:))))
        artStage.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(artTapped)))
        applyPalette()
        applyPage()
    }

    @objc private func artTapped() {
        Feedback.press()
        centerPressed()
    }

    @objc private func sliderTouched(_ g: UIGestureRecognizer) {
        guard slider.bounds.width > 0 else { return }
        let v = max(0, min(1, g.location(in: slider).x / slider.bounds.width))
        if page == .volume || temporaryVolume {
            volume.volume = Float(v)
            slider.value = CGFloat(volume.volume)
        } else {
            let player = Player.shared
            guard player.duration > 0 else { return }
            player.currentTime = min(player.duration - 1, Double(v) * player.duration)
            refreshTime()
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return L("Wird wiedergegeben") }
    override var slimToolbar: Bool { return touchControls }

    override func willAppear() {
        refreshItem()
        updateModeButtons()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.colors = [p.nowPlayingTop.cgColor, p.nowPlayingBottom.cgColor]
        CATransaction.commit()
        titleLabel.textColor = p.text
        artistLabel.textColor = p.secondaryText
        albumLabel.textColor = p.secondaryText
        countLabel.textColor = p.secondaryText
        ratingLabel.textColor = Palette.accent
        elapsedLabel.textColor = p.text
        remainingLabel.textColor = p.text
        renderLyrics()
        speakerLow.tintColor = p.text
        speakerHigh.tintColor = p.text
        placeholder.tintColor = p.thumbIcon
        artwork.backgroundColor = artwork.image == nil ? p.thumbBackground : .clear
        reflection.backgroundColor = artwork.backgroundColor
        slider.palette = p
        dots.palette = p
        [prevButton, playButton, nextButton].forEach { $0.idleColor = p.text }
        applyEdgeSmoothing()
        updateModeButtons()
    }

    /// Gekipptes Cover ohne Treppenkanten (Einstellungen → Darstellung → Kantenglättung).
    private func applyEdgeSmoothing() {
        let smooth = Settings.edgeSmoothing
        for v in [card, artwork, placeholder, reflectionContainer, reflection] {
            v.layer.allowsEdgeAntialiasing = smooth
            v.layer.minificationFilter = smooth ? .trilinear : .linear
        }
    }

    private func updateModeButtons() {
        let mp = Player.shared.mp
        shuffleButton.isActive = mp.shuffleMode == .songs || mp.shuffleMode == .albums
        repeatButton.isActive = mp.repeatMode == .one || mp.repeatMode == .all
        repeatButton.setIcon(mp.repeatMode == .one ? Icons.repeatOneImage : Icons.repeatImage)
        repeatButton.alpha = 1
        lyricsButton.isActive = page == .lyrics
    }

    // MARK: Inhalt

    func refreshItem() {
        let player = Player.shared
        guard let item = player.nowPlayingItem else {
            titleLabel.text = L("Keine Wiedergabe")
            artistLabel.text = L("Wähle Musik im Menü")
            albumLabel.text = nil
            lyricsItemID = nil
            setLyrics(.message(L("Keine Wiedergabe")))
            setRating(0)
            setArtwork(nil)
            currentItemID = nil
            refreshTime()
            setNeedsLayout()
            return
        }
        titleLabel.text = item.title ?? L("Unbekannter Titel")
        artistLabel.text = item.artist ?? L("Unbekannter Interpret")
        albumLabel.text = item.albumTitle
        setRating(item.rating)
        if currentItemID != item.persistentID {
            currentItemID = item.persistentID
            setArtwork(ArtworkCache.image(for: item, size: 500))
            lyricsItemID = nil
            if page == .lyrics {
                loadLyrics(for: item)
            } else {
                setLyrics(.message(L("Liedtext wird geladen…")))
            }
        }
        refreshTime()
        setNeedsLayout()
    }

    // MARK: Liedtext

    /// Liedtext erst laden, wenn die Liedtext-Seite gezeigt wird (spart Datenvolumen).
    private func ensureLyrics() {
        guard let item = Player.shared.nowPlayingItem, lyricsItemID != item.persistentID else { return }
        loadLyrics(for: item)
    }

    /// Mediathek → Cache → Internet (LRCLIB), siehe `LyricsService`.
    private func loadLyrics(for item: MPMediaItem) {
        let id = item.persistentID
        lyricsItemID = id
        setLyrics(.message(L("Liedtext wird geladen…")))
        LyricsService.load(for: item) { [weak self] result in
            guard let self = self, self.lyricsItemID == id else { return }
            switch result {
            case .found(let lyrics):
                let lines = lyrics.lines
                if lyrics.instrumental && lyrics.plain.isEmpty {
                    self.setLyrics(.message(L("Instrumental")))
                } else if lines.count >= 3 {
                    self.setLyrics(.synced(lines))
                } else {
                    self.setLyrics(.plain(lyrics.plain))
                }
            case .notFound:
                let hint = Settings.onlineLyrics ? "" : "\n\n" + L("Einstellungen → Verhalten → Liedtext aus dem Internet")
                self.setLyrics(.message(L("Kein Liedtext verfügbar.") + hint))
            case .offline:
                // Beim nächsten Öffnen erneut versuchen.
                self.lyricsItemID = nil
                self.setLyrics(.message(L("Keine Internetverbindung – Liedtext konnte nicht geladen werden.")))
            }
        }
    }

    private func setLyrics(_ content: LyricsContent) {
        lyricsContent = content
        currentLyricLine = -1
        manualLyricsScrollUntil = 0
        renderLyrics()
        lyricsView.setContentOffset(.zero, animated: false)
        updateLyricsLine(animated: false)
    }

    private func lyricsParagraph(centered: Bool) -> NSParagraphStyle {
        let para = NSMutableParagraphStyle()
        para.alignment = centered ? .center : .natural
        para.lineSpacing = 2
        para.paragraphSpacing = centered ? round(lyricsFont.pointSize * 0.5) : 0
        return para
    }

    private func lyricLineAttributes(current: Bool) -> [NSAttributedString.Key: Any] {
        let p = ScreenPalette.current
        return [.font: current ? UIFont.systemFont(ofSize: lyricsFont.pointSize, weight: .bold) : lyricsFont,
                .foregroundColor: current ? p.text : p.secondaryText]
    }

    /// Text neu aufbauen (Inhalt, Schriftgröße oder Farben geändert).
    private func renderLyrics() {
        let p = ScreenPalette.current
        let text = NSMutableAttributedString()
        lyricLineRanges = []
        switch lyricsContent {
        case .message(let message):
            text.append(NSAttributedString(string: message, attributes: [
                .font: lyricsFont, .foregroundColor: p.secondaryText, .paragraphStyle: lyricsParagraph(centered: true)]))
        case .plain(let plain):
            text.append(NSAttributedString(string: plain, attributes: [
                .font: lyricsFont, .foregroundColor: p.text, .paragraphStyle: lyricsParagraph(centered: false)]))
        case .synced(let lines):
            let para = lyricsParagraph(centered: true)
            for (i, line) in lines.enumerated() {
                let body = line.text.isEmpty ? "\u{266A}" : line.text
                let s = i < lines.count - 1 ? body + "\n" : body
                var attrs = lyricLineAttributes(current: i == currentLyricLine)
                attrs[.paragraphStyle] = para
                lyricLineRanges.append(NSRange(location: text.length, length: (s as NSString).length))
                text.append(NSAttributedString(string: s, attributes: attrs))
            }
        }
        lyricsView.attributedText = text
    }

    /// Mitlaufender Liedtext: aktuelle Zeile hervorheben und in die Mitte scrollen.
    private func updateLyricsLine(animated: Bool) {
        guard case .synced(let lines) = lyricsContent, !lines.isEmpty else { return }
        let t = Player.shared.currentTime + 0.15
        var index = -1
        for (i, line) in lines.enumerated() {
            if line.time <= t { index = i } else { break }
        }
        if lyricsView.isDragging || lyricsView.isDecelerating {
            manualLyricsScrollUntil = CACurrentMediaTime() + 4
        }
        if index != currentLyricLine {
            let old = currentLyricLine
            currentLyricLine = index
            let storage = lyricsView.textStorage
            storage.beginEditing()
            if old >= 0 && old < lyricLineRanges.count {
                storage.addAttributes(lyricLineAttributes(current: false), range: lyricLineRanges[old])
            }
            if index >= 0 && index < lyricLineRanges.count {
                storage.addAttributes(lyricLineAttributes(current: true), range: lyricLineRanges[index])
            }
            storage.endEditing()
        } else if animated {
            return
        }
        scrollToLyricLine(animated: animated)
    }

    private func scrollToLyricLine(animated: Bool) {
        guard page == .lyrics, !lyricsView.isHidden, lyricsView.bounds.height > 0,
              CACurrentMediaTime() > manualLyricsScrollUntil,
              currentLyricLine >= 0, currentLyricLine < lyricLineRanges.count else { return }
        let lm = lyricsView.layoutManager
        let tc = lyricsView.textContainer
        lm.ensureLayout(for: tc)
        let glyphs = lm.glyphRange(forCharacterRange: lyricLineRanges[currentLyricLine], actualCharacterRange: nil)
        let rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        let inset = lyricsView.textContainerInset
        let contentH = lm.usedRect(for: tc).height + inset.top + inset.bottom
        let maxY = max(0, contentH - lyricsView.bounds.height)
        let y = max(0, min(maxY, rect.midY + inset.top - lyricsView.bounds.height * 0.4))
        lyricsView.setContentOffset(CGPoint(x: 0, y: round(y)), animated: animated)
    }

    /// 1–5 Sterne; ohne Bewertung ausgeblendet.
    private func setRating(_ rating: Int) {
        let r = max(0, min(5, rating))
        hasRating = r > 0
        ratingLabel.text = String(repeating: "\u{2605}", count: r) + String(repeating: "\u{2606}", count: 5 - r)
        ratingLabel.isHidden = !hasRating || page == .lyrics
    }

    private func setArtwork(_ image: UIImage?) {
        artwork.image = image
        reflection.image = image
        placeholder.isHidden = image != nil
        let p = ScreenPalette.current
        artwork.backgroundColor = image == nil ? p.thumbBackground : .clear
        reflection.backgroundColor = artwork.backgroundColor
    }

    private func refreshTime() {
        let player = Player.shared
        countLabel.text = player.positionText
        let duration = player.duration
        let current = min(player.currentTime, duration)
        elapsedLabel.text = format(current)
        remainingLabel.text = "-" + format(max(0, duration - current))
        playButton.setIcon(player.isPlaying ? NowPlayingScreen.pauseImage : NowPlayingScreen.playImage)
        updateLyricsLine(animated: true)
        if page == .volume || temporaryVolume {
            // Folgt auch den Lautstärketasten am iPhone.
            slider.value = CGFloat(volume.volume)
        } else {
            slider.value = duration > 0 ? CGFloat(current / duration) : 0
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

    override func wheelRotated(_ delta: Int) -> Bool {
        switch page {
        case .scrub:
            let player = Player.shared
            guard player.duration > 0 else { return false }
            let before = player.currentTime
            let target = max(0, min(player.duration - 1, before + Double(delta) * 5))
            guard abs(target - before) > 0.01 else { return false }
            player.currentTime = target
            refreshTime()
            return true
        case .lyrics:
            let maxY = max(0, lyricsView.contentSize.height - lyricsView.bounds.height)
            let before = lyricsView.contentOffset.y
            let y = max(0, min(maxY, before + CGFloat(delta) * 18))
            guard y != before else { return false }
            manualLyricsScrollUntil = CACurrentMediaTime() + 4
            lyricsView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            return true
        case .volume:
            let before = volume.volume
            volume.change(by: delta)
            slider.value = CGFloat(volume.volume)
            return volume.volume != before
        case .progress:
            let before = volume.volume
            temporaryVolume = true
            volume.change(by: delta)
            applyPage()
            scheduleVolumeReset()
            return volume.volume != before
        }
    }

    override func centerPressed() {
        let next = Page(rawValue: (page.rawValue + 1) % Page.allCases.count) ?? .progress
        setPage(next)
    }

    private func setPage(_ p: Page) {
        page = (page == p && p == .lyrics) ? .progress : p
        temporaryVolume = false
        resetWork?.cancel()
        applyPage()
        updateModeButtons()
        if page == .lyrics {
            ensureLyrics()
            manualLyricsScrollUntil = 0
            layoutIfNeeded()
            scrollToLyricLine(animated: false)
        }
    }

    private func scheduleVolumeReset() {
        resetWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.temporaryVolume = false
            self?.applyPage()
        }
        resetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func applyPage() {
        let showVolume = page == .volume || temporaryVolume
        elapsedLabel.isHidden = showVolume
        remainingLabel.isHidden = showVolume
        speakerLow.isHidden = !showVolume
        speakerHigh.isHidden = !showVolume
        slider.highlighted = page == .scrub
        slider.showsKnob = !showVolume
        slider.showsFill = showVolume || page == .scrub
        dots.current = page.rawValue
        let lyrics = page == .lyrics
        lyricsView.isHidden = !lyrics
        [artStage, titleLabel, artistLabel, albumLabel, countLabel].forEach { $0.isHidden = lyrics }
        ratingLabel.isHidden = lyrics || !hasRating
        if showVolume {
            slider.value = CGFloat(volume.volume)
        } else {
            refreshTime()
        }
        setNeedsLayout()
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        let W = c.width, H = c.height
        // Maß für Schrift und kleine Symbole. nano: hoher, schmaler Bildschirm → nach der Breite, sonst wird der
        // Text höher als das Cover und rutscht oben unter die Leiste mit den Symbolen.
        let unit = touchControls ? min(H, W * 0.95) : H
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.frame = bounds
        CATransaction.commit()

        // Unterer Bereich: Seitenpunkte + Fortschritt
        let dotsH = max(14, round(H * 0.07))
        dots.frame = CGRect(x: 0, y: c.maxY - dotsH - 2, width: W, height: dotsH)
        let rowH = max(22, round(H * 0.1))
        // nano: Tastenreihe zwischen Fortschritt und Seitenpunkten.
        let controlsH = touchControls ? max(40, round(H * 0.13)) : 0
        [prevButton, playButton, nextButton].forEach { $0.isHidden = !touchControls }
        if touchControls {
            let b = min(round(controlsH * 0.8), round(W * 0.19))
            let cy = dots.frame.minY - controlsH + (controlsH - b) / 2
            playButton.frame = CGRect(x: round((W - b) / 2), y: cy, width: b, height: b)
            prevButton.frame = CGRect(x: playButton.frame.minX - b * 1.9, y: cy, width: b, height: b)
            nextButton.frame = CGRect(x: playButton.frame.maxX + b * 0.9, y: cy, width: b, height: b)
        }
        let rowY = dots.frame.minY - controlsH - rowH
        let timeFont = UIFont.monospacedDigitSystemFont(ofSize: max(12, round(unit * 0.048)), weight: .regular)
        elapsedLabel.font = timeFont
        remainingLabel.font = timeFont
        // Bei Titeln ab 1 Stunde (z. B. Hörbücher) braucht die Zeit "-0:00:00".
        let sample = Player.shared.duration >= 3600 ? "-0:00:00" : "-00:00"
        let labelW = ceil((sample as NSString).size(withAttributes: [.font: timeFont]).width) + 4
        let pad = round(W * 0.05)
        elapsedLabel.frame = CGRect(x: pad, y: rowY, width: labelW, height: rowH)
        remainingLabel.frame = CGRect(x: W - pad - labelW, y: rowY, width: labelW, height: rowH)
        let iconH = min(rowH, max(22, round(unit * 0.1))) * 0.5
        speakerLow.frame = CGRect(x: pad, y: rowY + (rowH - iconH) / 2, width: iconH, height: iconH)
        speakerHigh.frame = CGRect(x: W - pad - iconH * 1.3, y: rowY + (rowH - iconH) / 2, width: iconH * 1.3, height: iconH)
        if elapsedLabel.isHidden {
            slider.frame = CGRect(x: speakerLow.frame.maxX + 10, y: rowY, width: speakerHigh.frame.minX - speakerLow.frame.maxX - 20, height: rowH)
        } else {
            slider.frame = CGRect(x: elapsedLabel.frame.maxX + 6, y: rowY, width: remainingLabel.frame.minX - elapsedLabel.frame.maxX - 12, height: rowH)
        }

        // Liedtext
        lyricsView.frame = CGRect(x: 0, y: c.minY, width: W, height: rowY - c.minY - 4)
        let lyricsSize = max(13, round(unit * 0.05))
        if lyricsFont.pointSize != lyricsSize {
            lyricsFont = UIFont.systemFont(ofSize: lyricsSize)
            renderLyrics()
        }

        // Cover (gekippt) + Spiegelung
        let available = rowY - c.minY
        let side = round(min(W * 0.4, available * 0.62))
        let artX = round(W * 0.06)
        let artY = c.minY + round(available * 0.1)
        artStage.frame = CGRect(x: artX, y: artY, width: side, height: side * 1.4)
        var persp = CATransform3DIdentity
        persp.m34 = -1 / (side * 3)
        artStage.layer.sublayerTransform = persp
        card.layer.transform = CATransform3DIdentity
        card.frame = artStage.bounds
        card.layer.transform = CATransform3DMakeRotation(0.42, 0, 1, 0)
        artwork.frame = CGRect(x: 0, y: 0, width: side, height: side)
        placeholder.frame = artwork.frame
        reflectionContainer.frame = CGRect(x: 0, y: side + 1, width: side, height: side * 0.4 - 1)
        reflection.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        reflection.center = CGPoint(x: side / 2, y: side / 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        reflectionMask.frame = reflectionContainer.bounds
        CATransaction.commit()

        // Text rechts
        let textX = artX + side + round(W * 0.07)
        let textW = W - textX - pad
        titleLabel.font = UIFont.systemFont(ofSize: max(14, round(unit * 0.06)), weight: .bold)
        artistLabel.font = UIFont.systemFont(ofSize: max(12, round(unit * 0.05)), weight: .regular)
        albumLabel.font = artistLabel.font
        countLabel.font = UIFont.monospacedDigitSystemFont(ofSize: max(12, round(unit * 0.05)), weight: .regular)
        let fit = CGSize(width: textW, height: .greatestFiniteMagnitude)
        let th = min(ceil(titleLabel.sizeThatFits(fit).height), ceil(titleLabel.font.lineHeight * 2.2))
        let lh = ceil(artistLabel.font.lineHeight)
        let gap = round(unit * 0.012)
        ratingLabel.font = UIFont.systemFont(ofSize: max(12, round(unit * 0.05)))
        let ratingH = hasRating ? lh : 0
        let total = th + gap + lh + lh + ratingH + gap * 3 + lh
        // Nie über den Rand der Leiste hinaus nach oben.
        var y = max(c.minY + 4, artY + (side - total) / 2)
        titleLabel.frame = CGRect(x: textX, y: y, width: textW, height: th); y += th + gap
        artistLabel.frame = CGRect(x: textX, y: y, width: textW, height: lh); y += lh
        albumLabel.frame = CGRect(x: textX, y: y, width: textW, height: lh); y += lh
        ratingLabel.frame = CGRect(x: textX, y: y, width: textW, height: ratingH); y += ratingH + gap * 3
        countLabel.frame = CGRect(x: textX, y: y, width: textW, height: lh)
    }
}

/// Dünne Linie mit rundem Knopf (Fortschritt / Lautstärke).
final class LineSliderView: UIView {
    var value: CGFloat = 0 { didSet { setNeedsLayout() } }
    var showsKnob = true { didSet { setNeedsLayout() } }
    var showsFill = false { didSet { setNeedsLayout() } }
    var highlighted = false { didSet { setNeedsLayout() } }
    var palette: ScreenPalette = .dark { didSet { setNeedsLayout() } }

    private let track = CALayer()
    private let fill = CALayer()
    private let knob = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        [track, fill, knob].forEach(layer.addSublayer)
        knob.shadowColor = UIColor.black.cgColor
        knob.shadowOpacity = 0.35
        knob.shadowRadius = 2
        knob.shadowOffset = CGSize(width: 0, height: 1)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let v = max(0, min(1, value.isFinite ? value : 0))
        let lineH: CGFloat = highlighted ? 5 : 3.5
        let y = bounds.midY - lineH / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = CGRect(x: 0, y: y, width: bounds.width, height: lineH)
        track.cornerRadius = lineH / 2
        track.backgroundColor = palette.track.cgColor
        fill.isHidden = !showsFill
        fill.frame = CGRect(x: 0, y: y, width: bounds.width * v, height: lineH)
        fill.cornerRadius = lineH / 2
        fill.backgroundColor = Palette.accent.cgColor
        let d: CGFloat = highlighted ? min(bounds.height, 20) : min(bounds.height, 16)
        knob.isHidden = !showsKnob
        knob.frame = CGRect(x: bounds.width * v - d / 2, y: bounds.midY - d / 2, width: d, height: d)
        knob.cornerRadius = d / 2
        knob.backgroundColor = (highlighted ? Palette.accent : UIColor.white).cgColor
        CATransaction.commit()
    }
}

final class PageDotsView: UIView {
    var count = 4 { didSet { rebuild() } }
    var current = 0 { didSet { recolor() } }
    var palette: ScreenPalette = .dark { didSet { recolor() } }
    private var dots: [CALayer] = []

    private func rebuild() {
        dots.forEach { $0.removeFromSuperlayer() }
        dots = (0..<count).map { _ in CALayer() }
        dots.forEach(layer.addSublayer)
        recolor()
        setNeedsLayout()
    }

    private func recolor() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, d) in dots.enumerated() {
            d.backgroundColor = (i == current ? palette.text : palette.track).cgColor
        }
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let d: CGFloat = 7, spacing: CGFloat = 19
        let total = CGFloat(count - 1) * spacing
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, dot) in dots.enumerated() {
            let x = bounds.midX - total / 2 + CGFloat(i) * spacing
            dot.frame = CGRect(x: x - d / 2, y: bounds.midY - d / 2, width: d, height: d)
            dot.cornerRadius = d / 2
        }
        CATransaction.commit()
    }
}
