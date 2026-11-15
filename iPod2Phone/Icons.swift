import UIKit

/// Vektor-Icons (iOS 12 hat noch keine SF Symbols).
enum Icons {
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
        let triW = r.width * 0.48
        let p = play(in: CGRect(x: r.minX, y: r.minY, width: triW, height: r.height))
        p.append(pause(in: CGRect(x: r.minX + r.width * 0.58, y: r.minY,
                                  width: r.width * 0.42, height: r.height)))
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

    static func chevron(in r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        return p
    }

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

    static let chevronImage = image(size: CGSize(width: 9, height: 15), stroke: 2.2, chevron)
}
