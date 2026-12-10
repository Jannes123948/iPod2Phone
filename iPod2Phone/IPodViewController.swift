import UIKit
import MediaPlayer

/// Das komplette Gerät: Gehäuse, Bildschirm mit Navigations-Stack und Click Wheel (bzw. beim nano: Touchscreen
/// mit Home-Taste).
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
    /// Stil "Holo": iPod als durchsichtiges 2D-Hologramm (Umriss, Leuchten, Raster).
    private let holo = HoloStage()
    /// Stil "iPod nano": Glas-Vorderseite (weiß/schwarz) im farbigen Alu-Rahmen + Home-Taste.
    private let nanoFront = CALayer()
    private let homeButton = NanoHomeButton()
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
        view.layer.addSublayer(nanoFront)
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
        view.addSubview(homeButton)
        homeButton.onPress = { [weak self] in
            Feedback.press()
            self?.goHome()
        }
        homeButton.onHold = { [weak self] in
            Feedback.press()
            self?.toggleLock()
        }
        holo.install(in: view, bezel: bezel, parts: [wheel, homeButton])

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
        nc.addObserver(self, selector: #selector(radioChanged), name: .radioChanged, object: nil)

        push(makeRoot(), animated: false)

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
                self.showToast(self.lockHint)
                return
            }
            Feedback.press()
            // Läuft Radio, steuern ⏯/⏭/⏮ das Radio (⏭/⏮ = nächster/vorheriger Sender).
            let radio = RadioPlayer.shared
            switch button {
            case .menu: self.back()
            case .center: self.stack.last?.centerPressed()
            case .playPause:
                if radio.isActive { radio.togglePlay() } else { Player.shared.togglePlay() }
            case .next:
                if radio.isActive { radio.step(1) } else { Player.shared.next() }
            case .previous:
                if radio.isActive { radio.step(-1) } else { Player.shared.previous() }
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
            if RadioPlayer.shared.isActive, button == .next || button == .previous { return }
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

    private var lockHint: String {
        return Settings.deviceModel == .nano ? L("Gesperrt – Home-Taste halten zum Entsperren")
                                             : L("Gesperrt – MENU halten zum Entsperren")
    }

    func toggleLock() {
        locked.toggle()
        content.isUserInteractionEnabled = !locked
        swipeBack.isEnabled = !locked
        statusBar.locked = locked
        showToast(locked ? lockHint : L("Entsperrt"))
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
        push(makeRoot(), animated: false)
        path.forEach { push($0, animated: false) }
        applyTheme()
    }

    /// Startbildschirm: Hauptmenü (classic/Holo) bzw. Symbole (nano).
    private func makeRoot() -> ScreenView {
        if Settings.deviceModel == .nano { return NanoHomeScreen() }
        return Menus.main(slideshow: slideshow)
    }

    /// Gehäuse, Rad, Bildschirm und Systemfarbe neu anwenden (sofort sichtbar).
    func applyTheme() {
        // Wechsel zwischen nano und classic: anderer Startbildschirm → Navigation neu aufbauen.
        let nano = Settings.deviceModel == .nano
        let holoStyle = Settings.deviceStyle == .holo
        if let root = stack.first, (root is NanoHomeScreen) != nano {
            DispatchQueue.main.async { [weak self] in
                self?.rebuild(path: [Menus.settings(), Menus.appearance()])
            }
        }
        let theme = Theme.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.colors = theme.bodyColors.map { $0.cgColor }
        body.locations = theme.bodyLocations
        CATransaction.commit()
        if holoStyle {
            // Hologramm: Bildschirmrahmen leuchtet in der Holo-Farbe, Gehäuse zeichnet `HoloStage`.
            let c = Settings.holoBeam.color
            view.backgroundColor = Settings.holoBackground.color
            bezel.backgroundColor = c.withAlphaComponent(0.18)
            bezel.layer.borderColor = c.withAlphaComponent(0.8).cgColor
            bezel.layer.borderWidth = 1
            bezel.layer.shadowColor = c.cgColor
            bezel.layer.shadowOpacity = 0.6
            bezel.layer.shadowRadius = 10
            bezel.layer.shadowOffset = .zero
            homeButton.setHologram(c)
        } else if nano {
            // Schwarzer Rand ums Display in der Glasfront (weiß bei hellen, schwarz bei dunklen Farben).
            view.backgroundColor = theme.bodyColors.last
            bezel.backgroundColor = UIColor(white: 0.02, alpha: 1)
            bezel.layer.borderWidth = 0
            bezel.layer.shadowOpacity = 0
            let front = Settings.deviceColor.isDark ? UIColor(white: 0.06, alpha: 1) : UIColor(white: 0.97, alpha: 1)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            nanoFront.backgroundColor = front.cgColor
            nanoFront.borderColor = UIColor(white: Settings.deviceColor.isDark ? 1 : 0, alpha: 0.08).cgColor
            nanoFront.borderWidth = 1
            CATransaction.commit()
            homeButton.setColors(front: front)
        } else {
            view.backgroundColor = theme.bodyColors.last
            bezel.backgroundColor = theme.bezel
            bezel.layer.borderWidth = 0
            bezel.layer.shadowOpacity = 0
        }
        nanoFront.isHidden = !nano || holoStyle
        homeButton.isHidden = !nano
        wheel.isHidden = nano
        // Holo: kein echtes Gehäuse, nur der leuchtende Umriss.
        body.isHidden = holoStyle
        wheel.hologram = holoStyle ? Settings.holoBeam.color : nil
        holo.apply(active: holoStyle)
        view.setNeedsLayout()
        wheel.theme = theme
        screen.backgroundColor = ScreenPalette.current.background
        statusBar.applyPalette()
        stack.forEach { $0.applyPalette() }
        updateMotion()
        updateLight()
        Settings.applyKeepScreenOn()   // auch nach "Einstellungen zurücksetzen"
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
        let holoStyle = Settings.deviceStyle == .holo
        let nano = Settings.deviceModel == .nano
        // Normal füllt das Gehäuse den ganzen Bildschirm. Holo: derselbe iPod (gleiche Aufteilung),
        // aber als freistehender Umriss mit Rand rundherum und Platz für den Lichtkegel unten.
        let device: CGRect
        let sideMargin: CGFloat
        let top: CGFloat
        let bottom: CGFloat
        if holoStyle {
            let m = round(W * 0.07)
            let caseTop = max(safe.top, 20) + 6
            // Mit Lichtstrahlen unten Platz für den Kegel, ohne darf der iPod größer sein.
            let caseBottom = H - max(safe.bottom, 10) - (Settings.holoBeams ? round(H * 0.08) : 6)
            device = CGRect(x: m, y: caseTop, width: W - 2 * m, height: caseBottom - caseTop)
            sideMargin = round(device.width * 0.055)
            top = device.minY + sideMargin
            bottom = H - device.maxY + sideMargin * 0.6
        } else {
            device = view.bounds
            sideMargin = round(W * 0.043)
            top = safe.top > 20 ? safe.top : 20
            bottom = max(safe.bottom, 10)
        }
        let available = H - top - bottom
        let bezelW = device.width - 2 * sideMargin
        let bezelH = round(min(bezelW * 1.14, available * 0.53))
        bezel.frame = CGRect(x: device.minX + sideMargin, y: top, width: bezelW, height: bezelH)
        var border: CGFloat = holoStyle ? 4 : 5
        let caseRadius = holoStyle ? round(device.width * (nano ? 0.12 : 0.1)) : 0
        bezel.layer.cornerRadius = 10

        // nano: großes Display, darunter die Home-Taste. Normal in einer Glasfront mit farbigem Alu-Rahmen außen,
        // bei Holo im leuchtenden Umriss.
        if nano {
            let rim = holoStyle ? 0 : max(4, round(W * 0.022))
            let front = device.insetBy(dx: rim, dy: rim)
            let homeD = round(device.width * 0.16)
            let bottomInset = holoStyle ? round(homeD * 0.35) : max(safe.bottom, 12) + round(H * 0.012)
            let homeY = device.maxY - bottomInset - homeD
            homeButton.frame = CGRect(x: round(device.midX - homeD / 2), y: homeY, width: homeD, height: homeD)
            let side = round(device.width * 0.075)
            let bezelTop = holoStyle ? device.minY + side : max(safe.top, 20) + round(H * 0.012)
            let bezelBottom = homeY - round(homeD * 0.35)
            bezel.frame = CGRect(x: device.minX + side, y: bezelTop, width: device.width - 2 * side,
                                 height: bezelBottom - bezelTop)
            bezel.layer.cornerRadius = 5
            border = 3
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            nanoFront.frame = front
            nanoFront.cornerRadius = round(W * 0.09)
            CATransaction.commit()
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [body, shine, shade] {
            layer.frame = device
            layer.cornerRadius = caseRadius
            layer.masksToBounds = caseRadius > 0
        }
        CATransaction.commit()
        bezel.layer.shadowPath = UIBezierPath(roundedRect: bezel.bounds, cornerRadius: bezel.layer.cornerRadius).cgPath

        screen.frame = bezel.bounds.insetBy(dx: border, dy: border)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glare.frame = screen.frame
        CATransaction.commit()
        // nano: hoher, schmaler Bildschirm → Statusleiste nach der Breite bemessen (sonst zu dick, Symbole zu groß).
        let barH = nano ? max(18, round(min(screen.bounds.width * 0.068, screen.bounds.height * 0.045)))
                        : max(20, round(screen.bounds.height * 0.064))
        statusBar.frame = CGRect(x: 0, y: 0, width: screen.bounds.width, height: barH)
        content.frame = CGRect(x: 0, y: barH, width: screen.bounds.width, height: screen.bounds.height - barH)
        if !animating {
            stack.last?.frame = content.bounds
        }

        let wheelTop = bezel.frame.maxY
        let wheelAreaH = H - bottom - wheelTop
        let d = round(min(device.width * 0.70, wheelAreaH * 0.86))
        wheel.frame = CGRect(x: round(device.midX - d / 2), y: round(wheelTop + (wheelAreaH - d) / 2), width: d, height: d)
        if holoStyle {
            holo.layout(bounds: view.bounds, device: device, radius: caseRadius, emitter: CGPoint(x: W / 2, y: H - 2))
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

    /// "Wird wiedergegeben": bei aktivem Radio der Radio-Bildschirm, sonst die Musik-Wiedergabe.
    func showNowPlaying() {
        if RadioPlayer.shared.isActive && !Player.shared.isPlaying {
            showRadio()
            return
        }
        if stack.last is NowPlayingScreen { return }
        push(NowPlayingScreen(volume: volume))
    }

    func showRadio() {
        if stack.last is RadioScreen { return }
        push(RadioScreen(volume: volume))
    }

    /// nano: Home-Taste = zurück zum Startbildschirm.
    func goHome() {
        if locked {
            showToast(lockHint)
            return
        }
        guard !animating, stack.count > 1 else { return }
        // Zwischenebenen ohne Animation entfernen, dann von der obersten zurückgleiten.
        while stack.count > 2 {
            let s = stack.remove(at: 1)
            s.removeFromSuperview()
            s.didDisappear()
        }
        pop()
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

    private var radioWasActive = false

    @objc private func radioChanged() {
        statusBar.updatePlaybackState()
        // Hauptmenü / nano-Startbildschirm: "Wird wiedergegeben" ein- oder ausblenden (nur wenn Radio an/aus geht,
        // nicht bei jedem neuen Titel aus dem Stream).
        let active = RadioPlayer.shared.isActive
        guard active != radioWasActive else { return }
        radioWasActive = active
        if stack.count == 1 { stack.first?.willAppear() }
    }

    @objc private func appWillResignActive() {
        motion.stop()
    }

    @objc private func appBecameActive() {
        Settings.applyKeepScreenOn()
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
