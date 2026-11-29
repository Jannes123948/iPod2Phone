import UIKit
import MediaPlayer

/// Alben als Cover Flow: Rad dreht durch die Cover, Mitte öffnet das Album.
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
    private let onOpen: (MPMediaItemCollection) -> ScreenView

    init(albums: [MPMediaItemCollection], extraButtons: [ActionButton], onOpen: @escaping (MPMediaItemCollection) -> ScreenView) {
        self.albums = albums
        self.onOpen = onOpen
        super.init(frame: .zero)
        background.colors = [UIColor(white: 0.08, alpha: 1).cgColor, UIColor.black.cgColor]
        layer.insertSublayer(background, at: 0)

        stage.clipsToBounds = true
        addSubview(stage)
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
            guard let self = self else { return }
            self.descending.toggle()
            sort?.isActive = self.descending
            self.albums.reverse()
            self.index = max(0, self.albums.count - 1 - self.index)
            self.rebuild()
        }
        toolbar.setButtons(right: extraButtons + [sort])

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        stage.addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var title: String { return L("Alben") }

    override func willAppear() {
        rebuild()
    }

    private var side: CGFloat {
        let c = contentRect
        return round(min(c.width * 0.48, c.height * 0.56))
    }

    private var centerY: CGFloat {
        return contentRect.height * 0.40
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
        layoutCovers(animated: false)
    }

    private func rebuild() {
        covers.values.forEach { $0.removeFromSuperview() }
        covers.removeAll()
        index = max(0, min(index, albums.count - 1))
        setNeedsLayout()
        layoutIfNeeded()
        updateLabels()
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

    private func layoutCovers(animated: Bool) {
        guard !albums.isEmpty, stage.bounds.width > 0 else { return }
        let s = side
        let window = 6
        let lo = max(0, index - window), hi = min(albums.count - 1, index + window)

        for (i, v) in covers where i < lo || i > hi {
            v.removeFromSuperview()
            covers[i] = nil
        }

        var changes: [() -> Void] = []
        for i in lo...hi {
            let v: CoverView
            if let existing = covers[i] {
                v = existing
            } else {
                v = CoverView()
                v.image = ArtworkCache.image(for: albums[i].representativeItem, size: 400)
                v.bounds = CGRect(x: 0, y: 0, width: s, height: s * 1.5)
                v.center = CGPoint(x: stage.bounds.midX, y: centerY + s * 0.25)
                v.layer.transform = transform(for: i - index + (i > index ? 1 : -1), side: s)
                stage.addSubview(v)
                covers[i] = v
            }
            v.bounds = CGRect(x: 0, y: 0, width: s, height: s * 1.5)
            v.center = CGPoint(x: stage.bounds.midX, y: centerY + s * 0.25)
            let offset = i - index
            v.layer.zPosition = CGFloat(-abs(offset))
            let t = transform(for: offset, side: s)
            let shade: CGFloat = offset == 0 ? 0 : min(0.6, 0.25 + CGFloat(abs(offset)) * 0.07)
            changes.append {
                v.layer.transform = t
                v.shade = shade
            }
        }
        if animated {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction],
                           animations: { changes.forEach { $0() } }, completion: nil)
        } else {
            changes.forEach { $0() }
        }
    }

    private func transform(for offset: Int, side s: CGFloat) -> CATransform3D {
        guard offset != 0 else { return CATransform3DIdentity }
        let sign: CGFloat = offset > 0 ? 1 : -1
        let x = sign * (s * 0.62 + CGFloat(abs(offset) - 1) * s * 0.24)
        var t = CATransform3DMakeTranslation(x, 0, -s * 0.45)
        t = CATransform3DRotate(t, sign * 1.15, 0, 1, 0)
        return t
    }

    // MARK: Bedienung

    override func wheelRotated(_ delta: Int) -> Bool {
        return move(by: delta)
    }

    /// Rückgabe: ob sich das Cover geändert hat.
    @discardableResult
    private func move(by delta: Int) -> Bool {
        let n = max(0, min(albums.count - 1, index + delta))
        guard n != index else { return false }
        index = n
        layoutCovers(animated: true)
        updateLabels()
        return true
    }

    override func centerPressed() {
        guard albums.indices.contains(index) else { return }
        host?.push(onOpen(albums[index]))
    }

    /// Mitte halten: Album als Nächstes spielen.
    override func centerHeld() {
        guard albums.indices.contains(index), let host = host else { return }
        Menus.queueNext(albums[index].items, host)
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let x = g.location(in: stage).x
        let mid = stage.bounds.midX
        let half = side / 2
        Feedback.press()
        if x < mid - half {
            move(by: -1)
        } else if x > mid + half {
            move(by: 1)
        } else {
            centerPressed()
        }
    }
}

/// Ein Cover mit Spiegelung darunter.
final class CoverView: UIView {
    private let imageView = UIImageView()
    private let reflection = UIImageView()
    private let reflectionContainer = UIView()
    private let reflectionMask = CAGradientLayer()
    private let shadeView = UIView()
    private let placeholder = UIImageView(image: Icons.noteLarge)

    var image: UIImage? {
        didSet {
            imageView.image = image
            reflection.image = image
            placeholder.isHidden = image != nil
            let bg = image == nil ? UIColor(white: 0.22, alpha: 1) : UIColor.clear
            imageView.backgroundColor = bg
            reflection.backgroundColor = bg
        }
    }

    var shade: CGFloat = 0 { didSet { shadeView.alpha = shade } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        reflection.contentMode = .scaleAspectFill
        reflection.clipsToBounds = true
        reflection.transform = CGAffineTransform(scaleX: 1, y: -1)
        reflectionContainer.clipsToBounds = true
        reflectionContainer.addSubview(reflection)
        reflectionMask.colors = [UIColor(white: 0, alpha: 0.4).cgColor, UIColor.clear.cgColor]
        reflectionContainer.layer.mask = reflectionMask
        placeholder.tintColor = UIColor(white: 0.5, alpha: 1)
        placeholder.contentMode = .center
        shadeView.backgroundColor = .black
        shadeView.alpha = 0
        shadeView.isUserInteractionEnabled = false
        [imageView, reflectionContainer, placeholder, shadeView].forEach(addSubview)
        image = nil
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let s = bounds.width
        imageView.frame = CGRect(x: 0, y: 0, width: s, height: s)
        placeholder.frame = imageView.frame
        reflectionContainer.frame = CGRect(x: 0, y: s + 1, width: s, height: bounds.height - s - 1)
        reflection.bounds = CGRect(x: 0, y: 0, width: s, height: s)
        reflection.center = CGPoint(x: s / 2, y: s / 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        reflectionMask.frame = reflectionContainer.bounds
        CATransaction.commit()
        shadeView.frame = bounds
    }
}
