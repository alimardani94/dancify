import SceneKit
import simd
@testable import Dancify

/// Bodies with something particular about them, for tests that no dancer in the gallery is right for.
@MainActor
enum SampleBodies {
    /// The Mixamo stand-in in a short, closed skirt that is a mesh of its own. Centimetres, like the rest of it.
    static func skirted() -> SCNScene {
        let scene = MixamoFixture.scene(), sides = 32, rows = 8, bones = ["Hips", "LeftUpLeg", "RightUpLeg"]
        func rim(_ row: Int, _ i: Int) -> V3 {
            let t = Float(row) / Float(rows), a = 2 * .pi * Float(i % sides) / Float(sides), r: Float = 17 + 5 * t
            return V3(r * sin(a), 100 - 30 * t, r * cos(a))
        }
        var points: [V3] = [], triangles: [Int32] = []
        for row in 0...rows { for i in 0..<sides { points.append(rim(row, i)) } }
        for row in 0..<rows { for i in 0..<sides {
            let a = Int32(row * sides + i), b = Int32(row * sides + (i + 1) % sides), c = a + Int32(sides), d = b + Int32(sides)
            triangles += [a, c, b, b, c, d]
        } }
        // The underside is a fan. As in many downloads, every triangle has a centre of its own.
        for i in 0..<sides {
            triangles += [Int32(points.count), Int32(rows * sides + (i + 1) % sides), Int32(rows * sides + i)]
            points.append(V3(0, 73, 0))
        }
        // It hangs from the hips, and follows the nearest leg further down.
        let weights = points.map { p -> SIMD4<Float> in
            let legs = 0.7 * smooth((100 - p.y) / 30), left = smooth((p.x + 8) / 16)
            return SIMD4(1 - legs, legs * left, legs * (1 - left), 0)
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points.map { SCNVector3($0) })], elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)])
        let cloth = SCNMaterial(), node = SCNNode(geometry: geometry), body = scene.rootNode.childNode(withName: "Body", recursively: true)!.skinner!
        cloth.name = "Skirt"
        geometry.materials = [cloth]
        node.name = "Skirt"
        scene.rootNode.addChildNode(node)
        let used = bones.map { name in body.bones.firstIndex { $0.name == "mixamorig_" + name }! }
        LooseParts.replaceSkin(node, geometry, body, used.map { body.bones[$0] }, used.map { body.boneInverseBindTransforms![$0] }, weights, points.map { _ in SIMD4(0, 1, 2, 0) })
        return scene
    }

    /// The bride with one joint for the four fingers of a hand, and a thumb that belongs to the wrist, as in simpler rigs.
    static func simpleHands() async throws -> SCNScene {
        let scene = try await ModelLibrary.scene(CastFile.of("cast-bride")!.url)
        for node in scene.rootNode.childNodes(passingTest: { n, _ in n.skinner != nil }) {
            let skin = node.skinner!, geometry = node.geometry ?? skin.baseGeometry!
            guard var skinning = SkinWeights(skin, count: skin.boneWeights.vectorCount) else { throw ModelLibrary.Failure.unreadable }
            var becomes = skin.bones.indices.map(UInt16.init), binds = skin.boneInverseBindTransforms!
            for side in ["left", "right"] {
                func find(_ name: String) -> UInt16 { UInt16(skin.bones.firstIndex { ModelRig.plainName($0.name ?? "") == name }!) }
                let hand = find(side + "hand"), shared = find(side + "handmiddle1")
                // A shorter palm, so that her slim thumb stands out from it. Nothing moves: the bind goes along.
                let knuckle = skin.bones[Int(shared)], before = knuckle.simdTransform
                knuckle.simdPosition *= 0.88
                binds[Int(shared)] = NSValue(scnMatrix4: SCNMatrix4(knuckle.simdTransform.inverse * before * simd_float4x4(binds[Int(shared)].scnMatrix4Value)))
                for (i, bone) in skin.bones.enumerated() where i != Int(hand) && i != Int(shared) {
                    let name = ModelRig.plainName(bone.name ?? "")
                    guard name.hasPrefix(side + "hand") else { continue }
                    becomes[i] = name.contains("thumb") ? hand : shared
                }
            }
            for i in skinning.indices.indices { for k in 0..<4 { skinning.indices[i][k] = becomes[Int(skinning.indices[i][k])] } }
            LooseParts.replaceSkin(node, geometry, skin, skin.bones, binds, skinning.weights, skinning.indices)
            for (i, bone) in skin.bones.enumerated() where Int(becomes[i]) != i {
                bone.name = "unused"
                bone.removeFromParentNode()
                scene.rootNode.addChildNode(bone)
            }
        }
        return scene
    }

    /// Two different people whose outline can be measured: the officer, and the Mixamo stand-in.
    nonisolated static let measurable = ["cast-officer", "stand-in"]
    static func measurable(_ id: String) async throws -> SCNScene {
        guard let file = CastFile.of(id) else { return MixamoFixture.scene(texture: MixamoFixture.texture) }
        return try await ModelLibrary.scene(file.url)
    }
}
