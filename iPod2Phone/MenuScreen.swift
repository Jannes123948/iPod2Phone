import UIKit
import MediaPlayer

enum Accessory {
    case none
    case chevron
    case toggle(() -> Bool)
    case check(() -> Bool)
}

/// Ein Listeneintrag. Wird per Builder-Methoden konfiguriert:
/// `MenuItem("Alben").withArtwork(item).onSelect { $0.push(...) }`
struct MenuItem {
    var title: String
    var subtitle: String?
    var detail: (() -> String?)?
    var accessory: Accessory = .chevron
    var enabled = true
    var pinned = false
    var isCloud = false
    var songID: MPMediaEntityPersistentID?
    var artworkItem: MPMediaItem?
    var icon: UIImage?
    var action: ((IPodViewController) -> Void)?
    /// Mitte halten / lange antippen (z. B. "Als Nächstes spielen").
    var holdAction: ((IPodViewController) -> Void)?
    /// Empfang (Radio über den Pi): dünne Balken + dB rechts in der Zeile.
    var signal: PiRadio.Signal?

    init(_ title: String) {
        self.title = title
    }

    func withSubtitle(_ s: String?) -> MenuItem { var c = self; c.subtitle = s; return c }
    func withDetail(_ d: @escaping () -> String?) -> MenuItem { var c = self; c.detail = d; return c }
    func withAccessory(_ a: Accessory) -> MenuItem { var c = self; c.accessory = a; return c }
    func withArtwork(_ item: MPMediaItem?) -> MenuItem { var c = self; c.artworkItem = item; return c }
    func withIcon(_ img: UIImage) -> MenuItem { var c = self; c.icon = img; return c }
    func asCloud(_ cloud: Bool) -> MenuItem { var c = self; c.isCloud = cloud; return c }
    func asSong(_ id: MPMediaEntityPersistentID) -> MenuItem { var c = self; c.songID = id; return c }
    func asPinned() -> MenuItem { var c = self; c.pinned = true; return c }
    func asDisabled() -> MenuItem { var c = self; c.enabled = false; c.accessory = .none; return c }
    func onSelect(_ a: @escaping (IPodViewController) -> Void) -> MenuItem { var c = self; c.action = a; return c }
    func onHold(_ a: @escaping (IPodViewController) -> Void) -> MenuItem { var c = self; c.holdAction = a; return c }
    func withSignal(_ s: PiRadio.Signal?) -> MenuItem { var c = self; c.signal = s; return c }
}

/// Eine iPod-Liste mit farbigem Auswahlbalken.
final class MenuScreen: ScreenView, UITableViewDataSource, UITableViewDelegate {
    /// Liste bei jedem Erscheinen neu laden (Hauptmenü, Einstellungen).
    var reloadsOnAppear = false
    /// Bei jedem Erscheinen (z. B. Zustand vom Server neu holen).
    var onAppear: (() -> Void)?

    private let screenTitle: String
    private let provider: () -> [MenuItem]
    private let sidePanel: UIView?
    private let showsThumbnails: Bool
    private var items: [MenuItem] = []
    private var selectedIndex = 0
    private var loaded = false
    private var descending = false
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var lastStep: CFTimeInterval = 0
    private var streak = 0
    /// Buchstaben-Schnellsprung beim schnellen Drehen (nur in sortierten Listen).
    private let letterJump: Bool
    private var lastJump: CFTimeInterval = 0
    private let letterBadge = UILabel()
    private var badgeWork: DispatchWorkItem?

    init(title: String,
         sidePanel: UIView? = nil,
         thumbnails: Bool = false,
         toolbar: Bool = true,
         sortable: Bool = false,
         extraButtons: [ActionButton] = [],
         provider: @escaping () -> [MenuItem]) {
        self.screenTitle = title
        self.provider = provider
        self.sidePanel = sidePanel
        self.showsThumbnails = thumbnails
        self.letterJump = sortable
        super.init(frame: .zero)

        tableView.dataSource = self
        tableView.delegate = self
        tableView.separatorStyle = .none
        tableView.estimatedRowHeight = 0
        tableView.contentInsetAdjustmentBehavior = .never
        tableView.indicatorStyle = .default
        tableView.register(MenuCell.self, forCellReuseIdentifier: "cell")
        addSubview(tableView)
        if let side = sidePanel { addSubview(side) }

        letterBadge.textAlignment = .center
        letterBadge.textColor = .white
        letterBadge.backgroundColor = UIColor(white: 0, alpha: 0.55)
        letterBadge.layer.cornerRadius = 10
        letterBadge.clipsToBounds = true
        letterBadge.alpha = 0
        letterBadge.isUserInteractionEnabled = false
        addSubview(letterBadge)

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        hold.minimumPressDuration = 0.6
        tableView.addGestureRecognizer(hold)

        showsToolbar = toolbar
        var right = extraButtons
        if sortable {
            let sort = ActionButton(image: Icons.sortImage)
            sort.handler = { [weak self, weak sort] in
                guard let self = self else { return }
                self.descending.toggle()
                sort?.isActive = self.descending
                self.selectedIndex = 0
                self.reload(keepSelection: false)
            }
            right.append(sort)
        }
        self.toolbar.setButtons(right: right)
        applyPalette()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return screenTitle }

    override func applyPalette() {
        super.applyPalette()
        let p = ScreenPalette.current
        backgroundColor = p.background
        tableView.backgroundColor = p.background
        tableView.indicatorStyle = p.isDark ? .white : .black
        tableView.reloadData()
    }

    override func willAppear() {
        if let side = sidePanel, side.superview !== self { addSubview(side) }
        if !loaded || reloadsOnAppear {
            reload()
        } else {
            tableView.reloadData()
        }
        onAppear?()
    }

    /// Sortierrichtung der Liste (Z–A = absteigend). Gepinnte Einträge bleiben oben.
    var isDescending: Bool { return descending }

    /// `keepSelection: false` (beim Umsortieren) startet wieder oben, statt dem alten Eintrag nachzuspringen.
    func reload(keepSelection: Bool = true) {
        let previousTitle = keepSelection && items.indices.contains(selectedIndex) ? items[selectedIndex].title : nil
        var list = provider()
        if descending {
            let pinned = list.filter { $0.pinned }
            list = pinned + list.filter { !$0.pinned }.reversed()
        }
        items = list.isEmpty ? [MenuItem(L("Keine Einträge")).asDisabled()] : list
        if let t = previousTitle, let i = items.firstIndex(where: { $0.title == t }) {
            selectedIndex = i
        }
        selectedIndex = max(0, min(selectedIndex, items.count - 1))
        loaded = true
        tableView.reloadData()
        setNeedsLayout()
        layoutIfNeeded()
        scrollToSelection()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = contentRect
        if let side = sidePanel {
            let w = round(c.width / 2)
            tableView.frame = CGRect(x: c.minX, y: c.minY, width: w, height: c.height)
            side.frame = CGRect(x: c.minX + w, y: c.minY, width: c.width - w, height: c.height)
        } else {
            tableView.frame = c
        }
        // Buchstabe rechts statt mittig, damit er den blauen Balken nicht verdeckt.
        let badge = round(min(tableView.frame.width, tableView.frame.height) * 0.26)
        letterBadge.font = UIFont.systemFont(ofSize: round(badge * 0.62), weight: .bold)
        letterBadge.frame = CGRect(x: tableView.frame.maxX - badge - 10, y: tableView.frame.midY - badge / 2,
                                   width: badge, height: badge)
        bringSubviewToFront(letterBadge)
        // Dünne Leiste: mehr Platz für die Liste → mehr Zeilen statt höherer Zeilen.
        let rowsVisible: CGFloat = showsToolbar && !slimToolbar ? 6.6 : 7.2
        let rh = max(30, floor(c.height / rowsVisible))
        if c.height > 0, tableView.rowHeight != rh {
            tableView.rowHeight = rh
            tableView.reloadData()
            scrollToSelection()
        }
    }

    // MARK: Click Wheel

    override func wheelRotated(_ delta: Int) -> Bool {
        let before = selectedIndex
        let now = CACurrentMediaTime()
        streak = (now - lastStep < 0.09) ? streak + 1 : 0
        lastStep = now
        // Schnell gedreht: von Buchstabe zu Buchstabe springen, Buchstabe groß einblenden.
        if letterJump && items.count > 40 && streak > 10 {
            guard now - lastJump > 0.12 else { return false }
            lastJump = now
            let target = letterTarget(delta > 0 ? 1 : -1)
            setSelected(target)
            showLetter(letter(at: target))
            return selectedIndex != before
        }
        var mult = 1
        if items.count > 60 && streak > 8 { mult = streak > 25 ? 6 : 2 }
        setSelected(max(0, min(items.count - 1, selectedIndex + delta * mult)))
        return selectedIndex != before
    }

    override func centerPressed() {
        activate(selectedIndex)
    }

    override func centerHeld() {
        hold(selectedIndex)
    }

    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began,
              let path = tableView.indexPathForRow(at: g.location(in: tableView)) else { return }
        Feedback.press()
        setSelected(path.row)
        hold(path.row)
    }

    /// Halten: eigene Aktion, sonst wie normales Auswählen.
    private func hold(_ i: Int) {
        guard items.indices.contains(i), items[i].enabled, let host = host else { return }
        if let action = items[i].holdAction {
            action(host)
        } else {
            activate(i)
        }
    }

    // MARK: Buchstaben-Schnellsprung

    /// Anfangsbuchstabe (ohne Akzente); Ziffern/Zeichen = "#", gepinnte Einträge = "".
    private func letter(at i: Int) -> String {
        guard items.indices.contains(i), !items[i].pinned else { return "" }
        let folded = items[i].title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard let first = folded.first else { return "#" }
        let s = String(first).uppercased()
        return s.rangeOfCharacter(from: .letters) != nil ? s : "#"
    }

    /// Erster Eintrag des nächsten (dir > 0) bzw. aktuellen/vorherigen (dir < 0) Buchstabens.
    private func letterTarget(_ dir: Int) -> Int {
        let current = letter(at: selectedIndex)
        var i = selectedIndex
        if dir > 0 {
            while i < items.count - 1 && letter(at: i) == current { i += 1 }
            return i
        }
        var start = i
        while start > 0 && letter(at: start - 1) == current { start -= 1 }
        if start < i { return start }
        guard start > 0 else { return 0 }
        i = start - 1
        let previous = letter(at: i)
        while i > 0 && letter(at: i - 1) == previous { i -= 1 }
        return i
    }

    private func showLetter(_ s: String) {
        guard !s.isEmpty else { return }
        letterBadge.text = s
        letterBadge.alpha = 1
        badgeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.25) { self?.letterBadge.alpha = 0 }
        }
        badgeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    private func setSelected(_ i: Int) {
        guard i != selectedIndex else { return }
        selectedIndex = i
        scrollToSelection()
        // Sofort neu auslegen und alle sichtbaren Zeilen aktualisieren – so ist der blaue Balken
        // auch beim schnellen Drehen in jedem Bild an der richtigen Stelle (kein Flackern / Verschwinden).
        tableView.layoutIfNeeded()
        for cell in tableView.visibleCells {
            guard let menuCell = cell as? MenuCell, let path = tableView.indexPath(for: cell) else { continue }
            menuCell.setCurrent(path.row == selectedIndex)
        }
    }

    private func scrollToSelection() {
        guard items.indices.contains(selectedIndex), tableView.bounds.height > 0 else { return }
        tableView.scrollToRow(at: IndexPath(row: selectedIndex, section: 0), at: .none, animated: false)
    }

    private func activate(_ i: Int) {
        guard items.indices.contains(i), items[i].enabled, let host = host else { return }
        items[i].action?(host)
        // Werte (z. B. Schalter, Häkchen) aktualisieren.
        tableView.reloadData()
    }

    // MARK: Table

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath) as! MenuCell
        cell.configure(items[indexPath.row], row: indexPath.row, current: indexPath.row == selectedIndex,
                       thumbnails: showsThumbnails)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        Feedback.press()
        setSelected(indexPath.row)
        activate(indexPath.row)
    }
}

final class MenuCell: UITableViewCell {
    private enum Slot { case none, artwork, icon }

    private let label = UILabel()
    private let subLabel = UILabel()
    private let detail = UILabel()
    private let chevron = UIImageView(image: Icons.chevronImage)
    private let thumb = UIImageView()
    private let cloud = UIImageView(image: Icons.cloudImage)
    private let playing = UIImageView(image: Icons.speakerSmall)
    private let check = UIImageView(image: Icons.checkImage)
    private let toggle = UISwitch()
    private let bars = SignalBarsView()
    private let dbLabel = UILabel()
    private let gradient = CAGradientLayer()
    private var current = false
    private var stripe = false
    private var item = MenuItem("")
    private var slot: Slot = .none
    /// Zählt Neubelegungen: ein im Hintergrund geladenes Cover landet nur in der Zelle, für die es geladen wurde.
    private var artToken = 0
    /// Laufender Ladeauftrag; wird abgebrochen, sobald die Zeile etwas anderes zeigt (schnelles Scrollen).
    private var artWork: DispatchWorkItem?
    /// Schriften nur bei geänderter Zeilenhöhe neu setzen.
    private var fontKey: (CGFloat, Bool) = (0, false)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        contentView.layer.insertSublayer(gradient, at: 0)
        label.lineBreakMode = .byTruncatingTail
        subLabel.lineBreakMode = .byTruncatingTail
        detail.textAlignment = .right
        thumb.clipsToBounds = true
        [chevron, cloud, playing, check].forEach { $0.contentMode = .scaleAspectFit }
        toggle.isUserInteractionEnabled = false
        toggle.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
        dbLabel.textAlignment = .left
        [thumb, label, subLabel, detail, chevron, cloud, playing, check, toggle, bars, dbLabel].forEach(contentView.addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ item: MenuItem, row: Int, current: Bool, thumbnails: Bool) {
        self.item = item
        self.current = current
        stripe = row % 2 == 1
        if item.icon != nil {
            slot = .icon
        } else if thumbnails && !item.pinned {
            slot = .artwork
        } else if thumbnails {
            slot = .icon
        } else {
            slot = .none
        }

        label.text = item.title
        // Lange Sendernamen lieber etwas kleiner als abgeschnitten.
        label.adjustsFontSizeToFitWidth = item.signal != nil
        label.minimumScaleFactor = 0.7
        subLabel.text = item.subtitle
        if let s = item.signal {
            bars.bars = s.bars
            dbLabel.text = "\(PiRadio.format(s.db)) dB"
        }
        bars.isHidden = item.signal == nil
        dbLabel.isHidden = item.signal == nil
        detail.text = item.detail?()

        artToken += 1
        artWork?.cancel()
        artWork = nil
        switch slot {
        case .artwork:
            if let img = ArtworkCache.cached(for: item.artworkItem, size: MenuCell.artSize) {
                showArtwork(img)
            } else {
                showArtwork(nil)
                // Laden + Verkleinern im Hintergrund – sonst stockt schnelles Scrollen bei jeder neuen Zeile.
                if let art = item.artworkItem, art.artwork != nil {
                    let token = artToken
                    let work = DispatchWorkItem { [weak self] in
                        let img = ArtworkCache.image(for: art, size: MenuCell.artSize)
                        DispatchQueue.main.async {
                            guard let self = self, self.artToken == token, let img = img else { return }
                            self.showArtwork(img)
                            self.apply()
                        }
                    }
                    artWork = work
                    ArtworkCache.listQueue.async(execute: work)
                }
            }
        case .icon:
            thumb.image = item.icon
            thumb.contentMode = .center
            thumb.tag = 2
        case .none:
            thumb.image = nil
        }

        var showChevron = false, showToggle = false, showCheck = false
        switch item.accessory {
        case .none: break
        case .chevron: showChevron = true
        case .toggle(let isOn):
            showToggle = true
            toggle.isOn = isOn()
        case .check(let isOn):
            showCheck = isOn()
        }
        chevron.isHidden = !showChevron
        toggle.isHidden = !showToggle
        check.isHidden = !showCheck
        let isPlaying = item.songID != nil && item.songID == Player.shared.nowPlayingItem?.persistentID
        playing.isHidden = !isPlaying
        cloud.isHidden = !item.isCloud || isPlaying
        thumb.isHidden = slot == .none
        subLabel.isHidden = item.subtitle == nil
        apply()
        setNeedsLayout()
    }

    private static let artSize: CGFloat = 150

    private func showArtwork(_ img: UIImage?) {
        thumb.image = img ?? Icons.noteImage
        thumb.contentMode = img == nil ? .center : .scaleAspectFill
        thumb.tag = img == nil ? 0 : 1
    }

    /// Nur Farben ändern sich (kein neues Layout) – wird bei jedem Rad-Schritt für die sichtbaren Zeilen gerufen.
    func setCurrent(_ c: Bool) {
        guard c != current else { return }
        current = c
        apply()
    }

    private func apply() {
        let p = ScreenPalette.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = [Palette.selectionTop.cgColor, Palette.selectionBottom.cgColor]
        gradient.isHidden = !current
        CATransaction.commit()
        contentView.backgroundColor = stripe ? p.rowOdd : p.rowEven
        let fg: UIColor = current ? .white : p.text
        label.textColor = item.enabled ? fg : p.secondaryText
        subLabel.textColor = current ? UIColor(white: 1, alpha: 0.9) : p.secondaryText
        detail.textColor = current ? .white : p.secondaryText
        bars.color = current ? .white : p.text
        dbLabel.textColor = current ? UIColor(white: 1, alpha: 0.9) : p.secondaryText
        chevron.tintColor = current ? .white : p.chevron
        cloud.tintColor = current ? .white : p.secondaryText
        playing.tintColor = current ? .white : Palette.accent
        check.tintColor = current ? .white : Palette.accent
        toggle.onTintColor = Palette.accent
        toggle.tintColor = p.switchOff
        toggle.backgroundColor = p.switchOff
        toggle.layer.cornerRadius = 16
        switch thumb.tag {
        case 0:
            thumb.backgroundColor = p.thumbBackground
            thumb.tintColor = p.thumbIcon
        case 2:
            thumb.backgroundColor = .clear
            thumb.tintColor = current ? .white : p.secondaryText
        default:
            thumb.backgroundColor = .clear
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        let h = b.height
        let thumbW = slot == .none ? 0 : h

        thumb.frame = CGRect(x: 0, y: 0, width: thumbW, height: h)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Bei Covern beginnt der Auswahlbalken erst rechts vom Bild.
        let gx: CGFloat = slot == .artwork ? thumbW : 0
        gradient.frame = CGRect(x: gx, y: 0, width: b.width - gx, height: h)
        CATransaction.commit()

        let fontSize = round(h * 0.38)
        let hasSub = item.subtitle != nil
        if fontKey != (h, hasSub) {
            fontKey = (h, hasSub)
            label.font = UIFont.systemFont(ofSize: hasSub ? round(fontSize * 0.92) : fontSize, weight: .medium)
            subLabel.font = UIFont.systemFont(ofSize: round(fontSize * 0.72), weight: .regular)
            detail.font = UIFont.systemFont(ofSize: round(fontSize * 0.78), weight: .regular)
        }

        let pad = round(h * 0.3)
        var right = b.width - pad
        if !chevron.isHidden {
            chevron.frame = CGRect(x: right - 9, y: (h - 15) / 2, width: 9, height: 15)
            right = chevron.frame.minX - 8
        }
        if !toggle.isHidden {
            let s = toggle.frame.size
            toggle.center = CGPoint(x: right - s.width / 2, y: h / 2)
            right = toggle.frame.minX - 8
        }
        if !check.isHidden {
            check.frame = CGRect(x: right - 16, y: (h - 13) / 2, width: 16, height: 13)
            right = check.frame.minX - 8
        }
        if !playing.isHidden {
            playing.frame = CGRect(x: right - 16, y: (h - 16) / 2, width: 16, height: 16)
            right = playing.frame.minX - 8
        }
        if !cloud.isHidden {
            cloud.frame = CGRect(x: right - 20, y: (h - 14) / 2, width: 20, height: 14)
            right = cloud.frame.minX - 6
        }
        if !bars.isHidden {
            // Wie in der SDR-Zentrale: kleine, dünne Balken, darunter der Wert.
            dbLabel.font = UIFont.systemFont(ofSize: max(8, round(fontSize * 0.5)), weight: .medium)
            let lw = ceil(dbLabel.sizeThatFits(CGSize(width: b.width, height: h)).width)
            let bw: CGFloat = 13, bh: CGFloat = round(min(11, h * 0.3))
            let colW = max(bw, lw)
            let lh = ceil(dbLabel.font.lineHeight)
            let top = round((h - bh - 2 - lh) / 2)
            bars.frame = CGRect(x: right - colW + (colW - bw) / 2, y: top, width: bw, height: bh)
            dbLabel.frame = CGRect(x: right - colW + (colW - lw) / 2, y: top + bh + 2, width: lw, height: lh)
            right -= colW + 6
        }
        if let d = detail.text, !d.isEmpty {
            let w = min(b.width * 0.42, ceil(detail.sizeThatFits(CGSize(width: b.width, height: h)).width))
            detail.frame = CGRect(x: right - w, y: 0, width: w, height: h)
            right = detail.frame.minX - 6
        } else {
            detail.frame = .zero
        }

        let textX = thumbW + pad
        let textW = max(0, right - textX)
        if hasSub {
            let lh = label.font.lineHeight, sh = subLabel.font.lineHeight
            let top = (h - lh - sh) / 2
            label.frame = CGRect(x: textX, y: top, width: textW, height: lh)
            subLabel.frame = CGRect(x: textX, y: top + lh, width: textW, height: sh)
        } else {
            label.frame = CGRect(x: textX, y: 0, width: textW, height: h)
        }
    }
}
