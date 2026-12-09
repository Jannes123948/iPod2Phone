import UIKit
import MediaPlayer

/// Das komplette Gerät: Gehäuse, Bildschirm mit Navigations-Stack und Click Wheel.
final class IPodViewController: UIViewController, UIGestureRecognizerDelegate {
    private let body = CAGradientLayer()
    /// Lichteffekt: Glanzstreifen + Schattenseite auf dem Gehäuse, Spiegelung auf dem Bildschirmglas.
    private let shine = CAGradientLayer()
    private let shade = CAGradientLayer()
    private let glare = CAGradientLayer()
    private let motion = MotionLight()
    private let bezel = UIView()
    private let screen = UIView()
    private let statusBar = StatusBarView()
    private let content = UIView()
    private let wheel = ClickWheelView()
    private let slideshow = ArtworkSlideshowView()
    /// Stil "Holo": Projektor-Box bzw. Strahl aus dem iPhone, Lichtkegel, Leuchten und Raster.
    private let holo = HoloStage()
    let volume = VolumeController()

    private var stack: [ScreenView] = []
    private var animating = false
    private let swipeBack = UISwipeGestureRecognizer()
    private let toast = UILabel()
    private var toastWork: DispatchWorkItem?

    /// Tastensperre (MENU halten): Rad und Bildschirm reagieren nicht.
    private(set) var locked = false

    /// Der gerade sichtbare Bildschirm.
    var topScreen: ScreenView? { return stack.last }

    override var prefersStatusBarHidden: Bool { return true }
    override var prefersHomeIndicatorAutoHidden: Bool { return true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { return .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(white: 0.6, alpha: 1)
        view.layer.addSublayer(body)
        view.layer.addSublayer(shade)
        view.layer.addSublayer(shine)
        view.addSubview(volume.volumeView)

        bezel.layer.cornerRadius = 10
        screen.layer.cornerRadius = 3
        screen.clipsToBounds = true
        screen.backgroundColor = .white
        content.clipsToBounds = true
        screen.addSubview(content)
        screen.addSubview(statusBar)
        bezel.addSubview(screen)
        glare.cornerRadius = 3
        glare.masksToBounds = true
        bezel.layer.addSublayer(glare)
        view.addSubview(bezel)
        view.addSubview(wheel)
        holo.install(in: view, bezel: bezel, wheel: wheel)

        swipeBack.addTarget(self, action: #selector(swipedBack))
        swipeBack.direction = .right
        swipeBack.delegate = self
        screen.addGestureRecognizer(swipeBack)

        toast.numberOfLines = 0
        toast.textAlignment = .center
        toast.textColor = .white
        toast.backgroundColor = UIColor(white: 0, alpha: 0.78)
        toast.layer.cornerRadius = 8
        toast.clipsToBounds = true
        toast.alpha = 0
        toast.isUserInteractionEnabled = false
        screen.addSubview(toast)

        setupWheel()
        // Hauptmenü: Antippen des Covers rechts startet die Musik (nur dort startet Wiedergabe per Antippen).
        slideshow.onTap = { [weak self] album in
            guard let self = self, !self.locked else { return }
            let player = Player.shared
            if let album = album, !album.items.isEmpty {
                player.play(album.items, startAt: 0)        // gezeigtes Album abspielen
            } else if player.nowPlayingItem != nil {
                if !player.isPlaying { player.togglePlay() }   // laufenden Titel fortsetzen
            } else {
                return
            }
            Feedback.press()
            self.showNowPlaying()
        }
        motion.onChange = { [weak self] _, _ in self?.updateLight() }
        applyTheme()

        let nc = NotificationCenter.default
        let mp = Player.shared.mp
        nc.addObserver(self, selector: #selector(nowPlayingChanged),
                       name: .MPMusicPlayerControllerNowPlayingItemDidChange, object: mp)
        nc.addObserver(self, selector: #selector(playbackStateChanged),
                       name: .MPMusicPlayerControllerPlaybackStateDidChange, object: mp)
        nc.addObserver(self, selector: #selector(appBecameActive),
                       name: UIApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(appWillResignActive),
                       name: UIApplication.willResignActiveNotification, object: nil)

        push(Menus.main(slideshow: slideshow), animated: false)

        Library.requestAccess { [weak self] _ in
            self?.libraryAccessChanged()
        }
    }

    private func setupWheel() {
        wheel.onRotate = { [weak self] steps in
            guard let self = self, !self.locked else { return }
            guard let top = self.stack.last else { return }
            if top.wheelRotated(steps) {
                Feedback.tick(haptic: top.wheelHaptics)
            }
        }
        wheel.onPress = { [weak self] button in
            guard let self = self else { return }
            if self.locked {
                self.showToast(L("Gesperrt – MENU halten zum Entsperren"))
                return
            }
            Feedback.press()
            switch button {
            case .menu: self.back()
            case .center: self.stack.last?.centerPressed()
            case .playPause: Player.shared.togglePlay()
            case .next: Player.shared.next()
            case .previous: Player.shared.previous()
            }
        }
        wheel.onHoldBegan = { [weak self] button in
            guard let self = self else { return }
            if button == .menu {
                Feedback.press()
                self.toggleLock()
                return
            }
            guard !self.locked else { return }
            Feedback.press()
            switch button {
            case .next: Player.shared.mp.beginSeekingForward()
            case .previous: Player.shared.mp.beginSeekingBackward()
            case .center: self.stack.last?.centerHeld()
            default: break
            }
        }
        wheel.onHoldEnded = { button in
            if button == .next || button == .previous {
                Player.shared.mp.endSeeking()
            }
        }
    }

    // MARK: Tastensperre + Hinweise

    func toggleLock() {
        locked.toggle()
        content.isUserInteractionEnabled = !locked
        swipeBack.isEnabled = !locked
        statusBar.locked = locked
        showToast(locked ? L("Gesperrt – MENU halten zum Entsperren") : L("Entsperrt"))
    }

    /// Kurze Einblendung mitten auf dem Bildschirm.
    func showToast(_ text: String) {
        let b = screen.bounds
        guard b.width > 0 else { return }
        toast.text = text
        toast.font = UIFont.systemFont(ofSize: max(13, round(b.height * 0.05)), weight: .semibold)
        let maxW = b.width * 0.85
        let fit = toast.sizeThatFits(CGSize(width: maxW - 24, height: .greatestFiniteMagnitude))
        let w = min(maxW, ceil(fit.width) + 24), h = ceil(fit.height) + 16
        toast.frame = CGRect(x: round((b.width - w) / 2), y: round((b.height - h) / 2), width: w, height: h)
        screen.bringSubviewToFront(toast)
        toastWork?.cancel()
        UIView.animate(withDuration: 0.15) { self.toast.alpha = 1 }
        let work = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.3) { self?.toast.alpha = 0 }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    /// Texteingabe (z. B. Name einer Wiedergabeliste). `completion` nur bei nicht-leerem Text.
    func askForText(title: String, initial: String, action: String, completion: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = initial
            field.placeholder = L("Name")
            field.autocapitalizationType = .sentences
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: L("Abbrechen"), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: action, style: .default, handler: { [weak alert] _ in
            let text = alert?.textFields?.first?.text ?? ""
            let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            completion(name)
        }))
        present(alert, animated: true, completion: nil)
    }

    /// Navigation neu aufbauen (z. B. nach Sprachwechsel): Hauptmenü + `path`.
    func rebuild(path: [ScreenView]) {
        guard !animating else { return }
        stack.forEach {
            $0.removeFromSuperview()
            $0.didDisappear()
        }
        stack = []
        pendingPops = 0
        push(Menus.main(slideshow: slideshow), animated: false)
        path.forEach { push($0, animated: false) }
        applyTheme()
    }

    /// Gehäuse, Rad, Bildschirm und Systemfarbe neu anwenden (sofort sichtbar).
    func applyTheme() {
        let theme = Theme.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.colors = theme.bodyColors.map { $0.cgColor }
        body.locations = theme.bodyLocations
        CATransaction.commit()
        if Settings.deviceStyle == .holo {
            // Projizierter Bildschirm: leuchtender Rahmen in der Strahlfarbe statt Gehäuse.
            let c = Settings.holoBeam.color
            view.backgroundColor = Settings.holoBackground.color
            bezel.backgroundColor = c.withAlphaComponent(0.22)
            bezel.layer.borderColor = c.withAlphaComponent(0.8).cgColor
            bezel.layer.borderWidth = 1
            bezel.layer.shadowColor = c.cgColor
            bezel.layer.shadowOpacity = 0.75
            bezel.layer.shadowRadius = 16
            bezel.layer.shadowOffset = .zero
        } else {
            view.backgroundColor = theme.bodyColors.last
            bezel.backgroundColor = theme.bezel
            bezel.layer.borderWidth = 0
            bezel.layer.shadowOpacity = 0
        }
        let holoStyle = Settings.deviceStyle == .holo
        // Ohne Box gibt es kein Gehäuse, mit Box ist das Gehäuse die Vorderseite der Box.
        body.isHidden = holoStyle && Settings.holoSource == .phone
        wheel.hologram = holoStyle ? Settings.holoBeam.color : nil
        holo.apply(active: holoStyle)
        view.setNeedsLayout()
        wheel.theme = theme
        screen.backgroundColor = ScreenPalette.current.background
        statusBar.applyPalette()
        stack.forEach { $0.applyPalette() }
        updateMotion()
        updateLight()
    }

    // MARK: Lichteffekt

    /// Sensor nur laufen lassen, wenn der Effekt an ist (spart Akku).
    private func updateMotion() {
        let anyPart = Settings.lightCase || Settings.lightScreen || Settings.lightWheel
        if Settings.motionLight && anyPart && !UIAccessibility.isReduceMotionEnabled {
            motion.start()
        } else {
            motion.stop()
            motion.reset()
        }
    }

    /// Glanz und Schatten passend zur Neigung verschieben.
    /// Einstellungen → Darstellung → Lichteffekt: Gehäuse / Bildschirm / Rad einzeln, Bewegungssensor getrennt
    /// (ohne Sensor bleibt der 3D-Effekt in Ruhelage stehen).
    private func updateLight() {
        let k = Settings.caseFinish.shine
        let dark = Settings.deviceColor.isDark
        let ox = -motion.x * 0.35, oy = -motion.y * 0.35

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shine.isHidden = !Settings.lightCase || body.isHidden
        shade.isHidden = !Settings.lightCase || body.isHidden
        glare.isHidden = !Settings.lightScreen

        // Diagonaler Glanzstreifen, in Ruhelage im oberen Drittel.
        let shineAlpha = min(0.45, (dark ? 0.10 : 0.24) * k)
        shine.colors = [UIColor(white: 1, alpha: 0).cgColor, UIColor(white: 1, alpha: shineAlpha).cgColor,
                        UIColor(white: 1, alpha: 0).cgColor]
        shine.locations = [0.38, 0.5, 0.62]
        shine.startPoint = CGPoint(x: 0.2 + ox, y: -0.2 + oy)
        shine.endPoint = CGPoint(x: 0.8 + ox, y: 0.8 + oy)

        // Dunklere Seite gegenüber dem Licht.
        let shadeAlpha = min(0.4, (dark ? 0.22 : 0.16) * k)
        shade.colors = [UIColor(white: 0, alpha: 0).cgColor, UIColor(white: 0, alpha: 0).cgColor,
                        UIColor(white: 0, alpha: shadeAlpha).cgColor]
        shade.locations = [0, 0.45, 1]
        shade.startPoint = CGPoint(x: 0.3 + ox * 1.4, y: 0 + oy * 1.4)
        shade.endPoint = CGPoint(x: 0.7 - ox * 1.4, y: 1 - oy * 1.4)

        // Spiegelung auf dem Bildschirmglas (wandert stärker als der Gehäuseglanz).
        let glareAlpha = min(0.14, 0.07 * max(1, k))
        glare.colors = [UIColor(white: 1, alpha: 0).cgColor, UIColor(white: 1, alpha: glareAlpha).cgColor,
                        UIColor(white: 1, alpha: 0).cgColor]
        glare.locations = [0.3, 0.42, 0.56]
        glare.startPoint = CGPoint(x: 0 + ox * 1.6, y: 0 + oy * 1.6)
        glare.endPoint = CGPoint(x: 1 + ox * 1.6, y: 1 + oy * 1.6)
        CATransaction.commit()

        wheel.setLight(x: motion.x, y: motion.y, strength: Settings.lightWheel && wheel.hologram == nil ? k : 0)
    }

    /// Obersten Bildschirm ersetzen (z. B. Alben: Cover Flow ↔ Liste).
    func replaceTop(with s: ScreenView) {
        guard !animating, let old = stack.popLast() else { return }
        s.host = self
        stack.append(s)
        s.frame = content.bounds
        s.alpha = 0
        content.addSubview(s)
        s.willAppear()
        s.layoutIfNeeded()
        statusBar.title = s.title
        animating = true
        UIView.animate(withDuration: 0.2, animations: {
            s.alpha = 1
            old.alpha = 0
        }, completion: { _ in
            old.removeFromSuperview()
            old.didDisappear()
            self.animating = false
            self.runPendingPop()
        })
    }

    // MARK: Layout

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let W = view.bounds.width, H = view.bounds.height
        let safe = view.safeAreaInsets
        let sideMargin = round(W * 0.043)
        let top = safe.top > 20 ? safe.top : 20
        let bottom = max(safe.bottom, 10)
        let available = H - top - bottom
        let bezelW = W - 2 * sideMargin
        let holoStyle = Settings.deviceStyle == .holo
        var base = view.bounds
        let border: CGFloat
        var holoGeometry: HoloGeometry?

        if holoStyle {
            // Unten die Projektor-Box (oder nur die Unterkante des iPhones, etwa beim Home-Button);
            // von dort gehen Strahlen nach oben zum projizierten Rad und zum Bildschirm.
            let boxSource = Settings.holoSource == .box
            let emitter: CGPoint
            let emitterW: CGFloat
            var boxFront: CGRect?
            var boxTopH: CGFloat = 0
            if boxSource {
                let boxW = round(W * 0.46), boxH = round(W * 0.10)
                boxTopH = round(boxH * 0.45)
                let front = CGRect(x: round((W - boxW) / 2), y: H - bottom - boxH, width: boxW, height: boxH)
                boxFront = front
                base = front
                emitter = CGPoint(x: front.midX, y: front.minY - round(boxTopH / 2))
                emitterW = round(boxW * 0.34)
            } else {
                emitter = CGPoint(x: W / 2, y: H - 1)
                emitterW = round(W * 0.2)
            }
            let d = round(min(W * 0.58, H * 0.28))
            let sourceTop = boxFront.map { $0.minY - boxTopH } ?? (H - bottom - 6)
            let wheelGap = max(30, round(H * 0.05))
            let wheelY = sourceTop - wheelGap - d
            wheel.frame = CGRect(x: round((W - d) / 2), y: wheelY, width: d, height: d)
            let room = wheelY - max(14, round(H * 0.025)) - top
            let bezelH = round(min(bezelW * 1.14, room))
            bezel.frame = CGRect(x: sideMargin, y: top + round((room - bezelH) * 0.4), width: bezelW, height: bezelH)
            border = 4
            holoGeometry = HoloGeometry(emitter: emitter, emitterWidth: emitterW, boxFront: boxFront,
                                        boxTopHeight: boxTopH, wheelFrame: wheel.frame, bezelFrame: bezel.frame,
                                        screenFrame: .zero)
        } else {
            let bezelH = round(min(bezelW * 1.14, available * 0.53))
            bezel.frame = CGRect(x: sideMargin, y: top, width: bezelW, height: bezelH)
            border = 5
        }

        let radius: CGFloat = holoStyle ? 6 : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [body, shine, shade] {
            layer.frame = base
            layer.cornerRadius = radius
            layer.masksToBounds = radius > 0
        }
        CATransaction.commit()
        bezel.layer.shadowPath = UIBezierPath(roundedRect: bezel.bounds, cornerRadius: bezel.layer.cornerRadius).cgPath

        screen.frame = bezel.bounds.insetBy(dx: border, dy: border)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glare.frame = screen.frame
        CATransaction.commit()
        let barH = max(20, round(screen.bounds.height * 0.064))
        statusBar.frame = CGRect(x: 0, y: 0, width: screen.bounds.width, height: barH)
        content.frame = CGRect(x: 0, y: barH, width: screen.bounds.width, height: screen.bounds.height - barH)
        if !animating {
            stack.last?.frame = content.bounds
        }

        if !holoStyle {
            let wheelTop = bezel.frame.maxY
            let wheelAreaH = H - bottom - wheelTop
            let d = round(min(W * 0.70, wheelAreaH * 0.86))
            wheel.frame = CGRect(x: (W - d) / 2, y: wheelTop + (wheelAreaH - d) / 2, width: d, height: d)
        }
        if var g = holoGeometry {
            g.screenFrame = screen.frame
            holo.layout(bounds: view.bounds, g)
        }
    }

    // MARK: Navigation

    func push(_ s: ScreenView, animated: Bool = true) {
        guard !animating else { return }
        s.host = self
        let old = stack.last
        stack.append(s)
        s.frame = content.bounds
        content.addSubview(s)
        s.willAppear()
        s.layoutIfNeeded()
        statusBar.title = s.title

        guard animated, let previous = old else {
            old?.removeFromSuperview()
            old?.didDisappear()
            return
        }
        let w = content.bounds.width
        s.transform = CGAffineTransform(translationX: w, y: 0)
        animating = true
        UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut, animations: {
            s.transform = .identity
            previous.transform = CGAffineTransform(translationX: -w, y: 0)
        }, completion: { _ in
            previous.removeFromSuperview()
            previous.transform = .identity
            previous.didDisappear()
            self.animating = false
            self.runPendingPop()
        })
    }

    /// Während einer Animation gedrückte MENU-Tasten (werden danach nachgeholt).
    private var pendingPops = 0

    func pop() {
        if animating {
            // Nicht verschlucken: merken, solange es noch etwas zum Zurückgehen gibt.
            if stack.count - 1 > pendingPops { pendingPops += 1 }
            return
        }
        guard stack.count > 1 else { return }
        let old = stack.removeLast()
        guard let s = stack.last else { return }
        s.transform = .identity
        s.frame = content.bounds
        content.insertSubview(s, belowSubview: old)
        s.willAppear()
        s.layoutIfNeeded()
        statusBar.title = s.title

        let w = content.bounds.width
        s.transform = CGAffineTransform(translationX: -w, y: 0)
        animating = true
        UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut, animations: {
            s.transform = .identity
            old.transform = CGAffineTransform(translationX: w, y: 0)
        }, completion: { _ in
            old.removeFromSuperview()
            old.didDisappear()
            self.animating = false
            self.runPendingPop()
        })
    }

    private func runPendingPop() {
        guard pendingPops > 0 else { return }
        pendingPops -= 1
        pop()
    }

    func showNowPlaying() {
        if stack.last is NowPlayingScreen { return }
        push(NowPlayingScreen(volume: volume))
    }

    @objc private func swipedBack() {
        Feedback.press()
        back()
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === swipeBack { return stack.last?.allowsSwipeBack ?? true }
        return true
    }

    /// MENU / Zurück-Pfeil / Wischen: erst darf der Bildschirm reagieren (z. B. Cover zurückdrehen), sonst eine Ebene zurück.
    func back() {
        if !animating, let top = stack.last, top.menuPressed() { return }
        pop()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        ArtworkCache.clear()
    }

    // MARK: Ereignisse

    func libraryAccessChanged() {
        slideshow.resetPool()
        if stack.count == 1 { stack.first?.willAppear() }
        slideshow.nowPlayingChanged()
    }

    @objc private func nowPlayingChanged() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.nowPlayingChanged() }
            return
        }
        statusBar.updatePlaybackState()
        slideshow.nowPlayingChanged()
        if let np = stack.last as? NowPlayingScreen {
            np.refreshItem()
        } else if stack.count == 1 {
            stack.first?.willAppear()
        }
    }

    @objc private func playbackStateChanged() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.playbackStateChanged() }
            return
        }
        statusBar.updatePlaybackState()
    }

    @objc private func appWillResignActive() {
        motion.stop()
    }

    @objc private func appBecameActive() {
        updateMotion()
        holo.updateAnimations()
        statusBar.updatePlaybackState()
        if let np = stack.last as? NowPlayingScreen {
            np.refreshItem()
        } else if stack.count == 1 {
            stack.first?.willAppear()
        }
    }
}
