import SceneKit
import simd

/// Small-scale hem motion on top of the large fold around the waistband.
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
        // Local pivot and bind orientation let us remove the leg's motion without
        // changing its bone, even on imported skeletons expressed in centimetres.
        let localPivot: V3
        let restTurn: Quat
        let pivot: V3
        let outward: V3
        let bone: SCNNode
        let sector: Int
    }
    private var panels: [Panel] = []
    // Wraparound hems divide into angular sectors. A long open tabard
    // uses the same budget for rows running from the waist to the floor.
    private var stripNormal: V3?
    private var rowLength: Float = 0
    private var spin = ClothGravity.Spin()
    private var ring: HemRing
    private var folds = [ClothGravity.Fold](repeating: .init(), count: HemRing.count)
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

    init?(node: SCNNode, centre: V3, hips: V3, root: SCNNode) {
        guard let skin = node.skinner, let geometry = node.geometry ?? skin.baseGeometry, let first = skin.bones.first,
              let inverse = skin.boneInverseBindTransforms, inverse.count == skin.bones.count, let bind = inverse.first,
              skin.bones.count < 220 else { return nil }
        // A dedicated panel can hang only in front or only behind. A combined
        // mesh still needs the wraparound check to avoid lifting skin or trousers.
        let material = geometry.materials.count == 1 ? ModelRig.plainName(geometry.materials.first?.name ?? "") : ""
        if ["skin", "body", "legs", "pants", "trouser"].contains(where: material.contains) { return nil }
        let named = ["skirt", "dress", "gown"].contains(where: material.contains)
        let matrix = root.simdConvertTransform(matrix_identity_float4x4, from: first)
            * simd_float4x4(bind.scnMatrix4Value) * simd_float4x4(skin.baseGeometryBindTransform)
        guard let shape = MeshShape(geometry, place: matrix),
              shape.points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }),
              shape.points.contains(where: { $0.y < centre.y - 0.095 && abs($0.x - centre.x) < 0.055 && abs($0.z - centre.z) > 0.055 })
        else { return nil }
        let ids = named ? shape.points.indices.filter { shape.points[$0].y < centre.y - 0.015 } : Self.garment(shape, centre: centre)
        guard ids.count >= 24 else { return nil }
        let front = ids.allSatisfy { shape.points[$0].z > centre.z }
        let back = ids.allSatisfy { shape.points[$0].z < centre.z }
        let strip: Float = front ? 1 : (back ? -1 : 0)
        guard let bottom = ids.map({ shape.points[$0].y }).min() else { return nil }
        let drop = centre.y - bottom
        let rim = ids.map { shape.points[$0] - centre }.filter { $0.y < -drop * 0.8 }
        guard !rim.isEmpty else { return nil }
        let seam = ids.map { shape.points[$0] - centre }.filter { $0.y > -0.10 }
        guard !seam.isEmpty else { return nil }
        let width = seam.reduce(Float(0)) { $0 + (strip == 0 ? length(SIMD2($1.x, $1.z)) : abs($1.z)) } / Float(seam.count)
        let radius = rim.reduce(Float(0)) { $0 + length(SIMD2($1.x, $1.z)) } / Float(rim.count)
        ring = HemRing(drop: drop)
        let seamDepth = min(0.06, drop * (strip == 0 ? 0.14 : 0.25))
        if strip != 0 {
            stripNormal = V3(0, 0, strip)
            rowLength = (drop - seamDepth) / Float(HemRing.count)
        }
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
        for i in ids { free[i] = smooth((centre.y - shape.points[i].y - 0.02) / min(0.11, drop * 0.55)) }
        // Copy the inverse bind so a neutral helper preserves the original deformation.
        func proxy(_ original: Int, _ sector: Int) -> UInt16 {
            let key = original * HemRing.count + sector
            if let cached = lookup[key] { return cached }
            let id = UInt16(bones.count), bone = SCNNode()
            lookup[key] = id
            bone.name = "hem-\(sector)"
            let a = Float(sector) * (2 * .pi / Float(HemRing.count))
            let normal = strip == 0 ? V3(sin(a), 0, cos(a)) : V3(0, 0, strip)
            // A fitted dress is wider across the hips than front to back.
            // Rotate each part around its actual seam to preserve that shape.
            let near = seam.filter { dot($0, normal) > 0 && abs($0.x * normal.z - $0.z * normal.x) < 0.04 }
            let depth = strip != 0 || near.isEmpty ? width : near.reduce(Float(0)) { $0 + dot($1, normal) } / Float(near.count)
            let pivot = centre + normal * depth - V3(0, seamDepth + rowLength * Float(sector), 0)
            let source = bones[original]
            panels.append(Panel(localPivot: source.simdConvertPosition(pivot, from: root),
                                restTurn: root.simdWorldOrientation.inverse * source.simdWorldOrientation,
                                pivot: pivot - hips, outward: normal, bone: bone, sector: sector))
            bones.append(bone)
            binds.append(inverse[original])
            return id
        }
        for i in ids where free[i] > 0 {
            let q = shape.points[i] - centre
            // Some skirts have a closed underside with a triangle fan. Its
            // centre has no polar angle. Balance opposite edges instead of
            // sending the centre to a single side as the skirt folds over.
            if strip == 0, q.y < -drop * 0.5, hypot(q.x, q.z) < radius * 0.15 {
                let weights = influences.weights[i]
                let main = (0..<4).sorted { weights[$0] > weights[$1] }
                let sum = weights[main[0]] + weights[main[1]]
                guard sum > 0 else { return nil }
                let old = influences.indices[i]
                for k in 0..<2 {
                    let b = Int(old[main[k]])
                    guard b < original.count else { return nil }
                    for side in 0..<2 {
                        let slot = 2 * k + side
                        influences.indices[i][slot] = proxy(b, side * HemRing.count / 2)
                        influences.weights[i][slot] = 0.5 * weights[main[k]] / sum
                    }
                }
                continue
            }
            let sector = strip == 0 ? (atan2(q.x, q.z) / (2 * .pi) + 1) * Float(HemRing.count)
                : min(Float(HemRing.count - 1), max(0, (-q.y - seamDepth) / rowLength - 0.5))
            let lo = Int(sector), part = sector - Float(lo)
            let amounts = [1 - free[i], free[i] * (1 - part), free[i] * part]
            if strip != 0 {
                // One common coordinate frame for a whole row, even if the
                // source was painted separately onto the left and right legs.
                var ids = SIMD4<UInt16>.zero, weights = SIMD4<Float>.zero
                ids[0] = proxy(0, lo)
                ids[1] = proxy(0, min(lo + 1, HemRing.count - 1))
                weights[0] = amounts[1]
                weights[1] = amounts[2]
                let old = influences.weights[i]
                let pinned = (0..<4).sorted { old[$0] > old[$1] }.prefix(2)
                let sum = pinned.reduce(Float(0)) { $0 + old[$1] }
                guard sum > 0 else { return nil }
                for (j, k) in pinned.enumerated() {
                    ids[2 + j] = influences.indices[i][k]
                    weights[2 + j] = amounts[0] * old[k] / sum
                }
                influences.indices[i] = ids
                influences.weights[i] = weights
                continue
            }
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
        let hips = solved.rotation[Joint.hips.rawValue]
        let rim: [V3]
        if let normal = stripNormal {
            // Measure the motion of the hanging cloth independently of the feet.
            let end = solved[.hips] + hips.act(normal * 0.13 - V3(0, ring.drop, 0))
            rim = Array(repeating: end, count: HemRing.count)
        } else {
            rim = samples.map { sample in
                sample.reduce(V3.zero) { $0 + root.simdConvertPosition($1.point, from: $1.bone) * $1.weight }
            }
        }
        let offsets = ring.step(solved, travel: travel, dt: dt, samples: rim)
        let down = hips.act(V3(0, -1, 0))
        spin.step(hips, dt: dt)
        var amounts = [Float](repeating: -1, count: HemRing.count)
        var rows: [ClothGravity.Row] = []
        if let normal = stripNormal, let first = panels.first {
            let out = hips.act(normal)
            let fraction = folds[0].step(down: down, outward: out, travel: travel, dt: dt)
            let start = first.pivot - V3(0, -rowLength * Float(first.sector), 0)
            let seam = solved[.hips] + hips.act(start)
            let support = ClothGravity.Support(seam: seam, down: down, outward: out, pose: solved)
            rows = ClothGravity.drape(from: seam, down: down, outward: out,
                                      release: fraction, length: rowLength, count: HemRing.count,
                                      support: support, sweep: spin.sweep(down: down, outward: out))
            amounts = Array(repeating: fraction, count: HemRing.count)
        }
        for panel in panels {
            guard let parent = panel.bone.parent else { continue }
            let out = hips.act(panel.outward)
            let sector = panel.sector
            if amounts[sector] < 0 {
                amounts[sector] = folds[sector].step(down: down, outward: out, travel: travel, dt: dt)
            }
            let amount = amounts[sector]
            let sweep = spin.sweep(down: down, outward: out)
            let shift = rows.isEmpty ? offsets[sector] + sweep * min(0.06, ring.drop * 0.24)
                : offsets[panel.outward.z < 0 ? HemRing.count / 2 : 0] * (0.45 * Float(sector + 1) / Float(HemRing.count))
            let flutter = parent.simdConvertVector(shift, from: root)
            guard !rows.isEmpty || amount > 0.0001 else {
                panel.bone.simdOrientation = .identity
                panel.bone.simdPosition = flutter
                continue
            }
            // Release the leg weights before turning the panel over. Otherwise
            // a bent knee leaves a crease in the fabric long after it has fallen.
            let unpin: Float = rows.isEmpty ? smooth(amount / 0.42) : 1
            let turn = rows.isEmpty
                ? ClothGravity.bend(amount, down: down, outward: out, clearance: min(0.45, 0.08 / ring.drop))
                : rows[sector].turn
            let parentTurn = root.simdWorldOrientation.inverse * parent.simdWorldOrientation
            let follow = simd_slerp(parentTurn, hips * panel.restTurn, unpin)
            let local = (parentTurn.inverse * turn * follow).normalized
            let waist = rows.isEmpty ? solved[.hips] + hips.act(panel.pivot) + out * (0.045 * amount) : rows[sector].position
            let pivot = mix(panel.localPivot, parent.simdConvertPosition(waist, from: root), t: unpin)
            panel.bone.simdOrientation = local
            panel.bone.simdPosition = pivot - local.act(panel.localPivot) + flutter * (1 - 0.8 * amount)
        }
    }
}
