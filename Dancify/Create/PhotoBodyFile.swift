import Foundation
import SceneKit
import simd

extension PhotoBody {
    /// The person as a rigged .glb, which Dancify and other 3D programs can open.
    func glb() throws -> Data {
        let scene = scene()
        SkinBuilder.attach(scene)
        guard let skinner = scene.rootNode.childNode(withName: "Body", recursively: false)?.skinner, let inverse = skinner.boneInverseBindTransforms,
              let picture = Picture.jpeg(texture, quality: 0.93) else { throw ModelRig.Failure.unusableShape }

        var binary = Data(), views: [[String: Any]] = [], accessors: [[String: Any]] = []
        func view(_ data: Data) -> Int {
            while binary.count % 4 != 0 { binary.append(0) }
            views.append(["buffer": 0, "byteOffset": binary.count, "byteLength": data.count])
            binary.append(data)
            return views.count - 1
        }
        /// 5126 is a float, 5125 and 5123 are whole numbers of 4 and 2 bytes.
        func add(_ data: Data, _ component: Int, _ type: String, _ count: Int, _ more: [String: Any] = [:]) -> Int {
            accessors.append(["bufferView": view(data), "componentType": component, "count": count, "type": type].merging(more) { $1 })
            return accessors.count - 1
        }
        func bytes<T>(_ v: [T]) -> Data { v.withUnsafeBytes { Data($0) } }
        func flat(_ v: [V3]) -> [Float] { v.flatMap { [$0.x, $0.y, $0.z] } }

        var low = V3(repeating: .infinity), high = -low
        for p in mesh.positions { low = simd_min(low, p); high = simd_max(high, p) }
        let count = mesh.positions.count
        let attributes = [
            "POSITION": add(bytes(flat(mesh.positions)), 5126, "VEC3", count, ["min": [low.x, low.y, low.z].map(Double.init), "max": [high.x, high.y, high.z].map(Double.init)]),
            "NORMAL": add(bytes(flat(mesh.normals)), 5126, "VEC3", count),
            "TEXCOORD_0": add(bytes(uv), 5126, "VEC2", count),
            "JOINTS_0": add(skinner.boneIndices.data, 5123, "VEC4", count),
            "WEIGHTS_0": add(skinner.boneWeights.data, 5126, "VEC4", count),
        ]
        let triangles = add(bytes(mesh.indices), 5125, "SCALAR", mesh.indices.count)
        let binds = add(bytes(inverse.map { simd_float4x4($0.scnMatrix4Value) }), 5126, "MAT4", inverse.count)
        let image = view(picture)

        var nodes: [[String: Any]] = bones.enumerated().map { i, bone in
            let at = bone.at - (bone.parent.map { bones[$0].at } ?? .zero), children = bones.indices.filter { bones[$0].parent == i }
            var node: [String: Any] = ["name": bone.name, "translation": [at.x, at.y, at.z].map(Double.init)]
            if !children.isEmpty { node["children"] = children }
            return node
        }
        nodes.append(["name": "Body", "mesh": 0, "skin": 0])
        let joints = try skinner.bones.map { bone -> Int in
            guard let i = bones.firstIndex(where: { $0.name == bone.name }) else { throw ModelRig.Failure.unusableShape }
            return i
        }

        while binary.count % 4 != 0 { binary.append(0) }
        let json: [String: Any] = [
            "asset": ["version": "2.0", "generator": "Dancify"], "scene": 0, "scenes": [["nodes": [0, nodes.count - 1]]], "nodes": nodes,
            "meshes": [["primitives": [["attributes": attributes, "indices": triangles, "material": 0]]]],
            "skins": [["joints": joints, "inverseBindMatrices": binds, "skeleton": 0]],
            "materials": [["name": "Person", "doubleSided": true, "pbrMetallicRoughness": ["baseColorTexture": ["index": 0], "metallicFactor": 0, "roughnessFactor": 0.8]]],
            "textures": [["source": 0]], "images": [["bufferView": image, "mimeType": "image/jpeg"]],
            "accessors": accessors, "bufferViews": views, "buffers": [["byteLength": binary.count]],
        ]
        var text = try JSONSerialization.data(withJSONObject: json, options: .sortedKeys)
        while text.count % 4 != 0 { text.append(0x20) }
        func word(_ i: Int) -> Data { withUnsafeBytes(of: UInt32(i).littleEndian) { Data($0) } }
        return word(0x4654_6C67) + word(2) + word(28 + text.count + binary.count) + word(text.count) + word(0x4E4F_534A) + text + word(binary.count) + word(0x004E_4942) + binary
    }

    /// The body and its skeleton side by side, not yet attached to each other.
    private func scene() -> SCNScene {
        let scene = SCNScene()
        var nodes: [SCNNode] = []
        for bone in bones {
            let node = SCNNode()
            node.name = bone.name
            node.simdPosition = bone.at - (bone.parent.map { bones[$0].at } ?? .zero)
            (bone.parent.map { nodes[$0] } ?? scene.rootNode).addChildNode(node)
            nodes.append(node)
        }
        func source<T>(_ v: [T], _ semantic: SCNGeometrySource.Semantic) -> SCNGeometrySource {
            SCNGeometrySource(data: v.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: v.count, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let body = SCNNode(geometry: SCNGeometry(
            sources: [source(mesh.positions, .vertex), source(mesh.normals, .normal)],
            elements: [SCNGeometryElement(data: mesh.indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: mesh.indices.count / 3, bytesPerIndex: 4)]))
        body.name = "Body"
        scene.rootNode.addChildNode(body)
        return scene
    }
}
