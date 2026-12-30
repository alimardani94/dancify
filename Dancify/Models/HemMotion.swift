import SceneKit
import simd

/// Follow the legs with the original skin, then let the bottom of a skirt lag behind.
/// The ring runs once per dancer. Only the skin weights are computed per vertex, at load time.
struct HemRing {
    static let count = 12
    let drop: Float
    private var previous: [V3] = []
    private var offsets: [V3] = []
    private var velocity: [V3] = []

    init(drop: Float) {
        self.drop = drop
    }

    private static func limit(_ v: V3, _ bound: Float) -> V3 {
        let d = length(v)
        return d > bound ? v * (bound / d) : v
    }

    /// Push a sample out of the two tapered legs. Dissipate the inward part of
    /// its velocity on contact so the spring doesn't bounce through the leg.
    static func contact(_ point: V3, velocity: inout V3, pose: SolvedPose, radius: Float) -> V3 {
        var p = point
        for (a, b, c) in [(Joint.legL, Joint.shinL, Joint.footL), (.legR, .shinR, .footR)] {
            for (from, to, start, end) in [(pose[a], pose[b], radius, radius * 0.62),
                                            (pose[b], pose[c], radius * 0.62, radius * 0.40)] {
                let axis = to - from
                let t = min(1, max(0, dot(p - from, axis) / max(length_squared(axis), 1e-6)))
                let d = p - (from + axis * t), size = length(d)
                let clearance = start + (end - start) * t
                if size < clearance, size > 1e-5 {
                    let normal = d / size
                    p += normal * (clearance - size)
                    velocity -= normal * min(0, dot(velocity, normal))
                }
            }
        }
        if p.y < 0.008 { p.y = 0.008; velocity.y = max(0, velocity.y) }
        return p
    }

    mutating func step(_ pose: SolvedPose, travel: V3, dt: Float, samples target: [V3]) -> [V3] {
        let turn = pose.rotation[Joint.hips.rawValue]
        let down = turn.act(V3(0, -1, 0))
        precondition(target.count == Self.count)
        let radial = (0..<Self.count).map { i in
            let a = Float(i) * (2 * .pi / Float(Self.count))
            return turn.act(V3(sin(a), 0, cos(a)))
        }
        let legRadius = min(0.11, distance(pose[.legL], pose[.legR]) * 0.55)
        let slack = min(0.085, drop * 0.19)
        // Inverted fabric folds out around the hips. Limit the travel to the free portion of the hem.
        let gravity = V3(0, -1, 0)
        let folded = smooth(down.y)
        let bias = radial.map { n in
            (gravity - down * dot(gravity, down)) * (slack * 0.42)
                + gravity * (slack * 0.48 * folded)
                + n * (slack * 0.55 * smooth((down.y + 0.55) / 1.55))
        }
        defer { previous = target }
        guard dt > 0, dt <= 0.12, !previous.isEmpty, length(travel) < 0.45, distance(previous[0], target[0]) < 0.60 else {
            velocity = radial.map { _ in .zero }
            offsets = bias
            for i in radial.indices {
                let clear = Self.contact(target[i] + bias[i], velocity: &velocity[i], pose: pose, radius: legRadius)
                offsets[i] = Self.limit(clear - target[i], slack)
            }
            return offsets
        }
        let steps = Int(ceil(dt * 120)), h = dt / Float(steps)
        let speed = zip(target, previous).map { Self.limit(($0 - $1 + travel) / dt, 4) }
        for _ in 0..<steps {
            let old = offsets
            for i in radial.indices {
                let n = radial[i]
                let near = (old[(i + 1) % Self.count] + old[(i + Self.count - 1) % Self.count]) * 0.5
                // Neighbour coupling resists stretching. Air drag and turn speed give the hem its sweep.
                let relative = speed[i] - down * dot(speed[i], down)
                let flare = n * min(0.85 * slack, length_squared(relative) * 0.009)
                let pull = (bias[i] + flare - old[i]) * 390 + (near - old[i]) * 180
                velocity[i] += (pull - relative * 8 - velocity[i] * 18) * h
                let delta = old[i] + velocity[i] * h
                // At rest keep the edge clear of the skin. In a high kick the
                // thigh itself determines the contact normal, not the pelvis.
                let clear = Self.contact(target[i] + delta, velocity: &velocity[i], pose: pose, radius: legRadius)
                offsets[i] = Self.limit(clear - target[i], slack)
            }
        }
        return offsets
    }
}

@MainActor
struct HemMotion {
    private struct Panel {
        let bone: SCNNode
        let sector: Int
    }
    private var panels: [Panel] = []
    private var ring: HemRing
    /// A sample of the original weighted hem, before adding any cloth displacement.
    private struct Influence {
        let bone: SCNNode
        let point: V3
        let weight: Float
    }
    private var samples: [[Influence]] = []

    /// A separate garment may share a mesh and material with the rest of the dancer.
    /// Look for a connected surface bridging both legs in front and behind, clear of the shoes.
    private static func garment(_ shape: MeshShape, centre: V3) -> [Int] {
        let piece = MeshShape.pieces([shape])
        var bands: [Int32: [Int]] = [:]
        var excluded = Set<Int32>()
        for (i, p) in shape.points.enumerated() {
            if p.y < 0.045 || p.y > centre.y + 0.62 { excluded.insert(piece[i]) }
            if p.y < centre.y - 0.015 { bands[piece[i], default: []].append(i) }
        }
        return bands.flatMap { key, band -> [Int] in
            guard !excluded.contains(key), band.count >= 24 else { return [] }
            var front = false, back = false, left = false, right = false
            for i in band {
                let q = shape.points[i] - centre
                guard q.y < -0.095, abs(q.x) < 0.6 else { continue }
                if abs(q.x) < 0.055 {
                    if q.z > 0.055 { front = true }
                    if q.z < -0.055 { back = true }
                }
                if q.x > 0.135 { left = true }
                if q.x < -0.135 { right = true }
            }
            return front && back && left && right ? band : []
        }
    }

    init?(node: SCNNode, centre: V3, root: SCNNode) {
        guard let skin = node.skinner, let geometry = node.geometry ?? skin.baseGeometry, let first = skin.bones.first,
              let inverse = skin.boneInverseBindTransforms, inverse.count == skin.bones.count, let bind = inverse.first,
              skin.bones.count < 220 else { return nil }
        let matrix = root.simdConvertTransform(matrix_identity_float4x4, from: first)
            * simd_float4x4(bind.scnMatrix4Value) * simd_float4x4(skin.baseGeometryBindTransform)
        guard let shape = MeshShape(geometry, place: matrix),
              shape.points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }),
              shape.points.contains(where: { $0.y < centre.y - 0.095 && abs($0.x - centre.x) < 0.055 && $0.z - centre.z > 0.055 })
        else { return nil }
        let ids = Self.garment(shape, centre: centre)
        guard let bottom = ids.map({ shape.points[$0].y }).min() else { return nil }
        let drop = centre.y - bottom
        let rim = ids.map { shape.points[$0] - centre }.filter { $0.y < -drop * 0.8 }
        guard !rim.isEmpty else { return nil }
        let radius = rim.reduce(Float(0)) { $0 + length(SIMD2($1.x, $1.z)) } / Float(rim.count)
        ring = HemRing(drop: drop)
        guard var influences = SkinWeights(skin, count: shape.points.count) else { return nil }
        let edge = ids.filter { shape.points[$0].y < centre.y - drop * 0.80 }
        let original = skin.bones
        for sector in 0..<HemRing.count {
            let a = Float(sector) * (2 * .pi / Float(HemRing.count))
            let ideal = centre + V3(radius * sin(a), -drop, radius * cos(a))
            guard let i = edge.min(by: { distance_squared(shape.points[$0], ideal) < distance_squared(shape.points[$1], ideal) }) else { return nil }
            var sample: [Influence] = []
            for k in 0..<4 where influences.weights[i][k] > 0 {
                let b = Int(influences.indices[i][k])
                guard b < original.count else { return nil }
                let bone = original[b]
                sample.append(Influence(bone: bone, point: bone.simdConvertPosition(shape.points[i], from: root),
                                        weight: influences.weights[i][k]))
            }
            guard !sample.isEmpty else { return nil }
            samples.append(sample)
        }
        var bones = skin.bones, binds = inverse
        var lookup: [Int: UInt16] = [:]
        var free = [Float](repeating: 0, count: shape.points.count)
        for i in ids { free[i] = smooth(((centre.y - shape.points[i].y) / drop - 0.18) / 0.82) }
        // Copy a bone's inverse bind verbatim. A child at the origin then gives precisely
        // the original deformation, plus a small translation from the panel simulation.
        func proxy(_ original: Int, _ sector: Int) -> UInt16 {
            let key = original * HemRing.count + sector
            if let cached = lookup[key] { return cached }
            let id = UInt16(bones.count), bone = SCNNode()
            lookup[key] = id
            bone.name = "hem-\(sector)"
            panels.append(Panel(bone: bone, sector: sector))
            bones.append(bone)
            binds.append(inverse[original])
            return id
        }
        for i in ids where free[i] > 0 {
            let q = shape.points[i] - centre
            let sector = (atan2(q.x, q.z) / (2 * .pi) + 1) * Float(HemRing.count)
            let lo = Int(sector), part = sector - Float(lo)
            let amounts = [1 - free[i], free[i] * (1 - part), free[i] * part]
            // Split the largest weights first. Even with all four slots occupied,
            // every original influence keeps exactly its share of the vertex.
            let order = (0..<4).filter { influences.weights[i][$0] > 0 }.sorted { influences.weights[i][$0] > influences.weights[i][$1] }
            var out = SIMD4<UInt16>.zero, value = SIMD4<Float>.zero, slot = 0
            for (rank, k) in order.enumerated() {
                let id = Int(influences.indices[i][k])
                guard id < skin.bones.count else { continue }
                let space = 4 - slot - (order.count - rank - 1)
                let choices = amounts.indices.filter { amounts[$0] > 0 }.sorted { amounts[$0] > amounts[$1] }.prefix(space)
                let total = choices.reduce(Float(0)) { $0 + amounts[$1] }
                for c in choices {
                    out[slot] = c == 0 ? UInt16(id) : proxy(id, (lo + c - 1) % HemRing.count)
                    value[slot] = influences.weights[i][k] * amounts[c] / total
                    slot += 1
                }
            }
            influences.indices[i] = out
            influences.weights[i] = value
        }
        guard !panels.isEmpty, bones.count <= 255 else { return nil }
        for (key, id) in lookup { bones[key / HemRing.count].addChildNode(bones[Int(id)]) }
        LooseParts.replaceSkin(node, geometry, skin, bones, binds, influences.weights, influences.indices)
    }

    mutating func update(_ solved: SolvedPose, root: SCNNode, travel: V3, dt: Float) {
        let rim = samples.map { sample in
            sample.reduce(V3.zero) { $0 + root.simdConvertPosition($1.point, from: $1.bone) * $1.weight }
        }
        let offsets = ring.step(solved, travel: travel, dt: dt, samples: rim)
        for panel in panels {
            guard let parent = panel.bone.parent else { continue }
            panel.bone.simdPosition = parent.simdConvertVector(offsets[panel.sector], from: root)
        }
    }
}
