import AppKit
import Foundation
import SceneKit
import Testing
import simd
@testable import Dancify

/// Writes .glb files the way exporters do, following the published glTF 2.0 layout.
@MainActor
private final class GLBWriter {
    var json: [String: Any] = ["asset": ["version": "2.0", "generator": "Dancify tests"]]
    var binary = Data()
    var views: [[String: Any]] = [], accessors: [[String: Any]] = []

    func view(_ data: Data, stride: Int? = nil) -> Int {
        while binary.count % 4 != 0 { binary.append(0) }
        var v: [String: Any] = ["buffer": 0, "byteOffset": binary.count, "byteLength": data.count]
        if let stride { v["byteStride"] = stride }
        views.append(v)
        binary.append(data)
        return views.count - 1
    }
    func add<T>(_ v: [T], _ component: Int, _ type: String, count: Int, normalized: Bool = false) -> Int {
        var a: [String: Any] = ["bufferView": view(v.withUnsafeBytes { Data($0) }), "componentType": component, "count": count, "type": type]
        if normalized { a["normalized"] = true }
        accessors.append(a)
        return accessors.count - 1
    }
    func finish() throws -> Data {
        json["bufferViews"] = views; json["accessors"] = accessors
        while binary.count % 4 != 0 { binary.append(0) }
        json["buffers"] = [["byteLength": binary.count]]
        var text = try JSONSerialization.data(withJSONObject: json)
        while text.count % 4 != 0 { text.append(0x20) }
        func word(_ i: Int) -> Data { withUnsafeBytes(of: UInt32(i).littleEndian) { Data($0) } }
        return word(0x4654_6C67) + word(2) + word(28 + text.count + binary.count) + word(text.count) + word(0x4E4F_534A) + text + word(binary.count) + word(0x004E_4942) + binary
    }
}

@MainActor
@Suite struct GLBTests {
    private func temp() throws -> URL {
        let url = URL.cachesDirectory.appending(path: "DancifyTests/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private func numbers(_ s: SCNGeometrySource) -> [Float] {
        s.data.withUnsafeBytes { raw in
            (0..<s.vectorCount).flatMap { i in (0..<s.componentsPerVector).map { c in
                let at = s.dataOffset + i * s.dataStride + c * s.bytesPerComponent
                return s.usesFloatComponents ? raw.loadUnaligned(fromByteOffset: at, as: Float.self) : Float(raw.loadUnaligned(fromByteOffset: at, as: UInt16.self))
            } }
        }
    }

    /// The Mixamo stand-in as a .glb. `packed` uses byte weights and joints; `film` adds an animation.
    private func person(packed: Bool = false, body: Bool = true, clip: String? = nil, seconds: Double = 0, _ film: ((Double) -> Pose)? = nil) throws -> Data {
        let w = GLBWriter(), scene = MixamoFixture.scene()
        let skin = scene.rootNode.childNode(withName: "Body", recursively: true)!, skinner = skin.skinner!, shape = skin.geometry!
        let armature = scene.rootNode.childNode(withName: "Armature", recursively: true)!
        var list: [SCNNode] = []
        armature.enumerateHierarchy { n, _ in list.append(n) }
        func at(_ n: SCNNode) -> Int { list.firstIndex { $0 === n }! }
        func columns(_ m: simd_float4x4) -> [Float] { [m.columns.0, m.columns.1, m.columns.2, m.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] } }
        var nodes: [[String: Any]] = list.map { n in
            let q = n.simdOrientation, t = n.simdPosition
            var d: [String: Any] = ["name": n.name!, "translation": [t.x, t.y, t.z].map(Double.init), "rotation": [q.imag.x, q.imag.y, q.imag.z, q.real].map(Double.init)]
            if !n.childNodes.isEmpty { d["children"] = n.childNodes.map(at) }
            return d
        }
        nodes[0]["scale"] = [0.01, 0.01, 0.01]
        if body {
            let p = numbers(shape.sources(for: .vertex)[0]), count = p.count / 3
            let weights = numbers(skinner.boneWeights), joints = numbers(skinner.boneIndices)
            var attributes = [
                "POSITION": w.add(p, 5126, "VEC3", count: count), "NORMAL": w.add(numbers(shape.sources(for: .normal)[0]), 5126, "VEC3", count: count),
                "TEXCOORD_0": w.add(numbers(shape.sources(for: .texcoord)[0]), 5126, "VEC2", count: count),
            ]
            if packed {
                attributes["JOINTS_0"] = w.add(joints.map { UInt8($0) }, 5121, "VEC4", count: count)
                attributes["WEIGHTS_0"] = w.add(weights.map { UInt8(($0 * 255).rounded()) }, 5121, "VEC4", count: count, normalized: true)
            } else {
                attributes["JOINTS_0"] = w.add(joints.map { UInt16($0) }, 5123, "VEC4", count: count)
                attributes["WEIGHTS_0"] = w.add(weights, 5126, "VEC4", count: count)
            }
            let element = shape.elements[0], n = element.primitiveCount * 3
            let index = element.data.withUnsafeBytes { raw in (0..<n).map { raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) } }
            let png = NSBitmapImageRep(data: MixamoFixture.texture.tiffRepresentation!)!.representation(using: .png, properties: [:])!
            w.json["images"] = [["bufferView": w.view(png), "mimeType": "image/png"]]
            w.json["textures"] = [["source": 0]]
            w.json["materials"] = [["name": "Body", "pbrMetallicRoughness": ["baseColorTexture": ["index": 0], "metallicFactor": 0, "roughnessFactor": 0.8]]]
            w.json["meshes"] = [["primitives": [["attributes": attributes, "indices": w.add(index, 5125, "SCALAR", count: n), "material": 0]]]]
            let inverse = skinner.boneInverseBindTransforms!.flatMap { columns(simd_float4x4($0.scnMatrix4Value)) }
            w.json["skins"] = [["joints": skinner.bones.map(at), "inverseBindMatrices": w.add(inverse, 5126, "MAT4", count: skinner.bones.count)]]
            nodes.append(["name": "Body", "mesh": 0, "skin": 0])
        }
        w.json["nodes"] = nodes
        w.json["scenes"] = [["nodes": body ? [0, nodes.count - 1] : [0]]]
        w.json["scene"] = 0

        if let film {
            // Film a rig performing the poses, bone by bone, relative to each parent like any exporter.
            let rig = try ModelRig(scene: MixamoFixture.scene()), count = Int(seconds * 30), bones = list.dropFirst()
            let actors = bones.map { b in rig.root.childNode(withName: b.name!, recursively: true)! }
            var turns = [[Float]](repeating: [], count: actors.count), hips: [Float] = []
            for f in 0..<count {
                rig.apply(film(Double(f) / 30), expression: .neutral, squash: 0, dt: 0)
                for (i, a) in actors.enumerated() { let v = a.simdOrientation.vector * (f % 2 == 0 ? 1 : -1); turns[i] += [v.x, v.y, v.z, v.w] }
                let p = actors[0].simdPosition
                hips += [p.x, p.y, p.z]
            }
            // Starts at 2 s, as clips cut from longer takes do.
            let time = w.add((0..<count).map { 2 + Float($0) / 30 }, 5126, "SCALAR", count: count)
            var samplers: [[String: Any]] = [["input": time, "output": w.add(hips, 5126, "VEC3", count: count)]]
            var channels: [[String: Any]] = [["sampler": 0, "target": ["node": 1, "path": "translation"]]]
            for i in actors.indices {
                samplers.append(["input": time, "output": w.add(turns[i], 5126, "VEC4", count: count), "interpolation": "LINEAR"])
                channels.append(["sampler": i + 1, "target": ["node": i + 1, "path": "rotation"]])
            }
            w.json["animations"] = [["name": clip ?? "mixamo.com", "channels": channels, "samplers": samplers]]
        }
        return try w.finish()
    }

    private func importing(_ data: Data, _ name: String = "street_dancer.glb") async throws -> SCNScene {
        let source = try temp(), library = try temp()
        defer { [source, library].forEach { try? FileManager.default.removeItem(at: $0) } }
        let file = source.appending(path: name)
        try data.write(to: file)
        if let keep = ProcessInfo.processInfo.environment["FIXTURE_DIR"] { try? data.write(to: URL(fileURLWithPath: keep).appending(path: "glb-\(data.count).glb")) }
        let model = try ModelLibrary.copyIn(file, to: library)
        #expect(model.name == "Street Dancer" && model.file == "model.glb")
        return try await ModelLibrary.scene(library.appending(path: "\(model.id)/\(model.file)"))
    }

    @Test(arguments: [false, true])
    func aPersonImportsAndFollowsEveryMove(packed: Bool) async throws {
        let rig = try ModelRig(scene: try await importing(person(packed: packed)))
        let pairs: [(Joint, String, Float)] = [(.footL, "LeftFoot", 0.02), (.footR, "RightFoot", 0.02), (.handL, "LeftHand", 0.05), (.handR, "RightHand", 0.05), (.head, "Head", 0.05)]
        for move in Move.allCases {
            for i in 0..<16 {
                rig.apply(move.pose(beat: Double(i) * 0.37, energy: 0.8), expression: .happy, squash: 0, dt: 0)
                for (joint, name, slack) in pairs {
                    let bone = rig.root.childNode(withName: "mixamorig_" + name, recursively: true)!
                    #expect(distance(rig.root.simdConvertPosition(.zero, from: bone), rig.solved[joint]) < slack, "\(move) \(joint)")
                }
            }
        }
    }

    /// The same picture must come out whether the person arrived as .glb or straight from memory.
    @Test func looksLikeTheOriginal() async throws {
        func picture(_ scene: SCNScene) throws -> NSBitmapImageRep {
            let stage = StageScene(rig: try ModelRig(scene: scene))
            stage.update(Move.disco.pose(beat: 1.2, energy: 0.8), expression: .neutral, squash: 0, height: 0, dt: 0)
            return NSBitmapImageRep(data: Snapshot.render(stage, side: 200).tiffRepresentation!)!
        }
        let a = try picture(MixamoFixture.scene(texture: MixamoFixture.texture)), b = try picture(try await importing(person()))
        var gap = 0.0, covered = 0.0
        for x in stride(from: 0, to: a.pixelsWide, by: 2) {
            for y in stride(from: 0, to: a.pixelsHigh, by: 2) {
                let p = a.colorAt(x: x, y: y)!, q = b.colorAt(x: x, y: y)!
                guard p.alphaComponent > 0.5 || q.alphaComponent > 0.5 else { continue }
                covered += 1
                gap += Double(abs(p.redComponent - q.redComponent) + abs(p.greenComponent - q.greenComponent) + abs(p.blueComponent - q.blueComponent) + abs(p.alphaComponent - q.alphaComponent)) / 4
            }
        }
        #expect(covered > 300 && gap / covered < 0.04, "differs by \(gap / covered) over \(covered) points")
    }

    @Test func aDanceImports() async throws {
        let bpm = 110.0
        for body in [false, true] {
            let scene = try await importing(person(body: body, seconds: 8) { Move.salsaTurn.pose(beat: $0 * bpm / 60, energy: 0.8) })
            #expect(RecordedDance.hasMotion(scene))
            let dance = try RecordedDance(scene: scene, name: "Dance"), skeleton = Skeleton(p: Proportions())
            #expect(abs(dance.length - 8) < 0.2)
            var worst: Float = 0
            for i in 0..<200 {
                let t = Double(i) / 30
                let got = skeleton.solve(dance.pose(beat: (t - dance.firstBeat) * dance.bpm / 60, tempo: dance.bpm)), want = skeleton.solve(Move.salsaTurn.pose(beat: t * bpm / 60, energy: 0.8))
                for j in [Joint.handL, .handR, .footL, .footR, .head, .chest] {
                    worst = max(worst, distance(got[j] - V3(got[.hips].x, 0, got[.hips].z), want[j] - V3(want[.hips].x, 0, want[.hips].z)))
                }
            }
            #expect(worst < 0.14, "off by \(worst) m")
        }
    }

    @Test func aWalkThatComesWithAPersonIsNotADance() async throws {
        let scene = try await importing(person(clip: "Walking_A", seconds: 3) { Pastime.walking(Float($0), amount: 1) })
        #expect(!RecordedDance.hasMotion(scene))
        _ = try ModelRig(scene: scene)
    }

    @Test func damagedFilesAreRefusedNotFatal() throws {
        let good = try person()
        #expect(throws: GLBReader.Failure.damaged) { _ = try GLBReader(Data()) }
        #expect(throws: GLBReader.Failure.damaged) { _ = try GLBReader(Data("not a model at all".utf8)) }
        #expect(throws: GLBReader.Failure.damaged) { _ = try GLBReader(good.prefix(good.count / 2)) }
        var old = good; old[4] = 1
        #expect(throws: GLBReader.Failure.oldVersion) { _ = try GLBReader(old) }

        let folder = try temp()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "a.glb")
        func refuses(_ change: (GLBWriter) -> Void) throws -> GLBReader.Failure? {
            let w = GLBWriter()
            let p = w.add([Float](repeating: 0.5, count: 9), 5126, "VEC3", count: 3), i = w.add([UInt16](arrayLiteral: 0, 1, 2), 5123, "SCALAR", count: 3)
            w.json["nodes"] = [["mesh": 0]]
            w.json["meshes"] = [["primitives": [["attributes": ["POSITION": p], "indices": i]]]]
            change(w)
            try w.finish().write(to: file)
            do { _ = try GLBReader.scene(file); return nil } catch let e as GLBReader.Failure { return e }
        }
        #expect(try refuses { _ in } == nil)
        #expect(try refuses { $0.accessors[0]["count"] = 4000 } == .damaged)
        #expect(try refuses { $0.accessors[0]["byteOffset"] = -400 } == .damaged)
        #expect(try refuses { $0.accessors[0]["count"] = 2 } == .damaged)                 // an index points past the end
        #expect(try refuses { $0.accessors[0]["bufferView"] = 9 } == .damaged)
        #expect(try refuses { $0.json["nodes"] = [["children": [1]], ["children": [0]]] } == .damaged)
        #expect(try refuses { $0.json["extensionsRequired"] = ["KHR_draco_mesh_compression"] } == .compressed)
    }

    /// Bone names as other tools write them, and legs that hang from a pelvis beside the spine.
    @Test func otherSkeletonsAreRecognised() throws {
        let plain = ["Hips": "Hip", "LeftUpLeg": "L_Thigh", "LeftLeg": "L_Calf", "LeftFoot": "L_Foot", "RightUpLeg": "R_Thigh", "RightLeg": "R_Calf", "RightFoot": "R_Foot",
                     "LeftArm": "L_Upperarm", "LeftForeArm": "L_Forearm", "LeftHand": "L_Hand", "RightArm": "R_Upperarm", "RightForeArm": "R_Forearm", "RightHand": "R_Hand"]
        let biped = plain.mapValues { "Bip001 " + $0.replacing("_", with: " ") }.merging(["Neck": "Bip001 Neck", "Head": "Bip001 Head"]) { a, _ in a }
        let vrm = ["Hips": "J_Bip_C_Hips", "Neck": "J_Bip_C_Neck", "Head": "J_Bip_C_Head", "LeftUpLeg": "J_Bip_L_UpperLeg", "LeftLeg": "J_Bip_L_LowerLeg", "LeftFoot": "J_Bip_L_Foot",
                   "RightUpLeg": "J_Bip_R_UpperLeg", "RightLeg": "J_Bip_R_LowerLeg", "RightFoot": "J_Bip_R_Foot", "LeftArm": "J_Bip_L_UpperArm", "LeftForeArm": "J_Bip_L_LowerArm", "LeftHand": "J_Bip_L_Hand",
                   "RightArm": "J_Bip_R_UpperArm", "RightForeArm": "J_Bip_R_LowerArm", "RightHand": "J_Bip_R_Hand"]
        for (label, names) in [("plain", plain), ("biped", biped), ("vrm", vrm)] {
            let scene = MixamoFixture.scene(prefix: "")
            if label == "plain" {
                let hips = scene.rootNode.childNode(withName: "Hips", recursively: true)!, pelvis = SCNNode()
                pelvis.name = "Pelvis"
                for side in ["Left", "Right"] { pelvis.addChildNode(hips.childNode(withName: side + "UpLeg", recursively: false)!) }
                hips.addChildNode(pelvis)
            }
            scene.rootNode.enumerateHierarchy { n, _ in if let name = n.name, let other = names[name] { n.name = other } }
            let rig = try ModelRig(scene: scene)
            rig.apply(Move.groove.pose(beat: 1, energy: 1), expression: .neutral, squash: 0, dt: 0)
            let foot = rig.root.childNode(withName: names["LeftFoot"]!, recursively: true)!
            #expect(distance(rig.root.simdConvertPosition(.zero, from: foot), rig.solved[.footL]) < 0.02, "\(label)")
        }
    }
}
