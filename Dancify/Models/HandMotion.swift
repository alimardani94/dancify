import SceneKit
import simd

/// The bind pose gives each imported hand its own axes. Always start finger rotations
/// from that pose, including when jumping directly to a frame in the clip editor.
@MainActor
struct HandMotion {
    private struct Knuckle {
        var node: SCNNode
        var rest: Quat
        var axis: V3
        var relaxed: Float
        var closed: Float
    }
    private let left: Bool
    private let wrist: SCNNode
    private let palmOffset: Quat
    private let shared: Bool
    private var fingers: [Knuckle] = []

    init?(_ joint: Joint, joints: [Joint: SCNNode], root: SCNNode, skinned: [SCNNode]) {
        left = joint == .handL
        guard let hand = joints[joint], let elbow = joints[left ? .foreL : .foreR] else { return nil }
        wrist = hand
        func at(_ n: SCNNode) -> V3 { root.simdConvertPosition(.zero, from: n) }
        func turn(_ n: SCNNode) -> Quat { (root.simdWorldOrientation.inverse * n.simdWorldOrientation).normalized }
        let side: Float = left ? 1 : -1
        let keys = ["index", "middle", "ring", "pinky", "thumb"]
        func digit(_ n: SCNNode) -> String? {
            let name = ModelRig.plainName(n.name ?? "")
            guard n.geometry == nil, !name.contains("end"), !name.contains("metacarp") else { return nil }
            if name.contains("mid") { return "middle" }
            if name.contains("little") { return "pinky" }
            return keys.first { name.contains($0) }
        }
        let rows = hand.childNodes { node, _ in
            guard let key = digit(node) else { return false }
            return node.parent.flatMap(digit) != key
        }
        guard !rows.isEmpty else { return nil }
        func base(_ key: String) -> SCNNode? { rows.first { digit($0) == key } }
        let ray = base("middle").map { at($0) - at(hand) } ?? (at(hand) - at(elbow))
        guard length_squared(ray) > 1e-6 else { return nil }
        let forward = normalize(ray)
        var down = V3(0, -1, 0)
        if let index = base("index"), let pinky = base("pinky") {
            down = cross(forward, at(index) - at(pinky)) * side
        }
        guard length_squared(cross(forward, down)) > 1e-8 else { return nil }
        shared = rows.count == 1 && rows[0].childNodes.isEmpty && digit(rows[0]) == "middle"
        var across = normalize(cross(forward, down))
        if shared {
            // Some rigs have only one joint for all four fingers. Estimate the
            // knuckle line from the mesh before deciding which way to curl.
            let group = Self.extend(rows[0], hand: hand, root: root, skins: skinned, across: &across, side: side)
            let thumbAxis = normalize(forward * side + across * 0.38)
            for extra in group {
                let axis = extra.thumb ? thumbAxis : across
                fingers.append(Knuckle(node: extra.node, rest: extra.node.simdOrientation,
                                        axis: turn(extra.node.parent!).inverse.act(axis), relaxed: 0, closed: extra.angle))
            }
        }
        let frame = Quat(simd_float3x3(across, cross(forward, across), forward))
        palmOffset = (frame.inverse * turn(hand)).normalized
        for row in rows {
            guard let key = digit(row) else { continue }
            let thumb = key == "thumb"
            let curl: [Float] = thumb ? [0.48, 0.52, 0.40] : [shared ? 1.51 : 1.18, 1.53, 0.93]
            let axis = thumb ? normalize(across * 0.45 + forward * side) : across
            var next: SCNNode? = row
            for amount in curl {
                guard let node = next, let parent = node.parent else { break }
                // A single paddle bone moves the whole end of the hand. Keep its
                // authored silhouette at rest, including the wardrobe's T-pose.
                let relaxed: Float = shared ? 0 : thumb ? 0.04 : key == "index" ? 0.16 : 0.24
                fingers.append(Knuckle(node: node, rest: node.simdOrientation, axis: turn(parent).inverse.act(axis),
                                        relaxed: relaxed, closed: amount))
                next = node.childNodes.first { digit($0) == key }
            }
        }
    }

    private struct Bend {
        var node: SCNNode
        var angle: Float
        var thumb: Bool
    }

    /// Estimate the distal joints from the actual weighted points of an open hand.
    /// Only split weights already assigned to the wrist or the shared finger.
    private static func extend(_ finger: SCNNode, hand: SCNNode, root: SCNNode, skins: [SCNNode], across: inout V3, side: Float) -> [Bend] {
        let wrist = ModelRig.position(hand, in: root), base = ModelRig.position(finger, in: root)
        let palm = distance(wrist, base)
        guard (0.05...0.13).contains(palm) else { return [] }
        let forward = (base - wrist) / palm
        var added: [Bend] = []
        for node in skins {
            guard let skin = node.skinner, let geometry = node.geometry ?? skin.baseGeometry,
                  let fingerID = skin.bones.firstIndex(of: finger), let wristID = skin.bones.firstIndex(of: hand),
                  var binds = skin.boneInverseBindTransforms, binds.count == skin.bones.count,
                  binds.count <= 252 else { continue }
            let place = root.simdConvertTransform(matrix_identity_float4x4, from: hand)
                * simd_float4x4(binds[wristID].scnMatrix4Value) * simd_float4x4(skin.baseGeometryBindTransform)
            guard let shape = MeshShape(geometry, place: place),
                  var skinning = SkinWeights(skin, count: shape.points.count) else { continue }
            // The long axis of the cross section through the knuckles is
            // the hinge axis. A hand can be rolled even in a perfect T-pose.
            if added.isEmpty {
                let up = cross(forward, across)
                var sum = SIMD2<Float>.zero, squares = sum, product: Float = 0, count: Float = 0
                for (i, point) in shape.points.enumerated() {
                    let d = (point - base) / palm, along = dot(d, forward)
                    guard along > 0, along < 0.4, length_squared(d) < 0.80,
                          (0..<4).contains(where: { skinning.indices[i][$0] == fingerID && skinning.weights[i][$0] > 0.1 }) else { continue }
                    let q = SIMD2(dot(d, across), dot(d, up))
                    count += 1
                    sum += q
                    squares += q * q
                    product += q.x * q.y
                }
                if count >= 16 {
                    let variance = squares - sum * sum / count
                    let covariance = product - sum.x * sum.y / count
                    let axis = SIMD2(variance.x - variance.y, 2 * covariance)
                    if length(axis) > 0.4 * variance.sum() {
                        let roll = 0.5 * atan2(axis.y, axis.x)
                        across = across * cos(roll) + up * sin(roll)
                    }
                }
            }
            let thumbSide = -across * side
            var tips: [(Int, Int, Float)] = [], thumb: [(Int, Int, Float)] = []
            for (i, point) in shape.points.enumerated() {
                let d = point - wrist
                guard length_squared(d) < 0.24 * 0.24 else { continue }
                let depth = dot(d, forward) / palm
                let width = dot(d, thumbSide) / palm
                for k in 0..<4 where skinning.weights[i][k] > 0 {
                    let id = Int(skinning.indices[i][k])
                    if id == fingerID && depth > 1 { tips.append((i, k, depth - 1)) }
                    if id == wristID && width > 0.34 && depth > 0.25 && depth < 1.15 {
                        thumb.append((i, k, smooth((width - 0.34) / 0.30) * smooth((depth - 0.25) / 0.36)))
                    }
                }
            }
            guard tips.count >= 16, let span = tips.map({ $0.2 }).max(), (0.45...1.5).contains(span) else { continue }
            var bones = skin.bones
            func joint(_ name: String, at position: V3, parent: Int, angle: Float, thumb: Bool = false) -> UInt16 {
                let n = SCNNode()
                n.name = name
                n.simdPosition = bones[parent].simdConvertPosition(position, from: root)
                bones[parent].addChildNode(n)
                let inverse = n.simdTransform.inverse * simd_float4x4(binds[parent].scnMatrix4Value)
                binds.append(NSValue(scnMatrix4: SCNMatrix4(inverse)))
                let id = UInt16(bones.count)
                bones.append(n)
                added.append(Bend(node: n, angle: angle, thumb: thumb))
                return id
            }
            let reach = forward * (span * palm)
            let middle = joint("grip-pip", at: base + reach * 0.43, parent: fingerID, angle: 1.6)
            let end = joint("grip-dip", at: base + reach * 0.71, parent: Int(middle), angle: 1.04)
            for (i, k, along) in tips {
                let u = along / span
                if u < 0.57 {
                    skinning.split(i, slot: k, from: UInt16(fingerID), to: middle, amount: smooth((u - 0.29) / 0.28))
                } else {
                    skinning.split(i, slot: k, from: middle, to: end, amount: smooth((u - 0.57) / 0.28))
                }
            }
            if thumb.filter({ $0.2 > 0.85 }).count >= 6 {
                let origin = wrist + (forward * 0.44 + thumbSide * 0.31) * palm
                let base = joint("grip-opposition", at: origin, parent: wristID, angle: 1.72, thumb: true)
                for (i, k, amount) in thumb {
                    skinning.split(i, slot: k, from: UInt16(wristID), to: base, amount: amount)
                }
            }
            LooseParts.replaceSkin(node, geometry, skin, bones, binds, skinning.weights, skinning.indices)
        }
        return added
    }

    func apply(_ pose: Pose, solved: SolvedPose, root: SCNNode) {
        let arm = left ? pose.armL : pose.armR
        let grip = left ? pose.pole.left : pose.pole.right
        let closed = max(arm.fist, 0.70 * grip.amount)
        let open = max(pose.palms, smooth((length(arm.hand) - 0.9) / 0.18) * 0.65)
        for f in fingers {
            let angle = f.relaxed * (1 - open) * (1 - closed) + f.closed * closed
            f.node.simdOrientation = (Quat(angle: angle, axis: f.axis) * f.rest).normalized
        }
        guard let parent = wrist.parent, pose.palms > 0 || arm.fist > 0 else { return }
        let local = parent.simdWorldOrientation.inverse * root.simdWorldOrientation
        if arm.fist > 0 {
            // Align the knuckles with the forearm. Rotate inward from guard to
            // a flatter fist at full extension, independently of the bind pose.
            let extensionAmount = smooth((length(arm.hand) - 0.55) / 0.38)
            let turn = (left ? -1 : Float(1)) * (54 - 44 * extensionAmount)
            let axis = solved.rotation[(left ? Joint.handL : Joint.handR).rawValue]
            let fist = axis * Quat.turn(pitch: 90) * Quat.turn(roll: turn) * palmOffset
            wrist.simdOrientation = simd_slerp(wrist.simdOrientation, (local * fist).normalized, arm.fist).normalized
        }
        if pose.palms > 0 {
            let planted = Quat.turn(pitch: shared ? 5 : 0, yaw: pose.spin + (left ? 10 : -10)) * palmOffset
            wrist.simdOrientation = simd_slerp(wrist.simdOrientation, (local * planted).normalized, pose.palms).normalized
        }
    }
}
