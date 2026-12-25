import simd

/// One mesh of a character with a single finish.
struct Part: Sendable {
    enum Binding: Sendable {
        /// Follows the whole skeleton; modelled in root space in the bind pose.
        case skinned
        /// Attached to one joint; modelled in that joint's own space.
        case rigid(Joint)
        /// Hair that swings. Modelled in the head's space, `at` away from it; hangs along `tail`,
        /// or all around the head when that is empty.
        case hair(at: V3, tail: [V3])
    }
    /// Face parts are swapped in and out to change expression.
    enum Role: Sendable, CaseIterable { case body, openEyes, closedEyes, dizzyEyes, smile, openMouth }

    var sculpt: Sculpt
    var finish: Finish
    var binding: Binding
    var role: Role = .body
    var cell: Float = 0.010
}

struct PartMesh: Sendable {
    var mesh: MeshData
    var finish: Finish
    var binding: Part.Binding
    var role: Part.Role
    var boneIndices: [SIMD4<UInt16>] = []
    var boneWeights: [SIMD4<Float>] = []
}

struct CharacterMesh: Sendable {
    let spec: CharacterSpec
    let skeleton: Skeleton
    /// Every finish used, indexed by `MergedMesh.finish`.
    let finishes: [Finish]
    let meshes: [MergedMesh]
    /// Its bones come after the joints in every mesh's bone indices.
    let hair: HairStrands?

    init(spec: CharacterSpec, skeleton: Skeleton, parts: [PartMesh]) {
        self.spec = spec
        self.skeleton = skeleton
        let bind = skeleton.solve(.bind)
        var finishes: [Finish] = []
        var byRole: [Part.Role: MergedMesh] = [:]
        var hair: HairStrands?
        for part in parts {
            guard case let .hair(at, tail) = part.binding else { continue }
            let turn = bind.rotation[Joint.head.rawValue], origin = bind[.head]
            hair = tail.isEmpty
                ? HairStrands(around: origin, top: origin.y + 0.13 * skeleton.headSize, points: part.mesh.positions.map { origin + turn.act($0 + at) })
                : HairStrands(tail: tail.map { origin + turn.act($0) })
        }
        self.hair = hair
        for part in parts where !part.mesh.indices.isEmpty {
            let finish = finishes.firstIndex(of: part.finish) ?? finishes.count
            if finish == finishes.count { finishes.append(part.finish) }
            byRole[part.role, default: MergedMesh(role: part.role)].add(part, finish: finish, bind: bind, hair: hair)
        }
        self.finishes = finishes
        meshes = Part.Role.allCases.compactMap { byRole[$0] }
    }
}

/// All parts that are shown and hidden together, as one mesh. Drawing a dancer costs about the
/// same per mesh whatever its size, so a few big ones are far cheaper than dozens of small ones.
struct MergedMesh: Sendable {
    let role: Part.Role
    var mesh = MeshData()
    var finish: [UInt8] = []
    var boneIndices: [SIMD4<UInt16>] = []
    var boneWeights: [SIMD4<Float>] = []

    init(role: Part.Role) { self.role = role }

    mutating func add(_ part: PartMesh, finish index: Int, bind: SolvedPose, hair: HairStrands?) {
        let first = UInt32(mesh.positions.count), count = part.mesh.positions.count
        mesh.indices += part.mesh.indices.map { $0 + first }
        finish += repeatElement(UInt8(index), count: count)
        switch part.binding {
        case .skinned:
            mesh.positions += part.mesh.positions
            mesh.normals += part.mesh.normals
            boneIndices += part.boneIndices
            boneWeights += part.boneWeights
        case let .rigid(joint) where role == .body:
            // Joins the skinned body, following its one joint completely.
            let turn = bind.rotation[joint.rawValue], origin = bind[joint]
            mesh.positions += part.mesh.positions.map { origin + turn.act($0) }
            mesh.normals += part.mesh.normals.map { turn.act($0) }
            boneIndices += repeatElement(SIMD4(UInt16(joint.rawValue), 0, 0, 0), count: count)
            boneWeights += repeatElement(SIMD4(1, 0, 0, 0), count: count)
        case let .rigid(joint):
            // Faces stay in the head's own space.
            assert(joint == .head)
            mesh.positions += part.mesh.positions
            mesh.normals += part.mesh.normals
        case let .hair(at, _):
            let turn = bind.rotation[Joint.head.rawValue], origin = bind[.head], head = UInt16(Joint.head.rawValue)
            let placed = part.mesh.positions.map { origin + turn.act($0 + at) }
            mesh.positions += placed
            mesh.normals += part.mesh.normals.map { turn.act($0) }
            for p in placed {
                let (bones, weights) = Self.blend(hair?.influences(at: p) ?? [], head: head, first: UInt16(Joint.allCases.count))
                boneIndices.append(bones)
                boneWeights.append(weights)
            }
        }
    }

    /// Packs hair bones, and the head for what is left, into the four slots a vertex has.
    static func blend(_ influences: [(bone: Int, weight: Float)], head: UInt16, first: UInt16) -> (SIMD4<UInt16>, SIMD4<Float>) {
        var bones = SIMD4<UInt16>.zero, weights = SIMD4<Float>.zero
        var all = influences.map { (first + UInt16($0.bone), $0.weight) }
        all.append((head, max(0, 1 - influences.reduce(0) { $0 + $1.weight })))
        for (i, e) in all.sorted(by: { $0.1 > $1.1 }).prefix(4).enumerated() { bones[i] = e.0; weights[i] = e.1 }
        return (bones, weights / weights.sum())
    }
}

struct CharacterSculptor {
    let spec: CharacterSpec
    let skeleton: Skeleton
    private let b: SolvedPose
    private let p: Proportions
    private var parts: [Part] = []

    static func build(_ spec: CharacterSpec) -> CharacterMesh {
        var s = CharacterSculptor(spec: spec)
        s.sculpt()
        return CharacterMesh(spec: spec, skeleton: s.skeleton, parts: s.parts.map(s.meshed))
    }

    private init(spec: CharacterSpec) {
        self.spec = spec
        p = spec.proportions
        skeleton = Skeleton(p: spec.proportions)
        b = skeleton.solve(.bind)
    }

    private mutating func sculpt() {
        switch spec.look {
        case let .human(look): human(look)
        case let .critter(look): critter(look)
        case let .robot(shell, joints, glow): robot(shell, joints, glow)
        case let .alien(skin, suit, glow): alien(skin, suit, glow)
        case let .astronaut(suit, accent, visor): astronaut(suit, accent, visor)
        case .model: break
        }
    }

    // MARK: Shared body building blocks

    private mutating func skinned(_ shapes: [Shape], _ finish: Finish, cell: Float = 0.010) {
        parts.append(Part(sculpt: Sculpt(shapes: shapes), finish: finish, binding: .skinned, cell: cell))
    }
    private mutating func rigid(_ joint: Joint, _ shapes: [Shape], _ finish: Finish, role: Part.Role = .body, cell: Float = 0.008) {
        parts.append(Part(sculpt: Sculpt(shapes: shapes), finish: finish, binding: .rigid(joint), role: role, cell: cell))
    }

    private func arm(_ left: Bool) -> (V3, V3, V3) {
        left ? (b[.armL], b[.foreL], b[.handL]) : (b[.armR], b[.foreR], b[.handR])
    }
    private func leg(_ left: Bool) -> (V3, V3, V3) {
        left ? (b[.legL], b[.shinL], b[.footL]) : (b[.legR], b[.shinR], b[.footR])
    }

    /// A sleeve or trouser leg along a two-bone limb. `end` runs 0 (root) … 1 (middle joint) … 2 (tip).
    private func limb(_ l: (V3, V3, V3), to end: Float, radii: V3, blend: Float = 0.03) -> [Shape] {
        if end <= 1 {
            let r = radii.x + (radii.y - radii.x) * end
            return [.tube(l.0, mix(l.0, l.1, t: end), radii.x, r, blend: blend)]
        }
        let r = radii.y + (radii.z - radii.y) * (end - 1)
        return [
            .capsule(l.0, l.1, radii.x, radii.y, blend: blend),
            .cuff(l.1, mix(l.1, l.2, t: end - 1), radii.y, r),
        ]
    }

    /// A thin band around a limb, used for cuffs and stripes.
    private func band(_ l: (V3, V3, V3), at u: Float, width: Float, radius: Float) -> Shape {
        let (a, c) = u <= 1 ? (l.0, l.1) : (l.1, l.2)
        let t = u <= 1 ? u : u - 1
        let dir = normalize(c - a), mid = mix(a, c, t: t)
        return .tube(mid - dir * width / 2, mid + dir * width / 2, radius, blend: 0.001)
    }

    private func torso(_ e: Float, blend: Float = 0.06) -> [Shape] {
        let T = p.torso, bulk = 0.5 + 0.5 * p.limb
        return [
            .ball(b[.chest] + V3(0, 0.065 * T, 0), V3(p.shoulder * 0.95 + e, 0.135 * T, 0.098 * bulk + e), blend: blend),
            .ball(b[.spine] + V3(0, 0.01, 0.012 * (p.belly - 1) * 4), V3(0.116 * p.belly + e, 0.135 * T, 0.090 * p.belly + e), blend: blend),
            .ball(b[.hips], V3(p.hip + 0.052 * bulk + e, 0.095, 0.095 * bulk + e), blend: blend),
            .capsule(b[.armL] - V3(0.03, 0.004, 0), b[.armR] + V3(0.03, -0.004, 0), 0.046 * bulk + e, blend: blend),
        ]
    }

    private func below(_ y: Float) -> Shape {
        Shape.box(V3(0, y - 1, 0), V3(2, 1, 2), round: 0, blend: 0.008).carved
    }

    private var armRadii: V3 { V3(0.041, 0.034, 0.027) * p.limb }
    private var legRadii: V3 { V3(0.069, 0.048, 0.035) * p.limb }

    private mutating func hands(_ finish: Finish, size: Float = 1) {
        var shapes: [Shape] = [
            .ball(V3(0, -0.040, 0), V3(0.022, 0.045, 0.036) * size, blend: 0.012),
            // Reaches back up the sleeve so there is never a gap at the wrist.
            .capsule(V3(0, 0.055, 0), V3(0, -0.015, 0), armRadii.z * 0.95, blend: 0.02),
        ]
        for i in 0..<4 {
            let z = (Float(i) - 1.5) * 0.0175 * size
            let len: Float = [0.118, 0.128, 0.126, 0.108][3 - i] * size
            shapes.append(.capsule(V3(0, -0.065 * size, z), V3(0.004, -len, z * 1.12), 0.0105 * size, blend: 0.006))
        }
        shapes.append(.capsule(V3(0, -0.028, 0.024) * size, V3(0.002, -0.066, 0.056) * size, 0.0125 * size, blend: 0.012))
        rigid(.handL, shapes, finish, cell: 0.0055)
        rigid(.handR, shapes, finish, cell: 0.0055)
    }

    private mutating func paws(_ finish: Finish, size: Float) {
        for j in [Joint.handL, .handR] {
            rigid(j, [
                .ball(V3(0, -0.035, 0) * size, V3(0.046, 0.056, 0.052) * size, blend: 0.02),
                .capsule(V3(0, -0.02, 0.03) * size, V3(0, -0.045, 0.058) * size, 0.017 * size, blend: 0.02),
            ], finish)
        }
    }

    private mutating func shoes(_ upper: Finish, sole: Finish, size: Float = 1) {
        let s = size
        let floor = -Skeleton.ankleHeight
        for j in [Joint.footL, .footR] {
            rigid(j, [
                .ball(V3(0, -0.030, 0.075) * s, V3(0.051, 0.042, 0.075) * s, blend: 0.03),
                .ball(V3(0, -0.025, -0.005) * s, V3(0.044, 0.050, 0.050) * s, blend: 0.04),
                .tube(V3(0, -0.02, -0.005), V3(0, 0.030, -0.008), 0.043 * s, 0.045 * s, round: 0.012, blend: 0.02),
                below(floor + 0.012),
            ], upper)
            rigid(j, [
                .box(V3(0, floor + 0.013, 0.040 * s), V3(0.041 * s, 0.013, 0.096 * s), round: 0.013),
                .ball(V3(0, floor + 0.013, 0.095 * s), V3(0.049 * s, 0.014, 0.056 * s), blend: 0.02),
            ], sole)
        }
    }

    // MARK: Heads and faces (head-joint space, scaled by head size)

    private func scaled(_ shapes: [Shape]) -> [Shape] {
        let k = p.head
        return shapes.map { s in
            var s = s
            s.blend *= k
            switch s.kind {
            case let .capsule(a, b, ra, rb): s.kind = .capsule(a * k, b * k, ra * k, rb * k)
            case let .tube(a, b, ra, rb, r): s.kind = .tube(a * k, b * k, ra * k, rb * k, round: r * k)
            case let .cuff(a, b, ra, rb): s.kind = .cuff(a * k, b * k, ra * k, rb * k)
            case let .ellipsoid(c, r, q): s.kind = .ellipsoid(c * k, r * k, inverse: q)
            case let .box(c, h, r, q): s.kind = .box(c * k, h * k, round: r * k, inverse: q)
            }
            return s
        }
    }
    private mutating func looseHair(_ shapes: [Shape], _ finish: Finish, at: V3 = .zero, tail: [V3] = []) {
        parts.append(Part(sculpt: Sculpt(shapes: scaled(shapes)), finish: finish, binding: .hair(at: at * skeleton.headSize, tail: tail.map { $0 * skeleton.headSize }), cell: 0.008))
    }

    private mutating func onHead(_ shapes: [Shape], _ finish: Finish, role: Part.Role = .body, cell: Float = 0.008) {
        rigid(.head, scaled(shapes), finish, role: role, cell: cell)
    }

    /// Eyes, mouth and expressions, placed on whatever head surface they are given.
    private mutating func face(
        on head: Sculpt, eyeX: Float = 0.060, eyeY: Float = 0.130, eye: V3 = V3(0.021, 0.031, 0.012),
        mouthY: Float = 0.060, mouthWidth: Float = 0.036, ink: Finish = Finish(0x1B1A22, roughness: 0.15),
        shine: Bool = true, lip: Finish = Finish(0x7A2E35), tongue: Finish = Finish(0xE8686F), brow: Finish? = nil
    ) {
        func at(_ x: Float, _ y: Float, _ out: Float) -> V3 { V3(x, y, head.frontZ(x: x, y: y) + out) }
        func stroke(_ pts: [V3], _ r: Float) -> [Shape] {
            zip(pts, pts.dropFirst()).map { .capsule($0, $1, r, blend: 0.002) }
        }

        var open: [Shape] = [], shut: [Shape] = [], dizzy: [Shape] = [], glint: [Shape] = [], brows: [Shape] = []
        for side: Float in [1, -1] {
            let x = eyeX * side
            open.append(.ball(at(x, eyeY, 0.001), eye, blend: 0.001))
            let c = at(x, eyeY, 0)
            glint.append(.ball(V3(c.x + eye.x * 0.30, c.y + eye.y * 0.36, c.z + eye.z * 0.92), V3(repeating: eye.x * 0.34), blend: 0.001))
            shut += stroke((0...6).map { i in
                let t = Float(i) / 3 - 1
                return at(x + t * eye.x * 1.15, eyeY + (1 - t * t) * eye.y * 0.42 - eye.y * 0.2, 0.001)
            }, 0.0048)
            for d: Float in [1, -1] {
                dizzy += stroke([at(x - eye.x, eyeY - eye.x * d, 0.003), at(x, eyeY, 0.003), at(x + eye.x, eyeY + eye.x * d, 0.003)], 0.0055)
            }
            if brow != nil {
                brows += stroke((0...4).map { i in
                    let t = Float(i) / 2 - 1
                    return at(x + t * eye.x * 1.25, eyeY + eye.y + 0.016 - t * t * 0.006, 0.002)
                }, 0.0060)
            }
        }
        let fine: Float = 0.0035
        onHead(open, ink, role: .openEyes, cell: 0.004)
        if shine { onHead(glint, Finish(0xFFFFFF, roughness: 0.2, glow: 0.6), role: .openEyes, cell: 0.0028) }
        onHead(shut, ink, role: .closedEyes, cell: fine)
        onHead(dizzy, ink, role: .dizzyEyes, cell: fine)
        if let brow { onHead(brows, brow, cell: fine) }

        onHead(stroke((0...8).map { i in
            let t = Float(i) / 4 - 1
            return at(t * mouthWidth, mouthY + t * t * mouthWidth * 0.42, 0.001)
        }, 0.0050), lip, role: .smile, cell: fine)
        let m = at(0, mouthY - 0.004, 0)
        onHead([.ball(m, V3(mouthWidth * 0.62, mouthWidth * 0.72, 0.010), blend: 0.001)], lip, role: .openMouth, cell: 0.004)
        onHead([.ball(m + V3(0, -mouthWidth * 0.34, 0.0045), V3(mouthWidth * 0.40, mouthWidth * 0.28, 0.008), blend: 0.001)],
               tongue, role: .openMouth, cell: 0.004)
    }

    // MARK: Humans

    private mutating func human(_ k: HumanLook) {
        // Head
        let skull: [Shape] = [
            .ball(V3(0, 0.155, 0.000), V3(0.148, 0.165, 0.156), blend: 0.05),
            .ball(V3(0, 0.080, 0.030), V3(0.112, 0.092, 0.112), blend: 0.07),
        ]
        let head = Sculpt(shapes: skull)
        let noseZ = head.frontZ(x: 0, y: 0.098)
        onHead(skull + [
            .ball(V3(0, 0.098, noseZ + 0.002), V3(0.015, 0.014, 0.017), blend: 0.018),
            .ball(V3(0.147, 0.118, -0.005), V3(0.018, 0.036, 0.024), blend: 0.012),
            .ball(V3(-0.147, 0.118, -0.005), V3(0.018, 0.036, 0.024), blend: 0.012),
        ], k.skin)
        face(on: head, mouthY: k.extras.contains(.mustache) ? 0.044 : 0.060, brow: k.hairColor)
        var blush = k.skin
        blush.rgb = mix(blush.rgb, V3(0.95, 0.35, 0.38), t: 0.35)
        onHead([1, -1].map { (s: Float) in
            .ball(V3(0.086 * s, 0.082, head.frontZ(x: 0.086 * s, y: 0.082) - 0.002), V3(0.021, 0.014, 0.005), rot: .turn(yaw: 38 * s), blend: 0.001)
        }, blush, cell: 0.004)
        hair(k, on: head)

        // Skin: neck plus whatever the clothes leave bare
        let L = p.limb
        skinned([.capsule(b[.neck] - V3(0, 0.05, 0), b[.head] + V3(0, 0.05, 0.005), 0.050 * (0.6 + 0.4 * L), 0.046 * (0.6 + 0.4 * L))], k.skin)
        for left in [true, false] {
            if k.sleeve < 1.8 { skinned(limb(arm(left), to: 1.99, radii: armRadii), k.skin, cell: 0.008) }
            if k.trouser < 1.8 { skinned(limb(leg(left), to: 1.99, radii: legRadii), k.skin) }
        }
        hands(k.skin, size: 0.95 + 0.1 * (L - 1))

        // Top
        let sleeve = armRadii + V3(0.012, 0.013, 0.012) * k.looseness
        let hem = b[.hips].y - 0.045
        var top = torso(0.012 * k.looseness)
        top += limb(arm(true), to: k.sleeve, radii: sleeve, blend: 0.035) + limb(arm(false), to: k.sleeve, radii: sleeve, blend: 0.035)
        top.append(.tube(b[.neck] - V3(0, 0.03, 0), b[.neck] + V3(0, 0.012, 0.002), 0.066 * (0.7 + 0.3 * L), 0.060 * (0.7 + 0.3 * L), round: 0.006, blend: 0.03))
        if k.extras.contains(.hood) {
            top.append(.ball(b[.neck] + V3(0, 0.005, -0.075), V3(0.105, 0.060, 0.055), blend: 0.03))
            top.append(.box(b[.spine] + V3(0, -0.01, 0.105 * p.belly), V3(0.075, 0.040, 0.016), round: 0.014, blend: 0.012))
        }
        // Tucked in under a belt, or hanging loose over the trousers with a straight hem.
        let tucked = k.extras.contains(.belt)
        let thighReach = p.hip + legRadii.x + 0.012 * k.looseness
        if !tucked {
            top.append(.ball(b[.hips] + V3(0, 0.015, 0), V3(thighReach + 0.016, 0.150, 0.112 + 0.020 * k.looseness + 0.05 * (p.belly - 1)), blend: 0.05))
            top.append(.ball(mix(b[.hips], b[.chest], t: 0.45), V3(thighReach - 0.012, 0.240, 0.100 * p.belly + 0.012 * k.looseness), blend: 0.05))
        }
        let topSculpt = Sculpt(shapes: top)
        skinned(top + [below(hem)], k.top)

        // Bottom
        let cloth = legRadii + V3(0.012, 0.014, 0.016) * k.looseness
        var bottom: [Shape] = [.ball(b[.hips] + V3(0, -0.005, 0), V3(p.hip + 0.054 + 0.006 * L, 0.10, 0.10 * (0.5 + 0.5 * p.belly)), blend: 0.05)]
        bottom += limb(leg(true), to: k.trouser, radii: cloth) + limb(leg(false), to: k.trouser, radii: cloth)
        let waist = b[.hips].y + 0.048
        if tucked {
            bottom.append(.ball(b[.hips] + V3(0, 0.01, 0), V3(thighReach + 0.004, 0.088, 0.118 + 0.04 * (p.belly - 1)), blend: 0.05))
            bottom.append(Shape.box(V3(0, waist + 1, 0), V3(2, 1, 2), round: 0, blend: 0.006).carved)
        }
        skinned(bottom, k.bottom)
        shoes(k.shoes, sole: k.accent.metalness > 0.5 ? Finish(0xF5F5F5) : k.accent)

        // Trimmings
        func onChest(_ x: Float, _ y: Float) -> V3 { V3(x, y, topSculpt.frontZ(x: x, y: y)) }
        if k.extras.contains(.zip) {
            let ys = stride(from: hem + 0.015, through: b[.neck].y - 0.01, by: 0.03)
            let line = ys.map { onChest(0, $0) }
            skinned(zip(line, line.dropFirst()).map { .capsule($0, $1, 0.007, blend: 0.002) }, k.accent, cell: 0.005)
        }
        if k.extras.contains(.stripes) {
            for left in [true, false] {
                let r = sleeve.x + (sleeve.y - sleeve.x) * 0.5 + 0.004
                skinned([band(arm(left), at: 0.50, width: 0.018, radius: r), band(arm(left), at: 0.66, width: 0.018, radius: r - 0.001)], k.accent, cell: 0.007)
                skinned([band(leg(left), at: 1.80, width: 0.022, radius: cloth.y + (cloth.z - cloth.y) * 0.8 + 0.004)], k.accent, cell: 0.007)
            }
        }
        if k.extras.contains(.belt) {
            let y = waist - 0.012
            let belt = bottom.filter { !$0.carve }.map { $0.grown(0.007) }
            skinned(belt + [below(y - 0.016), Shape.box(V3(0, y + 1.016, 0), V3(2, 1, 2), round: 0, blend: 0.004).carved], Finish(0x2B1D16, roughness: 0.4), cell: 0.008)
            let z = Sculpt(shapes: belt).frontZ(x: 0, y: y)
            skinned([.box(V3(0, y, z), V3(0.022, 0.016, 0.008), round: 0.004)], Finish(0xE0C068, roughness: 0.25, metalness: 0.9), cell: 0.005)
        }
        if k.extras.contains(.medallion) {
            let centre = onChest(0, b[.chest].y + 0.045)
            var chain: [Shape] = [.ball(centre + V3(0, 0, 0.004), V3(0.022, 0.022, 0.007), blend: 0.002)]
            for s: Float in [1, -1] {
                let pts = (0...6).map { i -> V3 in
                    let t = Float(i) / 6
                    let q = onChest(s * 0.055 * t, centre.y + 0.115 * p.torso * t)
                    return q + V3(0, 0, 0.002)
                }
                chain += zip(pts, pts.dropFirst()).map { .capsule($0, $1, 0.0045, blend: 0.001) }
            }
            skinned(chain, k.accent, cell: 0.004)
        }
        if k.extras.contains(.scarf) {
            let n = b[.neck] + V3(0, 0.022, 0.004)
            var ring: [Shape] = (0..<14).map { i in
                let a0 = Float(i) / 14 * 2 * .pi, a1 = Float(i + 1) / 14 * 2 * .pi
                return .capsule(n + V3(cos(a0) * 0.070, sin(a0 * 2) * 0.004, sin(a0) * 0.066), n + V3(cos(a1) * 0.070, sin(a1 * 2) * 0.004, sin(a1) * 0.066), 0.024, blend: 0.004)
            }
            let tail = onChest(0.045, b[.chest].y + 0.03)
            ring.append(.capsule(n + V3(0.04, -0.01, 0.075), tail + V3(0, 0, 0.012), 0.020, 0.024, blend: 0.012))
            skinned(ring, k.accent, cell: 0.008)
        }
    }

    private mutating func hair(_ k: HumanLook, on head: Sculpt) {
        let faceWindow = Shape.box(V3(0, 0.062, 0.165), V3(0.112, 0.128, 0.13), round: 0.07, blend: 0.012).carved
        let nape = Shape.box(V3(0, -0.045, 0.02), V3(0.3, 0.085, 0.3), round: 0.02, blend: 0.015).carved
        let ears = [1, -1].map { (s: Float) in Shape.ball(V3(0.155 * s, 0.105, 0.004), V3(0.030, 0.046, 0.034), blend: 0.008).carved }
        let shell = Shape.ball(V3(0, 0.168, -0.010), V3(0.161, 0.172, 0.166), blend: 0.03)
        let fringe = Shape.ball(V3(0.03, 0.272, 0.085), V3(0.115, 0.045, 0.072), rot: .turn(pitch: 28, roll: -8), blend: 0.03)

        let covered = k.extras.contains(.cap) || k.extras.contains(.beanie)
        var s: [Shape] = [shell]
        switch k.hair {
        case .short:
            s += covered ? [faceWindow, nape] + ears : [fringe, faceWindow, nape] + ears
        case .sidePart:
            s += [.ball(V3(0.05, 0.300, 0.055), V3(0.115, 0.040, 0.085), rot: .turn(pitch: 18, roll: -14), blend: 0.03),
                  .ball(V3(-0.095, 0.275, 0.060), V3(0.055, 0.035, 0.065), rot: .turn(pitch: 18, roll: 30), blend: 0.02),
                  faceWindow, nape] + ears
        case .spiky:
            for i in 0..<9 {
                let a = Float(i) / 9 * 2 * .pi
                let d = normalize(V3(cos(a) * 0.8, 1, sin(a) * 0.8))
                s.append(.capsule(V3(0, 0.17, 0) + d * 0.12, V3(0, 0.17, 0) + d * 0.23, 0.045, 0.006, blend: 0.02))
            }
            s += [faceWindow, nape] + ears
        case .bob, .long:
            s = [shell]
            let long = k.hair == .long
            let drop: Float = long ? -0.135 : 0.010
            for x: Float in [1, -1] {
                s.append(.capsule(V3(0.132 * x, 0.17, -0.012), V3((long ? 0.118 : 0.140) * x, drop + 0.02, -0.018), 0.042, long ? 0.034 : 0.046, blend: 0.04))
            }
            s.append(.ball(V3(0, drop + 0.09, -0.095), V3(0.138, long ? 0.150 : 0.115, 0.062), blend: 0.05))
            if !covered { s.append(fringe) }
            s.append(Shape.box(V3(0, 0.062, 0.165), V3(0.108, 0.130, 0.13), round: 0.06, blend: 0.012).carved)
        case .ponytail, .spaceBuns, .bun:
            s += [fringe, faceWindow, nape] + ears
            if k.hair == .spaceBuns {
                for x: Float in [1, -1] { s.append(.ball(V3(0.108 * x, 0.325, -0.015), V3(0.062, 0.058, 0.058), blend: 0.012)) }
            } else if k.hair == .bun {
                s.append(.ball(V3(0, 0.365, -0.05), V3(0.065, 0.055, 0.06), blend: 0.012))
            } else {
                s.append(.ball(V3(0, 0.330, -0.095), V3(0.040, 0.036, 0.040), blend: 0.015))
                // Modelled hanging from the origin; the rig hangs it from the back of the head.
                looseHair([
                    .capsule(V3(0, 0, 0), V3(0, 0.030, -0.060), 0.026, 0.042, blend: 0.03),
                    .capsule(V3(0, 0.030, -0.060), V3(0, -0.08, -0.125), 0.042, 0.050, blend: 0.03),
                    .capsule(V3(0, -0.08, -0.125), V3(0, -0.24, -0.135), 0.050, 0.034, blend: 0.03),
                    .capsule(V3(0, -0.24, -0.135), V3(0, -0.345, -0.105), 0.034, 0.006, blend: 0.03),
                ], k.hairColor, at: V3(0, 0.338, -0.105), tail: [V3(0, 0.345, -0.11), V3(0, 0.29, -0.215), V3(0, 0.19, -0.236), V3(0, 0.09, -0.240), V3(0, -0.007, -0.210)])
            }
        case .afro:
            s = [.ball(V3(0, 0.215, -0.022), V3(0.232, 0.215, 0.212), blend: 0.02)]
            for i in 0..<26 {
                // Fibonacci-sphere tufts give the silhouette some texture.
                let y = 1 - Float(i) / 25 * 1.5, r = max(0, 1 - y * y).squareRoot(), a = Float(i) * 2.39996
                s.append(.ball(V3(0, 0.215, -0.022) + V3(cos(a) * r * 0.205, y * 0.19, sin(a) * r * 0.185), V3(repeating: 0.058), blend: 0.03))
            }
            s.append(Shape.box(V3(0, 0.070, 0.20), V3(0.122, 0.136, 0.18), round: 0.07, blend: 0.02).carved)
            s.append(nape)
        case .mohawk:
            s = (0..<8).map { i in
                let a = Float(i) / 7 * 2.5 - 0.55
                let d = V3(0, cos(a), -sin(a))
                return .capsule(V3(0, 0.155, 0) + d * 0.14, V3(0, 0.155, 0) + d * (0.275 - abs(Float(i) - 2.5) * 0.012), 0.036, 0.012, blend: 0.018)
            }
        }
        if k.hair == .bob || k.hair == .long { looseHair(s, k.hairColor) } else { onHead(s, k.hairColor) }

        if k.extras.contains(.cap) {
            onHead([
                .ball(V3(0, 0.185, -0.006), V3(0.172, 0.178, 0.178), blend: 0.01),
                Shape.box(V3(0, -0.782, 0), V3(1, 1, 1), round: 0, blend: 0.008).carved,
                .ball(V3(0, 0.366, -0.006), V3(0.016, 0.010, 0.016), blend: 0.006),
            ], k.top)
            onHead([
                .ball(V3(0, 0.222, 0.175), V3(0.125, 0.013, 0.115), rot: .turn(pitch: 10), blend: 0.01),
            ], k.accent)
        }
        if k.extras.contains(.beanie) {
            onHead([
                .ball(V3(0, 0.200, -0.010), V3(0.174, 0.185, 0.178), blend: 0.01),
                Shape.box(V3(0, -0.765, 0), V3(1, 1, 1), round: 0, blend: 0.008).carved,
            ], k.top)
            onHead([
                .tube(V3(0, 0.205, -0.008), V3(0, 0.262, -0.012), 0.185, 0.180, round: 0.022, blend: 0.004),
                .ball(V3(0, 0.400, -0.010), V3(repeating: 0.046), blend: 0.004),
            ], k.accent)
        }
        if k.extras.contains(.headphones) {
            let arc = (0...14).map { i -> V3 in
                let a = Float(i) / 14 * .pi
                return V3(cos(a) * 0.190, 0.150 + sin(a) * 0.222, 0)
            }
            onHead(zip(arc, arc.dropFirst()).map { .capsule($0, $1, 0.012, blend: 0.002) }, Finish(0x2A2A33, roughness: 0.35), cell: 0.007)
            onHead([1, -1].flatMap { (s: Float) -> [Shape] in
                [.tube(V3(0.150 * s, 0.125, 0), V3(0.205 * s, 0.125, 0), 0.054, 0.046, round: 0.016, blend: 0.002)]
            }, k.accent, cell: 0.007)
        }
        let glassesY: Float = 0.130
        if k.extras.contains(.glasses) || k.extras.contains(.shades) {
            let shades = k.extras.contains(.shades)
            var frame: [Shape] = [], lens: [Shape] = []
            for s: Float in [1, -1] {
                let c = V3(0.062 * s, glassesY, 0.166)
                if shades {
                    lens.append(.box(c, V3(0.054, 0.036, 0.008), round: 0.020, rot: .turn(yaw: 12 * s)))
                } else {
                    for i in 0..<16 {
                        let a0 = Float(i) / 16 * 2 * .pi, a1 = Float(i + 1) / 16 * 2 * .pi
                        let q = Quat.turn(yaw: 12 * s)
                        frame.append(.capsule(c + q.act(V3(cos(a0), sin(a0), 0) * 0.044), c + q.act(V3(cos(a1), sin(a1), 0) * 0.044), 0.0052, blend: 0.001))
                    }
                }
                frame.append(.capsule(c + V3(0.044 * s, 0.004, -0.008), V3(0.156 * s, 0.140, 0.010), 0.0052, blend: 0.001))
            }
            frame.append(.capsule(V3(-0.020, glassesY + 0.006, 0.172), V3(0.020, glassesY + 0.006, 0.172), 0.0052, blend: 0.001))
            onHead(frame, Finish(shades ? 0xD9B24C : 0x3E2C23, roughness: 0.3, metalness: shades ? 0.8 : 0), cell: 0.004)
            if shades { onHead(lens, Finish(0x2A1330, roughness: 0.06, metalness: 0.3), cell: 0.005) }
        }
        if k.extras.contains(.mustache) {
            onHead([1, -1].map { (s: Float) in
                .capsule(V3(0.012 * s, 0.079, head.frontZ(x: 0.012, y: 0.079) + 0.004), V3(0.056 * s, 0.066, head.frontZ(x: 0.056, y: 0.066) + 0.002), 0.016, 0.007, blend: 0.006)
            }, k.hairColor, cell: 0.005)
        }
    }

    // MARK: Animals

    private mutating func critter(_ k: CritterLook) {
        let body = torso(0.012)
        let arms = armRadii * V3(1.05, 1.1, 1.25), legs = legRadii * V3(1, 1.1, 1.3)
        let panda = k.kind == .panda
        if panda {
            skinned(body, k.fur)
            // A panda's dark band runs across the shoulders and down both arms.
            skinned([.capsule(b[.armL] - V3(0.02, 0.004, 0), b[.armR] + V3(0.02, -0.004, 0), 0.078, blend: 0.05)]
                + limb(arm(true), to: 1.98, radii: arms) + limb(arm(false), to: 1.98, radii: arms), k.limbs)
            skinned([.ball(b[.hips] - V3(0, 0.03, 0), V3(p.hip + 0.108, 0.105, 0.158), blend: 0.05)]
                + limb(leg(true), to: 1.98, radii: legs) + limb(leg(false), to: 1.98, radii: legs), k.limbs)
        } else {
            skinned(body + limb(arm(true), to: 1.98, radii: arms) + limb(arm(false), to: 1.98, radii: arms)
                + limb(leg(true), to: 1.98, radii: legs) + limb(leg(false), to: 1.98, radii: legs), k.fur)
            let y = b[.spine].y + 0.02
            let z = Sculpt(shapes: body).frontZ(x: 0, y: y)
            skinned([.ball(V3(0, y, z - 0.052), V3(0.086 * p.belly, 0.145 * p.torso, 0.062), blend: 0.01)], k.belly)
        }
        skinned([.capsule(b[.neck] - V3(0, 0.05, 0), b[.head] + V3(0, 0.05, 0), 0.068)], panda ? k.limbs : k.fur)
        paws(k.limbs, size: k.kind == .cat || k.kind == .bunny ? 0.85 : 1.05)
        for j in [Joint.footL, .footR] {
            let long: Float = k.kind == .bunny || k.kind == .frog ? 1.25 : 1
            rigid(j, [
                .ball(V3(0, -0.030, 0.040 * long), V3(0.066, 0.056, 0.098 * long), blend: 0.03),
                .ball(V3(0, 0, 0), V3(0.058, 0.055, 0.058), blend: 0.04),
                below(-Skeleton.ankleHeight),
            ], k.limbs)
        }

        var skull: [Shape] = [
            .ball(V3(0, 0.145, 0), V3(0.172, 0.152, 0.152), blend: 0.05),
            .ball(V3(0, 0.095, 0.020), V3(0.160, 0.100, 0.130), blend: 0.06),
        ]
        var muzzle: Shape? = .ball(V3(0, 0.086, 0.128), V3(0.064, 0.046, 0.048), blend: 0.03)
        var eyeY: Float = 0.150, eyeX: Float = 0.066
        switch k.kind {
        case .panda, .bear:
            let ear = panda ? k.limbs : k.fur
            onHead([1, -1].map { (s: Float) in .ball(V3(0.128 * s, 0.272, -0.01), V3(0.054, 0.054, 0.032), blend: 0.01) }, ear)
            if !panda { onHead([1, -1].map { (s: Float) in .ball(V3(0.128 * s, 0.272, 0.013), V3(0.032, 0.032, 0.018), blend: 0.01) }, k.belly) }
        case .bunny:
            for s: Float in [1, -1] {
                let lean = Quat.turn(pitch: -8, roll: -10 * s)
                onHead([.ball(V3(0.075 * s, 0.415, -0.02), V3(0.042, 0.155, 0.024), rot: lean, blend: 0.01)], k.fur)
                onHead([.ball(V3(0.075 * s, 0.415, -0.002), V3(0.024, 0.118, 0.012), rot: lean, blend: 0.01)], k.accent)
            }
            muzzle = .ball(V3(0, 0.090, 0.128), V3(0.050, 0.034, 0.036), blend: 0.03)
        case .cat:
            for s: Float in [1, -1] {
                skull.append(.capsule(V3(0.095 * s, 0.235, 0), V3(0.130 * s, 0.335, -0.005), 0.052, 0.008, blend: 0.02))
                onHead([.capsule(V3(0.100 * s, 0.252, 0.034), V3(0.126 * s, 0.312, 0.016), 0.024, 0.005, blend: 0.01)], Finish(0xF8BBD0))
                for i: Float in [-1, 0, 1] {
                    onHead([.capsule(V3(0.055 * s, 0.092 + i * 0.008, 0.158), V3(0.200 * s, 0.098 + i * 0.030, 0.105), 0.0028, 0.0014, blend: 0.001)], Finish(0xFFFFFF), cell: 0.0024)
                }
            }
            muzzle = .ball(V3(0, 0.088, 0.128), V3(0.050, 0.034, 0.038), blend: 0.03)
            let h = b[.hips]
            skinned([
                .capsule(h + V3(0, -0.02, -0.09), h + V3(0.06, -0.06, -0.22), 0.026, blend: 0.02),
                .capsule(h + V3(0.06, -0.06, -0.22), h + V3(0.17, 0.05, -0.26), 0.026, blend: 0.02),
                .capsule(h + V3(0.17, 0.05, -0.26), h + V3(0.20, 0.19, -0.24), 0.026, 0.020, blend: 0.02),
            ], k.fur)
        case .frog:
            skull = [
                .ball(V3(0, 0.110, 0.005), V3(0.185, 0.120, 0.150), blend: 0.05),
                .ball(V3(0.092, 0.222, 0.030), V3(0.060, 0.060, 0.058), blend: 0.03),
                .ball(V3(-0.092, 0.222, 0.030), V3(0.060, 0.060, 0.058), blend: 0.03),
            ]
            muzzle = nil
            eyeX = 0.092; eyeY = 0.232
        }
        onHead(skull, k.fur)
        var surface = Sculpt(shapes: skull)
        if panda {
            onHead([1, -1].map { (s: Float) in
                .ball(V3(0.074 * s, 0.146, surface.frontZ(x: 0.074 * s, y: 0.146) - 0.006), V3(0.040, 0.050, 0.013), rot: .turn(yaw: 24 * s, roll: 24 * s), blend: 0.002)
            }, k.limbs, cell: 0.006)
        }
        if let muzzle {
            onHead([muzzle], k.belly, cell: 0.007)
            surface.shapes.append(muzzle)
            let nose = k.kind == .cat || k.kind == .bunny ? Finish(0xF06292, roughness: 0.3) : Finish(0x2A2024, roughness: 0.25)
            onHead([.ball(V3(0, 0.112, surface.frontZ(x: 0, y: 0.112)), V3(0.021, 0.014, 0.012), blend: 0.002)], nose, cell: 0.004)
        }
        if panda {
            // Light-ringed eyes stay readable on the dark patches.
            onHead([1, -1].map { (s: Float) in .ball(V3(eyeX * s, eyeY, surface.frontZ(x: eyeX * s, y: eyeY) + 0.005), V3(0.026, 0.030, 0.007), blend: 0.001) },
                   Finish(0xFFFFFF, roughness: 0.3), role: .openEyes, cell: 0.004)
            surface.shapes.append(.ball(V3(0.074, 0.146, surface.frontZ(x: 0.074, y: 0.146)), V3(0.04, 0.05, 0.013), blend: 0.002))
            surface.shapes.append(.ball(V3(-0.074, 0.146, surface.frontZ(x: -0.074, y: 0.146)), V3(0.04, 0.05, 0.013), blend: 0.002))
            face(on: surface, eyeX: eyeX, eyeY: eyeY, eye: V3(0.017, 0.022, 0.010), mouthY: 0.070, mouthWidth: 0.030)
        } else if k.kind == .frog {
            onHead([1, -1].map { (s: Float) in .ball(V3(eyeX * s, eyeY, surface.frontZ(x: eyeX * s, y: eyeY) - 0.010), V3(0.042, 0.042, 0.018), blend: 0.001) },
                   Finish(0xFFFDE7, roughness: 0.25), cell: 0.005)
            var eyes = surface
            for s: Float in [1, -1] { eyes.shapes.append(.ball(V3(eyeX * s, eyeY, surface.frontZ(x: eyeX * s, y: eyeY) - 0.010), V3(0.042, 0.042, 0.018), blend: 0.001)) }
            face(on: eyes, eyeX: eyeX, eyeY: eyeY, eye: V3(0.022, 0.026, 0.009), mouthY: 0.080, mouthWidth: 0.078)
        } else {
            face(on: surface, eyeX: eyeX, eyeY: eyeY, eye: V3(0.022, 0.032, 0.012), mouthY: 0.072, mouthWidth: 0.030)
        }

        // Bow tie for the bear, a neckerchief ring for everyone else
        let n = b[.neck] + V3(0, 0.002, 0)
        let front = Sculpt(shapes: body).frontZ(x: 0, y: n.y - 0.035)
        if k.kind == .bear {
            skinned([
                .ball(V3(0.042, n.y - 0.035, front + 0.014), V3(0.040, 0.030, 0.016), rot: .turn(roll: 8), blend: 0.004),
                .ball(V3(-0.042, n.y - 0.035, front + 0.014), V3(0.040, 0.030, 0.016), rot: .turn(roll: -8), blend: 0.004),
                .ball(V3(0, n.y - 0.035, front + 0.020), V3(0.015, 0.018, 0.016), blend: 0.002),
            ], k.accent, cell: 0.006)
        } else {
            skinned((0..<14).map { i in
                let a0 = Float(i) / 14 * 2 * .pi, a1 = Float(i + 1) / 14 * 2 * .pi
                return .capsule(n + V3(cos(a0) * 0.082, 0, sin(a0) * 0.078), n + V3(cos(a1) * 0.082, 0, sin(a1) * 0.078), 0.017, blend: 0.004)
            }, k.accent, cell: 0.007)
        }
    }

    // MARK: Robot, alien, astronaut

    private mutating func robot(_ shell: Finish, _ joints: Finish, _ glow: Finish) {
        let T = p.torso, sw = p.shoulder
        // Plates are rigid per bone, so nothing stretches like skin would.
        rigid(.chest, [.box(V3(0, 0.055 * T, 0), V3(sw * 0.86, 0.105 * T, 0.098), round: 0.045)], shell)
        rigid(.chest, [.box(V3(0, 0.070 * T, 0.088), V3(0.066, 0.044, 0.018), round: 0.014)], joints)
        rigid(.chest, (0..<4).map { i in
            .box(V3(-0.039 + Float(i) * 0.026, 0.070 * T, 0.108), V3(0.0075, 0.012 + 0.007 * Float([1, 3, 2, 0][i]), 0.005), round: 0.003)
        }, glow, cell: 0.004)
        rigid(.spine, [.tube(V3(0, -0.05, 0), V3(0, 0.12, 0), 0.062, blend: 0.01), .tube(V3(0, 0.0, 0), V3(0, 0.022, 0), 0.080, blend: 0.002), .tube(V3(0, 0.05, 0), V3(0, 0.072, 0), 0.080, blend: 0.002)], joints)
        rigid(.hips, [.box(V3(0, -0.005, 0), V3(p.hip + 0.062, 0.062, 0.088), round: 0.040)], shell)
        rigid(.neck, [.tube(V3(0, -0.04, 0), V3(0, 0.09, 0), 0.036)], joints)

        let ua = skeleton.upperArm, fa = skeleton.foreArm, th = skeleton.thigh, sh = skeleton.shin
        for (upper, lower, hand, a, c, r) in [
            (Joint.armL, Joint.foreL, Joint.handL as Joint?, ua, fa, Float(0.044)), (.armR, .foreR, .handR, ua, fa, 0.044),
            (.legL, .shinL, nil, th, sh, 0.058), (.legR, .shinR, nil, th, sh, 0.058),
        ] {
            rigid(upper, [.ball(.zero, V3(repeating: r * 1.15), blend: 0.004), .tube(V3(0, 0, 0), V3(0, -a, 0), r * 0.55, blend: 0.01)], joints)
            rigid(upper, [.tube(V3(0, -0.055, 0), V3(0, -a + 0.045, 0), r * 0.98, r * 0.88, round: 0.018)], shell)
            rigid(lower, [.ball(.zero, V3(repeating: r * 0.90), blend: 0.004), .tube(V3(0, 0, 0), V3(0, -c, 0), r * 0.52, blend: 0.01)], joints)
            rigid(lower, [.tube(V3(0, -0.045, 0), V3(0, -c + 0.012, 0), r * 0.90, r * 1.12, round: 0.018)], shell)
            rigid(lower, [.tube(V3(0, -c + 0.040, 0), V3(0, -c + 0.052, 0), r * 1.13, blend: 0.001)], glow, cell: 0.006)
            if let hand {
                rigid(hand, [
                    .box(V3(0, -0.032, 0), V3(0.026, 0.030, 0.036), round: 0.012),
                    .capsule(V3(0, -0.055, 0.022), V3(0, -0.108, 0.026), 0.0135, blend: 0.004),
                    .capsule(V3(0, -0.055, -0.020), V3(0, -0.108, -0.022), 0.0135, blend: 0.004),
                    .capsule(V3(0, -0.022, 0.034), V3(0, -0.062, 0.062), 0.0135, blend: 0.004),
                ], joints, cell: 0.006)
            }
        }
        for j in [Joint.footL, .footR] {
            rigid(j, [.box(V3(0, -0.044, 0.035), V3(0.058, 0.036, 0.100), round: 0.026)], shell)
            rigid(j, [.ball(V3(0, -0.005, 0), V3(repeating: 0.042), blend: 0.004)], joints)
        }

        onHead([.box(V3(0, 0.145, 0), V3(0.168, 0.128, 0.135), round: 0.060)], shell)
        let screen: [Shape] = [.box(V3(0, 0.140, 0.122), V3(0.138, 0.094, 0.022), round: 0.020)]
        onHead(screen, Finish(0x10151C, roughness: 0.12, metalness: 0.2))
        onHead([1, -1].map { (s: Float) in .tube(V3(0.160 * s, 0.145, 0), V3(0.196 * s, 0.145, 0), 0.046, 0.038, round: 0.010, blend: 0.002) }
            + [.capsule(V3(0, 0.265, 0), V3(0, 0.345, 0), 0.008, blend: 0.002)], joints, cell: 0.007)
        onHead([.ball(V3(0, 0.362, 0), V3(repeating: 0.025), blend: 0.002)], glow, cell: 0.006)
        face(on: Sculpt(shapes: screen), eyeX: 0.058, eyeY: 0.156, eye: V3(0.021, 0.032, 0.005), mouthY: 0.088, mouthWidth: 0.036,
             ink: glow, shine: false, lip: glow, tongue: glow)
    }

    private mutating func alien(_ skin: Finish, _ suit: Finish, _ glow: Finish) {
        let skull: [Shape] = [
            .ball(V3(0, 0.180, -0.012), V3(0.172, 0.158, 0.160), blend: 0.05),
            .ball(V3(0, 0.070, 0.022), V3(0.082, 0.084, 0.092), blend: 0.09),
        ]
        onHead(skull, skin)
        for s: Float in [1, -1] {
            onHead([.capsule(V3(0.060 * s, 0.310, 0), V3(0.105 * s, 0.415, 0.010), 0.011, 0.008, blend: 0.004)], skin, cell: 0.006)
            onHead([.ball(V3(0.110 * s, 0.428, 0.012), V3(repeating: 0.026), blend: 0.002)], glow, cell: 0.006)
        }
        face(on: Sculpt(shapes: skull), eyeX: 0.070, eyeY: 0.150, eye: V3(0.038, 0.050, 0.014), mouthY: 0.046, mouthWidth: 0.026)
        skinned([.capsule(b[.neck] - V3(0, 0.05, 0), b[.head] + V3(0, 0.05, 0), 0.036)], skin)
        hands(skin, size: 1.05)
        let arms = armRadii + 0.010, legs = legRadii + 0.010
        skinned(torso(0.008) + limb(arm(true), to: 1.9, radii: arms) + limb(arm(false), to: 1.9, radii: arms)
            + limb(leg(true), to: 1.95, radii: legs) + limb(leg(false), to: 1.95, radii: legs), suit)
        let n = b[.neck]
        skinned((0..<16).map { i in
            let a0 = Float(i) / 16 * 2 * .pi, a1 = Float(i + 1) / 16 * 2 * .pi
            return .capsule(n + V3(cos(a0) * 0.066, 0, sin(a0) * 0.062), n + V3(cos(a1) * 0.066, 0, sin(a1) * 0.062), 0.012, blend: 0.003)
        } + [true, false].flatMap { l in
            [band(arm(l), at: 1.86, width: 0.016, radius: arms.z + 0.006), band(leg(l), at: 1.0, width: 0.016, radius: legs.y + 0.005)]
        }, glow, cell: 0.007)
        shoes(suit, sole: glow, size: 0.95)
    }

    private mutating func astronaut(_ suit: Finish, _ accent: Finish, _ visor: Finish) {
        let arms = armRadii * V3(1.0, 1.05, 1.15), legs = legRadii * V3(1, 1.08, 1.2)
        skinned(torso(0.018) + limb(arm(true), to: 1.95, radii: arms) + limb(arm(false), to: 1.95, radii: arms)
            + limb(leg(true), to: 1.95, radii: legs) + limb(leg(false), to: 1.95, radii: legs), suit)
        skinned([true, false].flatMap { l in
            [band(arm(l), at: 0.62, width: 0.026, radius: arms.y + 0.009), band(arm(l), at: 1.88, width: 0.030, radius: arms.z + 0.006),
             band(leg(l), at: 0.72, width: 0.030, radius: legs.y + 0.014), band(leg(l), at: 1.82, width: 0.034, radius: legs.z + 0.007)]
        }, accent)
        let front = Sculpt(shapes: torso(0.018))
        let c = V3(0, b[.chest].y + 0.02, 0)
        let z = front.frontZ(x: 0, y: c.y)
        skinned([.box(V3(0, c.y, z + 0.004), V3(0.070, 0.044, 0.022), round: 0.010)], Finish(0x90A4AE, roughness: 0.5))
        skinned([.ball(V3(-0.036, c.y + 0.010, z + 0.027), V3(repeating: 0.012), blend: 0.001), .box(V3(0.020, c.y - 0.012, z + 0.027), V3(0.030, 0.007, 0.005), round: 0.003)], accent, cell: 0.005)
        rigid(.chest, [.box(V3(0, 0.04, -0.170), V3(0.120, 0.150, 0.065), round: 0.035)], suit)
        rigid(.chest, [.box(V3(0, 0.04, -0.232), V3(0.070, 0.090, 0.012), round: 0.010)], accent)
        paws(accent, size: 0.95)
        for j in [Joint.footL, .footR] {
            rigid(j, [
                .ball(V3(0, -0.028, 0.040), V3(0.068, 0.060, 0.102), blend: 0.03),
                .tube(V3(0, -0.03, 0), V3(0, 0.045, 0), 0.062, round: 0.014, blend: 0.03), below(-Skeleton.ankleHeight + 0.020),
            ], suit)
            rigid(j, [.box(V3(0, -0.066, 0.040), V3(0.068, 0.014, 0.106), round: 0.013)], Finish(0x546E7A))
        }
        onHead([
            .ball(V3(0, 0.150, 0), V3(0.196, 0.190, 0.186), blend: 0.03),
            .tube(V3(0, -0.040, 0), V3(0, 0.010, 0), 0.125, round: 0.018, blend: 0.03),
            Shape.box(V3(0, 0.152, 0.19), V3(0.140, 0.112, 0.10), round: 0.095, blend: 0.012).carved,
        ], suit)
        onHead([.ball(V3(0, 0.150, 0.008), V3(0.180, 0.172, 0.176), blend: 0.01)], visor)
        onHead([1, -1].map { (s: Float) in .tube(V3(0.180 * s, 0.150, 0), V3(0.214 * s, 0.150, 0), 0.048, 0.040, round: 0.012, blend: 0.002) }, accent, cell: 0.007)
    }

    // MARK: Meshing and skinning

    private struct BoneSegment { var joint: Joint; var a: V3; var b: V3; var radius: Float }

    private var segments: [BoneSegment] {
        let c = b[.chest], sw = p.shoulder * 0.5
        let y = b[.armL].y
        return [
            BoneSegment(joint: .hips, a: b[.hips] - V3(0, 0.02, 0), b: b[.spine], radius: 0.11),
            BoneSegment(joint: .spine, a: b[.spine], b: c, radius: 0.11),
            BoneSegment(joint: .chest, a: c, b: b[.neck], radius: 0.11),
            BoneSegment(joint: .chest, a: V3(-sw, y - 0.02, 0), b: V3(sw, y - 0.02, 0), radius: 0.075),
            BoneSegment(joint: .neck, a: b[.neck], b: b[.head], radius: 0.05),
            BoneSegment(joint: .head, a: b[.head], b: b[.head] + V3(0, 0.1, 0), radius: 0.05),
            BoneSegment(joint: .armL, a: b[.armL], b: b[.foreL], radius: armRadii.x),
            BoneSegment(joint: .foreL, a: b[.foreL], b: b[.handL], radius: armRadii.y),
            BoneSegment(joint: .armR, a: b[.armR], b: b[.foreR], radius: armRadii.x),
            BoneSegment(joint: .foreR, a: b[.foreR], b: b[.handR], radius: armRadii.y),
            BoneSegment(joint: .legL, a: b[.legL], b: b[.shinL], radius: legRadii.x),
            BoneSegment(joint: .shinL, a: b[.shinL], b: b[.footL], radius: legRadii.y),
            BoneSegment(joint: .legR, a: b[.legR], b: b[.shinR], radius: legRadii.x),
            BoneSegment(joint: .shinR, a: b[.shinR], b: b[.footR], radius: legRadii.y),
        ]
    }

    private func meshed(_ part: Part) -> PartMesh {
        var out = PartMesh(mesh: part.sculpt.mesh(cell: part.cell), finish: part.finish, binding: part.binding, role: part.role)
        guard case .skinned = part.binding else { return out }
        let segs = segments
        for v in out.mesh.positions {
            var best = [Float](repeating: .greatestFiniteMagnitude, count: Joint.allCases.count)
            for s in segs {
                let d = Shape.capsule(s.a, s.b, s.radius).distance(v)
                best[s.joint.rawValue] = min(best[s.joint.rawValue], d)
            }
            let nearest = best.min()!
            let top = best.indices.sorted { best[$0] < best[$1] }.prefix(4)
            var idx = SIMD4<UInt16>.zero, w = SIMD4<Float>.zero
            for (i, j) in top.enumerated() {
                idx[i] = UInt16(j)
                w[i] = exp(-(best[j] - nearest) / 0.018)
            }
            out.boneIndices.append(idx)
            out.boneWeights.append(w / w.sum())
        }
        return out
    }
}
