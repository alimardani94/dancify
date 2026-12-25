import Foundation
import SceneKit
import Testing
import simd
@testable import Dancify

@MainActor
@Suite struct RecordedDanceTests {
    /// Writes a skeleton-only Collada file with a matrix track per bone, the way Mixamo's
    /// "Without Skin" downloads are laid out, by filming a rig while it performs `pose`.
    private func film(seconds: Double, to url: URL, _ pose: (Double) -> Pose) throws {
        let rig = try ModelRig(scene: MixamoFixture.scene()), fps = 30.0, count = Int(seconds * fps)
        let hips = try #require(rig.root.childNode(withName: "mixamorig_Hips", recursively: true))
        var bones: [SCNNode] = []
        hips.enumerateHierarchy { n, _ in if n.name?.hasPrefix("mixamorig_") == true { bones.append(n) } }
        var tracks = [[String]](repeating: [], count: bones.count)
        func text(_ m: simd_float4x4) -> String { (0..<4).flatMap { r in (0..<4).map { c in String(m[c][r]) } }.joined(separator: " ") }
        for i in 0..<count {
            rig.apply(pose(Double(i) / fps), expression: .neutral, squash: 0, dt: 0)
            for (b, n) in bones.enumerated() { tracks[b].append(text(n.simdTransform)) }
        }
        func node(_ n: SCNNode) -> String {
            let name = n.name!, i = bones.firstIndex(of: n)!
            return "<node id=\"\(name)\" name=\"\(name)\" sid=\"\(name)\" type=\"JOINT\"><matrix sid=\"matrix\">\(tracks[i][0])</matrix>"
                + n.childNodes.filter { bones.contains($0) }.map(node).joined() + "</node>"
        }
        let times = (0..<count).map { String(Double($0) / fps) }.joined(separator: " ")
        let animations = bones.enumerated().map { i, n in
            let id = "\(n.name!)-Matrix"
            return """
            <animation id="\(n.name!)-anim"><source id="\(id)-in"><float_array id="\(id)-in-a" count="\(count)">\(times)</float_array><technique_common><accessor source="#\(id)-in-a" count="\(count)"><param name="TIME" type="float"/></accessor></technique_common></source><source id="\(id)-out"><float_array id="\(id)-out-a" count="\(count * 16)">\(tracks[i].joined(separator: " "))</float_array><technique_common><accessor source="#\(id)-out-a" count="\(count)" stride="16"><param type="float4x4"/></accessor></technique_common></source><source id="\(id)-i"><Name_array id="\(id)-i-a" count="\(count)">\(Array(repeating: "LINEAR", count: count).joined(separator: " "))</Name_array><technique_common><accessor source="#\(id)-i-a" count="\(count)"><param type="name"/></accessor></technique_common></source><sampler id="\(id)-s"><input semantic="INPUT" source="#\(id)-in"/><input semantic="OUTPUT" source="#\(id)-out"/><input semantic="INTERPOLATION" source="#\(id)-i"/></sampler><channel source="#\(id)-s" target="\(n.name!)/matrix"/></animation>
            """
        }.joined()
        try """
        <?xml version="1.0" encoding="utf-8"?>
        <COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1"><asset><unit name="centimeter" meter="0.01"/><up_axis>Y_UP</up_axis></asset><library_animations>\(animations)</library_animations><library_visual_scenes><visual_scene id="s" name="s">\(node(hips))</visual_scene></library_visual_scenes><scene><instance_visual_scene url="#s"/></scene></COLLADA>
        """.write(to: url, atomically: true, encoding: .utf8)
    }

    private func record(_ seconds: Double, _ pose: @escaping (Double) -> Pose) async throws -> RecordedDance {
        let folder = URL.cachesDirectory.appending(path: "DancifyTests/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "Dance.dae")
        try film(seconds: seconds, to: file, pose)
        let scene = try await ModelLibrary.scene(file)
        #expect(RecordedDance.hasMotion(scene))
        return try RecordedDance(scene: scene, name: "Dance")
    }

    @Test(arguments: [Move.groove, .disco, .salsaTurn, .charleston])
    func aDanceSurvivesTheRoundTrip(move: Move) async throws {
        let bpm = 110.0
        let dance = try await record(9) { move.pose(beat: $0 * bpm / 60, energy: 0.8) }
        let skeleton = Skeleton(p: Proportions())
        #expect(abs(dance.length - 9) < 0.2)
        // Play it back at its own speed, undoing the shift to the first beat.
        var worst: [Joint: Float] = [:]
        for i in 0..<220 {
            let t = Double(i) / 30
            let got = skeleton.solve(dance.pose(beat: (t - dance.firstBeat) * dance.bpm / 60, tempo: dance.bpm))
            let want = skeleton.solve(move.pose(beat: t * bpm / 60, energy: 0.8))
            for j in [Joint.hips, .chest, .foreL, .handL, .handR, .footL, .footR, .shinR, .head] {
                // Compared relative to the hips' floor point, as recordings are recentred.
                let a = got[j] - V3(got[.hips].x, 0, got[.hips].z), b = want[j] - V3(want[.hips].x, 0, want[.hips].z)
                worst[j] = max(worst[j] ?? 0, distance(a, b))
            }
        }
        for (j, gap) in worst { #expect(gap < 0.14, "\(move) \(j) is \(gap) m off") }
    }

    @Test(arguments: [92.0, 118, 132])
    func findsTheDancersTempo(bpm: Double) async throws {
        let dance = try await record(12) { Move.groove.pose(beat: $0 * bpm / 60, energy: 1) }
        let ratio = dance.bpm / bpm
        #expect([0.5, 1, 2].contains { abs(ratio / $0 - 1) < 0.03 }, "heard \(dance.bpm) for \(bpm)")
        // Played to other music, it keeps that music's time without silly speeds.
        for tempo in stride(from: 65.0, through: 190, by: 5) { #expect((0.70...1.42).contains(dance.speed(tempo))) }
    }

    @Test func everybodyPerformsRecordingsAndStaysSmooth() async throws {
        let dances = [try await record(8) { Move.disco.pose(beat: $0 * 2, energy: 0.8) }, try await record(10) { Move.salsaTurn.pose(beat: $0 * 2, energy: 0.8) }]
        var sim = BodySim(skeleton: Skeleton(p: Proportions()), signature: .groove, camera: StageCamera(side: 420), position: .zero, seed: 3)
        var world = BodySim.Surroundings(), clock = PhraseClock(), last: SolvedPose?, fastest: (Float, Double) = (0, 0)
        world.isDancing = true; world.dances = dances; world.bpm = 124
        let skeleton = Skeleton(p: Proportions())
        for f in 0..<(60 * 60) {
            world.beat = Double(f) / 60 * 124 / 60
            clock.advance(beat: world.beat, bpm: 124, feel: world.feel)
            world.cue = clock.cue
            sim.step(1 / 60, world)
            let s = skeleton.solve(sim.pose)
            if let last, f > 60 { for j in Joint.allCases { let v = distance(s[j], last[j]) * 60; if v > fastest.0 { fastest = (v, world.beat) } } }
            last = s
        }
        #expect(fastest.0 < 8.5, "\(fastest)")
    }

    @Test func recordingsAreStoredExactly() async throws {
        let dance = try await record(4) { Move.groove.pose(beat: $0 * 2, energy: 0.8) }
        let copy = try PropertyListDecoder().decode(RecordedDance.self, from: PropertyListEncoder().encode(dance))
        #expect(distance(copy.pose(beat: 1.3, tempo: 120).armL.hand, dance.pose(beat: 1.3, tempo: 120).armL.hand) < 1e-6)
        #expect(copy.name == dance.name && copy.count == dance.count)
    }
}
