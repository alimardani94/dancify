import AppKit
import SceneKit

/// Where the music is, as far as the lights care.
struct PartyBeat: Sendable, Equatable {
    var beat: Double
    /// 1 on a kick drum, then fading.
    var kick: Float

    /// Two colours that belong together, gliding to the next pair every four beats.
    var colours: (V3, V3) {
        let bar = max(0, beat / 4), i = Int(bar), t = smooth(Float(bar - Double(i)) * 4 - 3), all = Self.pairs
        let a = all[i % all.count], b = all[(i + 1) % all.count]
        return (mix(a.0, b.0, t: t), mix(a.1, b.1, t: t))
    }
    private static let pairs: [(V3, V3)] = [
        (V3(1.00, 0.16, 0.62), V3(0.10, 0.75, 1.00)), (V3(0.55, 0.25, 1.00), V3(1.00, 0.55, 0.12)),
        (V3(0.20, 0.60, 1.00), V3(1.00, 0.30, 0.34)), (V3(1.00, 0.72, 0.15), V3(0.35, 0.30, 1.00)),
    ]
}

/// A coloured light from either side and a glow on the floor, all pumping with the kick drum.
@MainActor
final class PartyLights {
    private let lights: [SCNLight], pool = SCNNode()
    var hidesPool = false

    init(in root: SCNNode) {
        lights = [V3(-3.2, 1.8, 0.9), V3(3.2, 1.8, 0.9)].map { from in
            let light = SCNLight(), node = SCNNode()
            light.type = .directional
            node.light = light
            node.simdPosition = from
            node.simdLook(at: V3(0, 0.95, 0))
            root.addChildNode(node)
            return light
        }
        let plane = SCNPlane(width: 2.1, height: 1.5), m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = Self.glow
        m.writesToDepthBuffer = false
        plane.materials = [m]
        pool.geometry = plane
        pool.simdOrientation = .turn(pitch: -90)
        pool.castsShadow = false
        pool.renderingOrder = -2
        pool.isHidden = true
        root.addChildNode(pool)
    }

    /// nil turns them off. `share` is how much of the glow is left, up in the air.
    func update(_ party: PartyBeat?, at floor: V3, share: Float) {
        pool.isHidden = party == nil || hidesPool
        guard let party else { return lights.forEach { $0.intensity = 0 } }
        let (a, b) = party.colours, pump = 0.55 + 0.75 * min(1, party.kick)
        for (light, colour) in zip(lights, [a, b]) {
            // A little white in it is kinder to a face.
            light.color = Self.colour(mix(colour, V3(1, 1, 1), t: 0.25))
            light.intensity = CGFloat(1500 * pump)
        }
        pool.simdPosition = floor + V3(0, 0.0005, 0)
        pool.simdScale = V3(repeating: 0.85 + 0.2 * party.kick)
        pool.opacity = CGFloat(min(1, 0.6 * pump) * (0.3 + 0.7 * share))
        pool.geometry?.firstMaterial?.multiply.contents = Self.colour(mix(a, b, t: 0.5 + 0.5 * Float(sin(party.beat * .pi / 4))))
    }

    static func colour(_ c: V3) -> NSColor { NSColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1) }

    private static let glow = NSImage(size: NSSize(width: 256, height: 256), flipped: false) { rect in
        NSGradient(colorsAndLocations: (NSColor(white: 1, alpha: 0.95), 0), (NSColor(white: 1, alpha: 0.42), 0.4), (NSColor(white: 1, alpha: 0), 1))?
            .draw(fromCenter: NSPoint(x: rect.midX, y: rect.midY), radius: 0, toCenter: NSPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2, options: [])
        return true
    }
}

/// A burst of paper that flutters down around the dancer. It follows the clock it is given, so it
/// looks the same on the desktop and in a clip.
@MainActor
final class Confetti {
    private struct Piece { let node: SCNNode, speed: V3, axis: V3, turns: Float, sway: Float, delay: Float }

    static let length: Float = 3.2
    private let root = SCNNode()
    private var pieces: [Piece] = []
    private var time: Float = 0

    init(in scene: SCNNode) {
        root.isHidden = true
        scene.addChildNode(root)
        let shapes = [0xFF3D8B, 0x2BC4FF, 0xFFC52E, 0x7C5CFF, 0x35E0A1, 0xFF7A3D].map { (hex: UInt32) -> SCNGeometry in
            let paper = SCNPlane(width: 0.034, height: 0.022)
            paper.materials = [CharacterRig.material(Finish(hex, roughness: 0.5, glow: 0.35))]
            paper.firstMaterial?.isDoubleSided = true
            return paper
        }
        for i in 0..<90 {
            let node = SCNNode(geometry: shapes[i % shapes.count])
            node.castsShadow = false
            root.addChildNode(node)
            let angle = Float.random(in: 0...(2 * .pi)), out = Float.random(in: 0.2...2.2)
            pieces.append(Piece(node: node, speed: V3(cos(angle) * out, .random(in: 2.0...3.7), sin(angle) * out * 0.6), axis: normalize(V3(.random(in: -1...1), .random(in: -1...1), 0.3)),
                                turns: .random(in: 2...7), sway: .random(in: 0...6), delay: .random(in: 0...0.12)))
        }
    }

    func launch() { time = 0; root.isHidden = false; place() }

    /// Whether there is still paper in the air.
    func update(_ dt: Float) -> Bool {
        time += dt
        guard time < Self.length else { root.isHidden = true; return false }
        place()
        return true
    }

    private func place() {
        for p in pieces {
            let t = max(0, time - p.delay), drag: Float = 2.4, slowed = (1 - exp(-drag * t)) / drag, falling: Float = 0.62
            // Shot up, then sinking at the steady pace of paper.
            var at = V3(0, 0.75, 0.15) + p.speed * slowed - V3(0, falling * (t - slowed), 0)
            at.x += 0.05 * sin(t * 4 + p.sway) * min(1, t)
            let floor = at.y < 0.01
            at.y = max(at.y, 0.01)
            p.node.simdPosition = at
            if !floor { p.node.simdOrientation = Quat(angle: t * p.turns + p.sway, axis: p.axis) }
            p.node.simdScale = V3(repeating: smooth(t / 0.08) * smooth((Self.length - time) / 0.6))
        }
    }
}
