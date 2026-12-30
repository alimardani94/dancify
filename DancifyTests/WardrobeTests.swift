import AVFoundation
import AppKit
import SceneKit
import Testing
import simd
@testable import Dancify

/// Outfits, the files dancers travel in, and the clip maker.
@MainActor
@Suite struct WardrobeTests {
    private func place() throws -> URL {
        let folder = URL.cachesDirectory.appending(path: "DancifyTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// A dancer with one spare outfit, in a folder that isn't the user's.
    private func dancer(in folder: URL) throws -> ImportedModel {
        var model = ImportedModel(id: "model-test", name: "Sam: a/b", file: "model.glb", isFromPhoto: true)
        let outfit = ImportedModel.Outfit(name: "Disco Night")
        model.outfits = [outfit]
        model.wearing = outfit.id
        model.favourite = Move.disco.rawValue
        for (name, text) in [("model.glb", "original"), ("thumbnail.png", "face"), ("\(outfit.id).glb", "disco"), ("\(outfit.id).png", "disco face"), ("original-front.jpg", "drawing"), ("\(outfit.id)-side.jpg", "drawing")] {
            try Data(text.utf8).write(to: folder.appending(path: name))
        }
        return model
    }

    // MARK: Files

    @Test func aDancerTravelsWithTheirWardrobe() throws {
        let from = try place(), to = try place()
        defer { try? FileManager.default.removeItem(at: from); try? FileManager.default.removeItem(at: to) }
        let model = try dancer(in: from), packed = try DancerFile(model, in: from)
        #expect(packed.files.count == 4 && !packed.files.keys.contains { $0.hasSuffix(".jpg") }, "OpenAI's drawings stay behind")
        let file = to.appending(path: "Sam.dancer")
        try packed.write(to: file)
        // The way the gallery adds it.
        let copy = try ModelLibrary.copyIn(file, to: to), home = to.appending(path: copy.id)
        #expect(copy.id != model.id && copy.id.hasPrefix("model-") && copy.name == "Sam: A/b" && copy.isFromPhoto == true)
        #expect(copy.outfits == model.outfits && copy.wearing == model.wearing && copy.spec.signature == .disco)
        for (path, data) in packed.files { #expect(try Data(contentsOf: home.appending(path: path)) == data) }
        #expect(model.fileName == "Sam- a-b")
    }

    @Test func strangeFilesAreRefused() throws {
        let home = try place(), from = try place()
        defer { try? FileManager.default.removeItem(at: home); try? FileManager.default.removeItem(at: from) }
        let good = try DancerFile(try dancer(in: from), in: from)
        for path in ["../escaped", "/tmp/escaped", "a/../../escaped", ".hidden", "a//b", ""] {
            var bad = good
            bad.files[path] = Data("x".utf8)
            #expect(throws: DancerFile.Failure.damaged) { try bad.unpack(to: home) }
        }
        var script = good
        script.dancer.file = "model.sh"
        script.files["model.sh"] = Data()
        #expect(throws: DancerFile.Failure.damaged) { try script.unpack(to: home) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.path).isEmpty, "nothing is left behind")

        var later = good
        later.format = 99
        let file = home.appending(path: "later.dancer")
        try later.write(to: file)
        #expect(throws: DancerFile.Failure.tooNew) { try DancerFile(contentsOf: file) }
        #expect(throws: DancerFile.Failure.damaged) { try DancerFile(data: Data("hello".utf8)) }
        #expect(throws: DancerFile.Failure.builtIn) { try DancerFile(ImportedModel(id: "cast-elara", name: "Elara", file: "cast-elara.glb")) }
    }

    /// An outfit that isn't in the file, or has a made-up name, doesn't come along.
    @Test func onlyKnownOutfitsAreTakenOver() throws {
        let home = try place(), from = try place()
        defer { try? FileManager.default.removeItem(at: home); try? FileManager.default.removeItem(at: from) }
        var file = try DancerFile(try dancer(in: from), in: from)
        file.dancer.outfits = [.init(id: "outfit-gone", name: "Gone"), .init(id: "model", name: "Odd")]
        file.dancer.wearing = "outfit-gone"
        file.dancer.favourite = "tableDance"
        let copy = try file.unpack(to: home)
        #expect(copy.outfits == nil && copy.wearing == nil && copy.favourite == nil && copy.url.lastPathComponent == "model.glb")
    }

    @Test func dancersFromEarlierVersionsStillLoad() throws {
        let old = try JSONDecoder().decode([ImportedModel].self, from: Data(#"[{"id":"model-1","name":"Ana","file":"model.dae","isFromPhoto":true}]"#.utf8))[0]
        #expect(old.wearing == nil && old.outfits == nil && old.url.lastPathComponent == "model.dae" && old.thumbnail.lastPathComponent == "thumbnail.png")
        var dressed = old
        dressed.wearing = "outfit-1"
        #expect(dressed.url.lastPathComponent == "outfit-1.glb" && dressed.thumbnail.lastPathComponent == "outfit-1.png" && dressed.spec.signature == old.spec.signature)
    }

    // MARK: Outfits

    @Test func outfitsGetAName() {
        let tailor = Tailor()
        for (wish, name) in [("a green silk bomber jacket and jeans", "Green Silk Bomber"), ("the same, but in blue", "Same But In"), (" wearing a tuxedo. ", "Tuxedo"), ("a", "A"), ("!!", "Dancer"), (Tailor.ideas[0].wish, Tailor.ideas[0].name)] {
            tailor.wish = wish
            #expect(tailor.outfitName == name)
        }
        #expect(!tailor.canStart, "nobody to dress yet")
        for view in DancerPrompt.View.allCases {
            let text = DancerPrompt.outfit(view, wish: "  a red suit ")
            #expect(text.contains("a red suit") && text.contains("fully dressed") && text.contains("T-pose") && DancerPrompt.outfit(view, wish: String(repeating: "x", count: 9000)).count < 32000)
        }
    }

    /// Dancers without drawings are photographed instead, in a way that can be measured again.
    @Test(arguments: ["cast-elara", "cast-officer"]) func dancersCanBePhotographedForANewOutfit(id: String) async throws {
        let url = try #require(Bundle.main.url(forResource: id, withExtension: "glb"))
        let shots = ReferenceShots.take(try ModelRig(scene: try await ModelLibrary.scene(url)))
        #expect(shots.count == 3)
        let front = try #require(shots[.front].flatMap(Picture.image))
        #expect(front.width == 1600)
        try PhotoBody.check(front: front)
        #expect(throws: PhotoBody.Failure.notTPose) { try PhotoBody.check(front: try #require(Picture.image(shots[.side]!))) }
    }

    // MARK: Clips

    private func maker() -> ClipMaker {
        let maker = ClipMaker(CharacterSpec.roster[0], bpm: 240)       // faster than allowed
        maker.open(StageScene(CharacterSculptor.build(CharacterSpec.roster[0])))
        maker.seconds = 1
        return maker
    }

    @Test func filmsAVideo() async throws {
        let m = maker()
        defer { m.close() }
        #expect(m.bpm == 180)
        for (backdrop, ending) in [(Backdrop.synthwave, "mp4"), (.clear, "mov")] {
            m.backdrop = backdrop
            let file = try await m.film(), film = AVURLAsset(url: file), track = try #require(try await film.loadTracks(withMediaType: .video).first)
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            #expect(file.pathExtension == ending && file.lastPathComponent.hasPrefix("Nova Dancing"))
            #expect(try await track.load(.naturalSize) == CGSize(width: 1080, height: 1920))
            #expect(abs(try await film.load(.duration).seconds - Double(m.frames) / 30) < 0.05)
        }
    }

    @Test func filmsAGIFAndAPicture() async throws {
        let m = maker()
        defer { m.close() }
        m.kind = .gif; m.shape = .square; m.backdrop = .spotlight
        let gif = try await m.film(), frames = try #require(CGImageSourceCreateWithURL(gif as CFURL, nil))
        #expect(gif.pathExtension == "gif" && CGImageSourceGetCount(frames) == m.frames && m.frames == 27)
        m.kind = .picture; m.backdrop = .clear; m.shape = .tall
        let picture = try #require(Picture.image(try Data(contentsOf: try await m.film())))
        #expect(picture.width == 1080 && picture.height == 1920)
        let see = NSBitmapImageRep(cgImage: picture)
        #expect(see.colorAt(x: 5, y: 5)?.alphaComponent == 0 && (0..<1920).contains { (see.colorAt(x: 540, y: $0)?.alphaComponent ?? 0) > 0.9 }, "a dancer on nothing")
        // A GIF's pixels are there or not, so the glow on the floor would turn into a solid disc.
        m.kind = .gif; m.shape = .square; m.hasLights = true
        let clear = try #require(CGImageSourceCreateWithURL(try await m.film() as CFURL, nil)), last = try #require(CGImageSourceCreateImageAtIndex(clear, m.frames - 1, nil))
        let edges = NSBitmapImageRep(cgImage: last), floor = 420 - Int(420 * 0.085)
        #expect([30, 60, 90, 330, 360, 390].allSatisfy { (edges.colorAt(x: $0, y: floor)?.alphaComponent ?? 1) == 0 }, "nothing beside the feet")
    }

    /// The same performance each time, and one chosen move is kept up throughout.
    @Test func performancesAreRepeatable() {
        func run(_ move: Move?) -> (moves: Set<String>, last: V3, drops: Int) {
            var p = Performer(skeleton: Skeleton(p: Proportions()), signature: .groove, move: move, bpm: 120), moves: Set<String> = [], drops = 0
            for _ in 0..<(60 * 15) { p.step(1 / 60); moves.insert(p.sim.move.rawValue); drops += p.isDrop ? 1 : 0 }
            return (moves, p.sim.pose.hipsPosition, drops)
        }
        #expect(run(.vogue).moves == ["vogue"])
        let a = run(nil), b = run(nil)
        #expect(a.moves.count > 2 && a.moves == b.moves && a.last == b.last && a.drops == 1)
    }

    @Test func confettiComesDownAndIsGone() {
        let paper = Confetti(in: SCNNode())
        paper.launch()
        var time: Float = 0
        while paper.update(1 / 60) { time += 1 / 60; if time > 10 { break } }
        #expect(abs(time - Confetti.length) < 0.1)
        for beat in [0, 3.9, 4, 1e6] { let c = PartyBeat(beat: beat, kick: 1).colours; #expect([c.0, c.1].allSatisfy { $0.min() >= 0 && $0.max() <= 1 }) }
    }
}

/// A change of clothes leaves the head alone.
@MainActor
@Suite struct KeptHeadTests {
    private func url(_ id: String) throws -> URL { try #require(Bundle.main.url(forResource: id, withExtension: "glb")) }

    /// Somebody's own pictures made into a body, the way an outfit is.
    private func outfit(of id: String) async throws -> URL {
        let v = try DrawnViews.draw(try await ModelLibrary.scene(try url(id)))
        let file = URL.cachesDirectory.appending(path: "DancifyTests-\(UUID().uuidString).glb")
        try PhotoBody(front: v[.front]!, back: v[.back]!, side: v[.side]!, cell: 0.014, pixelsPerMetre: 300).glb().write(to: file)
        return file
    }

    /// The face from close by, without lights.
    private func face(_ rig: ModelRig) throws -> [V3] {
        let scene = SCNScene(), camera = SCNNode(), renderer = SCNRenderer(device: nil, options: nil), side = 96
        scene.background.contents = NSColor.gray
        scene.rootNode.addChildNode(rig.root)
        rig.root.enumerateHierarchy { node, _ in node.geometry?.materials.forEach { $0.lightingModel = .constant } }
        camera.camera = SCNCamera()
        camera.camera!.usesOrthographicProjection = true
        camera.camera!.orthographicScale = 0.075
        camera.simdPosition = rig.solved[.head] + V3(0, 0.07, 3)
        scene.rootNode.addChildNode(camera)
        renderer.scene = scene; renderer.pointOfView = camera
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .multisampling4X).cgImage(forProposedRect: nil, context: nil, hints: nil))
        let see = NSBitmapImageRep(cgImage: image)
        return (0..<(side * side)).map { i in
            let c = see.colorAt(x: i % side, y: i / side)!.usingColorSpace(.sRGB)!
            return V3(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent))
        }
    }
    private func apart(_ a: [V3], _ b: [V3]) -> Float { zip(a, b).reduce(0) { $0 + distance($1.0, $1.1) } / Float(a.count) }

    @Test(arguments: ["cast-elara", "cast-officer"]) func theFaceSurvivesNewClothes(id: String) async throws {
        let file = try await outfit(of: id)
        defer { try? FileManager.default.removeItem(at: file) }
        let before = try face(try ModelRig(scene: try await ModelLibrary.scene(try url(id))))
        let drawn = try face(try ModelRig(scene: try await ModelLibrary.scene(file)))
        let body = try await ModelLibrary.scene(file)
        #expect(KeptHead.put(from: try await ModelLibrary.scene(try url(id)), on: body))
        let rig = try ModelRig(scene: body), after = try face(rig)
        #expect(apart(before, after) < 0.6 * apart(before, drawn), "\(apart(before, after)) with their own head, \(apart(before, drawn)) without")

        // And it still dances: every joint is where the pose puts it.
        let joints = try ModelRig.bones(in: rig.root)
        for move in Move.allCases {
            rig.apply(move.pose(beat: 0.74, energy: 0.8), expression: .happy, squash: 0, dt: 0)
            for joint in [Joint.footL, .handR, .neck, .head] {
                let gap = distance(rig.root.simdConvertPosition(.zero, from: joints[joint]!), rig.solved[joint])
                #expect(gap < 0.05, "\(move) \(joint) is \(gap) m off")
            }
        }
    }

    /// Dancers made from photos were drawn themselves, and keep that first head.
    @Test func dancersFromPhotosKeepTheirHeadToo() async throws {
        let first = try await outfit(of: "cast-elara"), second = try await outfit(of: "cast-officer")
        defer { for f in [first, second] { try? FileManager.default.removeItem(at: f) } }
        let own = try face(try ModelRig(scene: try await ModelLibrary.scene(first))), other = try face(try ModelRig(scene: try await ModelLibrary.scene(second)))
        let dressed = try face(try ModelRig(scene: try await ModelLibrary.scene(second, headFrom: [first], mustFit: true)))
        #expect(apart(own, dressed) < 0.6 * apart(own, other), "\(apart(own, dressed)) from their own face, which is \(apart(own, other)) from the drawn one")
    }

    /// A new outfit fails rather than change somebody's face, and a file that was no drawing is left as it is.
    @Test func nobodyGetsAnotherFace() async throws {
        let file = try await outfit(of: "cast-elara"), gone = URL.cachesDirectory.appending(path: "DancifyTests-gone.glb")
        defer { try? FileManager.default.removeItem(at: file) }
        await #expect(throws: (any Error).self) { try await ModelLibrary.scene(file, headFrom: [gone], mustFit: true) }
        #expect(try await !ModelLibrary.scene(file, headFrom: [gone]).rootNode.childNodes.isEmpty, "an outfit from before still opens")
        #expect(!KeptHead.isFound(in: SCNScene()))
        #expect(KeptHead.isFound(in: try await ModelLibrary.scene(try url("cast-elara"))))
        let plain = try await ModelLibrary.scene(try url("cast-elara"), headFrom: [gone], mustFit: true)
        #expect(plain.rootNode.childNodes(passingTest: { n, _ in n.skinner != nil }).count == (try await ModelLibrary.scene(try url("cast-elara"))).rootNode.childNodes(passingTest: { n, _ in n.skinner != nil }).count)
    }

    /// An outfit made over another one takes the head from the first look that has one of its own.
    @Test func headsComeFromTheRightLook() throws {
        var model = ImportedModel(id: "model-test", name: "Sam", file: "model.dae")
        model.outfits = [.init(id: "outfit-a", name: "A"), .init(id: "outfit-b", name: "B", from: "outfit-a"), .init(id: "outfit-c", name: "C", from: "outfit-b"),
                         .init(id: "outfit-d", name: "D", from: "outfit-gone"), .init(id: "outfit-e", name: "E", from: "outfit-f"), .init(id: "outfit-f", name: "F", from: "outfit-e")]
        func looks(_ id: String) -> [String] { model.looks(before: id).map(\.lastPathComponent) }
        #expect(looks("outfit-a") == ["model.dae"])
        #expect(looks("outfit-c") == ["outfit-b.glb", "outfit-a.glb", "model.dae"])
        #expect(looks("outfit-d") == ["model.dae"])
        #expect(looks("outfit-e") == ["outfit-f.glb", "model.dae"], "a circle ends")
        // Outfits from before this was kept still load.
        #expect(try JSONDecoder().decode(ImportedModel.Outfit.self, from: Data(#"{"id":"outfit-1","name":"Old"}"#.utf8)).from == nil)
    }
}
