import AppKit
import SceneKit
import Testing
import simd
@testable import Dancify

/// The realistic people who come with Dancify, and what is done to make downloads like them usable.
@MainActor
@Suite struct CastTests {
    /// Where every point of the model's skin is right now.
    private func skin(_ root: SCNNode, of isWanted: (SCNNode) -> Bool = { _ in true },
                      restVertex: (V3) -> Bool = { _ in true }, _ use: (_ point: V3, _ bone: SCNNode) -> Void) {
        for node in root.childNodes(passingTest: { n, _ in n.skinner != nil }) where isWanted(node) {
            guard let s = node.skinner, let shape = (node.geometry ?? s.baseGeometry).flatMap({ MeshShape($0, place: matrix_identity_float4x4) }) else { continue }
            let places = zip(s.bones, s.boneInverseBindTransforms!).map { bone, inverse in
                root.simdConvertTransform(matrix_identity_float4x4, from: bone) * simd_float4x4(inverse.scnMatrix4Value) * simd_float4x4(s.baseGeometryBindTransform)
            }
            let ws = s.boneWeights, js = s.boneIndices
            ws.data.withUnsafeBytes { w in js.data.withUnsafeBytes { j in
                for (i, p) in shape.points.enumerated() where restVertex(p) {
                    var at = V3.zero, total: Float = 0, best = (bone: 0, weight: Float(0))
                    for k in 0..<min(ws.componentsPerVector, js.componentsPerVector) {
                        let v = w.loadUnaligned(fromByteOffset: ws.dataOffset + i * ws.dataStride + k * 4, as: Float.self), o = js.dataOffset + i * js.dataStride + k * js.bytesPerComponent
                        let b = js.bytesPerComponent == 1 ? Int(j[o]) : Int(j.loadUnaligned(fromByteOffset: o, as: UInt16.self))
                        guard v > 0 else { continue }
                        let q = places[b] * SIMD4(p, 1)
                        at += V3(q.x, q.y, q.z) * v; total += v
                        if v > best.weight { best = (b, v) }
                    }
                    if total > 0 { use(at / total, s.bones[best.bone]) }
                }
            } }
        }
    }

    @Test func theHemDropsWhenHeldByTheFeet() async throws {
        guard case let .model(model)? = CharacterSpec.realistic.first(where: { $0.id == "cast-elara" })?.look else {
            Issue.record("Missing red dress fixture")
            return
        }
        let rig = try ModelRig(scene: try await ModelLibrary.scene(model.url))
        func heights() -> [Float] {
            var values: [Float] = []
            skin(rig.root) { point, bone in
                if bone.name?.hasPrefix("hem-") == true { values.append(point.y - rig.solved[.hips].y) }
            }
            return values
        }
        let rest = heights()
        let low = try #require(rest.min())
        let edge = rest.indices.filter { rest[$0] < low + 0.025 }
        #expect(edge.count > 5)
        for k in 1...120 {
            var p = Pose.standing
            p.rotateWhole(.turn(roll: min(180, Float(k) * 4)), about: V3(0, 0.97, 0))
            rig.apply(p, expression: .neutral, squash: 0, dt: 1 / 60)
        }
        let inverted = heights()
        // The underside is a fan. No centre vertex should spike through the hem.
        var radii: [Float] = []
        skin(rig.root, restVertex: { hypot($0.x, $0.z) < 0.002 && (0.70...0.76).contains($0.y) }) { point, _ in
            let offset = point - rig.solved[.hips]
            radii.append(hypot(offset.x, offset.z))
        }
        #expect(radii.count > 10)
        #expect(radii.allSatisfy { $0 < 0.06 }, "Furthest centre point: \(radii.max() ?? 0)")
        // Check the actual bottom edge, not just the rotations of helper bones.
        #expect(edge.allSatisfy { inverted[$0] < -low - 0.06 })
        for _ in 0..<120 { rig.apply(.standing, expression: .neutral, squash: 0, dt: 1 / 60) }
        let settled = heights()
        #expect(edge.allSatisfy { abs(settled[$0] - rest[$0]) < 0.005 })
    }

    @Test(arguments: CharacterSpec.realistic.map(\.id))
    func everyoneInTheCastDances(id: String) async throws {
        let spec = try #require(CharacterSpec.realistic.first { $0.id == id })
        guard case let .model(model) = spec.look else { Issue.record("not a model"); return }
        #expect(model.isBuiltIn && NSImage(contentsOf: model.thumbnail) != nil)
        let rig = try ModelRig(scene: try await ModelLibrary.scene(model.url)), joints = try ModelRig.bones(in: rig.root)
        #expect(!rig.root.childNodes(passingTest: { n, _ in n.skinner != nil }).isEmpty)
        for move in Move.allCases { for i in 0..<8 {
            rig.apply(move.pose(beat: Double(i) * 0.37, energy: 0.8), expression: .happy, squash: 0, dt: 0)
            for (joint, slack) in [(Joint.footL, Float(0.02)), (.footR, 0.02), (.shinL, 0.02), (.handL, 0.05), (.handR, 0.05), (.head, 0.05)] {
                let gap = distance(rig.root.simdConvertPosition(.zero, from: joints[joint]!), rig.solved[joint])
                #expect(gap < slack, "\(id) \(move) \(joint) is \(gap) m off")
            }
        } }
        // Standing: heel and ball of both feet on the floor, nothing under it, nothing left behind.
        rig.apply(.standing, expression: .neutral, squash: 0, dt: 0)
        for foot in [Joint.footL, .footR] {
            var points: [V3] = []
            skin(rig.root) { p, bone in if sequence(first: bone, next: \.parent).contains(where: { $0 === joints[foot]! }) { points.append(p) } }
            let ankle = rig.solved[foot], out = rig.solved.rotation[foot.rawValue].act(V3(0, 0, 1)), along = points.map { dot($0 - ankle, normalize(V3(out.x, 0, out.z))) }
            let near = try #require(along.min()), far = try #require(along.max())
            let heel = zip(points, along).filter { $1 < near + 0.3 * (far - near) }.map(\.0.y).min()!, ball = zip(points, along).filter { $1 > near + 0.55 * (far - near) }.map(\.0.y).min()!
            #expect(abs(heel) < 0.03 && abs(ball) < 0.03, "\(id) \(foot): heel \(heel), ball \(ball)")
        }
        // In a stretch, every point stays with the bone it belongs to.
        rig.apply(Move.handsUp.pose(beat: 1.25, energy: 1), expression: .neutral, squash: 0, dt: 0)
        let hands = [Joint.handL, .handR].map { (joints[$0]!, rig.solved[$0]) }
        var furthest: Float = 0, count = 0
        skin(rig.root) { p, bone in
            for (hand, at) in hands where sequence(first: bone, next: \.parent).contains(where: { $0 === hand }) { furthest = max(furthest, distance(p, at)); count += 1 }
        }
        #expect(count > 100 && furthest < 0.28, "\(id): \(count) points up to \(furthest) m from the wrist")
    }

    /// Arms go up, shoulders with them, and the ribs stay where they are.
    @Test(arguments: CharacterSpec.realistic.map(\.id))
    func armpitsDoNotStretch(id: String) async throws {
        guard case let .model(model)? = CharacterSpec.realistic.first(where: { $0.id == id })?.look else { Issue.record("not a model"); return }
        let rig = try ModelRig(scene: try await ModelLibrary.scene(model.url)), joints = try ModelRig.bones(in: rig.root)
        var spine: [SCNNode] = []
        for n in sequence(first: joints[.chest]!, next: \.parent) { spine.append(n); if n === joints[.hips]! { break } }
        func pose(_ arm: ArmTarget) -> (points: [V3], isTrunk: [Bool], shoulders: [Float]) {
            var p = Pose.standing, points: [V3] = [], isTrunk: [Bool] = []
            p.armL = arm; p.armR = arm
            rig.apply(p, expression: .neutral, squash: 0, dt: 0)
            skin(rig.root) { at, bone in points.append(at); isTrunk.append(spine.contains { $0 === bone }) }
            // What is measured is where the model's own bones are, not where they should be.
            return (points, isTrunk, [Joint.armL, .armR].map { rig.root.simdConvertPosition(.zero, from: joints[$0]!).y })
        }
        let down = pose(ArmTarget(0.35, -0.9, 0.1)), up = pose(ArmTarget(0.35, 0.9, 0.1)), armpit = down.shoulders[0] - 0.14
        for (low, high) in zip(down.shoulders, up.shoulders) { #expect(high - low > 0.03 && high - low < 0.09, "\(id): shoulder up by \(high - low) m") }
        var worst: Float = 0, count = 0
        for i in down.points.indices where down.isTrunk[i] && down.points[i].y < armpit { worst = max(worst, distance(down.points[i], up.points[i])); count += 1 }
        #expect(count > 500 && worst < 0.03, "\(id): of \(count) points on the trunk one moves \(worst) m")
    }

    /// Looking down moves the chin, not the skin inside the collar: that would come out through it.
    @Test func theNeckStaysInItsCollar() async throws {
        guard case let .model(model)? = CharacterSpec.realistic.first(where: { $0.id == "cast-officer" })?.look else { Issue.record("not a model"); return }
        let rig = try ModelRig(scene: try await ModelLibrary.scene(model.url))
        func has(_ names: Set<String>) -> (SCNNode) -> Bool { { n in n.geometry?.materials.contains { names.contains($0.name ?? "") } ?? false } }
        // The turtleneck.
        let isShirt = has(["default.002"]), isBody = has(["Body", "Face", "Head"])
        // Only what is still drawn counts.
        var drawn: [Bool] = []
        for node in rig.root.childNodes(passingTest: { n, _ in n.skinner != nil }) where isBody(node) {
            let geometry = try #require(node.geometry), shape = try #require(MeshShape(geometry, place: matrix_identity_float4x4)), used = Set(shape.triangles.flatMap { [$0.x, $0.y, $0.z] })
            drawn += shape.points.indices.map { used.contains(Int32($0)) }
        }
        func pose(_ down: Float) -> (body: [V3], shirt: [V3]) {
            var p = Pose.standing, body: [V3] = [], shirt: [V3] = []
            p.neck = .turn(pitch: down * 0.4); p.head = .turn(pitch: down * 0.6)
            rig.apply(p, expression: .neutral, squash: 0, dt: 0)
            skin(rig.root, of: isBody) { at, _ in body.append(at) }
            skin(rig.root, of: isShirt) { at, _ in shirt.append(at) }
            return (body, shirt)
        }
        let ahead = pose(0), middle = rig.solved[.neck], down = pose(30)
        let collar = try #require(rig.root.childNodes(passingTest: { n, _ in n.skinner != nil && isShirt(n) }).first?.geometry)
        let cloth = try #require(MeshShape(collar, place: matrix_identity_float4x4)).triangles.map { SIMD3<Int>(Int($0.x), Int($0.y), Int($0.z)) }
        #expect(drawn.count == ahead.body.count)
        /// How far a point is outside a bit of cloth, if it is in front of or behind it at all.
        func out(_ p: V3, _ t: SIMD3<Int>, _ shirt: [V3], _ sign: Float) -> (far: Float, isBeside: Bool) {
            let a = shirt[t.x], u = shirt[t.y] - a, v = shirt[t.z] - a, n = cross(u, v), l = length_squared(n)
            guard l > 0 else { return (0, true) }
            let y = dot(cross(u, p - a), n) / l, x = dot(cross(p - a, v), n) / l
            return (dot(p - a, n) / l.squareRoot() * sign, x < 0 || y < 0 || x + y > 1)
        }
        var worst: Float = -1, count = 0
        for i in ahead.body.indices where drawn[i] && distance(ahead.body[i], middle) < 0.15 {
            var best: (far: Float, cloth: SIMD3<Int>, sign: Float)?
            for t in cloth {
                let a = ahead.shirt[t.x], away = a - middle, sign: Float = dot(cross(ahead.shirt[t.y] - a, ahead.shirt[t.z] - a), V3(away.x, 0, away.z)) < 0 ? -1 : 1
                let (far, isBeside) = out(ahead.body[i], t, ahead.shirt, sign)
                if !isBeside, far < -0.001, far > -0.03, far > best?.far ?? -1 { best = (far, t, sign) }
            }
            guard let best else { continue }
            worst = max(worst, out(down.body[i], best.cloth, down.shirt, best.sign).far); count += 1
        }
        #expect(count > 20 && worst < 0.002, "of \(count) points under the collar one comes \(worst) m out of it")
    }

    /// Whoever was drawn before, everybody can be seen, hair included.
    @Test func everyoneShowsUpInAnyOrder() async throws {
        for id in ["cast-officer", "cast-elara", "cast-elara", "cast-officer", "cast-officer", "cast-elara"] {
            guard case let .model(model)? = CharacterSpec.realistic.first(where: { $0.id == id })?.look else { Issue.record("not a model"); return }
            let stage = StageScene(rig: try ModelRig(scene: try await ModelLibrary.scene(model.url)))
            stage.update(.standing, expression: .neutral, squash: 0, height: 0, dt: 0)
            func picture() throws -> NSBitmapImageRep { try #require(Snapshot.render(stage, side: 256).tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))) }
            let whole = try picture()
            // Take away what the hair is part of; for Elara that is everything.
            let part = try #require(stage.scene.rootNode.childNodes(passingTest: { n, _ in n.skinner != nil }).last)
            part.isHidden = true
            let without = try picture()
            var changed = 0
            for y in 0..<150 { for x in 0..<256 where whole.colorAt(x: x, y: y) != without.colorAt(x: x, y: y) { changed += 1 } }
            #expect(changed > 100, "\(id): only \(changed) pixels of \(part.name ?? "the skin") were drawn")
        }
    }

    @Test(arguments: CharacterSpec.realistic.map(\.id), [Joint.head, .chest, .handL, .footR])
    func everyoneInTheCastAnswersATouch(id: String, joint: Joint) async throws {
        guard case let .model(model)? = CharacterSpec.realistic.first(where: { $0.id == id })?.look else { Issue.record("not a model"); return }
        let rig = try ModelRig(scene: try await ModelLibrary.scene(model.url)), joints = try ModelRig.bones(in: rig.root)
        var sim = BodySim(skeleton: rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(700, 0), seed: 2), calm = sim, most: Float = 0
        for f in 0..<110 {
            if f == 10 { sim.poke(joint, at: sim.screenPoint(rig.skeleton.solve(sim.pose)[joint])) }
            sim.step(1 / 60, .init()); calm.step(1 / 60, .init())
            guard f % 6 == 0 else { continue }
            var places: [[Joint: V3]] = []
            for s in [calm, sim] {
                rig.apply(s.pose, expression: s.expression, squash: 0, dt: 0)
                places.append(joints.mapValues { rig.root.simdConvertPosition(.zero, from: $0) })
            }
            most = max(most, places[0].map { distance($0.value, places[1][$0.key]!) }.max()!)
        }
        #expect(most > 0.05, "\(id) only moved \(most) m")
    }

    @Test func aBodyThatLostItsSkeletonLinkGetsItBack() throws {
        let scene = MixamoFixture.scene(), body = scene.rootNode.childNode(withName: "Body", recursively: true)!
        body.skinner = nil
        SkinBuilder.attach(scene)
        #expect(body.skinner != nil)
        let rig = try ModelRig(scene: scene), joints = try ModelRig.bones(in: rig.root)
        for move in [Move.handsUp, .airGuitar, .vogue, .runningMan] {
            rig.apply(move.pose(beat: 1.25, energy: 1), expression: .neutral, squash: 0, dt: 0)
            var worst: Float = 0, count = 0
            skin(rig.root) { p, bone in
                // Nothing may be torn off: each point is within reach of its own bone.
                worst = max(worst, distance(p, rig.root.simdConvertPosition(.zero, from: bone))); count += 1
            }
            #expect(count > 1000 && worst < 0.55, "\(move): \(worst) m")
            #expect(distance(rig.root.simdConvertPosition(.zero, from: joints[.handL]!), rig.solved[.handL]) < 0.05)
        }
        // A skin that is already there is left alone.
        let whole = MixamoFixture.scene(), before = whole.rootNode.childNode(withName: "Body", recursively: true)!.skinner
        SkinBuilder.attach(whole)
        #expect(whole.rootNode.childNode(withName: "Body", recursively: true)!.skinner === before)
        // So is a mesh without a person's skeleton.
        let chair = SCNScene(), box = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
        chair.rootNode.addChildNode(box)
        SkinBuilder.attach(chair)
        #expect(box.skinner == nil)
    }

    @Test func backgroundsAreFilledInButSwatchesAreLeftAlone() throws {
        let side = 512, space = CGColorSpace(name: CGColorSpace.sRGB)!
        let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        c.setFillColor(CGColor(srgbRed: 0.8, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 128, y: 128, width: 256, height: 256))
        let picture = c.makeImage()!
        func square(_ a: Float, _ b: Float) -> [SIMD2<Float>] { [SIMD2(a, a), SIMD2(b, a), SIMD2(b, b), SIMD2(a, a), SIMD2(b, b), SIMD2(a, b)] }
        let filled = try #require(TexturePadding.fill(picture, triangles: square(0.25, 0.75)))
        let bytes = [UInt8](filled.dataProvider!.data! as Data), corner = (100 * filled.bytesPerRow) + 100 * 4
        #expect(bytes[corner] > 180 && bytes[corner + 1] < 25 && bytes[corner + 2] < 25)
        // Edges may be mixed with the background, unless whoever made the picture says they are clean.
        let edge = (300 * filled.bytesPerRow) + 129 * 4
        let striped = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        striped.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        striped.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0.8, alpha: 1)); striped.fill(CGRect(x: 128, y: 128, width: 2, height: 256))
        func blue(_ clean: Bool) throws -> UInt8 { [UInt8](try #require(TexturePadding.fill(striped.makeImage()!, triangles: square(0.25, 0.75), cleanEdges: clean)).dataProvider!.data! as Data)[edge + 2] }
        #expect(try blue(true) > 180 && blue(false) < 40)
        // Whole parts that take their colour from one dot: spreading colours would change it.
        let dots = (0..<40).flatMap { i in [SIMD2<Float>](repeating: SIMD2(Float(i) / 80 + 0.01, 0.1), count: 3) }
        #expect(TexturePadding.fill(picture, triangles: square(0.25, 0.75) + dots) == nil)
    }

    @Test func opensRarDownloads() throws {
        let fm = FileManager.default, source = URL.cachesDirectory.appending(path: "DancifyTests/\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: source) }
        let inner = source.appending(path: "in/Some Person/3D File"), library = source.appending(path: "library")
        try fm.createDirectory(at: inner, withIntermediateDirectories: true)
        // macOS can't make a real .rar. The unpacker goes by content, so this takes the same road.
        func pack(_ name: String) throws -> URL {
            let file = source.appending(path: name), p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
            p.arguments = ["-cf", file.path, "-C", source.appending(path: "in").path, "."]
            try p.run(); p.waitUntilExit()
            return file
        }
        try Data([1]).write(to: inner.appending(path: "a.fbx"))
        let useless = try pack("only fbx.rar")
        #expect(throws: ModelLibrary.Failure.fbx) { try ModelLibrary.copyIn(useless, to: library) }
        try Data([1, 2, 3]).write(to: inner.appending(path: "GLB.glb"))
        let model = try ModelLibrary.copyIn(try pack("High-Quality+Person.rar"), to: library)
        #expect(model.name == "High Quality Person" && !model.isBuiltIn)
        #expect(try Data(contentsOf: library.appending(path: "\(model.id)/model.glb")) == Data([1, 2, 3]))
        let broken = source.appending(path: "broken.rar")
        try Data("not an archive".utf8).write(to: broken)
        #expect(throws: ModelLibrary.Failure.badArchive) { try ModelLibrary.copyIn(broken, to: library) }
    }
}
