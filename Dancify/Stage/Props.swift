import AppKit
import SceneKit

/// Draws the things dancers use: each is built the first time it is needed.
@MainActor
final class PropBox {
    private let root: SCNNode
    private var nodes: [Prop.Kind: SCNNode] = [:]

    init(in root: SCNNode) { self.root = root }

    func place(_ prop: Prop?, solved s: SolvedPose, size: Float, facing: Float) {
        for (kind, node) in nodes where kind != prop?.kind && !node.isHidden { node.isHidden = true }
        guard let prop, prop.amount > 0.02 else {
            if let prop { nodes[prop.kind]?.isHidden = true }
            return
        }
        let node = nodes[prop.kind] ?? make(prop.kind)
        node.isHidden = false
        let turn = Quat.turn(yaw: facing)
        func palm(_ hand: Joint, _ along: Float) -> V3 { s[hand] + s.rotation[hand.rawValue].act(V3(0, -along, 0.02)) }
        switch prop.kind {
        case .phone:
            // The screen always faces its owner.
            let at = palm(.handR, 0.085) + V3(0, 0.035, 0), eyes = s[.head] + V3(0, 0.12, 0)
            node.simdPosition = at
            node.simdLook(at: at * 2 - eyes)
            node.simdScale = V3(repeating: size * prop.amount)
        case .mug:
            let at = palm(.handR, 0.075), mouth = s[.head] + turn.act(V3(0, 0.02, 0.10))
            node.simdPosition = at + V3(0, 0.02, 0)
            node.simdOrientation = turn * .turn(pitch: -48 * smooth((0.30 - simd_distance(at, mouth)) / 0.16))
            node.simdScale = V3(repeating: 1.25 * size * prop.amount)
        case .balls:
            node.simdScale = V3(repeating: 1)
            let hands = [palm(.handL, 0.08) + V3(0, 0.05, 0), palm(.handR, 0.08) + V3(0, 0.05, 0)]
            for (i, ball) in node.childNodes.enumerated() {
                // Every ball leaves a hand on each third throw, and lands in the other one.
                let since = prop.clock / Pastime.throwTime - Float(i), round = (since / 3).rounded(.down), u = min((since - 3 * round) / Pastime.throwFlight, 1)
                let from = abs(i + 3 * Int(round)) % 2
                ball.simdPosition = simd_mix(hands[from], hands[1 - from], V3(repeating: u)) + V3(0, 4 * u * (1 - u) * 0.46 * size, 0)
                ball.simdScale = V3(repeating: size * prop.amount)
            }
        case .heart:
            node.simdPosition = turn.act(prop.at * size)
            node.simdScale = V3(repeating: size * prop.amount * (1 + 0.08 * sin(prop.at.z * 30)))
        }
    }

    private func make(_ kind: Prop.Kind) -> SCNNode {
        let node = SCNNode()
        func add(_ shape: SCNGeometry, _ finish: Finish, at: V3 = .zero, turned: Quat = .identity) {
            shape.materials = [CharacterRig.material(finish)]
            let n = SCNNode(geometry: shape)
            n.simdPosition = at
            n.simdOrientation = turned
            node.addChildNode(n)
        }
        switch kind {
        case .phone:
            add(SCNBox(width: 0.078, height: 0.150, length: 0.012, chamferRadius: 0.006), Finish(0x23252B, roughness: 0.35))
            add(SCNBox(width: 0.026, height: 0.026, length: 0.004, chamferRadius: 0.002), Finish(0x0E0F12, roughness: 0.2), at: V3(0.020, 0.052, -0.008))
            add(SCNPlane(width: 0.070, height: 0.140), Finish(0xBFE3FF, roughness: 0.4, glow: 0.8), at: V3(0, 0, 0.0065))
        case .mug:
            add(SCNTube(innerRadius: 0.031, outerRadius: 0.037, height: 0.085), Finish(0xE8543F, roughness: 0.35))
            add(SCNCylinder(radius: 0.033, height: 0.062), Finish(0x4A2A18, roughness: 0.3), at: V3(0, -0.008, 0))
            add(SCNTorus(ringRadius: 0.024, pipeRadius: 0.006), Finish(0xE8543F, roughness: 0.35), at: V3(-0.050, 0, 0), turned: .turn(pitch: 90))
        case .balls:
            for color in [0xE8543F, 0xF4B52E, 0x2E8FE8] as [UInt32] { add(SCNSphere(radius: 0.040), Finish(color, roughness: 0.4)) }
        case .heart:
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 0, y: -9))
            path.curve(to: NSPoint(x: 0, y: 5), controlPoint1: NSPoint(x: -17, y: 3), controlPoint2: NSPoint(x: -7, y: 14))
            path.curve(to: NSPoint(x: 0, y: -9), controlPoint1: NSPoint(x: 7, y: 14), controlPoint2: NSPoint(x: 17, y: 3))
            path.flatness = 0.1
            let shape = SCNShape(path: path, extrusionDepth: 4)
            shape.chamferRadius = 1.4
            shape.materials = [CharacterRig.material(Finish(0xF2345B, roughness: 0.35, glow: 0.35))]
            let n = SCNNode(geometry: shape)
            n.simdScale = V3(repeating: 0.0085)
            node.addChildNode(n)
        }
        root.addChildNode(node)
        nodes[kind] = node
        return node
    }
}

/// White gauze round whatever was hurt in a hard throw.
@MainActor
final class Bandage {
    private let root: SCNNode
    private var nodes: [Injury.Part: SCNNode] = [:]

    init(in root: SCNNode) { self.root = root }

    func place(_ injury: Injury?, on body: Skeleton, brow: Brow, solved s: SolvedPose) {
        for (part, node) in nodes where part != injury?.part && !node.isHidden { node.isHidden = true }
        guard let injury else { return }
        let node = nodes[injury.part] ?? make(injury.part)
        node.isHidden = false
        let isLeft = injury.side > 0
        switch injury.part {
        case .head:
            let turn = s.rotation[Joint.head.rawValue]
            node.simdPosition = s[.head] + turn.act(V3(0, brow.height, (brow.front - brow.back) / 2))
            node.simdOrientation = turn * .turn(pitch: -3, roll: injury.side * 4)
            node.simdScale = V3(brow.halfWidth, body.headSize, (brow.front + brow.back) / 2)
        case .arm:
            wrap(node, from: s[isLeft ? .foreL : .foreR], to: s[isLeft ? .handL : .handR], turn: s.rotation[(isLeft ? Joint.foreL : .foreR).rawValue], thickness: 0.050 * body.limbSize)
        case .leg:
            wrap(node, from: s[isLeft ? .shinL : .shinR], to: s[isLeft ? .footL : .footR], turn: s.rotation[(isLeft ? Joint.shinL : .shinR).rawValue], thickness: 0.068 * body.limbSize)
        }
    }

    private func wrap(_ node: SCNNode, from a: V3, to b: V3, turn: Quat, thickness: Float) {
        node.simdPosition = simd_mix(a, b, V3(repeating: 0.5))
        node.simdOrientation = turn
        node.simdScale = V3(thickness, distance(a, b), thickness)
    }

    /// Bands side by side rather than one smooth tube, so it reads as gauze.
    private func make(_ part: Injury.Part) -> SCNNode {
        let node = SCNNode(), gauze = CharacterRig.material(Finish(0xF6F1E6, roughness: 0.95)), seam = CharacterRig.material(Finish(0xD9D0BE, roughness: 0.95))
        func band(_ shape: SCNGeometry, _ material: SCNMaterial, y: Float) {
            shape.materials = [material]
            let n = SCNNode(geometry: shape)
            n.simdPosition = V3(0, y, 0)
            node.addChildNode(n)
        }
        if part == .head {
            for i in 0..<3 { band(SCNTube(innerRadius: 0.94, outerRadius: 1.075 - CGFloat(i % 2) * 0.015, height: 0.019), i == 1 ? seam : gauze, y: Float(i - 1) * 0.017) }
        } else {
            for i in 0..<5 { band(SCNCylinder(radius: 1 - CGFloat(i % 2) * 0.05, height: 0.125), i % 2 == 0 ? gauze : seam, y: Float(i - 2) * 0.118) }
        }
        root.addChildNode(node)
        nodes[part] = node
        return node
    }
}

/// Hats for special days. They sit on top of whatever hair, ears or helmet there is.
@MainActor
final class HatBox {
    private let root: SCNNode
    private var nodes: [Hat: SCNNode] = [:]

    init(in root: SCNNode) { self.root = root }

    func place(_ hat: Hat?, on body: Skeleton, brow: Brow, solved s: SolvedPose) {
        for (kind, node) in nodes where kind != hat && !node.isHidden { node.isHidden = true }
        guard let hat else { return }
        let node = nodes[hat] ?? make(hat), turn = s.rotation[Joint.head.rawValue]
        node.isHidden = false
        // Far enough down for a round head to fill the brim.
        node.simdPosition = s[.head] + turn.act(V3(0.012 * body.headSize, brow.top - (hat == .santa ? 0.045 : 0.022) * body.headSize, -0.005))
        node.simdOrientation = turn * .turn(pitch: -6, roll: -9)
        node.simdScale = V3(repeating: body.headSize)
    }

    private func make(_ hat: Hat) -> SCNNode {
        let node = SCNNode()
        func add(_ shape: SCNGeometry, _ colour: UInt32, at: V3, turned: Quat = .identity) {
            shape.materials = [CharacterRig.material(Finish(colour, roughness: 0.85))]
            let n = SCNNode(geometry: shape)
            n.simdPosition = at
            n.simdOrientation = turned
            node.addChildNode(n)
        }
        switch hat {
        case .santa:
            add(SCNTorus(ringRadius: 0.098, pipeRadius: 0.026), 0xFAF7F0, at: V3(0, 0.012, 0))
            add(SCNCone(topRadius: 0.052, bottomRadius: 0.102, height: 0.110), 0xD42A34, at: V3(0, 0.065, 0))
            // The tip flops over to the side.
            add(SCNSphere(radius: 0.052), 0xD42A34, at: V3(0, 0.120, 0))
            add(SCNCone(topRadius: 0.016, bottomRadius: 0.051, height: 0.130), 0xD42A34, at: V3(-0.060, 0.128, 0), turned: .turn(roll: 100))
            add(SCNSphere(radius: 0.030), 0xFAF7F0, at: V3(-0.132, 0.112, 0))
        case .party:
            add(SCNCone(topRadius: 0.004, bottomRadius: 0.074, height: 0.190), 0x7C3AED, at: V3(0, 0.095, 0))
            for (y, r, colour) in [(0.045, 0.058, 0xFFC93C), (0.100, 0.037, 0xFF5C8A)] as [(Float, CGFloat, UInt32)] {
                add(SCNTorus(ringRadius: r, pipeRadius: 0.007), colour, at: V3(0, y, 0))
            }
            add(SCNSphere(radius: 0.022), 0xFFC93C, at: V3(0, 0.195, 0))
        }
        root.addChildNode(node)
        nodes[hat] = node
        return node
    }
}
