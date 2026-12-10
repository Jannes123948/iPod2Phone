import UIKit
import MediaPlayer

/// Alben als Cover Flow wie beim iPod classic:
/// Rad = durch die Cover blättern (nur Klicken, keine Vibration), Mitte = Cover umdrehen → Titelliste auf der Rückseite,
/// dort Rad = Titel wählen, Mitte = abspielen, MENU = Cover zurückdrehen.
final class CoverFlowScreen: ScreenView {
    private var albums: [MPMediaItemCollection]
    private var index = 0
    private var descending = false
    private let stage = UIView()
    private var covers: [Int: CoverView] = [:]
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let emptyLabel = UILabel()
    private let background = CAGradientLayer()
    private let back = AlbumBackView()
    private let pan = UIPanGestureRecognizer()
    private var panCarry: CGFloat = 0
    /// Rückseite (Titelliste) wird gezeigt.
    private var flipped = false
    /// Dreh-Animation läuft gerade.
    private var flipping = false
    /// Angezeigte, fließende Position. Läuft dem Ziel `index` Bild für Bild hinterher:
    /// schnelles Drehen = schnelles Scrollen, jedes Album fährt sichtbar durch (nichts wird übersprungen).
    private var position: CGFloat = 0
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    /// Abstand des ersten Seiten-Covers bzw. der weiteren (× Kantenlänge).
    private let firstGap: CGFloat = 0.85
    private let stepGap: CGFloat = 0.36

    init(albums: [MPMediaItemCollection], extraButtons: [ActionButton]) {
        self.albums = albums
        super.init(frame: .zero)
        background.colors = [UIColor(white: 0.08, alpha: 1).cgColor, UIColor.black.cgColor]
        layer.insertSublayer(background, at: 0)

        stage.clipsToBounds = true
        addSubview(stage)
        back.isHidden = true
        back.layer.allowsEdgeAntialiasing = Settings.edgeSmoothing
        stage.addSubview(back)
        titleLabel.textAlignment = .center
        titleLabel.textColor = .white
        artistLabel.textAlignment = .center
        artistLabel.textColor = UIColor(white: 0.62, alpha: 1)
        emptyLabel.text = L("Keine Alben")
        emptyLabel.textAlignment = .center
        emptyLabel.textColor = UIColor(white: 0.6, alpha: 1)
        emptyLabel.isHidden = !albums.isEmpty
        [titleLabel, artistLabel, emptyLabel].forEach(addSubview)

        showsToolbar = true
        let sort = ActionButton(image: Icons.sortImage)
        sort.handler = { [weak self, weak sort] in
            guard let self = self, !self.flipped, !self.flipping else { return }
            self.descending.toggle()
            sort?.isActive = self.descending
            self.albums.reverse()
            self.index = max(0, self.albums.count - 1 - self.index)
            self.position = CGFloat(self.index)
            self.rebuild()
        }
        toolbar.setButtons(right: extraButtons + [sort])

        stage.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        pan.addTarget(self, action: #selector(panned(_:)))
        stage.addGestureRecognizer(pan)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return L("Alben") }

    /// Wischen blättert durch die Cover statt zurückzugehen.
    override var allowsSwipeBack: Bool { return false }

    /// Wie beim iPod: Klicken ja, Vibration nein.
    override var wheelHaptics: Bool { return false }

    override func willAppear() {
        rebuild()
    }

    override func didDisappear() {
        stopScrolling()
        position = CGFloat(index)
    }

    override func applyPalette() {
        super.applyPalette()
        covers.values.forEach { $0.applyEdgeSmoothing() }
        back.layer.allowsEdgeAntialiasing = Settings.edgeSmoothing
    }

    // MARK: Geometrie

    private var side: CGFloat {
        let c = contentRect
        return round(min(c.width * 0.42, c.height * 0.56))
    }

    /// Mitte des Cover-Bildes (in Stage-Koordinaten).
    private var centerY: CGFloat {
        return contentRect.height * 0.40
    }

    /// Größe der Rückseite (größer als das Cover, füllt fast den Bildschirm).
    private var backSide: CGFloat {
        let c = contentRect
        return round(min(c.width * 0.7, c.height * 0.9))
    }

    private var backCenter: CGPoint { return CGPoint(x: stage.bounds.midX, y: stage.bounds.midY) }
    private var coverImageCenter: CGPoint { return CGPoint(x: stage.bounds.midX, y: centerY) }

    private func flipTransform(angle: CGFloat, scale: CGFloat) -> CATransform3D {
        return CATransform3DScale(CATransform3DMakeRotation(angle, 0, 1, 0), scale, scale, 1)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.frame = bounds
        CATransaction.commit()
        stage.frame = c
        var t = CATransform3DIdentity
        t.m34 = -1 / max(300, side * 3.2)
        stage.layer.sublayerTransform = t

        let s = side
        let titleSize = max(14, round(c.height * 0.062))
        titleLabel.font = UIFont.systemFont(ofSize: titleSize, weight: .bold)
        artistLabel.font = UIFont.systemFont(ofSize: round(titleSize * 0.85), weight: .regular)
        let ty = c.minY + centerY + s / 2 + s * 0.28
        titleLabel.frame = CGRect(x: c.width * 0.05, y: ty, width: c.width * 0.9, height: titleLabel.font.lineHeight + 2)
        artistLabel.frame = CGRect(x: c.width * 0.05, y: titleLabel.frame.maxY, width: c.width * 0.9, height: artistLabel.font.lineHeight + 2)
        emptyLabel.frame = c
        emptyLabel.font = UIFont.systemFont(ofSize: titleSize)
        // Während des Umdrehens nichts verschieben, sonst springt die Animation.
        if !flipping {
            layoutCovers()
            if flipped { layoutBack() }
        }
    }

    private func layoutBack() {
        let b = backSide
        back.bounds = CGRect(x: 0, y: 0, width: b, height: b)
        back.center = backCenter
    }

    private func rebuild() {
        covers.values.forEach { $0.removeFromSuperview() }
        covers.removeAll()
        index = max(0, min(index, albums.count - 1))
        stopScrolling()
        position = CGFloat(index)
        setNeedsLayout()
        layoutIfNeeded()
        updateLabels()
        applyFlipState()
    }

    /// Sichtbarkeit passend zum Zustand setzen (ohne Animation), z. B. nach Rückkehr aus der Wiedergabe.
    private func applyFlipState() {
        for (i, v) in covers {
            v.isHidden = flipped && i == index
            v.alpha = flipped && i != index ? 0.25 : 1
        }
        back.isHidden = !flipped
        back.layer.transform = CATransform3DIdentity
        back.layer.zPosition = 20
        titleLabel.alpha = flipped ? 0 : 1
        artistLabel.alpha = flipped ? 0 : 1
        pan.isEnabled = !flipped
        if flipped { layoutBack() }
    }

    private func updateLabels() {
        guard albums.indices.contains(index) else {
            titleLabel.text = nil
            artistLabel.text = nil
            return
        }
        let item = albums[index].representativeItem
        titleLabel.text = item?.albumTitle ?? L("Unbekanntes Album")
        artistLabel.text = item?.albumArtist ?? item?.artist
    }

    /// Cover passend zur fließenden `position` setzen (ohne Animation – die Bewegung macht `scrollStep`).
    private func layoutCovers() {
        guard !albums.isEmpty, stage.bounds.width > 0 else { return }
        let s = side
        let window = 6
        let center = Int(position.rounded())
        let lo = max(0, center - window), hi = min(albums.count - 1, center + window)

        for (i, v) in covers where i < lo || i > hi {
            v.removeFromSuperview()
            covers[i] = nil
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in lo...hi {
            let v: CoverView
            if let existing = covers[i] {
                v = existing
            } else {
                v = CoverView()
                v.load(albums[i].representativeItem)
                stage.insertSubview(v, belowSubview: back)
                covers[i] = v
            }
            let b = CGRect(x: 0, y: 0, width: s, height: s * 1.5)
            if v.bounds != b { v.bounds = b }
            let cpt = CGPoint(x: stage.bounds.midX, y: centerY + s * 0.25)
            if v.center != cpt { v.center = cpt }
            let f = CGFloat(i) - position
            // Je näher an der Mitte, desto weiter vorne – in jedem Bild neu, damit nichts übereinander springt.
            v.layer.zPosition = -abs(f)
            v.layer.transform = transform(for: f, side: s)
            v.shade = abs(f) < 1 ? 0.32 * abs(f) : min(0.6, 0.25 + abs(f) * 0.07)
        }
        CATransaction.commit()
    }

    /// Lage eines Covers mit (fließendem) Abstand `f` zur Mitte.
    private func transform(for f: CGFloat, side s: CGFloat) -> CATransform3D {
        let a = min(1, abs(f))
        guard a > 0.0001 else { return CATransform3DIdentity }
        let sign: CGFloat = f > 0 ? 1 : -1
        let x = abs(f) <= 1 ? sign * a * s * firstGap : sign * (s * firstGap + (abs(f) - 1) * s * stepGap)
        var t = CATransform3DMakeTranslation(x, 0, -s * 0.45 * a)
        t = CATransform3DRotate(t, sign * 1.15 * a, 0, 1, 0)
        return t
    }

    // MARK: Fließendes Scrollen

    private func startScrolling() {
        guard link == nil else { return }
        lastFrame = 0
        let l = CADisplayLink(target: self, selector: #selector(scrollStep(_:)))
        l.preferMaxFrameRate()
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stopScrolling() {
        link?.invalidate()
        link = nil
    }

    @objc private func scrollStep(_ l: CADisplayLink) {
        let dt = lastFrame == 0 ? 1.0 / 60 : min(1.0 / 20, l.timestamp - lastFrame)
        lastFrame = l.timestamp
        let diff = CGFloat(index) - position
        if abs(diff) < 0.002 {
            position = CGFloat(index)
            stopScrolling()
        } else {
            // Je weiter das Ziel entfernt ist, desto schneller – folgt so dem Tempo am Rad.
            position += diff * min(1, CGFloat(dt) * 12)
        }
        layoutCovers()
    }

    /// Sofort am Ziel (z. B. vor dem Umdrehen).
    private func settle() {
        stopScrolling()
        position = CGFloat(index)
        layoutCovers()
    }
    // MARK: Umdrehen (Rückseite mit Titelliste)

    private func openAlbum() {
        guard albums.indices.contains(index), !flipped, !flipping else { return }
        settle()
        guard let cover = covers[index] else { return }
        back.configure(albums[index])
        layoutBack()
        back.center = coverImageCenter
        back.layer.transform = flipTransform(angle: -.pi / 2, scale: side / backSide)
        back.layer.zPosition = 20
        back.isHidden = true
        cover.layer.zPosition = 19
        flipping = true
        pan.isEnabled = false
        UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseIn, animations: {
            cover.layer.transform = self.flipTransform(angle: .pi / 2, scale: 1)
            for (i, v) in self.covers where i != self.index { v.alpha = 0.25 }
            self.titleLabel.alpha = 0
            self.artistLabel.alpha = 0
        }, completion: { _ in
            cover.isHidden = true
            self.back.isHidden = false
            UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut, animations: {
                self.back.layer.transform = CATransform3DIdentity
                self.back.center = self.backCenter
            }, completion: { _ in
                self.flipping = false
                self.flipped = true
            })
        })
    }

    /// Rückgabe: ob etwas zu tun war (Rückseite offen oder Animation läuft).
    @discardableResult
    private func closeAlbum() -> Bool {
        guard flipped, !flipping else { return flipping }
        flipping = true
        let startScale = side / backSide
        UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseIn, animations: {
            self.back.layer.transform = self.flipTransform(angle: -.pi / 2, scale: startScale)
            self.back.center = self.coverImageCenter
        }, completion: { _ in
            self.back.isHidden = true
            let cover = self.covers[self.index]
            cover?.isHidden = false
            cover?.layer.transform = self.flipTransform(angle: .pi / 2, scale: 1)
            UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut, animations: {
                cover?.layer.transform = CATransform3DIdentity
                self.covers.values.forEach { $0.alpha = 1 }
                self.titleLabel.alpha = 1
                self.artistLabel.alpha = 1
            }, completion: { _ in
                cover?.layer.zPosition = 0
                self.flipping = false
                self.flipped = false
                self.pan.isEnabled = true
            })
        })
        return true
    }

    private func playSelected() {
        guard back.items.indices.contains(back.selected) else { return }
        Player.shared.play(back.items, startAt: back.selected)
        host?.showNowPlaying()
    }

    // MARK: Bedienung

    override func wheelRotated(_ delta: Int) -> Bool {
        if flipping { return false }
        if flipped { return back.move(by: delta) }
        return move(by: delta)
    }

    /// Rückgabe: ob sich das Cover geändert hat.
    @discardableResult
    private func move(by delta: Int) -> Bool {
        let n = max(0, min(albums.count - 1, index + delta))
        guard n != index else { return false }
        index = n
        updateLabels()
        startScrolling()
        return true
    }

    override func centerPressed() {
        guard !flipping else { return }
        if flipped { playSelected() } else { openAlbum() }
    }

    /// Mitte halten: Optionen (als Nächstes, On-The-Go, Wiedergabeliste) für Album bzw. gewählten Titel.
    override func centerHeld() {
        guard !flipping, let host = host else { return }
        if flipped {
            guard back.items.indices.contains(back.selected) else { return }
            let song = back.items[back.selected]
            host.push(Menus.actions(title: song.title ?? L("Unbekannter Titel")) { return [song] })
        } else if albums.indices.contains(index) {
            let album = albums[index]
            host.push(Menus.actions(title: album.representativeItem?.albumTitle ?? L("Unbekanntes Album")) { album.items })
        }
    }

    /// MENU dreht erst das Cover zurück, danach geht es eine Ebene zurück.
    override func menuPressed() -> Bool {
        return closeAlbum()
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard !flipping else { return }
        Feedback.press()
        if flipped {
            let p = g.location(in: back)
            if back.bounds.contains(p) {
                if let row = back.row(at: p) {
                    back.select(row)
                    playSelected()
                }
            } else {
                closeAlbum()
            }
            return
        }
        let x = g.location(in: stage).x
        let mid = stage.bounds.midX
        let half = side / 2
        if x < mid - half {
            move(by: -1)
        } else if x > mid + half {
            move(by: 1)
        } else {
            openAlbum()
        }
    }

    /// Wischen: Cover folgen dem Finger, schnelles Wischen blättert mehrere weiter.
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        guard !flipped, !flipping else { return }
        let step = max(30, side * 0.35)
        switch g.state {
        case .began:
            panCarry = 0
        case .changed:
            panCarry += g.translation(in: stage).x
            g.setTranslation(.zero, in: stage)
            var steps = 0
            while panCarry <= -step { steps += 1; panCarry += step }
            while panCarry >= step { steps -= 1; panCarry -= step }
            if steps != 0, move(by: steps) { Feedback.tick(haptic: false) }
        case .ended:
            let v = g.velocity(in: stage).x
            if abs(v) > 700 {
                let extra = -Int((v / 700).rounded())
                if move(by: max(-8, min(8, extra))) { Feedback.tick(haptic: false) }
            }
        default:
            break
        }
    }
}

/// Ein Cover mit Spiegelung darunter. Die Spiegelung ist fest ins Bild eingerechnet (keine Masken) und
/// das Bild wird im Hintergrund geladen – so bleibt der Cover Flow auch beim schnellen Scrollen flüssig.
final class CoverView: UIView {
    private static let queue = DispatchQueue(label: "ipod2phone.coverflow.artwork", qos: .userInitiated,
                                             autoreleaseFrequency: .workItem)
    private static let pixelSize: CGFloat = 400

    private let imageView = UIImageView()
    private let placeholderBox = UIView()
    private let placeholder = UIImageView(image: Icons.noteLarge)
    private let shadeView = UIView()
    private var token = 0

    var shade: CGFloat = 0 { didSet { shadeView.alpha = shade } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleToFill
        placeholderBox.backgroundColor = UIColor(white: 0.22, alpha: 1)
        placeholder.tintColor = UIColor(white: 0.5, alpha: 1)
        placeholder.contentMode = .center
        shadeView.backgroundColor = .black
        shadeView.alpha = 0
        [placeholderBox, placeholder, imageView, shadeView].forEach {
            $0.isUserInteractionEnabled = false
            addSubview($0)
        }
        applyEdgeSmoothing()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Cover laden: aus dem Cache sofort, sonst im Hintergrund (bis dahin Platzhalter).
    func load(_ item: MPMediaItem?) {
        token += 1
        let current = token
        if let ready = ArtworkCache.reflected(for: item, size: CoverView.pixelSize, onlyCached: true) {
            show(ready)
            return
        }
        show(nil)
        guard item?.artwork != nil else { return }
        CoverView.queue.async {
            let img = ArtworkCache.reflected(for: item, size: CoverView.pixelSize, onlyCached: false)
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.token == current else { return }
                self.show(img)
            }
        }
    }

    private func show(_ img: UIImage?) {
        imageView.image = img
        placeholderBox.isHidden = img != nil
        placeholder.isHidden = img != nil
    }

    /// Schräg gestellte Cover ohne Treppenkanten (Einstellungen → Darstellung → Kantenglättung).
    func applyEdgeSmoothing() {
        let smooth = Settings.edgeSmoothing
        for v in [self, imageView, placeholderBox, shadeView] as [UIView] {
            v.layer.allowsEdgeAntialiasing = smooth
        }
        imageView.layer.minificationFilter = smooth ? .trilinear : .linear
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let s = bounds.width
        let square = CGRect(x: 0, y: 0, width: s, height: s)
        imageView.frame = bounds
        placeholderBox.frame = square
        placeholder.frame = square
        shadeView.frame = square
    }
}
/// Rückseite eines Covers (wie beim iPod classic): Kopf mit Album/Interpret, darunter die Titel mit Dauer.
final class AlbumBackView: UIView, UITableViewDataSource {
    private let headerBackground = CAGradientLayer()
    private let albumLabel = UILabel()
    private let artistLabel = UILabel()
    private let table = UITableView(frame: .zero, style: .plain)
    private(set) var items: [MPMediaItem] = []
    private(set) var selected = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        clipsToBounds = true
        layer.cornerRadius = 2
        layer.insertSublayer(headerBackground, at: 0)
        headerBackground.colors = [UIColor(white: 0.30, alpha: 1).cgColor, UIColor(white: 0.12, alpha: 1).cgColor]
        albumLabel.textColor = .white
        artistLabel.textColor = UIColor(white: 0.75, alpha: 1)
        for label in [albumLabel, artistLabel] {
            label.textAlignment = .center
            label.lineBreakMode = .byTruncatingTail
        }
        table.dataSource = self
        table.separatorStyle = .none
        table.allowsSelection = false
        table.backgroundColor = .white
        table.estimatedRowHeight = 0
        table.contentInsetAdjustmentBehavior = .never
        table.register(TrackCell.self, forCellReuseIdentifier: "track")
        [albumLabel, artistLabel, table].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ album: MPMediaItemCollection) {
        items = album.items
        selected = 0
        let rep = album.representativeItem
        albumLabel.text = rep?.albumTitle ?? L("Unbekanntes Album")
        artistLabel.text = rep?.albumArtist ?? rep?.artist
        table.reloadData()
        table.setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    /// Auswahl verschieben; Rückgabe: ob sie sich geändert hat.
    func move(by delta: Int) -> Bool {
        let n = max(0, min(items.count - 1, selected + delta))
        guard n != selected else { return false }
        select(n)
        return true
    }

    func select(_ i: Int) {
        guard items.indices.contains(i) else { return }
        selected = i
        table.reloadData()
        table.layoutIfNeeded()
        guard table.numberOfRows(inSection: 0) > i else { return }
        table.scrollToRow(at: IndexPath(row: i, section: 0), at: .none, animated: false)
    }

    /// Titel unter einem Punkt (eigene Koordinaten), sonst nil.
    func row(at point: CGPoint) -> Int? {
        let p = convert(point, to: table)
        guard let row = table.indexPathForRow(at: p)?.row, items.indices.contains(row) else { return nil }
        return row
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }
        let headerH = round(h * 0.2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        headerBackground.frame = CGRect(x: 0, y: 0, width: w, height: headerH)
        CATransaction.commit()
        albumLabel.font = UIFont.systemFont(ofSize: max(11, round(headerH * 0.32)), weight: .bold)
        artistLabel.font = UIFont.systemFont(ofSize: max(10, round(headerH * 0.26)))
        let lh1 = ceil(albumLabel.font.lineHeight), lh2 = ceil(artistLabel.font.lineHeight)
        let top = max(0, (headerH - lh1 - lh2) / 2)
        albumLabel.frame = CGRect(x: 6, y: top, width: w - 12, height: lh1)
        artistLabel.frame = CGRect(x: 6, y: top + lh1, width: w - 12, height: lh2)
        table.frame = CGRect(x: 0, y: headerH, width: w, height: h - headerH)
        let rh = max(18, floor((h - headerH) / 6))
        if table.rowHeight != rh {
            table.rowHeight = rh
            table.reloadData()
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "track", for: indexPath) as! TrackCell
        let item = items[indexPath.row]
        cell.configure(title: item.title ?? L("Unbekannter Titel"),
                       time: AlbumBackView.format(item.playbackDuration),
                       current: indexPath.row == selected,
                       stripe: indexPath.row % 2 == 1)
        return cell
    }

    static func format(_ t: TimeInterval) -> String {
        guard t.isFinite, t > 0 else { return "" }
        let s = Int(t.rounded())
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Zeile auf der Cover-Rückseite: Titel links, Dauer rechts, Auswahl in Systemfarbe.
final class TrackCell: UITableViewCell {
    private let titleLabel = UILabel()
    private let timeLabel = UILabel()
    private let gradient = CAGradientLayer()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        contentView.layer.insertSublayer(gradient, at: 0)
        titleLabel.lineBreakMode = .byTruncatingTail
        timeLabel.textAlignment = .right
        [titleLabel, timeLabel].forEach(contentView.addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, time: String, current: Bool, stripe: Bool) {
        titleLabel.text = title
        timeLabel.text = time
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = [Palette.selectionTop.cgColor, Palette.selectionBottom.cgColor]
        gradient.isHidden = !current
        CATransaction.commit()
        contentView.backgroundColor = stripe ? UIColor(white: 0.93, alpha: 1) : .white
        titleLabel.textColor = current ? .white : UIColor(white: 0.08, alpha: 1)
        timeLabel.textColor = current ? .white : UIColor(white: 0.4, alpha: 1)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = b
        CATransaction.commit()
        let fs = max(10, round(b.height * 0.42))
        titleLabel.font = UIFont.systemFont(ofSize: fs, weight: .medium)
        timeLabel.font = UIFont.monospacedDigitSystemFont(ofSize: round(fs * 0.9), weight: .regular)
        let pad = round(b.height * 0.3)
        let tw = ceil(timeLabel.sizeThatFits(b.size).width)
        timeLabel.frame = CGRect(x: b.width - pad - tw, y: 0, width: tw, height: b.height)
        titleLabel.frame = CGRect(x: pad, y: 0, width: max(0, timeLabel.frame.minX - pad - 6), height: b.height)
    }
}
