import AppKit
import SceneKit
import simd
@testable import Dancify

/// Builds a stand-in for a Mixamo download: centimetres, "mixamorig" names, a T-pose, bones whose
/// Y axis runs along the limb, and a skinned body.
@MainActor
enum MixamoFixture {
    /// Joint positions in cm for a 1.78 m adult.
    static let layout: [(name: String, parent: String?, at: V3)] = {
        var l: [(String, String?, V3)] = [
            ("Hips", nil, [0, 98, 0]), ("Spine", "Hips", [0, 108, -1]), ("Spine1", "Spine", [0, 120, -1.5]), ("Spine2", "Spine1", [0, 133, -1.5]),
            ("Neck", "Spine2", [0, 149, -1]), ("Head", "Neck", [0, 156, 1]), ("HeadTop_End", "Head", [0, 178, 3]),
        ]
        for (side, s) in [("Left", Float(1)), ("Right", -1)] {
            l += [
                ("\(side)Shoulder", "Spine2", [6 * s, 145, -1]), ("\(side)Arm", "\(side)Shoulder", [18 * s, 144, -2]),
                ("\(side)ForeArm", "\(side)Arm", [46 * s, 144, -2]), ("\(side)Hand", "\(side)ForeArm", [72 * s, 144, -2]),
                ("\(side)HandIndex1", "\(side)Hand", [81 * s, 144, 0]), ("\(side)HandIndex2", "\(side)HandIndex1", [85 * s, 144, 0]),
                ("\(side)HandIndex3", "\(side)HandIndex2", [88 * s, 144, 0]),
                ("\(side)UpLeg", "Hips", [9 * s, 93, 0]), ("\(side)Leg", "\(side)UpLeg", [10 * s, 51, 0]),
                ("\(side)Foot", "\(side)Leg", [11 * s, 9, -2]), ("\(side)ToeBase", "\(side)Foot", [11 * s, 2, 10]),
            ]
        }
        return l
    }()

    static func scene(prefix: String = "mixamorig_", dancing: Bool = false, texture: NSImage? = nil) -> SCNScene {
        let scene = SCNScene()
        let armature = SCNNode()
        armature.name = "Armature"
        scene.rootNode.addChildNode(armature)

        let at = Dictionary(uniqueKeysWithValues: layout.map { ($0.name, $0.at) })
        var world: [String: simd_float4x4] = [:], nodes: [String: SCNNode] = [:]
        for bone in layout {
            // Y towards the first child, like Mixamo's own rigs.
            let child = layout.first { $0.parent == bone.name && !$0.name.contains("Shoulder") && !$0.name.contains("UpLeg") }
            let y = child.map { normalize($0.at - bone.at) } ?? V3(0, 1, 0)
            let z0 = abs(y.z) > 0.9 ? V3(0, 1, 0) : V3(0, 0, 1)
            let x = normalize(cross(y, z0)), z = cross(x, y)
            var m = simd_float4x4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(bone.at, 1))
            m.columns.3.w = 1
            world[bone.name] = m
            let node = SCNNode()
            node.name = prefix + bone.name
            (bone.parent.flatMap { nodes[$0] } ?? armature).addChildNode(node)
            node.simdTransform = (bone.parent.flatMap { world[$0] }?.inverse ?? matrix_identity_float4x4) * m
            nodes[bone.name] = node
        }

        // One skinned mesh made of a capsule or two per bone.
        func seg(_ a: String, _ b: String, _ ra: Float, _ rb: Float) -> (String, Shape) { (a, .capsule(at[a]! / 100, at[b]! / 100, ra, rb, blend: 0.03)) }
        var segments = [
            ("Head", Shape.ball(V3(0, 1.665, 0.03), V3(0.078, 0.115, 0.098), blend: 0.02)), seg("Neck", "Head", 0.055, 0.052),
            ("Spine2", .ball(V3(0, 1.36, -0.01), V3(0.165, 0.15, 0.105), blend: 0.06)), ("Spine", .ball(V3(0, 1.14, 0), V3(0.135, 0.15, 0.10), blend: 0.06)),
            ("Hips", .ball(V3(0, 0.96, 0), V3(0.16, 0.10, 0.11), blend: 0.06)),
        ]
        for s in ["Left", "Right"] {
            segments += [
                seg("\(s)Shoulder", "\(s)Arm", 0.055, 0.06), seg("\(s)Arm", "\(s)ForeArm", 0.052, 0.042), seg("\(s)ForeArm", "\(s)Hand", 0.040, 0.028),
                seg("\(s)Hand", "\(s)HandIndex1", 0.026, 0.034), seg("\(s)HandIndex1", "\(s)HandIndex3", 0.030, 0.018),
                seg("\(s)UpLeg", "\(s)Leg", 0.085, 0.058), seg("\(s)Leg", "\(s)Foot", 0.056, 0.042), seg("\(s)Foot", "\(s)ToeBase", 0.045, 0.035),
                // A heel, or they would be standing on tiptoe.
                ("\(s)Foot", .capsule(at["\(s)Foot"]! / 100, at["\(s)Foot"]! / 100 + V3(0, -0.055, -0.025), 0.042, 0.035, blend: 0.03)),
            ]
        }
        let sculpt = Sculpt(shapes: segments.map(\.1) + [Shape.box(V3(0, -1, 0), V3(2, 1, 2), round: 0).carved])
        let mesh = sculpt.mesh(cell: 0.018)
        let boneNames = layout.map(\.name).filter { $0 != "HeadTop_End" }
        var indices: [SIMD4<UInt16>] = [], weights: [SIMD4<Float>] = [], uv: [SIMD2<Float>] = []
        for p in mesh.positions {
            var best: [String: Float] = [:]
            for (bone, shape) in segments { best[bone] = min(best[bone] ?? 9, shape.distance(p)) }
            let near = best.sorted { $0.value < $1.value }.prefix(4)
            var i = SIMD4<UInt16>.zero, w = SIMD4<Float>.zero
            for (k, e) in near.enumerated() {
                i[k] = UInt16(boneNames.firstIndex(of: e.key)!)
                w[k] = exp(-(e.value - near.first!.value) / 0.02)
            }
            indices.append(i); weights.append(w / w.sum()); uv.append(SIMD2(0.5, p.y > 1.52 ? 0.1 : p.y > 1.0 ? 0.5 : 0.9))
        }
        func source<T>(_ v: [T], _ s: SCNGeometrySource.Semantic, float: Bool, n: Int, bytes: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: v.withUnsafeBytes { Data($0) }, semantic: s, vectorCount: v.count, usesFloatComponents: float,
                              componentsPerVector: n, bytesPerComponent: bytes, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let geometry = SCNGeometry(
            sources: [source(mesh.positions.map { $0 * 100 }, .vertex, float: true, n: 3, bytes: 4), source(mesh.normals, .normal, float: true, n: 3, bytes: 4),
                      source(uv, .texcoord, float: true, n: 2, bytes: 4)],
            elements: [SCNGeometryElement(data: mesh.indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: mesh.indices.count / 3, bytesPerIndex: 4)])
        let material = SCNMaterial()
        material.name = "Body"
        material.lightingModel = .phong
        material.diffuse.contents = texture ?? NSColor(srgbRed: 0.75, green: 0.55, blue: 0.42, alpha: 1)
        geometry.materials = [material]
        let body = SCNNode(geometry: geometry)
        body.name = "Body"
        body.skinner = SCNSkinner(
            baseGeometry: geometry, bones: boneNames.map { nodes[$0]! },
            boneInverseBindTransforms: boneNames.map { NSValue(scnMatrix4: SCNMatrix4(world[$0]!.inverse)) },
            boneWeights: source(weights, .boneWeights, float: true, n: 4, bytes: 4), boneIndices: source(indices, .boneIndices, float: false, n: 4, bytes: 2))
        body.skinner?.skeleton = nodes["Hips"]
        scene.rootNode.addChildNode(body)

        if dancing {
            // As if the file was saved part-way through an animation.
            nodes["LeftArm"]!.simdOrientation *= Quat(angle: 1.1, axis: normalize(V3(1, 0.3, 0)))
            nodes["RightLeg"]!.simdOrientation *= Quat(angle: 0.9, axis: V3(1, 0, 0))
            nodes["Spine1"]!.simdOrientation *= Quat(angle: 0.4, axis: V3(0, 0, 1))
        }
        return scene
    }

    /// Skin, shirt and trousers bands, so a lost texture is obvious.
    static let texture = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
        for (i, c) in [NSColor(srgbRed: 0.16, green: 0.22, blue: 0.38, alpha: 1), NSColor(srgbRed: 0.80, green: 0.25, blue: 0.22, alpha: 1), NSColor(srgbRed: 0.78, green: 0.58, blue: 0.45, alpha: 1)].enumerated() {
            c.setFill()
            NSRect(x: 0, y: [0, 19, 45][i], width: 64, height: [19, 26, 19][i]).fill()
        }
        return true
    }
}
