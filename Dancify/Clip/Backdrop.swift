import AppKit
import simd

/// What is behind the dancer in a clip. Drawn the same way for the preview and for the finished file.
enum Backdrop: String, CaseIterable, Identifiable, Sendable {
    case synthwave, spotlight, sunset, clear
    var id: Self { self }
    var title: String {
        switch self {
        case .synthwave: "Synthwave"
        case .spotlight: "Mirror Ball"
        case .sunset: "Sunset"
        case .clear: "Transparent"
        }
    }

    /// `floor` is how high the dancer's feet are. The origin is at the bottom left.
    func draw(in c: CGContext, size: CGSize, floor: CGFloat, party: PartyBeat) {
        let w = size.width, h = size.height, (a, b) = party.colours, kick = CGFloat(min(1, party.kick)), beat = CGFloat(party.beat)
        func rgb(_ v: V3, _ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(v.x), green: CGFloat(v.y), blue: CGFloat(v.z), alpha: alpha) }
        func fill(_ colours: [(CGColor, CGFloat)], from: CGPoint, to: CGPoint) {
            guard let g = Self.gradient(colours) else { return }
            c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        func glow(_ colour: V3, _ alpha: CGFloat, at p: CGPoint, radius: CGFloat) {
            guard let g = Self.gradient([(rgb(colour, alpha), 0), (rgb(colour, alpha * 0.35), 0.45), (rgb(colour, 0), 1)]) else { return }
            c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: radius, options: [])
        }
        switch self {
        case .clear: break
        case .sunset:
            fill([(rgb(V3(1, 0.42, 0.45)), 0), (rgb(V3(1, 0.80, 0.40)), 1)], from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: h))
            let r = w * (0.36 + 0.012 * kick)
            c.setFillColor(CGColor(gray: 1, alpha: 0.24))
            c.fillEllipse(in: CGRect(x: w / 2 - r, y: floor + 0.42 * w - r, width: 2 * r, height: 2 * r))
        case .synthwave:
            let horizon = floor + 0.10 * w, reach = max(0.40 * w, horizon)
            fill([(rgb(V3(0.36, 0.06, 0.42)), 0), (rgb(V3(0.10, 0.03, 0.24)), 0.5), (rgb(V3(0.03, 0.01, 0.10)), 1)], from: CGPoint(x: 0, y: horizon), to: CGPoint(x: 0, y: h))
            glow(V3(1, 0.25, 0.60), 0.35 + 0.25 * kick, at: CGPoint(x: w / 2, y: horizon + 0.3 * w), radius: 0.75 * w)
            // The sun, sliced into stripes towards the horizon.
            let r = w * 0.33, middle = CGPoint(x: w / 2, y: horizon + 0.32 * w)
            c.saveGState()
            var stripes: [CGRect] = [CGRect(x: 0, y: middle.y, width: w, height: r)]
            for i in 0..<7 {
                let step = 2 * r / 14, y = middle.y - CGFloat(i + 1) * step, thick = step * (0.92 - 0.10 * CGFloat(i))
                stripes.append(CGRect(x: 0, y: y + step - thick, width: w, height: thick + 0.5))
            }
            c.clip(to: stripes)
            c.addEllipse(in: CGRect(x: middle.x - r, y: middle.y - r, width: 2 * r, height: 2 * r))
            c.clip()
            fill([(rgb(V3(1, 0.18, 0.55)), 0), (rgb(V3(1, 0.78, 0.25)), 1)], from: CGPoint(x: 0, y: middle.y - r), to: CGPoint(x: 0, y: middle.y + r))
            c.restoreGState()
            // The floor is a grid that rolls towards the viewer, one line a beat.
            c.saveGState()
            c.clip(to: CGRect(x: 0, y: 0, width: w, height: horizon))
            fill([(rgb(V3(0.05, 0.01, 0.14)), 0), (rgb(V3(0.20, 0.04, 0.32)), 1)], from: .zero, to: CGPoint(x: 0, y: horizon))
            c.setStrokeColor(rgb(b, 0.55 + 0.45 * kick))
            c.setLineWidth(w / 420)
            for i in -14...14 {
                c.move(to: CGPoint(x: w / 2 + CGFloat(i) * w * 0.030, y: horizon))
                c.addLine(to: CGPoint(x: w / 2 + CGFloat(i) * w * 0.030 * 9, y: horizon - reach))
            }
            let roll = beat - beat.rounded(.down)
            for i in 0..<14 {
                let depth = CGFloat(i) + 1 - roll, y = horizon - reach / (1 + depth * 1.1)
                c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: w, y: y))
            }
            c.strokePath()
            c.restoreGState()
            glow(a, 0.35 + 0.35 * kick, at: CGPoint(x: w / 2, y: horizon), radius: 0.5 * w)
        case .spotlight:
            fill([(rgb(V3(0.05, 0.05, 0.12)), 0), (rgb(V3(0.10, 0.08, 0.22)), 0.3), (rgb(V3(0.02, 0.02, 0.06)), 1)], from: .zero, to: CGPoint(x: 0, y: h))
            glow(a, 0.30 + 0.3 * kick, at: CGPoint(x: 0.08 * w, y: 0.62 * h), radius: 0.7 * w)
            glow(b, 0.30 + 0.3 * kick, at: CGPoint(x: 0.92 * w, y: 0.62 * h), radius: 0.7 * w)
            // Two beams sweep across each other.
            for (i, colour) in [a, b].enumerated() {
                let side: CGFloat = i == 0 ? -1 : 1, foot = w / 2 + side * 0.24 * w * sin(beat * .pi / 4), top = CGPoint(x: w / 2 + side * 0.36 * w, y: h * 1.02)
                c.saveGState()
                c.move(to: top)
                c.addLine(to: CGPoint(x: foot - 0.20 * w, y: 0)); c.addLine(to: CGPoint(x: foot + 0.20 * w, y: 0))
                c.closePath(); c.clip()
                fill([(rgb(mix(colour, V3(1, 1, 1), t: 0.35), 0.42), 0), (rgb(colour, 0.05), 1)], from: top, to: CGPoint(x: foot, y: 0))
                c.restoreGState()
            }
            // Specks off a mirror ball, drifting round the room.
            for i in 0..<46 {
                let x = Self.scatter(i, 1), y = Self.scatter(i, 2), across = (x + beat * 0.012).truncatingRemainder(dividingBy: 1)
                let r = w * (0.006 + 0.008 * Self.scatter(i, 3)), shine = 0.25 + 0.45 * pow(max(0, sin(beat * .pi / 2 + 6 * x)), 2)
                c.setFillColor(rgb(mix(i % 2 == 0 ? a : b, V3(1, 1, 1), t: 0.6), shine))
                c.fillEllipse(in: CGRect(x: across * w * 1.04 - r, y: floor + 0.06 * w + y * (h - floor), width: 2.4 * r, height: 1.7 * r))
            }
            c.saveGState()
            c.translateBy(x: w / 2, y: floor); c.scaleBy(x: 1, y: 0.16)
            glow(mix(a, V3(1, 1, 1), t: 0.4), 0.55, at: .zero, radius: 0.48 * w)
            c.restoreGState()
        }
    }

    private static func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))
    }
    /// 0…1, always the same for the same speck.
    private static func scatter(_ i: Int, _ salt: Int) -> CGFloat {
        let v = sin(Double(i * 127 + salt * 311)) * 43758.5453
        return CGFloat(v - v.rounded(.down))
    }
}
