import AppKit
import SceneKit
import Testing
import simd
@testable import Dancify

/// Stands in for OpenAI's drawings: a rigged person photographed in a T-pose without perspective.
@MainActor
enum DrawnViews {
    /// Turns are in degrees, clockwise from above. The profile faces right.
    static let turns: [DancerPrompt.View: Float] = [.front: 0, .back: 180, .side: 90]

    static func draw(_ scene: SCNScene, side: Int = 1024) throws -> [DancerPrompt.View: CGImage] {
        // The bind pose of these models is the T-pose; ModelRig brings them to the right size and facing.
        let rig = try ModelRig(scene: scene), stage = SCNScene(), camera = SCNNode(), turner = SCNNode()
        let joints = try ModelRig.bones(in: rig.root)
        // Arms straight out, whatever pose they were saved in.
        for (upper, lower, end, sign) in [(Joint.armL, Joint.foreL, Joint.handL, Float(1)), (.armR, .foreR, .handR, -1)] {
            for (a, b) in [(upper, lower), (lower, end)] {
                let node = joints[a]!, from = rig.root.simdConvertPosition(.zero, from: node), to = rig.root.simdConvertPosition(.zero, from: joints[b]!)
                let turn = Quat(from: normalize(to - from), to: V3(sign, 0, 0)), parent = Quat(rig.root.simdConvertTransform(matrix_identity_float4x4, from: node.parent!).rotationOnly)
                node.simdOrientation = (parent.inverse * turn * parent * node.simdOrientation).normalized
            }
        }
        turner.addChildNode(rig.root)
        stage.rootNode.addChildNode(turner)
        stage.background.contents = NSColor.clear
        // Colours without light or shadow, as the prompt asks for.
        rig.root.enumerateHierarchy { node, _ in node.geometry?.materials.forEach { $0.lightingModel = .constant } }
        let lens = SCNCamera()
        lens.usesOrthographicProjection = true
        lens.orthographicScale = 1.0
        lens.zNear = 0.1; lens.zFar = 20
        camera.camera = lens
        camera.simdPosition = V3(0, 0.9, 5)
        stage.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = stage
        renderer.pointOfView = camera
        return try turns.mapValues { turn in
            turner.simdOrientation = .turn(yaw: turn)
            return try #require(renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .multisampling4X).cgImage(forProposedRect: nil, context: nil, hints: nil))
        }
    }
}

private extension simd_float4x4 {
    var rotationOnly: simd_float3x3 {
        func axis(_ c: SIMD4<Float>) -> V3 { normalize(V3(c.x, c.y, c.z)) }
        return simd_float3x3(axis(columns.0), axis(columns.1), axis(columns.2))
    }
}

@MainActor
@Suite(.serialized) struct PhotoBodyTests {
    private static var kept: [String: [DancerPrompt.View: CGImage]] = [:]
    private func views(_ id: String = "cast-elara") async throws -> [DancerPrompt.View: CGImage] {
        if let v = Self.kept[id] { return v }
        let v = try DrawnViews.draw(try await ModelLibrary.scene(try #require(Bundle.main.url(forResource: id, withExtension: "glb"))))
        Self.kept[id] = v
        if let out = ProcessInfo.processInfo.environment["VIEWS"] {
            for (view, image) in v { try png(image).write(to: URL(fileURLWithPath: out).appending(path: "\(id)-\(view.rawValue).png")) }
        }
        return v
    }
    private func png(_ image: CGImage) throws -> Data { try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])) }
    private func body(_ v: [DancerPrompt.View: CGImage]) throws -> PhotoBody { try PhotoBody(front: v[.front]!, back: v[.back]!, side: v[.side]!, cell: 0.014, pixelsPerMetre: 300) }

    /// A picture drawn over again, turned round or on a background.
    private func redrawn(_ image: CGImage, mirrored: Bool = false, on colour: CGColor? = nil) throws -> CGImage {
        let w = image.width, h = image.height
        let c = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        if let colour { c.setFillColor(colour); c.fill(all) }
        if mirrored { c.translateBy(x: CGFloat(w), y: 0); c.scaleBy(x: -1, y: 1) }
        c.draw(image, in: all)
        return try #require(c.makeImage())
    }

    @Test(arguments: ["cast-elara", "cast-officer"])
    func drawingsBecomeADancer(id: String) async throws {
        let file = URL.cachesDirectory.appending(path: "DancifyTests-\(UUID().uuidString).glb")
        defer { try? FileManager.default.removeItem(at: file) }
        let made = try body(try await views(id))
        try made.glb().write(to: file)

        // One closed surface: every edge is shared by two triangles that run along it in opposite directions.
        let shape = MeshShape.welded([MeshShape(geometry(made), place: matrix_identity_float4x4)!])
        var edges: [SIMD2<Int32>: Int] = [:]
        for t in stride(from: 0, to: made.mesh.indices.count, by: 3) {
            let v = (0..<3).map { shape[Int(made.mesh.indices[t + $0])] }
            for k in 0..<3 where v[k] != v[(k + 1) % 3] { edges[SIMD2(v[k], v[(k + 1) % 3]), default: 0] += 1 }
        }
        let open = edges.filter { edges[SIMD2($0.key.y, $0.key.x)] != $0.value }.count
        #expect(Double(open) < 0.002 * Double(edges.count), "\(open) of \(edges.count) edges are open")

        let scene = try await ModelLibrary.scene(file)
        let skinner = try #require(scene.rootNode.childNodes(passingTest: { n, _ in n.skinner != nil }).first?.skinner)
        // Asked for once: every `boneWeights` is a new copy of all of them, and thousands of those fill the memory.
        let weights = skinner.boneWeights, stride = weights.dataStride
        weights.data.withUnsafeBytes { raw in
            for i in 0..<weights.vectorCount {
                let sum = (0..<4).reduce(Float(0)) { $0 + raw.loadUnaligned(fromByteOffset: i * stride + $1 * 4, as: Float.self) }
                if abs(sum - 1) > 0.01 { Issue.record("point \(i) has weights adding up to \(sum)"); return }
            }
        }
        let rig = try ModelRig(scene: scene), joints = try ModelRig.bones(in: rig.root)
        for move in Move.allCases { for i in 0..<4 {
            rig.apply(move.pose(beat: Double(i) * 0.74, energy: 0.8), expression: .happy, squash: 0, dt: 0)
            for joint in [Joint.footL, .footR, .shinL, .handL, .handR, .head] {
                let gap = distance(rig.root.simdConvertPosition(.zero, from: joints[joint]!), rig.solved[joint])
                #expect(gap < 0.05, "\(move) \(joint) is \(gap) m off")
            }
        } }
    }

    private func geometry(_ b: PhotoBody) -> SCNGeometry {
        SCNGeometry(sources: [SCNGeometrySource(vertices: b.mesh.positions.map { SCNVector3($0) })], elements: [SCNGeometryElement(indices: b.mesh.indices, primitiveType: .triangles)])
    }

    /// Joints found in the drawing are where the person's own joints are.
    @Test func jointsAreInTheRightPlaces() async throws {
        let made = try body(try await views()), rig = try ModelRig(scene: try await ModelLibrary.scene(Bundle.main.url(forResource: "cast-elara", withExtension: "glb")!))
        func at(_ name: String) throws -> V3 { try #require(made.bones.first { $0.name == "mixamorig_" + name }).at }
        let upper = try distance(at("LeftArm"), at("LeftForeArm")), fore = try distance(at("LeftForeArm"), at("LeftHand"))
        #expect(abs(upper - rig.skeleton.upperArm) < 0.06 && abs(fore - rig.skeleton.foreArm) < 0.06, "\(upper) \(fore), really \(rig.skeleton.upperArm) \(rig.skeleton.foreArm)")
        #expect(try at("LeftArm").x > 0.1 && at("RightArm").x < -0.1)
        #expect(try abs(at("LeftUpLeg").y - 0.9) < 0.1 && at("LeftToe_End").z > at("LeftFoot").z + 0.08)
    }

    /// From the front, the dancer has the outline and the colours of the drawing.
    @Test func looksLikeTheDrawing() async throws {
        let v = try await views(), made = try body(v), scene = SCNScene(), camera = SCNNode(), renderer = SCNRenderer(device: nil, options: nil)
        let shape = SCNGeometry(sources: [SCNGeometrySource(vertices: made.mesh.positions.map { SCNVector3($0) }), SCNGeometrySource(textureCoordinates: made.uv.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })],
                                elements: [SCNGeometryElement(indices: made.mesh.indices, primitiveType: .triangles)])
        shape.firstMaterial!.lightingModel = .constant
        shape.firstMaterial!.diffuse.contents = made.texture
        scene.rootNode.addChildNode(SCNNode(geometry: shape))
        scene.background.contents = NSColor.clear
        camera.camera = SCNCamera()
        camera.camera!.usesOrthographicProjection = true
        camera.camera!.orthographicScale = 1.0
        camera.simdPosition = V3(0, 0.9, 5)
        scene.rootNode.addChildNode(camera)
        renderer.scene = scene; renderer.pointOfView = camera
        let picture = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: 1024, height: 1024), antialiasingMode: .none).cgImage(forProposedRect: nil, context: nil, hints: nil))
        let a = try #require(Cutout(v[.front]!)), b = try #require(Cutout(picture))
        var both = 0, either = 0, apart: Float = 0
        a.withPixels { p in b.withPixels { q in
            for y in stride(from: Float(0.01), to: 1.71, by: 0.005) { for x in stride(from: Float(-0.85), to: 0.85, by: 0.005) {
                let i = a.mask[a.pixelRow(y) * a.width + a.pixelColumn(x)], j = b.mask[b.pixelRow(y) * b.width + b.pixelColumn(x)]
                if i || j { either += 1 }
                if i && j { both += 1; apart += distance(a.colour(x, y, p), b.colour(x, y, q)) }
            } }
        } }
        #expect(Double(both) > 0.88 * Double(either), "outlines overlap \(both) of \(either)")
        #expect(apart / Float(both) < 22, "colours are \(apart / Float(both)) apart")
    }

    /// Paints over the head. `colour` gets how far across the head a spot is, from 0 to 1, and its height in metres.
    private func headPainted(_ image: CGImage, _ colour: (Float, Float) -> SIMD3<UInt8>) throws -> CGImage {
        let w = image.width, cut = try #require(Cutout(image))
        let c = try #require(CGContext(data: nil, width: w, height: image.height, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: image.height))
        let bytes = try #require(c.data).assumingMemoryBound(to: UInt8.self)
        for row in cut.low.y...cut.high.y {
            let y = (Float(cut.high.y - row) + 0.5) * cut.metresPerPixel, inside = (0..<w).filter { cut.mask[row * w + $0] }
            guard y > 1.5, let a = inside.first, let b = inside.last else { continue }
            for x in inside {
                let paint = colour(Float(x - a) / Float(max(b - a, 1)), y)
                for k in 0..<3 { bytes[(row * w + x) * 4 + k] = paint[k] }
                bytes[(row * w + x) * 4 + 3] = 255
            }
        }
        return try #require(c.makeImage())
    }

    /// The front drawing sees ears from their edge. Next to the ear in the profile, that must not become a second one.
    @Test(arguments: [false, true]) func theSideOfTheHeadHasOneEar(longHair: Bool) async throws {
        let skin = SIMD3<UInt8>(210, 160, 130), hair = SIMD3<UInt8>(40, 30, 25), ear = SIMD3<UInt8>(0, 220, 0), eye = SIMD3<UInt8>(200, 150, 160)
        var v = try await views()
        v[.front] = try headPainted(v[.front]!) { t, y in
            let out = abs(t - 0.5) * 2
            if y > 1.64 || (longHair && out > 0.5) { return hair }
            return out > 0.86 && y > 1.54 ? ear : skin
        }
        // The profile's eye is in front of where the surface turns to the side.
        v[.side] = try headPainted(v[.side]!) { t, y in y > 1.64 || (longHair && t < 0.55) ? hair : !longHair && t > 0.8 ? eye : skin }
        let made = try body(v), w = made.texture.width, h = made.texture.height, bytes = [UInt8](try #require(made.texture.dataProvider?.data) as Data)
        var seen = 0, green = 0, bare = 0, turning = 0, blue = 0
        for (i, p) in made.mesh.positions.enumerated() where p.y > 1.56 && p.y < 1.61 {
            let n = normalize(made.mesh.normals[i]), at = (min(Int(made.uv[i].y * Float(h)), h - 1) * w + min(Int(made.uv[i].x * Float(w)), w - 1)) * 4
            if !longHair, n.z > 0, abs(n.x) > 0.6, abs(n.x) < 0.78 { turning += 1; if bytes[at + 2] > skin.z + 8 { blue += 1 } }
            // What faces sideways, and with long hair also what lies between there and the face.
            guard abs(n.x) > (longHair ? 0.7 : 0.85), n.z > 0 else { continue }
            seen += 1
            if Int(bytes[at + 1]) > Int(bytes[at]) + 30 { green += 1 }
            if bytes[at] > 125 { bare += 1 }
        }
        #expect(seen > 20 && green == 0, "\(green) of \(seen) spots show the front's ear")
        #expect(longHair || (turning > 10 && blue == 0), "\(blue) of \(turning) spots show the profile's eye")
        #expect(longHair ? bare * 10 < seen : bare * 10 > seen * 9, "\(bare) of \(seen) spots are skin")
    }

    @Test func aProfileFacingTheOtherWayIsTurnedRound() async throws {
        var v = try await views()
        let right = try body(v)
        v[.side] = try redrawn(v[.side]!, mirrored: true)
        let left = try body(v)
        func toe(_ b: PhotoBody) -> Float { b.bones.last!.at.z }
        #expect(toe(right) > 0.08 && abs(toe(right) - toe(left)) < 0.02)
    }

    @Test func aPaintedBackgroundIsTakenOut() async throws {
        let v = try await views(), clean = try PhotoBody.Front(v[.front]!), busy = try PhotoBody.Front(redrawn(v[.front]!, on: CGColor(srgbRed: 0.93, green: 0.94, blue: 0.96, alpha: 1)))
        #expect(distance(clean.arms[0][1], busy.arms[0][1]) < 0.04 && distance(clean.legs[1][1], busy.legs[1][1]) < 0.04)
    }

    @Test func otherPicturesAreRefused() async throws {
        let v = try await views()
        let empty = try #require(CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        #expect(throws: PhotoBody.Failure.noFigure(.front)) { try PhotoBody.check(front: empty) }
        #expect(throws: PhotoBody.Failure.notTPose) { try PhotoBody.check(front: v[.side]!) }          // arms not out
        #expect(throws: PhotoBody.Failure.badSide) { try self.body([.front: v[.front]!, .back: v[.back]!, .side: v[.front]!]) }
    }

    // MARK: Talking to OpenAI

    private func script(_ change: (inout PretendOpenAI.Script) -> Void = { _ in }) async throws {
        var s = PretendOpenAI.Script()
        for (view, image) in try await views() { s.drawings[view] = try png(image) }
        change(&s)
        let ready = s
        PretendOpenAI.script.withLock { $0 = ready }
    }
    private var asked: [(request: URLRequest, body: Data, view: DancerPrompt.View)] { PretendOpenAI.script.withLock { $0.asked } }

    @Test func asksOpenAIProperly() async throws {
        try await script()
        _ = try await PretendOpenAI.images(key: "sk-test-secret").draw(DancerPrompt.text(.front, photos: 2, notes: " a red suit "), from: [Data([1]), Data([2])], quality: .best)
        let sent = try #require(asked.first), body = try #require(JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
        #expect(sent.request.url?.absoluteString == "https://api.openai.com/v1/images/edits" && sent.request.httpMethod == "POST")
        #expect(sent.request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-secret")
        #expect(body["model"] as? String == "gpt-image-2.6-sunburst" && body["background"] as? String == "transparent" && body["output_format"] as? String == "png")
        #expect(body["store"] as? Bool == false && (body["images"] as? [[String: String]])?.map { $0["image_url"] } == ["data:image/jpeg;base64,AQ==", "data:image/jpeg;base64,Ag=="])
        #expect((body["prompt"] as? String)?.contains("a red suit") == true)
        #expect(!String(decoding: sent.body, as: UTF8.self).contains("secret"))
        for view in DancerPrompt.View.allCases { #expect(DancerPrompt.text(view, photos: 4, notes: String(repeating: "x", count: 9000)).count < 32000) }
    }

    @Test(arguments: [
        (401, #"{"error":{"message":"Incorrect API key provided: sk-test-secret","code":"invalid_api_key"}}"#, OpenAIImages.Failure.badKey, 1),
        (429, #"{"error":{"message":"Quota","type":"insufficient_quota","code":"insufficient_quota"}}"#, .noCredit, 1),
        (429, #"{"error":{"message":"Slow down","code":"rate_limit_exceeded"}}"#, .busy, 3),
        (400, #"{"error":{"message":"Rejected","code":"moderation_blocked"}}"#, .refused, 1),
        (403, #"{"error":{"message":"Verify your organization, sk-test-secret","code":null}}"#, .notAllowed("Verify your organization, your key"), 1),
        (400, "not json", .other("Error 400."), 1),
        (200, #"{"data":[]}"#, .noPicture, 1),
    ] as [(Int, String, OpenAIImages.Failure, Int)])
    func explainsProblems(status: Int, answer: String, failure: OpenAIImages.Failure, tries: Int) async throws {
        try await script { $0.problems[.front] = Array(repeating: (status, answer), count: 5) }
        await #expect(throws: failure) { _ = try await PretendOpenAI.images(key: "sk-test-secret").draw("hello", from: [], quality: .quick) }
        #expect(asked.count == tries)
        #expect(failure.localizedDescription.contains("sk-") == false)
    }

    /// A studio with one photo in it that never touches the user's own key.
    private func studio() async throws -> PhotoStudio {
        let photo = URL.cachesDirectory.appending(path: "DancifyTests-\(UUID().uuidString).png")
        try png(try await views()[.front]!).write(to: photo)
        defer { try? FileManager.default.removeItem(at: photo) }
        let studio = PhotoStudio(keys: OpenAIKey(service: "Dancify Tests, None"))
        #expect(!studio.hasKey && !studio.canStart)
        studio.pretend()
        studio.add([photo])
        #expect(studio.canStart)
        return studio
    }
    private func finish(_ s: PhotoStudio) async throws { for _ in 0..<3000 where s.step != nil { try await Task.sleep(for: .milliseconds(20)) } }

    @Test func tryingAgainOnlyPaysForWhatIsMissing() async throws {
        // The side fails while the back is still being drawn.
        try await script { $0.problems[.side] = [(400, #"{"error":{"message":"Hiccup"}}"#)]; $0.delay = 0.3 }
        let s = try await studio()
        var made: [(size: Int, name: String)] = []
        s.name = "  sam lee "
        s.start { file, name in made.append((try Data(contentsOf: file).count, name)) }
        try await finish(s)
        #expect(made.isEmpty && s.problem?.contains("Hiccup") == true && s.drawings[.front] != nil && s.drawings[.back] != nil)
        s.start { file, name in made.append((try Data(contentsOf: file).count, name)) }
        try await finish(s)
        #expect(made.count == 1 && made.first?.name == "Sam Lee" && (made.first?.size ?? 0) > 100_000 && s.problem == nil)
        let times = Dictionary(grouping: asked, by: \.view).mapValues(\.count)
        #expect(times == [.front: 1, .back: 1, .side: 2])
        #expect(s.photos.isEmpty && s.drawings.isEmpty)
    }

    @Test func theTailorStartsFromWhatTheyHaveOn() async throws {
        try await script { $0.problems[.back] = [(400, #"{"error":{"message":"Hiccup"}}"#)] }
        let tailor = Tailor(), now = [DancerPrompt.View.front: Data([1]), .back: Data([2]), .side: Data([3])]
        tailor.measure(ImportedModel(id: "model-1", name: "Sam", file: "model.glb"))
        tailor.wish = "a red suit"
        var made: [(size: Int, drawings: Int, name: String)] = [], looks = 0
        func go() async throws {
            tailor.start(with: PretendOpenAI.images(key: "sk-test")) { looks += 1; return now } deliver: { file, drawings, name in made.append((try Data(contentsOf: file).count, drawings.count, name)) }
            for _ in 0..<3000 where tailor.isWorking { try await Task.sleep(for: .milliseconds(20)) }
        }
        try await go()
        #expect(made.isEmpty && tailor.sketcher.problem?.contains("Hiccup") == true && tailor.sketcher.drawings.count == 2)
        try await go()
        #expect(made.count == 1 && made[0].size > 100_000 && made[0].drawings == 3 && made[0].name == "Red Suit" && looks == 2 && tailor.wish.isEmpty)
        #expect(Dictionary(grouping: asked, by: \.view).mapValues(\.count) == [.front: 1, .back: 2, .side: 1])
        for ask in asked {
            let sent = try #require(JSONSerialization.jsonObject(with: ask.body) as? [String: Any]), pictures = (sent["images"] as? [[String: String]] ?? []).compactMap { $0["image_url"] }
            #expect((sent["prompt"] as? String)?.contains("a red suit") == true)
            // The back and side see the new front first, and then themselves in the old clothes.
            #expect(pictures.count == (ask.view == .front ? 1 : 2) && pictures.last == "data:image/jpeg;base64,\(now[ask.view]!.base64EncodedString())")
        }
        // Somebody else, or other clothes, and the drawings are of no use any more.
        tailor.wish = "a hat"
        tailor.measure(ImportedModel(id: "model-2", name: "Ana", file: "model.glb"))
        #expect(tailor.wish.isEmpty && tailor.client?.id == "model-2" && tailor.sketcher.drawings.isEmpty)
    }

    @Test func aBadFrontStopsBeforeTheOthersArePaidFor() async throws {
        let side = try png(try await views()[.side]!)
        try await script { $0.drawings[.front] = side }
        let s = try await studio()
        s.start { _, _ in Issue.record("made a dancer") }
        try await finish(s)
        #expect(s.problem == PhotoBody.Failure.notTPose.localizedDescription && asked.count == 1 && s.drawings.isEmpty)
    }

    @Test func stoppingIsQuiet() async throws {
        try await script { $0.delay = 5 }
        let s = try await studio()
        s.start { _, _ in Issue.record("made a dancer") }
        try await Task.sleep(for: .milliseconds(200))
        s.cancel()
        try await finish(s)
        #expect(s.step == nil && s.problem == nil && asked.count == 1 && s.photos.count == 1)
    }

    // MARK: Keys and photos

    @Test func theKeyLivesInTheKeychain() throws {
        #expect(OpenAIKey.tidy(" sk-proj-0123456789abcdef\n") == "sk-proj-0123456789abcdef")
        for bad in ["", "sk-", "hello there, this is no key", "sk-proj 0123456789abcdef"] { #expect(OpenAIKey.tidy(bad) == nil) }
        let keys = OpenAIKey(service: "Dancify Tests \(UUID().uuidString)")
        defer { try? keys.delete() }
        #expect(!keys.isSaved && keys.load() == nil)
        try keys.save("sk-one"); try keys.save("sk-two")
        #expect(keys.isSaved && keys.load() == "sk-two")
        try keys.delete(); try keys.delete()
        #expect(!keys.isSaved)
    }

    /// Photos carry where they were taken. That stays on this Mac.
    @Test func photosAreSentWithoutTheirLocation() async throws {
        let raw = NSMutableData(), to = try #require(CGImageDestinationCreateWithData(raw, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(to, try redrawn(try await views()[.front]!, on: .white), [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 52.1, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
        #expect(CGImageDestinationFinalize(to))
        func gps(_ d: Data) throws -> Any? { (CGImageSourceCopyPropertiesAtIndex(try #require(CGImageSourceCreateWithData(d as CFData, nil)), 0, nil) as? [CFString: Any])?[kCGImagePropertyGPSDictionary] }
        let ready = try #require(Picture.prepared(raw as Data, side: 400))
        #expect(try gps(raw as Data) != nil && gps(ready) == nil && Picture.image(ready)?.width == 400)
        #expect(Picture.prepared(Data("no picture".utf8)) == nil)
    }
}
