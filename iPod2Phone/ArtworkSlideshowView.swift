import UIKit
import MediaPlayer

/// Rechte Hälfte des Hauptmenüs: aktuelles Cover bzw. Diashow der Album-Cover mit langsamem Zoom.
final class ArtworkSlideshowView: UIView {
    private let first = UIImageView()
    private let second = UIImageView()
    private lazy var front: UIImageView = first
    private let placeholder = UILabel()
    private var timer: Timer?
    private var pool: [MPMediaItemCollection] = []
    private var poolLoaded = false
    /// Gerade gezeigtes Album aus der Diashow (nil = Cover des laufenden Titels oder nichts).
    private(set) var shownAlbum: MPMediaItemCollection?

    /// Antippen des Covers: übergibt das gezeigte Album (nil, wenn das Cover des laufenden Titels zu sehen ist).
    var onTap: ((MPMediaItemCollection?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0.12, alpha: 1)
        clipsToBounds = true
        placeholder.text = "♫"
        placeholder.textAlignment = .center
        placeholder.textColor = UIColor(white: 0.45, alpha: 1)
        addSubview(placeholder)
        for iv in [first, second] {
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            iv.alpha = 0
            addSubview(iv)
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @objc private func tapped() {
        onTap?(shownAlbum)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            start()
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    func resetPool() {
        poolLoaded = false
        pool = []
    }

    func nowPlayingChanged() {
        guard window != nil else { return }
        start()
    }

    private func start() {
        timer?.invalidate()
        showNext()
        timer = Timer.scheduledTimer(withTimeInterval: 9, repeats: true) { [weak self] _ in
            self?.showNext()
        }
    }

    private func nextImage() -> UIImage? {
        let size = CGSize(width: 600, height: 600)
        // Auf 600 px verkleinern: das Original kann ein Vielfaches an Speicher brauchen.
        if let img = Player.shared.nowPlayingItem?.artwork?.image(at: size) {
            shownAlbum = nil
            return ArtworkCache.downscaled(img, maxPixels: 600)
        }
        if !poolLoaded {
            pool = Library.albumPool()
            poolLoaded = true
        }
        for _ in 0..<5 {
            if let album = pool.randomElement(), let img = album.representativeItem?.artwork?.image(at: size) {
                shownAlbum = album
                return ArtworkCache.downscaled(img, maxPixels: 600)
            }
        }
        shownAlbum = nil
        return nil
    }

    private func showNext() {
        guard bounds.width > 0 else { return }
        guard let img = nextImage() else {
            first.alpha = 0
            second.alpha = 0
            return
        }
        let back = (front === first) ? second : first
        let old = front
        back.layer.removeAllAnimations()
        back.transform = .identity
        back.bounds = bounds
        back.center = CGPoint(x: bounds.midX, y: bounds.midY)
        back.image = img
        back.alpha = 0
        bringSubviewToFront(back)

        UIView.animate(withDuration: 1.0, animations: {
            back.alpha = 1
        }, completion: { _ in
            if old !== self.front { old.alpha = 0 }
        })
        let dx = CGFloat.random(in: -0.06...0.06) * bounds.width
        let dy = CGFloat.random(in: -0.06...0.06) * bounds.height
        UIView.animate(withDuration: 10, delay: 0, options: [.curveLinear, .allowUserInteraction], animations: {
            back.transform = CGAffineTransform(scaleX: 1.18, y: 1.18).translatedBy(x: dx, y: dy)
        }, completion: nil)
        front = back
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeholder.frame = bounds
        placeholder.font = UIFont.systemFont(ofSize: bounds.width * 0.4)
        for iv in [first, second] where iv.transform == .identity {
            iv.bounds = bounds
            iv.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }
}
