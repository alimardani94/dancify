import AppKit
import Foundation
import SceneKit
import Testing
import simd
@testable import Dancify

@MainActor
@Suite struct ModelRigTests {
    private func temp() throws -> URL {
        // Not the temporary folder: macOS reads Collada in a helper process that isn't allowed in there.
        let url = URL.cachesDirectory.appending(path: "DancifyTests/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Every hand and foot of the *model* must end up where the pose solver says it is.
    private func checkFollowsPoses(_ rig: ModelRig, _ label: String) {
        func node(_ name: String) -> SCNNode { rig.root.childNode(withName: name, recursively: true)! }
        func bone(_ plain: String) -> SCNNode? {
            rig.root.childNodes { n, _ in n.geometry == nil && ModelRig.plainName(n.name ?? "") == plain }.first
        }
        let pairs: [(Joint, String, Float)] = [
            (.footL, "leftfoot", 0.02), (.footR, "rightfoot", 0.02), (.shinL, "leftleg", 0.02), (.head, "head", 0.05),
            (.handL, "lefthand", 0.05), (.handR, "righthand", 0.05), (.foreL, "leftforearm", 0.05),
        ]
        for move in Move.allCases {
            for i in 0..<16 {
                rig.apply(move.pose(beat: Double(i) * 0.37, energy: 0.8), expression: .happy, squash: 0, dt: 0)
                for (joint, name, slack) in pairs {
                    guard let b = bone(name) else { Issue.record("\(label): no \(name)"); return }
                    let gap = distance(rig.root.simdConvertPosition(.zero, from: b), rig.solved[joint])
                    #expect(gap < slack, "\(label) \(move) \(joint) is \(gap) m off")
                }
            }
        }
    }

    @Test func measuresTheBody() throws {
        let s = try ModelRig(scene: MixamoFixture.scene()).skeleton
        let k = ModelRig.height / 1.78
        #expect(abs(s.thigh - 0.42 * k) < 0.03 && abs(s.upperArm - 0.28 * k) < 0.02 && abs(s.foreArm - 0.26 * k) < 0.02)
        #expect(abs(s.ankle - 0.09 * k) < 0.02)
    }

    @Test(arguments: ["mixamorig_", "mixamorig:", "mixamorig7_", ""])
    func followsPosesInMemory(prefix: String) throws {
        checkFollowsPoses(try ModelRig(scene: MixamoFixture.scene(prefix: prefix)), "prefix '\(prefix)'")
    }

    @Test func filesSavedMidDanceStillWork() throws {
        checkFollowsPoses(try ModelRig(scene: MixamoFixture.scene(dancing: true)), "mid-dance")
    }

    @Test func modelsFacingAwayOrLyingDownAreTurnedRound() throws {
        for q in [Quat.turn(yaw: 180), .turn(pitch: -90), .turn(pitch: 90, yaw: 40)] {
            let scene = MixamoFixture.scene()
            scene.rootNode.childNodes.forEach { n in
                let holder = SCNNode(); holder.simdOrientation = q
                scene.rootNode.addChildNode(holder); holder.addChildNode(n)
            }
            checkFollowsPoses(try ModelRig(scene: scene), "turned")
        }
    }

    /// The whole path a download takes: written to disk, copied in, read back, posed.
    @Test(arguments: ["dae", "usdz"])
    func importsFromDisk(ext: String) async throws {
        let source = try temp(), library = try temp()
        defer { [source, library].forEach { try? FileManager.default.removeItem(at: $0) } }
        let file = source.appending(path: "street_dancer.\(ext)")
        #expect(MixamoFixture.scene(texture: MixamoFixture.texture).write(to: file, options: nil, delegate: nil))
        // Kept for looking at with `--render-model`.
        if let keep = ProcessInfo.processInfo.environment["FIXTURE_DIR"] {
            try? FileManager.default.copyItem(at: source, to: URL(fileURLWithPath: keep).appending(path: ext))
        }
        try Data("private".utf8).write(to: source.appending(path: "taxes.txt"))

        let model = try ModelLibrary.copyIn(file, to: library)
        #expect(model.name == "Street Dancer")
        let home = library.appending(path: model.id)
        #expect(!FileManager.default.fileExists(atPath: home.appending(path: "taxes.txt").path))
        let rig = try ModelRig(scene: try await ModelLibrary.scene(home.appending(path: model.file)))
        checkFollowsPoses(rig, ext)
        let skin = rig.root.childNodes { n, _ in n.skinner != nil }.first?.geometry?.firstMaterial?.diffuse.contents
        #expect(skin != nil && !(skin is NSColor), "\(ext) lost its texture")

    }

    @Test func importsZipAndExplainsProblems() throws {
        let source = try temp(), library = try temp()
        defer { [source, library].forEach { try? FileManager.default.removeItem(at: $0) } }
        let inner = source.appending(path: "Ty")
        try FileManager.default.createDirectory(at: inner.appending(path: "textures"), withIntermediateDirectories: true)
        try Data("<COLLADA><image><init_from>textures/skin%20a.png</init_from></image><image><init_from>../../secret.png</init_from></image></COLLADA>".utf8)
            .write(to: inner.appending(path: "Ty.dae"))
        try Data([1]).write(to: inner.appending(path: "textures/skin a.png"))
        try Data([1]).write(to: source.appending(path: "secret.png"))
        let zip = source.appending(path: "Ty.zip")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", inner.path, zip.path]
        try p.run(); p.waitUntilExit()

        let model = try ModelLibrary.copyIn(zip, to: library)
        let home = library.appending(path: model.id)
        #expect(FileManager.default.fileExists(atPath: home.appending(path: "textures/skin a.png").path))
        #expect(!FileManager.default.fileExists(atPath: home.appending(path: "secret.png").path))

        // Textures named by a path on somebody else's computer are found and relinked.
        let far = source.appending(path: "Far")
        try FileManager.default.createDirectory(at: far.appending(path: "textures"), withIntermediateDirectories: true)
        try Data("<COLLADA><init_from>file:///C:/Users/me/Desktop/top.png</init_from></COLLADA>".utf8).write(to: far.appending(path: "Far.dae"))
        try Data([1]).write(to: far.appending(path: "textures/top.png"))
        let relinked = try ModelLibrary.copyIn(far, to: library)
        let text = try String(contentsOf: library.appending(path: "\(relinked.id)/model.dae"), encoding: .utf8)
        #expect(text.contains("<init_from>textures/top.png</init_from>"))

        let fbx = source.appending(path: "a.fbx")
        try Data([0]).write(to: fbx)
        #expect(throws: ModelLibrary.Failure.fbx) { try ModelLibrary.copyIn(fbx, to: library) }
        #expect(throws: ModelLibrary.Failure.unsupported("txt")) {
            let t = source.appending(path: "a.txt"); try Data([0]).write(to: t); _ = try ModelLibrary.copyIn(t, to: library)
        }
        #expect(throws: ModelRig.Failure.notRigged) { try ModelRig(scene: SCNScene()) }
    }

    @Test func crashesAndGetsUp() throws {
        let rig = try ModelRig(scene: MixamoFixture.scene())
        var sim = BodySim(skeleton: rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(700, 80), seed: 5)
        var world = BodySim.Surroundings()
        world.floorY = 80
        sim.grab(.chest, at: sim.screenPoint(rig.solved[.chest]))
        for i in 1...40 { sim.drag(to: SIMD2(700, 200 + Double(i) * 18)); sim.step(1 / 60, world) }
        sim.release(world)
        var states: [BodySim.State] = [sim.state]
        for _ in 0..<360 { sim.step(1 / 60, world); if sim.state != states.last { states.append(sim.state) } }
        #expect(states == [.falling(crash: true), .crashed, .gettingUp, .grounded])
    }
}

/// People who used the app as Dancer keep their settings and the dancers they added.
@Test func thePreviousNamesFilesMoveIn() throws {
    let fm = FileManager.default, support = fm.temporaryDirectory.appending(path: UUID().uuidString), suite = "test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { try? fm.removeItem(at: support); defaults.removePersistentDomain(forName: suite) }
    try fm.createDirectory(at: support.appending(path: "Dancer/Models/model-1"), withIntermediateDirectories: true)
    try Data("a".utf8).write(to: support.appending(path: "Dancer/Models/models.json"))
    defaults.set(400.0, forKey: "size")
    PreviousName.moveIn(support: support, to: defaults, settings: ["size": 200.0, "onStage": ["leo"]])
    #expect(fm.fileExists(atPath: support.appending(path: "Dancify/Models/models.json").path) && !fm.fileExists(atPath: support.appending(path: "Dancer").path))
    #expect(defaults.stringArray(forKey: "onStage") == ["leo"] && defaults.double(forKey: "size") == 400)
    // Only once, and never over what is already there.
    try fm.createDirectory(at: support.appending(path: "Dancer"), withIntermediateDirectories: true)
    PreviousName.moveIn(support: support, to: defaults, settings: ["late": 1])
    #expect(fm.fileExists(atPath: support.appending(path: "Dancer").path) && defaults.object(forKey: "late") == nil)
}
