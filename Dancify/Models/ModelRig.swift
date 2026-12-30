import SceneKit
import simd

/// Drives a rigged human model (Mixamo, Unreal-style and similar skeletons) with the same
/// poses as the built-in cast.
///
/// The model's own joints are measured first, so IK runs on its real bone lengths and its feet
/// meet the floor. Each bone then gets "pose rotation × how the bone rests in the model".
@MainActor
final class ModelRig: Rig {
    enum Failure: LocalizedError, Equatable {
        case notRigged
        case missingBones([String])
        case unusableShape

        var errorDescription: String? {
            switch self {
            case .notRigged: "This model has no skeleton, so it can’t dance. Dancify needs a whole person with a rig (“With Skin” on Mixamo)."
            case let .missingBones(names): "This model’s skeleton isn’t a human one Dancify recognises. Missing: \(names.joined(separator: ", "))."
            case .unusableShape: "This model’s skeleton couldn’t be measured. Try downloading it in a T-pose."
            }
        }
    }

    /// Everybody is brought to a natural height next to the rest of the cast.
    nonisolated static let height: Float = 1.72

    let root = SCNNode()
    let skeleton: Skeleton
    private(set) var solved = SolvedPose()
    let brow: Brow

    private enum Drive {
        /// Keeps its place relative to its parent bone.
        case rest(Quat)
        case joint(Joint, offset: Quat)
        /// Extra spine bones bend part of the way between lower spine and chest.
        case between(Float, offset: Quat)
        /// Lifts the shoulder as the arm goes up: 0 is the left one, 1 the right one.
        case collar(Int, offset: Quat)
    }
    private struct Bone {
        let node: SCNNode
        let parent: Int?
        let drive: Drive
    }

    private var bones: [Bone] = []
    private let baseRotation: Quat
    private let hips: SCNNode
    private let toHipsParent: simd_float4x4
    private let stars: DizzyStars
    var travel = V3.zero
    private var loose = LooseParts()

    init(scene: SCNScene) throws {
        let content = SCNNode()
        for child in scene.rootNode.childNodes { content.addChildNode(child) }
        root.addChildNode(content)
        var skinned: [SCNNode] = []
        content.enumerateHierarchy { node, _ in
            node.removeAllAnimations()
            node.light = nil
            node.camera = nil
            if node.skinner != nil { skinned.append(node) }
        }
        guard !skinned.isEmpty else { throw Failure.notRigged }

        Self.restoreBindPose(skinned.compactMap(\.skinner))
        let found = try Self.findBones(in: content, skinned: skinned)
        Self.standUp(content, found, root: root)
        try Self.scaleToHeight(content, found, skinned: skinned, root: root)

        // Measure the body as it now stands.
        var rest: [Joint: V3] = [:]
        for (joint, node) in found.joints { rest[joint] = Self.position(node, in: root) }
        var collars: [Joint: V3] = [:]
        for (arm, node) in found.collars { collars[arm] = Self.position(node, in: root) }
        var measured = Skeleton(measuring: rest, collars: collars)
        let level = Self.levelFeet(found, rest: rest, skinned: skinned, root: root)
        if let ankle = level.ankle { measured.ankle = ankle }
        guard [measured.thigh, measured.shin, measured.upperArm, measured.foreArm].allSatisfy({ $0.isFinite && $0 > 0.05 && $0 < 1 })
        else { throw Failure.unusableShape }
        skeleton = measured
        brow = Self.brow(skinned, head: rest[.head]!, headSize: measured.headSize, root: root)
        stars = DizzyStars(headSize: measured.headSize)

        hips = found.joints[.hips]!
        toHipsParent = root.simdConvertTransform(matrix_identity_float4x4, from: hips.parent ?? content).inverse
        baseRotation = Self.rotation(content, in: root)

        loose = LooseParts(content: content, joints: found.joints, rest: rest, headSize: measured.headSize, skinned: skinned, root: root)
        Self.relaxFingers(found, root: root)
        bones = Self.drives(content: content, found: found, skeleton: measured, rest: rest, level: level.turns, root: root)
        skinned.forEach(Self.prepareMaterials)
        root.addChildNode(stars.node)
        apply(.standing, expression: .neutral, squash: 0, dt: 0)
    }

    func apply(_ pose: Pose, expression: Expression, squash: Float, dt: Float) {
        solved = skeleton.solve(pose)
        var world = [Quat](repeating: .identity, count: bones.count)
        let lower = solved.rotation[Joint.spine.rawValue], upper = solved.rotation[Joint.chest.rawValue]
        for (i, bone) in bones.enumerated() {
            let parent = bone.parent.map { world[$0] } ?? baseRotation
            switch bone.drive {
            case let .rest(local): world[i] = parent * local
            case let .joint(joint, offset): world[i] = solved.rotation[joint.rawValue] * offset
            case let .collar(side, offset): world[i] = solved.collars[side] * offset
            case let .between(t, offset): world[i] = simd_slerp(lower, upper, t) * offset
            }
            bone.node.simdOrientation = (parent.inverse * world[i]).normalized
        }
        let p = toHipsParent * SIMD4(solved[.hips], 1)
        hips.simdPosition = V3(p.x, p.y, p.z)
        loose.update(solved, skeleton, travel: travel, dt: dt)
        // Realistic bodies only take a hint of the cartoon squash.
        root.simdScale = V3(1 + squash * 0.10, 1 - squash * 0.16, 1 + squash * 0.10)
        stars.update(solved, visible: expression == .dizzy, dt: dt)
    }

    // MARK: Recognising the skeleton

    struct Found {
        var joints: [Joint: SCNNode] = [:]
        /// Spine bones from the one above the hips up to the chest.
        var spine: [SCNNode] = []
        /// The collarbone each arm hangs from, for skeletons that have them on both sides.
        var collars: [Joint: SCNNode] = [:]
    }

    nonisolated private static let names: [Joint: [String]] = [
        .hips: ["hips", "pelvis", "hip"],
        .neck: ["neck", "neck01", "neck1", "necklower"],
        .head: ["head"],
        .armL: ["leftarm", "leftupperarm", "upperarml", "lupperarm", "larm", "lshldrbend", "lshldr"],
        .foreL: ["leftforearm", "leftlowerarm", "lowerarml", "forearml", "lforearm", "llowerarm", "lforearmbend"],
        .handL: ["lefthand", "handl", "lhand"],
        .armR: ["rightarm", "rightupperarm", "upperarmr", "rupperarm", "rarm", "rshldrbend", "rshldr"],
        .foreR: ["rightforearm", "rightlowerarm", "lowerarmr", "forearmr", "rforearm", "rlowerarm", "rforearmbend"],
        .handR: ["righthand", "handr", "rhand"],
        .legL: ["leftupleg", "leftupperleg", "thighl", "upperlegl", "lthigh", "lupperleg", "lthighbend"],
        .shinL: ["leftleg", "leftlowerleg", "calfl", "shinl", "lowerlegl", "lcalf", "llowerleg", "lshin"],
        .footL: ["leftfoot", "footl", "lfoot"],
        .legR: ["rightupleg", "rightupperleg", "thighr", "upperlegr", "rthigh", "rupperleg", "rthighbend"],
        .shinR: ["rightleg", "rightlowerleg", "calfr", "shinr", "lowerlegr", "rcalf", "rlowerleg", "rshin"],
        .footR: ["rightfoot", "footr", "rfoot"],
    ]

    /// "mixamorig1:LeftUpLeg" → "leftupleg", "thigh_l" → "thighl"
    nonisolated static func plainName(_ raw: String) -> String {
        var s = raw.split(whereSeparator: { "/|:".contains($0) }).last.map(String.init) ?? raw
        s = s.lowercased()
        if let r = s.range(of: #"^(mixamorig\d*_?|bip\d+[ _]*|j_bip_(c_)?|def[-_])"#, options: .regularExpression) { s.removeSubrange(r) }
        return s.filter { $0.isLetter || $0.isNumber }
    }

    nonisolated static func findBones(in content: SCNNode, skinned: [SCNNode]) throws -> Found {
        var byName: [String: SCNNode] = [:]
        // Real bones win over meshes or groups that happen to share a name.
        for bone in skinned.flatMap({ $0.skinner?.bones ?? [] }) {
            if let name = bone.name, byName[plainName(name)] == nil { byName[plainName(name)] = bone }
        }
        content.enumerateHierarchy { node, _ in
            guard node.geometry == nil, let name = node.name, byName[plainName(name)] == nil else { return }
            byName[plainName(name)] = node
        }

        var found = Found()
        for (joint, aliases) in names { found.joints[joint] = aliases.lazy.compactMap { byName[$0] }.first }
        guard var hips = found.joints[.hips], let head = found.joints[.head] else {
            throw Failure.missingBones([Joint.hips, .head].filter { found.joints[$0] == nil }.map { "\($0)" })
        }
        // Without a neck bone the head hangs straight off the chest.
        let neck = found.joints[.neck] ?? head
        found.joints[.neck] = neck
        // Some rigs hang the legs from a pelvis beside the spine; the bone that carries both is the one to move.
        func line(_ node: SCNNode) -> [SCNNode] { Array(sequence(first: node, next: \.parent)) }
        if !line(neck).contains(where: { $0 === hips }), let leg = found.joints[.legL],
           let both = line(leg).dropFirst().first(where: { n in line(neck).dropFirst().contains { $0 === n } }), both.name != nil {
            hips = both
            found.joints[.hips] = both
        }
        var above = neck.parent
        while let node = above, node !== hips { found.spine.insert(node, at: 0); above = node.parent }
        guard above === hips, let low = found.spine.first, let high = found.spine.last else { throw Failure.missingBones(["spine"]) }
        found.joints[.spine] = low
        found.joints[.chest] = high
        let missing = Joint.allCases.filter { found.joints[$0] == nil }
        guard missing.isEmpty else { throw Failure.missingBones(missing.map { "\($0)" }) }
        for arm in [Joint.armL, .armR] {
            if let collar = line(found.joints[arm]!).dropFirst().first(where: { $0.parent === high }) { found.collars[arm] = collar }
        }
        if found.collars.count < 2 || found.collars[.armL] === found.collars[.armR] { found.collars = [:] }
        return found
    }

    /// The human joints of any skeleton, with or without a body on it.
    static func bones(in root: SCNNode) throws -> [Joint: SCNNode] {
        try findBones(in: root, skinned: root.childNodes { node, _ in node.skinner != nil }).joints
    }

    // MARK: Normalising the model

    /// Files saved with an animation open mid-dance; the skin remembers the neutral pose.
    nonisolated static func restoreBindPose(_ skinners: [SCNSkinner]) {
        for skinner in skinners {
            guard let inverse = skinner.boneInverseBindTransforms, inverse.count == skinner.bones.count else { continue }
            var bind: [ObjectIdentifier: simd_float4x4] = [:]
            for (bone, value) in zip(skinner.bones, inverse) { bind[ObjectIdentifier(bone)] = simd_float4x4(value.scnMatrix4Value).inverse }
            for bone in skinner.bones {
                guard let parent = bone.parent, let p = bind[ObjectIdentifier(parent)], let c = bind[ObjectIdentifier(bone)] else { continue }
                bone.simdTransform = p.inverse * c
            }
        }
    }

    /// Turns the model upright and towards the viewer, whichever way its file had it.
    nonisolated static func standUp(_ content: SCNNode, _ f: Found, root: SCNNode) {
        func at(_ j: Joint) -> V3 { position(f.joints[j]!, in: root) }
        let hips = (at(.legL) + at(.legR)) / 2
        let up = normalize(at(.neck) - hips)
        var left = at(.legL) - at(.legR)
        left = normalize(left - up * dot(left, up))
        let now = Quat(simd_float3x3(left, up, cross(left, up))).normalized
        // A few degrees is just posture; leave that alone.
        if now.angle > 0.2, now.angle < 2 * .pi - 0.2 {
            content.simdOrientation = (now.inverse * content.simdOrientation).normalized
        }
    }

    nonisolated static func scaleToHeight(_ content: SCNNode, _ f: Found, skinned: [SCNNode], root: SCNNode) throws {
        var low = Float.greatestFiniteMagnitude, high = -low
        for node in skinned {
            guard let skinner = node.skinner, let geometry = node.geometry ?? skinner.baseGeometry,
                  let bone = skinner.bones.first, let inverse = skinner.boneInverseBindTransforms?.first else { continue }
            // At rest every bone maps the mesh to the same place, so any one of them will do.
            let m = root.simdConvertTransform(matrix_identity_float4x4, from: bone) * simd_float4x4(inverse.scnMatrix4Value)
                * simd_float4x4(skinner.baseGeometryBindTransform)
            let (a, b) = geometry.boundingBox
            for i in 0..<8 {
                let corner = SIMD4<Float>(Float(i & 1 == 0 ? a.x : b.x), Float(i & 2 == 0 ? a.y : b.y), Float(i & 4 == 0 ? a.z : b.z), 1)
                let y = (m * corner).y
                low = min(low, y); high = max(high, y)
            }
        }
        let size = high - low
        guard size.isFinite, size > 1e-5 else { throw Failure.unusableShape }
        let s = height / size
        let hips = position(f.joints[.hips]!, in: root)
        var fit = matrix_identity_float4x4
        fit.columns.0.x = s; fit.columns.1.y = s; fit.columns.2.z = s
        fit.columns.3 = SIMD4(-hips.x * s, -low * s, -hips.z * s, 1)
        content.simdTransform = fit * content.simdTransform
    }

    /// T-pose models have stiff, splayed fingers; curl them slightly towards the palm.
    private static func relaxFingers(_ f: Found, root: SCNNode) {
        for (hand, elbow) in [(Joint.handL, Joint.foreL), (.handR, .foreR)] {
            guard let hand = f.joints[hand], let elbow = f.joints[elbow] else { continue }
            let along = position(hand, in: root) - position(elbow, in: root)
            // In a T- or A-pose the palms face down, so fingers curl about this axis.
            let axis = cross(along, V3(0, -1, 0))
            guard length_squared(axis) > 1e-6 else { continue }
            hand.enumerateChildNodes { node, _ in
                let name = plainName(node.name ?? "")
                guard ["index", "mid", "ring", "pinky"].contains(where: name.contains), node.childNodes.count > 0, let parent = node.parent else { return }
                let p = rotation(parent, in: root)
                let local = p.inverse.act(normalize(axis))
                node.simdOrientation = (Quat(angle: 0.28, axis: normalize(local)) * node.simdOrientation).normalized
            }
        }
    }

    /// The bone at the ball of the foot, when there is one.
    nonisolated static func toes(of foot: SCNNode) -> SCNNode? {
        var row = foot.childNodes
        while !row.isEmpty {
            if let hit = row.first(where: { n in n.geometry == nil && ["toe", "ball"].contains { plainName(n.name ?? "").contains($0) } }) { return hit }
            row = row.flatMap(\.childNodes)
        }
        return nil
    }

    /// Some people were saved standing on tiptoe. Finds the turn that puts their heels down, and how
    /// high the ankles are after that. A shoe with a tall heel already touches the floor at both ends.
    private static func brow(_ skinned: [SCNNode], head: V3, headSize: Float, root: SCNNode) -> Brow {
        var points: [V3] = []
        for node in skinned {
            guard let skinner = node.skinner, let geometry = node.geometry ?? skinner.baseGeometry, let bone = skinner.bones.first, let inverse = skinner.boneInverseBindTransforms?.first else { continue }
            let place = root.simdConvertTransform(matrix_identity_float4x4, from: bone) * simd_float4x4(inverse.scnMatrix4Value) * simd_float4x4(skinner.baseGeometryBindTransform)
            points += (MeshShape(geometry, place: place)?.points ?? []).lazy.map { $0 - head }.filter { $0.y > 0 && abs($0.x) < 0.3 }
        }
        return Brow(height: 0.66 * (points.map(\.y).max() ?? 0.18), points: points, headSize: headSize)
    }

    private static func levelFeet(_ f: Found, rest: [Joint: V3], skinned: [SCNNode], root: SCNNode) -> (turns: [Joint: Quat], ankle: Float?) {
        var feet: [(joint: Joint, node: SCNNode, points: [V3])] = [.footL, .footR].map { ($0, f.joints[$0]!, []) }
        for node in skinned {
            guard let skinner = node.skinner, let geometry = node.geometry ?? skinner.baseGeometry, let bone = skinner.bones.first, let inverse = skinner.boneInverseBindTransforms?.first else { continue }
            let side = skinner.bones.map { b in feet.firstIndex { foot in sequence(first: b, next: \.parent).contains { $0 === foot.node } } }
            guard side.contains(where: { $0 != nil }) else { continue }
            let ws = skinner.boneWeights, js = skinner.boneIndices, width = min(ws.componentsPerVector, js.componentsPerVector)
            let place = root.simdConvertTransform(matrix_identity_float4x4, from: bone) * simd_float4x4(inverse.scnMatrix4Value) * simd_float4x4(skinner.baseGeometryBindTransform)
            guard ws.usesFloatComponents, ws.bytesPerComponent == 4, [1, 2].contains(js.bytesPerComponent), let shape = MeshShape(geometry, place: place),
                  shape.points.count == ws.vectorCount, shape.points.count == js.vectorCount else { continue }
            ws.data.withUnsafeBytes { w in js.data.withUnsafeBytes { j in
                for (i, p) in shape.points.enumerated() where p.y < 0.35 {
                    var best = (bone: 0, weight: Float(0))
                    for k in 0..<width {
                        let v = w.loadUnaligned(fromByteOffset: ws.dataOffset + i * ws.dataStride + k * 4, as: Float.self), at = js.dataOffset + i * js.dataStride + k * js.bytesPerComponent
                        if v > best.weight { best = (js.bytesPerComponent == 1 ? Int(j[at]) : Int(j.loadUnaligned(fromByteOffset: at, as: UInt16.self)), v) }
                    }
                    if best.weight > 0, best.bone < side.count, let s = side[best.bone] { feet[s].points.append(p) }
                }
            } }
        }
        var turns: [Joint: Quat] = [:], ankles: [Float] = []
        for foot in feet {
            let ankle = rest[foot.joint]!, toes = toes(of: foot.node)
            guard let near = foot.points.map({ $0.z }).min(), let far = foot.points.map({ $0.z }).max(), far - near > 0.12 else { return ([:], nil) }
            let ball = toes.map { position($0, in: root).z } ?? near + 0.7 * (far - near)
            let heel = foot.points.filter { $0.z < near + 0.3 * (far - near) }, front = foot.points.filter { abs($0.z - ball) < 0.035 }
            var angle: Float = 0
            func low(_ part: [V3]) -> V3? {
                part.map { ankle + Quat(angle: angle, axis: V3(1, 0, 0)).act($0 - ankle) }.min { $0.y < $1.y }
            }
            for _ in 0..<4 {
                guard let h = low(heel), let b = low(front), b.z - h.z > 0.04 else { return ([:], nil) }
                angle -= atan2(h.y - b.y, b.z - h.z)
            }
            // Under a couple of centimetres it's just how the shoe is made.
            guard angle < -0.14, angle > -1.1, let h = low(heel), let b = low(front) else { return ([:], nil) }
            turns[foot.joint] = Quat(angle: angle, axis: V3(1, 0, 0))
            ankles.append(ankle.y - min(h.y, b.y))
        }
        // The toes were flat on the floor already, so they bend back by as much as the foot turns.
        for foot in feet {
            guard let toes = toes(of: foot.node), let parent = toes.parent, let turn = turns[foot.joint] else { continue }
            toes.simdOrientation = ((turn * rotation(parent, in: root)).inverse * rotation(toes, in: root)).normalized
        }
        return (turns, ankles.reduce(0, +) / Float(ankles.count))
    }

    private static func drives(content: SCNNode, found: Found, skeleton: Skeleton, rest: [Joint: V3], level: [Joint: Quat], root: SCNNode) -> [Bone] {
        var wanted: [ObjectIdentifier: (SCNNode) -> Drive] = [:]
        func limb(_ a: Joint, _ b: Joint) -> Quat { Skeleton.limbRotation(from: rest[a]!, to: rest[b]!, front: V3(0, 0, 1)) }
        // How the pose system would describe each bone in the model's rest position.
        let neutral: [Joint: Quat] = [
            .armL: limb(.armL, .foreL), .foreL: limb(.foreL, .handL), .handL: limb(.foreL, .handL),
            .armR: limb(.armR, .foreR), .foreR: limb(.foreR, .handR), .handR: limb(.foreR, .handR),
            .legL: limb(.legL, .shinL), .shinL: limb(.shinL, .footL), .legR: limb(.legR, .shinR), .shinR: limb(.shinR, .footR),
        ]
        for (i, node) in found.spine.enumerated() {
            let t = found.spine.count > 1 ? Float(i) / Float(found.spine.count - 1) : 1
            wanted[ObjectIdentifier(node)] = { .between(t, offset: rotation($0, in: root)) }
        }
        for (side, arm) in [Joint.armL, .armR].enumerated() {
            if skeleton.collar != nil, let node = found.collars[arm] { wanted[ObjectIdentifier(node)] = { .collar(side, offset: rotation($0, in: root)) } }
        }
        for (joint, node) in found.joints where joint != .spine && joint != .chest {
            if joint == .neck, node === found.joints[.head] { continue }
            let undo = level[joint] ?? (neutral[joint] ?? .identity).inverse
            wanted[ObjectIdentifier(node)] = { .joint(joint, offset: (undo * rotation($0, in: root)).normalized) }
        }

        // Every driven bone plus whatever sits between them, parents first.
        var needed = Set<ObjectIdentifier>()
        for node in Array(found.joints.values) + found.spine {
            var n: SCNNode? = node
            while let here = n, here !== content { needed.insert(ObjectIdentifier(here)); n = here.parent }
        }
        var bones: [Bone] = []
        func visit(_ node: SCNNode, _ parent: Int?) {
            for child in node.childNodes where needed.contains(ObjectIdentifier(child)) {
                bones.append(Bone(node: child, parent: parent, drive: wanted[ObjectIdentifier(child)]?(child) ?? .rest(child.simdOrientation)))
                visit(child, bones.count - 1)
            }
        }
        visit(content, nil)
        return bones
    }

    private static func prepareMaterials(_ node: SCNNode) {
        for material in node.geometry?.materials ?? [] {
            // Older formats carry shiny plastic-looking materials; relight them like the rest of the stage.
            if material.lightingModel != .physicallyBased {
                material.lightingModel = .physicallyBased
                material.roughness.contents = NSNumber(value: 0.72)
                material.metalness.contents = NSNumber(value: 0)
                material.ambientOcclusion.contents = nil
                material.emission.contents = NSColor.black
            }
            material.isDoubleSided = true
        }
    }

    // MARK: Transforms in stage space

    nonisolated static func position(_ node: SCNNode, in root: SCNNode) -> V3 { root.simdConvertPosition(.zero, from: node) }

    private static func rotation(_ node: SCNNode, in root: SCNNode) -> Quat {
        let m = root.simdConvertTransform(matrix_identity_float4x4, from: node)
        func axis(_ c: SIMD4<Float>) -> V3 { normalize(V3(c.x, c.y, c.z)) }
        return Quat(simd_float3x3(axis(m.columns.0), axis(m.columns.1), axis(m.columns.2))).normalized
    }
}
