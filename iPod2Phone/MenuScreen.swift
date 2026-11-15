import UIKit

/// Basisklasse für alles, was im iPod-Bildschirm angezeigt wird.
class ScreenView: UIView {
    weak var host: IPodViewController?
    var title: String { return "" }

    func wheelRotated(_ delta: Int) {}
    func centerPressed() {}
    func willAppear() {}
    func didDisappear() {}
}

struct MenuItem {
    var title: String
    var detail: (() -> String?)?
    var showsChevron: Bool
    var enabled: Bool
    var action: ((IPodViewController) -> Void)?

    init(_ title: String,
         chevron: Bool = true,
         enabled: Bool = true,
         action: ((IPodViewController) -> Void)? = nil) {
        self.title = title
        self.detail = nil
        self.showsChevron = chevron
        self.enabled = enabled
        self.action = action
    }

    init(_ title: String,
         detail: @escaping () -> String?,
         chevron: Bool = true,
         action: ((IPodViewController) -> Void)? = nil) {
        self.title = title
        self.detail = detail
        self.showsChevron = chevron
        self.enabled = true
        self.action = action
    }
}

/// Eine iPod-Liste mit blauer Auswahlleiste. Optional mit Seitenbereich (Cover im Hauptmenü).
final class MenuScreen: ScreenView, UITableViewDataSource, UITableViewDelegate {
    /// Liste bei jedem Erscheinen neu laden (Hauptmenü, Einstellungen).
    var reloadsOnAppear = false
    var rowsVisible: CGFloat = 7

    private let screenTitle: String
    private let provider: () -> [MenuItem]
    private let sidePanel: UIView?
    private var items: [MenuItem] = []
    private var selectedIndex = 0
    private var loaded = false
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var lastStep: CFTimeInterval = 0
    private var streak = 0

    init(title: String, sidePanel: UIView? = nil, provider: @escaping () -> [MenuItem]) {
        self.screenTitle = title
        self.provider = provider
        self.sidePanel = sidePanel
        super.init(frame: .zero)
        backgroundColor = .white
        clipsToBounds = true

        tableView.dataSource = self
        tableView.delegate = self
        tableView.separatorStyle = .none
        tableView.backgroundColor = .white
        tableView.estimatedRowHeight = 0
        tableView.contentInsetAdjustmentBehavior = .never
        tableView.register(MenuCell.self, forCellReuseIdentifier: "cell")
        addSubview(tableView)
        if let side = sidePanel { addSubview(side) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return screenTitle }

    override func willAppear() {
        if let side = sidePanel, side.superview !== self { addSubview(side) }
        if !loaded || reloadsOnAppear {
            reload()
        } else {
            tableView.reloadData()
        }
    }

    func reload() {
        let previousTitle = items.indices.contains(selectedIndex) ? items[selectedIndex].title : nil
        items = provider()
        if items.isEmpty {
            items = [MenuItem("Keine Einträge", chevron: false, enabled: false)]
        }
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
        if let side = sidePanel {
            let w = round(bounds.width / 2)
            tableView.frame = CGRect(x: 0, y: 0, width: w, height: bounds.height)
            side.frame = CGRect(x: w, y: 0, width: bounds.width - w, height: bounds.height)
        } else {
            tableView.frame = bounds
        }
        let rh = max(28, floor(bounds.height / rowsVisible))
        if bounds.height > 0, tableView.rowHeight != rh {
            tableView.rowHeight = rh
            tableView.reloadData()
            scrollToSelection()
        }
    }

    // MARK: Click Wheel

    override func wheelRotated(_ delta: Int) {
        let now = CACurrentMediaTime()
        streak = (now - lastStep < 0.09) ? streak + 1 : 0
        lastStep = now
        var mult = 1
        if items.count > 60 && streak > 8 { mult = streak > 25 ? 6 : 2 }
        setSelected(max(0, min(items.count - 1, selectedIndex + delta * mult)))
    }

    override func centerPressed() {
        activate(selectedIndex)
    }

    private func setSelected(_ i: Int) {
        guard i != selectedIndex else { return }
        let old = selectedIndex
        selectedIndex = i
        (tableView.cellForRow(at: IndexPath(row: old, section: 0)) as? MenuCell)?.setCurrent(false)
        (tableView.cellForRow(at: IndexPath(row: i, section: 0)) as? MenuCell)?.setCurrent(true)
        scrollToSelection()
    }

    private func scrollToSelection() {
        guard items.indices.contains(selectedIndex), tableView.bounds.height > 0 else { return }
        tableView.scrollToRow(at: IndexPath(row: selectedIndex, section: 0), at: .none, animated: false)
    }

    private func activate(_ i: Int) {
        guard items.indices.contains(i), items[i].enabled, let host = host else { return }
        items[i].action?(host)
        if items.indices.contains(i) {
            tableView.reloadRows(at: [IndexPath(row: i, section: 0)], with: .none)
        }
    }

    // MARK: Table

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath) as! MenuCell
        cell.configure(items[indexPath.row], row: indexPath.row, current: indexPath.row == selectedIndex)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        Feedback.press()
        setSelected(indexPath.row)
        activate(indexPath.row)
    }
}

final class MenuCell: UITableViewCell {
    private let label = UILabel()
    private let detail = UILabel()
    private let chevron = UIImageView(image: Icons.chevronImage)
    private let gradient = CAGradientLayer()
    private var current = false
    private var stripe = false
    private var enabled = true
    private var showsChevron = true

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        gradient.colors = [Palette.selectionTop.cgColor, Palette.selectionBottom.cgColor]
        contentView.layer.insertSublayer(gradient, at: 0)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        label.lineBreakMode = .byTruncatingTail
        detail.textAlignment = .right
        chevron.contentMode = .scaleAspectFit
        [label, detail, chevron].forEach(contentView.addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ item: MenuItem, row: Int, current: Bool) {
        label.text = item.title
        detail.text = item.detail?()
        stripe = row % 2 == 1
        enabled = item.enabled
        showsChevron = item.showsChevron
        self.current = current
        apply()
        setNeedsLayout()
    }

    func setCurrent(_ c: Bool) {
        current = c
        apply()
    }

    private func apply() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.isHidden = !current
        CATransaction.commit()
        contentView.backgroundColor = stripe ? Palette.rowOdd : Palette.rowEven
        label.textColor = current ? .white : (enabled ? Palette.text : Palette.secondaryText)
        detail.textColor = current ? .white : Palette.secondaryText
        chevron.tintColor = current ? .white : Palette.chevron
        chevron.isHidden = !showsChevron
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = b
        CATransaction.commit()

        let h = b.height
        let fontSize = round(h * 0.40)
        label.font = UIFont.systemFont(ofSize: fontSize, weight: .medium)
        detail.font = UIFont.systemFont(ofSize: round(fontSize * 0.85), weight: .regular)

        let pad = round(h * 0.3)
        let chevW: CGFloat = 9, chevH: CGFloat = 15
        chevron.frame = CGRect(x: b.width - pad - chevW, y: (h - chevH) / 2, width: chevW, height: chevH)
        var right = showsChevron ? chevron.frame.minX - 6 : b.width - pad
        if let d = detail.text, !d.isEmpty {
            let w = min(b.width * 0.45, detail.sizeThatFits(CGSize(width: b.width, height: h)).width)
            detail.frame = CGRect(x: right - w, y: 0, width: w, height: h)
            right = detail.frame.minX - 6
        } else {
            detail.frame = .zero
        }
        label.frame = CGRect(x: pad, y: 0, width: max(0, right - pad), height: h)
    }
}
