import AppKit
import SceneKit

enum Expression: Sendable { case neutral, happy, scared, dizzy, yawning, asleep }

/// An oval round the forehead, hair included, for tying something around it. In metres from the head joint.
struct Brow: Equatable, Sendable {
    var height: Float, halfWidth: Float, front: Float, back: Float
    /// The top of the head, for putting a hat on it. Ears, a crest or a pompom go through the hat instead of lifting it.
    var top: Float

    /// `points` are the surface of the head at rest. A ponytail doesn't count.
    init(height: Float, points: some Sequence<V3>, headSize: Float) {
        self.height = height
        halfWidth = 0; front = 0; back = 0; top = 0
        // How far each slice of the head reaches to the sides, and to the front and back.
        let slice: Float = 0.012
        var reach: [Int: SIMD2<Float>] = [:]
        for p in points where abs(p.x) < 0.3 && abs(p.z) < 0.3 {
            if p.y > height { reach[Int(p.y / slice)] = simd_max(reach[Int(p.y / slice)] ?? .zero, SIMD2(abs(p.x), abs(p.z))) }
            guard abs(p.y - height) < 0.016 else { continue }
            halfWidth = max(halfWidth, abs(p.x)); front = max(front, p.z); back = max(back, -p.z)
        }
        // Nothing sensible there: about as wide as most heads.
        if halfWidth < 0.04 || front < 0.03 { halfWidth = 0.13 * headSize; front = 0.14 * headSize; back = front }
        back = min(back, 1.2 * halfWidth)
        // A round head goes on a little above the last slice that is this wide.
        let wide = reach.filter { $0.value.min() > 0.07 * headSize }.keys.max() ?? 0
        top = max(Float(wide + 1) * slice + 0.012 * headSize, 1.3 * height)
    }
}

/// A body the stage can pose: either sculpted in code or loaded from a model file.
@MainActor
protocol Rig: AnyObject {
    var root: SCNNode { get }
    var skeleton: Skeleton { get }
    /// Joint positions of the last applied pose.
    var solved: SolvedPose { get }
    var brow: Brow { get }
    /// How far the dancer was carried across the screen since the last pose, in metres.
    var travel: V3 { get set }
    /// `dt == 0` poses the body without advancing hair, blinks or stars.
    func apply(_ pose: Pose, expression: Expression, squash: Float, dt: Float)
}

/// Stars circling a sore head.
@MainActor
final class DizzyStars {
    let node = SCNNode()
    private let headSize: Float
    private var angle: Float = 0

    init(headSize: Float) {
        self.headSize = headSize
        let path = NSBezierPath()
        for i in 0..<10 {
            let r: CGFloat = i % 2 == 0 ? 0.042 : 0.018
            let a = CGFloat(i) / 10 * 2 * .pi + .pi / 2
            let point = NSPoint(x: cos(a) * r, y: sin(a) * r)
            if i == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: 0.014)
        shape.materials = [CharacterRig.material(Finish(0xFFD740, roughness: 0.4, glow: 0.45))]
        for i in 0..<4 {
            let star = SCNNode(geometry: shape)
            let a = Float(i) / 4 * 2 * .pi
            star.simdPosition = V3(cos(a), 0, sin(a)) * 0.21 * headSize
            star.constraints = [SCNBillboardConstraint()]
            node.addChildNode(star)
        }
        node.isHidden = true
    }

    func update(_ solved: SolvedPose, visible: Bool, dt: Float) {
        node.isHidden = !visible
        guard visible else { return }
        angle += dt * 4.2
        node.simdPosition = solved[.head] + solved.rotation[Joint.head.rawValue].act(V3(0, 0.34 * headSize, 0))
        node.simdOrientation = .turn(pitch: 14) * Quat(angle: angle, axis: [0, 1, 0])
    }
}

/// Turns sculpted meshes into SceneKit nodes and poses them.
@MainActor
final class CharacterRig: Rig {
    let root = SCNNode()
    let skeleton: Skeleton
    private(set) var solved = SolvedPose()
    let brow: Brow

    private var bones: [SCNNode] = []
    private var faceNodes: [Part.Role: SCNNode] = [:]
    var travel = V3.zero
    private var hair: HairMotion?
    private var hairBones: [[SCNNode]] = []
    /// Undoes where the head was when the body was modelled.
    private var headAtRest = matrix_identity_float4x4
    private let stars: DizzyStars
    private var blinkIn: Float = 2

    init(_ character: CharacterMesh) {
        skeleton = character.skeleton
        stars = DizzyStars(headSize: character.skeleton.headSize)
        let bind = skeleton.solve(.bind), top = bind[.head]
        brow = Brow(height: 0.200 * character.skeleton.headSize, points: character.meshes.lazy.filter { $0.role == .body }.flatMap(\.mesh.positions).map { $0 - top }, headSize: character.skeleton.headSize)
        for joint in Joint.allCases {
            let node = SCNNode()
            node.name = "\(joint)"
            node.simdTransform = bind.transform(joint)
            root.addChildNode(node)
            bones.append(node)
        }
        var inverseBind = Joint.allCases.map { NSValue(scnMatrix4: SCNMatrix4(bind.transform($0).inverse)) }
        var allBones = bones
        if let strands = character.hair {
            headAtRest = bind.transform(.head).inverse
            hair = HairMotion(rest: strands.chains, spine: HairMotion.spine(bind), skull: HairMotion.skull(bind, skeleton), together: strands.chains.count)
            hairBones = HairMotion.bones(for: strands, in: root)
            allBones += hairBones.flatMap { $0 }
            inverseBind += HairMotion.inverseBind(strands).map { NSValue(scnMatrix4: SCNMatrix4($0)) }
        }

        let material = Self.palette(character.finishes)
        for part in character.meshes {
            let geometry = Self.geometry(part, colours: character.finishes.count)
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            let head = bones[Joint.head.rawValue]
            switch part.role {
            case .body:
                let count = part.boneWeights.count
                node.skinner = SCNSkinner(
                    baseGeometry: geometry, bones: allBones, boneInverseBindTransforms: inverseBind,
                    boneWeights: SCNGeometrySource(
                        data: part.boneWeights.withUnsafeBytes { Data($0) }, semantic: .boneWeights, vectorCount: count,
                        usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16),
                    boneIndices: SCNGeometrySource(
                        data: part.boneIndices.withUnsafeBytes { Data($0) }, semantic: .boneIndices, vectorCount: count,
                        usesFloatComponents: false, componentsPerVector: 4, bytesPerComponent: 2, dataOffset: 0, dataStride: 8))
                root.addChildNode(node)
            default:
                // Eyes and mouths lie on the face; their shadows would never be seen.
                node.castsShadow = false
                head.addChildNode(node)
                faceNodes[part.role] = node
            }
        }
        root.addChildNode(stars.node)
        setExpression(.happy, blinking: false)
    }

    /// `dt == 0` poses the character without advancing hair, blinks or stars.
    func apply(_ pose: Pose, expression: Expression, squash: Float, dt: Float) {
        solved = skeleton.solve(pose)
        for joint in Joint.allCases {
            let node = bones[joint.rawValue]
            node.simdPosition = solved.position[joint.rawValue]
            node.simdOrientation = solved.rotation[joint.rawValue]
        }
        root.simdScale = V3(1 + squash * 0.35, 1 - squash * 0.55, 1 + squash * 0.35)

        blinkIn -= dt
        if blinkIn < -0.11 { blinkIn = Float.random(in: 1.4...4.8) }
        setExpression(expression, blinking: blinkIn < 0)
        swingHair(dt)

        stars.update(solved, visible: expression == .dizzy, dt: dt)
    }

    private func setExpression(_ e: Expression, blinking: Bool) {
        let shut = e == .yawning || e == .asleep || blinking && (e == .neutral || e == .happy)
        show(.openEyes, !shut && e != .dizzy)
        show(.closedEyes, shut)
        show(.dizzyEyes, e == .dizzy)
        show(.smile, e == .neutral || e == .happy || e == .asleep)
        show(.openMouth, e == .scared || e == .dizzy || e == .yawning)
    }

    private func show(_ role: Part.Role, _ visible: Bool) {
        guard let node = faceNodes[role], node.isHidden == visible else { return }
        node.isHidden = !visible
    }

    private func swingHair(_ dt: Float) {
        guard hair != nil else { return }
        let head = bones[Joint.head.rawValue].simdTransform
        let placed = hair!.update(anchors: [simd_float4x4](repeating: head * headAtRest, count: hairBones.count), spine: HairMotion.spine(solved),
                                  skull: HairMotion.skull(solved, skeleton), chest: solved.rotation[Joint.chest.rawValue], travel: travel, dt: dt)
        for (nodes, places) in zip(hairBones, placed) {
            for (node, place) in zip(nodes, places) { node.simdPosition = place.position; node.simdOrientation = place.turn }
        }
    }

    private static func geometry(_ part: MergedMesh, colours: Int) -> SCNGeometry {
        let m = part.mesh
        func source(_ v: [V3], _ semantic: SCNGeometrySource.Semantic) -> SCNGeometrySource {
            SCNGeometrySource(
                data: v.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: v.count, usesFloatComponents: true,
                componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<V3>.stride)
        }
        let element = SCNGeometryElement(
            data: m.indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
            primitiveCount: m.indices.count / 3, bytesPerIndex: 4)
        let lookup = part.finish.map { SIMD2<Float>((Float($0) + 0.5) / Float(colours), 0.5) }
        let finish = SCNGeometrySource(
            data: lookup.withUnsafeBytes { Data($0) }, semantic: .texcoord, vectorCount: lookup.count, usesFloatComponents: true,
            componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8)
        return SCNGeometry(sources: [source(m.positions, .vertex), source(m.normals, .normal), finish], elements: [element])
    }

    /// One material for the whole character: each finish is a pixel in a row that vertices point at.
    private static func palette(_ finishes: [Finish]) -> SCNMaterial {
        func row(_ space: CFString, _ pixel: (Finish) -> V3) -> CGImage {
            let bytes = finishes.flatMap { f -> [UInt8] in
                let c = simd_clamp(pixel(f), .zero, .one) * 255
                return [UInt8(c.x.rounded()), UInt8(c.y.rounded()), UInt8(c.z.rounded()), 255]
            }
            return CGImage(
                width: finishes.count, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: finishes.count * 4,
                space: CGColorSpace(name: space)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        }
        func fill(_ property: SCNMaterialProperty, _ image: CGImage) {
            property.contents = image
            property.minificationFilter = .nearest
            property.magnificationFilter = .nearest
            property.mipFilter = .none
        }
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        fill(m.diffuse, row(CGColorSpace.sRGB) { $0.rgb })
        fill(m.roughness, row(CGColorSpace.linearSRGB) { V3(repeating: $0.roughness) })
        if finishes.contains(where: { $0.metalness > 0 }) {
            fill(m.metalness, row(CGColorSpace.linearSRGB) { V3(repeating: $0.metalness) })
        } else {
            m.metalness.contents = NSNumber(value: 0)
        }
        if finishes.contains(where: { $0.glow > 0 }) {
            // Glow scales light, not the stored colour, so go through linear and back.
            fill(m.emission, row(CGColorSpace.sRGB) { f in
                let linear = f.rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) } * f.glow
                return linear.map { $0 <= 0.0031308 ? $0 * 12.92 : 1.055 * pow($0, 1 / 2.4) - 0.055 }
            })
        }
        return m
    }

    static func material(_ f: Finish) -> SCNMaterial {
        let m = SCNMaterial()
        let color = NSColor(srgbRed: CGFloat(f.rgb.x), green: CGFloat(f.rgb.y), blue: CGFloat(f.rgb.z), alpha: 1)
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = NSNumber(value: f.roughness)
        m.metalness.contents = NSNumber(value: f.metalness)
        if f.glow > 0 {
            m.emission.contents = color
            m.emission.intensity = CGFloat(f.glow)
        }
        return m
    }
}

private extension V3 {
    func map(_ f: (Float) -> Float) -> V3 { V3(f(x), f(y), f(z)) }
}
