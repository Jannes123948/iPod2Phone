import UIKit

/// Vektor-Icons (iOS 12 hat noch keine SF Symbols).
enum Icons {
    // MARK: Gefüllte Formen

    static func play(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.close()
        return p
    }

    static func pause(in r: CGRect) -> UIBezierPath {
        let w = r.width * 0.36
        let p = UIBezierPath(rect: CGRect(x: r.minX, y: r.minY, width: w, height: r.height))
        p.append(UIBezierPath(rect: CGRect(x: r.maxX - w, y: r.minY, width: w, height: r.height)))
        return p
    }

    static func next(in r: CGRect) -> UIBezierPath {
        let bar = r.width * 0.12
        let triW = (r.width - bar) / 2
        let p = play(in: CGRect(x: r.minX, y: r.minY, width: triW, height: r.height))
        p.append(play(in: CGRect(x: r.minX + triW, y: r.minY, width: triW, height: r.height)))
        p.append(UIBezierPath(rect: CGRect(x: r.maxX - bar, y: r.minY, width: bar, height: r.height)))
        return p
    }

    static func previous(in r: CGRect) -> UIBezierPath {
        let p = next(in: r)
        p.apply(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * r.midX, ty: 0))
        return p
    }

    static func playPause(in r: CGRect) -> UIBezierPath {
        let p = play(in: CGRect(x: r.minX, y: r.minY, width: r.width * 0.48, height: r.height))
        p.append(pause(in: CGRect(x: r.minX + r.width * 0.58, y: r.minY, width: r.width * 0.42, height: r.height)))
        return p
    }

    static func speaker(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        let bodyW = r.width * 0.32
        let coneX = r.minX + r.width * 0.68
        p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.32))
        p.addLine(to: CGPoint(x: r.minX + bodyW, y: r.minY + r.height * 0.32))
        p.addLine(to: CGPoint(x: coneX, y: r.minY))
        p.addLine(to: CGPoint(x: coneX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + bodyW, y: r.minY + r.height * 0.68))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.68))
        p.close()
        return p
    }

    static func speakerLoud(in r: CGRect) -> UIBezierPath {
        let p = speaker(in: CGRect(x: r.minX, y: r.minY, width: r.width * 0.7, height: r.height))
        let c = CGPoint(x: r.minX + r.width * 0.48, y: r.midY)
        for (i, radius) in [r.width * 0.3, r.width * 0.5].enumerated() {
            let arc = UIBezierPath(arcCenter: c, radius: radius, startAngle: -.pi / 4, endAngle: .pi / 4, clockwise: true)
            let stroked = arc.cgPath.copy(strokingWithWidth: r.width * (i == 0 ? 0.09 : 0.08),
                                          lineCap: .round, lineJoin: .round, miterLimit: 1)
            p.append(UIBezierPath(cgPath: stroked))
        }
        return p
    }

    /// Doppel-Achtelnote als Platzhalter für fehlende Cover.
    static func note(in r: CGRect) -> UIBezierPath {
        let w = r.width, h = r.height
        let headW = w * 0.40, headH = h * 0.27
        let stem = w * 0.09
        let p = UIBezierPath(ovalIn: CGRect(x: r.minX, y: r.maxY - headH, width: headW, height: headH))
        p.append(UIBezierPath(ovalIn: CGRect(x: r.maxX - headW, y: r.maxY - headH - h * 0.1, width: headW, height: headH)))
        p.append(UIBezierPath(rect: CGRect(x: r.minX + headW - stem, y: r.minY + h * 0.17, width: stem, height: h * 0.7)))
        p.append(UIBezierPath(rect: CGRect(x: r.maxX - stem, y: r.minY, width: stem, height: h * 0.77)))
        let beam = UIBezierPath()
        beam.move(to: CGPoint(x: r.minX + headW - stem, y: r.minY + h * 0.17))
        beam.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        beam.addLine(to: CGPoint(x: r.maxX, y: r.minY + h * 0.15))
        beam.addLine(to: CGPoint(x: r.minX + headW - stem, y: r.minY + h * 0.32))
        beam.close()
        p.append(beam)
        return p
    }

    static func coverFlow(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath(rect: CGRect(x: r.minX + r.width * 0.28, y: r.minY, width: r.width * 0.44, height: r.height))
        p.append(UIBezierPath(rect: CGRect(x: r.minX, y: r.minY + r.height * 0.15, width: r.width * 0.2, height: r.height * 0.7)))
        p.append(UIBezierPath(rect: CGRect(x: r.maxX - r.width * 0.2, y: r.minY + r.height * 0.15, width: r.width * 0.2, height: r.height * 0.7)))
        return p
    }

    static func checkmark(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }

    // MARK: Linien-Icons (werden gestrichelt gezeichnet)

    static func chevron(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        return p
    }

    static func backChevron(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        return p
    }

    static func cloud(in r: CGRect) -> UIBezierPath {
        let w = r.width, h = r.height, b = r.maxY
        let p = UIBezierPath()
        p.move(to: CGPoint(x: r.minX + w * 0.24, y: b))
        p.addArc(withCenter: CGPoint(x: r.minX + w * 0.24, y: b - h * 0.28), radius: h * 0.28,
                 startAngle: .pi / 2, endAngle: .pi * 1.5, clockwise: true)
        p.addArc(withCenter: CGPoint(x: r.minX + w * 0.50, y: b - h * 0.48), radius: h * 0.42,
                 startAngle: .pi * 1.12, endAngle: .pi * 1.92, clockwise: true)
        p.addArc(withCenter: CGPoint(x: r.maxX - w * 0.22, y: b - h * 0.28), radius: h * 0.28,
                 startAngle: .pi * 1.5, endAngle: .pi * 2.5, clockwise: true)
        p.close()
        return p
    }

    static func database(in r: CGRect) -> UIBezierPath {
        let eh = r.height * 0.28
        let p = UIBezierPath(ovalIn: CGRect(x: r.minX, y: r.minY, width: r.width, height: eh))
        p.move(to: CGPoint(x: r.minX, y: r.minY + eh / 2))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - eh / 2))
        p.move(to: CGPoint(x: r.maxX, y: r.minY + eh / 2))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - eh / 2))
        for cy in [r.midY, r.maxY - eh / 2] {
            let arc = UIBezierPath(arcCenter: .zero, radius: 1, startAngle: 0, endAngle: .pi, clockwise: true)
            arc.apply(CGAffineTransform(scaleX: r.width / 2, y: eh / 2))
            arc.apply(CGAffineTransform(translationX: r.midX, y: cy))
            p.append(arc)
        }
        return p
    }

    static func sliders(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        let knobs: [CGFloat] = [0.3, 0.7, 0.45]
        for (i, k) in knobs.enumerated() {
            let y = r.minY + r.height * (0.15 + CGFloat(i) * 0.35)
            let kx = r.minX + r.width * k
            let kr = r.height * 0.11
            p.move(to: CGPoint(x: r.minX, y: y))
            p.addLine(to: CGPoint(x: kx - kr, y: y))
            p.move(to: CGPoint(x: kx + kr, y: y))
            p.addLine(to: CGPoint(x: r.maxX, y: y))
            p.append(UIBezierPath(ovalIn: CGRect(x: kx - kr, y: y - kr, width: 2 * kr, height: 2 * kr)))
        }
        return p
    }

    static func palette(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath(ovalIn: r)
        let d = r.width * 0.12
        for (x, y) in [(0.3, 0.32), (0.55, 0.22), (0.72, 0.42), (0.3, 0.6)] as [(CGFloat, CGFloat)] {
            p.append(UIBezierPath(ovalIn: CGRect(x: r.minX + r.width * x - d / 2, y: r.minY + r.height * y - d / 2, width: d, height: d)))
        }
        return p
    }

    static func reset(in r: CGRect) -> UIBezierPath {
        let c = CGPoint(x: r.midX, y: r.midY)
        let rad = r.width / 2
        let p = UIBezierPath(arcCenter: c, radius: rad, startAngle: -.pi * 0.65, endAngle: .pi * 1.0, clockwise: true)
        let start = CGPoint(x: c.x + rad * cos(-.pi * 0.65), y: c.y + rad * sin(-.pi * 0.65))
        p.move(to: CGPoint(x: start.x - rad * 0.55, y: start.y - rad * 0.05))
        p.addLine(to: start)
        p.addLine(to: CGPoint(x: start.x + rad * 0.05, y: start.y + rad * 0.55))
        return p
    }

    static func trash(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.2))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.2))
        p.move(to: CGPoint(x: r.minX + r.width * 0.35, y: r.minY + r.height * 0.2))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.38, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.35, y: r.minY + r.height * 0.2))
        p.move(to: CGPoint(x: r.minX + r.width * 0.12, y: r.minY + r.height * 0.2))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.2, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.2, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.12, y: r.minY + r.height * 0.2))
        return p
    }

    static func info(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath(ovalIn: r)
        p.move(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.45))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.75))
        p.move(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.27))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.29))
        return p
    }

    static func device(in r: CGRect) -> UIBezierPath {
        let body = CGRect(x: r.minX + r.width * 0.18, y: r.minY, width: r.width * 0.64, height: r.height)
        let p = UIBezierPath(roundedRect: body, cornerRadius: r.width * 0.1)
        p.append(UIBezierPath(rect: CGRect(x: body.minX + body.width * 0.18, y: body.minY + body.height * 0.1,
                                           width: body.width * 0.64, height: body.height * 0.32)))
        let wr = body.width * 0.26
        p.append(UIBezierPath(ovalIn: CGRect(x: body.midX - wr, y: body.maxY - body.height * 0.1 - 2 * wr, width: 2 * wr, height: 2 * wr)))
        return p
    }

    static func wheel(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath(ovalIn: r)
        p.append(UIBezierPath(ovalIn: r.insetBy(dx: r.width * 0.32, dy: r.height * 0.32)))
        return p
    }

    static func drop(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY),
                   controlPoint1: CGPoint(x: r.minX - r.width * 0.15, y: r.midY),
                   controlPoint2: CGPoint(x: r.minX, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY),
                   controlPoint1: CGPoint(x: r.maxX, y: r.maxY),
                   controlPoint2: CGPoint(x: r.maxX + r.width * 0.15, y: r.midY))
        return p
    }

    static func screen(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath(roundedRect: CGRect(x: r.minX, y: r.minY + r.height * 0.1, width: r.width, height: r.height * 0.65), cornerRadius: 2)
        p.move(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.75))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.move(to: CGPoint(x: r.minX + r.width * 0.28, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.28, y: r.maxY))
        return p
    }

    /// Gefülltes Schloss (Statusleiste bei Tastensperre).
    static func lock(in r: CGRect) -> UIBezierPath {
        let body = CGRect(x: r.minX, y: r.minY + r.height * 0.45, width: r.width, height: r.height * 0.55)
        let p = UIBezierPath(roundedRect: body, cornerRadius: r.width * 0.12)
        let sw = r.width * 0.16
        let arcR = r.width * 0.3
        let arcCenter = CGPoint(x: r.midX, y: r.minY + arcR + sw / 2)
        let shackle = UIBezierPath(arcCenter: arcCenter, radius: arcR, startAngle: .pi, endAngle: 0, clockwise: true)
        shackle.addLine(to: CGPoint(x: r.midX + arcR, y: body.minY))
        shackle.move(to: CGPoint(x: r.midX - arcR, y: arcCenter.y))
        shackle.addLine(to: CGPoint(x: r.midX - arcR, y: body.minY))
        let stroked = shackle.cgPath.copy(strokingWithWidth: sw, lineCap: .butt, lineJoin: .round, miterLimit: 1)
        p.append(UIBezierPath(cgPath: stroked))
        return p
    }

    static func plus(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath(ovalIn: r)
        p.move(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.25))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY - r.height * 0.25))
        p.move(to: CGPoint(x: r.minX + r.width * 0.25, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.25, y: r.midY))
        return p
    }

    /// Wiedergabeliste: drei Zeilen mit Punkten.
    static func list(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        for i in 0..<3 {
            let y = r.minY + r.height * (0.2 + CGFloat(i) * 0.3)
            let d = r.width * 0.12
            p.append(UIBezierPath(ovalIn: CGRect(x: r.minX, y: y - d / 2, width: d, height: d)))
            p.move(to: CGPoint(x: r.minX + r.width * 0.3, y: y))
            p.addLine(to: CGPoint(x: r.maxX, y: y))
        }
        return p
    }

    static func battery(in r: CGRect) -> UIBezierPath {
        let body = CGRect(x: r.minX, y: r.minY + r.height * 0.25, width: r.width * 0.86, height: r.height * 0.5)
        let p = UIBezierPath(roundedRect: body, cornerRadius: r.height * 0.08)
        p.move(to: CGPoint(x: r.maxX, y: r.midY - r.height * 0.1))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY + r.height * 0.1))
        p.move(to: CGPoint(x: body.minX + body.width * 0.2, y: body.midY))
        p.addLine(to: CGPoint(x: body.minX + body.width * 0.55, y: body.midY))
        return p
    }

    static func clock(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath(ovalIn: r)
        p.move(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.22))
        p.addLine(to: CGPoint(x: r.midX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.72, y: r.minY + r.height * 0.64))
        return p
    }

    /// Sonne hinter Wolke (Wetter).
    static func weather(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        let sc = CGPoint(x: r.minX + r.width * 0.36, y: r.minY + r.height * 0.34)
        let sr = r.width * 0.17
        p.append(UIBezierPath(arcCenter: sc, radius: sr, startAngle: .pi * 0.75, endAngle: .pi * 2.1, clockwise: true))
        for i in 0..<5 {
            let a = CGFloat.pi * (0.75 + CGFloat(i) * 0.3) + .pi * 0.2
            p.move(to: CGPoint(x: sc.x + cos(a) * sr * 1.45, y: sc.y + sin(a) * sr * 1.45))
            p.addLine(to: CGPoint(x: sc.x + cos(a) * sr * 1.9, y: sc.y + sin(a) * sr * 1.9))
        }
        let base = r.minY + r.height * 0.86
        p.move(to: CGPoint(x: r.minX + r.width * 0.24, y: base))
        p.addArc(withCenter: CGPoint(x: r.minX + r.width * 0.26, y: base - r.height * 0.13), radius: r.height * 0.13,
                 startAngle: .pi / 2, endAngle: .pi * 1.4, clockwise: true)
        p.addArc(withCenter: CGPoint(x: r.minX + r.width * 0.52, y: base - r.height * 0.24), radius: r.height * 0.22,
                 startAngle: .pi * 1.05, endAngle: .pi * 1.9, clockwise: true)
        p.addArc(withCenter: CGPoint(x: r.minX + r.width * 0.78, y: base - r.height * 0.12), radius: r.height * 0.12,
                 startAngle: .pi * 1.4, endAngle: .pi / 2, clockwise: true)
        p.close()
        return p
    }

    static func stopwatch(in r: CGRect) -> UIBezierPath {
        let face = CGRect(x: r.minX + r.width * 0.06, y: r.minY + r.height * 0.16,
                          width: r.width * 0.88, height: r.height * 0.84)
        let p = UIBezierPath(ovalIn: face)
        p.move(to: CGPoint(x: r.midX - r.width * 0.12, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX + r.width * 0.12, y: r.minY))
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: face.minY))
        p.move(to: CGPoint(x: face.midX, y: face.midY))
        p.addLine(to: CGPoint(x: face.midX + face.width * 0.2, y: face.midY - face.height * 0.22))
        return p
    }

    static func game(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        let bw = r.width * 0.28, bh = r.height * 0.16
        for i in 0..<3 {
            p.append(UIBezierPath(rect: CGRect(x: r.minX + CGFloat(i) * (bw + r.width * 0.08), y: r.minY, width: bw, height: bh)))
        }
        let br = r.width * 0.09
        p.append(UIBezierPath(ovalIn: CGRect(x: r.midX + r.width * 0.05, y: r.midY - br, width: 2 * br, height: 2 * br)))
        p.move(to: CGPoint(x: r.minX + r.width * 0.25, y: r.maxY - r.height * 0.06))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.25, y: r.maxY - r.height * 0.06))
        return p
    }

    static func star(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        let c = CGPoint(x: r.midX, y: r.midY + r.height * 0.04)
        let outer = r.width * 0.5, inner = r.width * 0.21
        for i in 0..<10 {
            let rad = i % 2 == 0 ? outer : inner
            let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
            let pt = CGPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.close()
        return p
    }

    static func globe(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath(ovalIn: r)
        p.append(UIBezierPath(ovalIn: r.insetBy(dx: r.width * 0.28, dy: 0)))
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        return p
    }

    static func book(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.15))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        for side: CGFloat in [-1, 1] {
            let outerX = r.midX + side * r.width * 0.5
            p.move(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.15))
            p.addLine(to: CGPoint(x: outerX, y: r.minY))
            p.addLine(to: CGPoint(x: outerX, y: r.maxY - r.height * 0.15))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        }
        return p
    }

    static func podcast(in r: CGRect) -> UIBezierPath {
        let c = CGPoint(x: r.midX, y: r.minY + r.height * 0.42)
        let dot = r.width * 0.1
        let p = UIBezierPath(ovalIn: CGRect(x: c.x - dot, y: c.y - dot, width: 2 * dot, height: 2 * dot))
        for rad in [r.width * 0.28, r.width * 0.46] {
            p.append(UIBezierPath(arcCenter: c, radius: rad, startAngle: .pi * 0.8, endAngle: .pi * 0.2, clockwise: true))
        }
        p.move(to: CGPoint(x: c.x, y: c.y + dot))
        p.addLine(to: CGPoint(x: c.x, y: r.maxY))
        return p
    }

    /// Radio: Gerät mit Lautsprecher, Skala und Antenne.
    static func radio(in r: CGRect) -> UIBezierPath {
        let body = CGRect(x: r.minX, y: r.minY + r.height * 0.32, width: r.width, height: r.height * 0.62)
        let p = UIBezierPath(roundedRect: body, cornerRadius: r.width * 0.1)
        p.move(to: CGPoint(x: r.minX + r.width * 0.18, y: body.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.12, y: r.minY + r.height * 0.04))
        let sr = body.height * 0.26
        let sc = CGPoint(x: body.minX + body.width * 0.32, y: body.midY)
        p.append(UIBezierPath(ovalIn: CGRect(x: sc.x - sr, y: sc.y - sr, width: 2 * sr, height: 2 * sr)))
        let lx = body.minX + body.width * 0.62, lw = body.width * 0.24
        for f in [0.36, 0.52, 0.68] as [CGFloat] {
            p.move(to: CGPoint(x: lx, y: body.minY + body.height * f))
            p.addLine(to: CGPoint(x: lx + lw, y: body.minY + body.height * f))
        }
        return p
    }

    /// Zahnrad (Einstellungen).
    static func gear(in r: CGRect) -> UIBezierPath {
        let c = CGPoint(x: r.midX, y: r.midY)
        let outer = r.width * 0.5, inner = r.width * 0.36
        let p = UIBezierPath()
        let teeth = 8
        for i in 0..<(teeth * 2) {
            let a0 = CGFloat(i) * .pi / CGFloat(teeth) - .pi / 2
            let a1 = a0 + .pi / CGFloat(teeth)
            let rad = i % 2 == 0 ? outer : inner
            let pt0 = CGPoint(x: c.x + cos(a0 + 0.08) * rad, y: c.y + sin(a0 + 0.08) * rad)
            let pt1 = CGPoint(x: c.x + cos(a1 - 0.08) * rad, y: c.y + sin(a1 - 0.08) * rad)
            if i == 0 { p.move(to: pt0) } else { p.addLine(to: pt0) }
            p.addLine(to: pt1)
        }
        p.close()
        let hole = r.width * 0.15
        p.append(UIBezierPath(ovalIn: CGRect(x: c.x - hole, y: c.y - hole, width: 2 * hole, height: 2 * hole)))
        return p
    }

    static func sun(in r: CGRect) -> UIBezierPath {
        let c = CGPoint(x: r.midX, y: r.midY)
        let core = r.width * 0.2
        let p = UIBezierPath(ovalIn: CGRect(x: c.x - core, y: c.y - core, width: 2 * core, height: 2 * core))
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4
            p.move(to: CGPoint(x: c.x + cos(a) * r.width * 0.34, y: c.y + sin(a) * r.width * 0.34))
            p.addLine(to: CGPoint(x: c.x + cos(a) * r.width * 0.5, y: c.y + sin(a) * r.width * 0.5))
        }
        return p
    }

    static func shuffle(in r: CGRect) -> UIBezierPath {
        let w = r.width, h = r.height
        let p = UIBezierPath()
        let y1 = r.minY + h * 0.22, y2 = r.maxY - h * 0.22
        p.move(to: CGPoint(x: r.minX, y: y1))
        p.addCurve(to: CGPoint(x: r.maxX - w * 0.05, y: y2),
                   controlPoint1: CGPoint(x: r.minX + w * 0.5, y: y1), controlPoint2: CGPoint(x: r.minX + w * 0.45, y: y2))
        p.move(to: CGPoint(x: r.minX, y: y2))
        p.addCurve(to: CGPoint(x: r.maxX - w * 0.05, y: y1),
                   controlPoint1: CGPoint(x: r.minX + w * 0.5, y: y2), controlPoint2: CGPoint(x: r.minX + w * 0.45, y: y1))
        for y in [y1, y2] {
            p.move(to: CGPoint(x: r.maxX - w * 0.25, y: y - h * 0.2))
            p.addLine(to: CGPoint(x: r.maxX, y: y))
            p.addLine(to: CGPoint(x: r.maxX - w * 0.25, y: y + h * 0.2))
        }
        return p
    }

    static func repeatIcon(in r: CGRect) -> UIBezierPath {
        let w = r.width, h = r.height
        let box = CGRect(x: r.minX, y: r.minY + h * 0.18, width: w, height: h * 0.64)
        let p = UIBezierPath(roundedRect: box, cornerRadius: box.height * 0.35)
        let ax = r.minX + w * 0.62
        p.move(to: CGPoint(x: ax - w * 0.14, y: box.minY - h * 0.16))
        p.addLine(to: CGPoint(x: ax, y: box.minY))
        p.addLine(to: CGPoint(x: ax - w * 0.14, y: box.minY + h * 0.16))
        return p
    }

    /// Aufnahme: Punkt im Ring (gefüllt).
    static func record(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath(ovalIn: r)
        p.append(UIBezierPath(ovalIn: r.insetBy(dx: r.width * 0.1, dy: r.height * 0.1)).reversing())
        p.append(UIBezierPath(ovalIn: r.insetBy(dx: r.width * 0.24, dy: r.height * 0.24)))
        return p
    }

    /// Sendemast mit Wellen (Kurzwelle, Amateurfunk).
    static func antenna(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        let c = CGPoint(x: r.midX, y: r.minY + r.height * 0.36)
        p.move(to: c)
        p.addLine(to: CGPoint(x: r.midX - r.width * 0.2, y: r.maxY))
        p.move(to: c)
        p.addLine(to: CGPoint(x: r.midX + r.width * 0.2, y: r.maxY))
        for f in [0.24, 0.46] as [CGFloat] {
            let rad = r.width * f
            for a in [0, CGFloat.pi] {
                p.move(to: CGPoint(x: c.x + rad * cos(a - .pi / 4), y: c.y + rad * sin(a - .pi / 4)))
                p.addArc(withCenter: c, radius: rad, startAngle: a - .pi / 4, endAngle: a + .pi / 4, clockwise: true)
            }
        }
        return p
    }

    // MARK: Rendering

    /// Rendert einen Pfad als Template-Bild (Farbe kommt über tintColor).
    static func image(size: CGSize, stroke lineWidth: CGFloat? = nil,
                      _ build: (CGRect) -> UIBezierPath) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { _ in
            UIColor.black.setFill()
            UIColor.black.setStroke()
            if let lw = lineWidth {
                let path = build(CGRect(origin: .zero, size: size).insetBy(dx: lw, dy: lw))
                path.lineWidth = lw
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.stroke()
            } else {
                build(CGRect(origin: .zero, size: size)).fill()
            }
        }
        return img.withRenderingMode(.alwaysTemplate)
    }

    static func textImage(_ text: String, size: CGSize, font: UIFont) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { _ in
            let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
            let s = (text as NSString).size(withAttributes: attr)
            (text as NSString).draw(at: CGPoint(x: (size.width - s.width) / 2, y: (size.height - s.height) / 2), withAttributes: attr)
        }
        return img.withRenderingMode(.alwaysTemplate)
    }

    static let chevronImage = image(size: CGSize(width: 9, height: 15), stroke: 2.2, chevron)
    static let backImage = image(size: CGSize(width: 12, height: 20), stroke: 2.4, backChevron)
    static let noteImage = image(size: CGSize(width: 24, height: 24), note)
    static let noteLarge = image(size: CGSize(width: 80, height: 80), note)
    static let shuffleSmall = image(size: CGSize(width: 22, height: 18), stroke: 1.6, shuffle)
    static let cloudImage = image(size: CGSize(width: 22, height: 15), stroke: 1.5, cloud)
    static let checkImage = image(size: CGSize(width: 16, height: 13), stroke: 2.2, checkmark)
    static let speakerSmall = image(size: CGSize(width: 14, height: 14), speakerLoud)
    static let coverFlowImage = image(size: CGSize(width: 26, height: 18), coverFlow)
    static let shuffleImage = image(size: CGSize(width: 24, height: 20), stroke: 2, shuffle)
    static let repeatImage = image(size: CGSize(width: 24, height: 20), stroke: 2, repeatIcon)
    static let recordImage = image(size: CGSize(width: 22, height: 22), record)
    static let slidersImage = image(size: CGSize(width: 22, height: 22), stroke: 1.8, sliders)
    static let quoteImage = textImage("\u{201D}", size: CGSize(width: 24, height: 24), font: UIFont.systemFont(ofSize: 34, weight: .heavy))

    /// Wiederholen "Eins": Wiederholen-Symbol mit einer 1 darin (wie beim iPod).
    static let repeatOneImage: UIImage = {
        let size = CGSize(width: 24, height: 20)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.black.setStroke()
            let path = Icons.repeatIcon(in: CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2))
            path.lineWidth = 2
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
            let attr: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 9, weight: .heavy),
                                                       .foregroundColor: UIColor.black]
            let one = "1" as NSString
            let s = one.size(withAttributes: attr)
            one.draw(at: CGPoint(x: (size.width - s.width) / 2, y: (size.height - s.height) / 2), withAttributes: attr)
        }.withRenderingMode(.alwaysTemplate)
    }()

    static let sortImage: UIImage = {
        let size = CGSize(width: 24, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let font = UIFont.systemFont(ofSize: 10, weight: .heavy)
            let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
            ("A" as NSString).draw(at: CGPoint(x: 2, y: 0), withAttributes: attr)
            ("Z" as NSString).draw(at: CGPoint(x: 2, y: 11), withAttributes: attr)
            UIColor.black.setStroke()
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 17, y: 2))
            p.addLine(to: CGPoint(x: 17, y: 21))
            p.move(to: CGPoint(x: 13, y: 17))
            p.addLine(to: CGPoint(x: 17, y: 21.5))
            p.addLine(to: CGPoint(x: 21, y: 17))
            p.lineWidth = 2
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            p.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }()

    static func settingsIcon(_ build: (CGRect) -> UIBezierPath) -> UIImage {
        return image(size: CGSize(width: 22, height: 22), stroke: 1.6, build)
    }
}
