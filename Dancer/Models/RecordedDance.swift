import Foundation
import SceneKit
import simd

/// A performance by a real dancer, read from a motion-capture file such as Mixamo's dances and
/// kept as ordinary poses. That way anybody can perform it, whatever their build, with feet
/// planted, at the tempo of the music, and stepping in and out of it like any other move.
struct RecordedDance: Codable, Sendable, Identifiable, Equatable {
    static let rate = 30.0
    private static let width = 42

    var id: String
    var name: String
    /// Beats per minute the dancer moved at, and seconds from the start to a beat.
    var bpm: Double
    var firstBeat: Double
    /// 0…1, how much movement there is.
    var energy: Float
    private var data: [Float]

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }

    var count: Int { data.count / Self.width }
    var length: Double { Double(count) / Self.rate }

    /// Beats of music one run-through takes, once matched to the music's tempo.
    func beats(at tempo: Double) -> Double { length / speed(tempo) * tempo / 60 }

    /// Seconds of recording per second of music. Doubling or halving the count keeps it near 1.
    func speed(_ tempo: Double) -> Double {
        [0.5, 1, 2].map { tempo * $0 / bpm }.min { abs(log2($0)) < abs(log2($1)) }!
    }

    func pose(beat: Double, tempo: Double) -> Pose {
        let time = firstBeat + beat * 60 / tempo * speed(tempo)
        var f = time * Self.rate
        f -= Double(count) * (f / Double(count)).rounded(.down)
        let i = Int(f) % count, j = (i + 1) % count, t = Float(f - f.rounded(.down))
        var a = frame(i), b = frame(j)
        // `spin` counts whole turns, so the last frame may be a few turns from the first.
        if j == 0 { b.spin = a.spin + remainder(b.spin - a.spin, 360) }
        let spin = a.spin + (b.spin - a.spin) * t
        a.spin = 0; b.spin = 0
        var p = a.mixed(b, t)
        p.spin = spin
        return p
    }

    private func frame(_ i: Int) -> Pose {
        var k = i * Self.width
        func f() -> Float { defer { k += 1 }; return data[k] }
        func v() -> V3 { V3(f(), f(), f()) }
        func q() -> Quat { Quat(ix: f(), iy: f(), iz: f(), r: f()) }
        var p = Pose()
        p.hipsPosition = v(); p.hips = q(); p.spine = q(); p.chest = p.spine; p.head = q()
        for arm in [\Pose.armL, \Pose.armR] { p[keyPath: arm].hand = v(); p[keyPath: arm].elbow = v() }
        for foot in [\Pose.footL, \Pose.footR] { p[keyPath: foot].position = v(); p[keyPath: foot].rotation = q() }
        p.spin = f()
        return p
    }

    private static func pack(_ p: Pose) -> [Float] {
        func v(_ x: V3) -> [Float] { [x.x, x.y, x.z] }
        func q(_ x: Quat) -> [Float] { [x.imag.x, x.imag.y, x.imag.z, x.real] }
        return v(p.hipsPosition) + q(p.hips) + q(p.spine) + q(p.head)
            + v(p.armL.hand) + v(p.armL.elbow) + v(p.armR.hand) + v(p.armR.elbow)
            + v(p.footL.position) + q(p.footL.rotation) + v(p.footR.position) + q(p.footR.rotation) + [p.spin]
    }
}

// MARK: Reading a recording

extension RecordedDance {
    enum Failure: LocalizedError, Equatable {
        case noMotion, tooShort
        var errorDescription: String? {
            switch self {
            case .noMotion: "There’s no dance in this file."
            case .tooShort: "The dance in this file is too short to use."
            }
        }
    }

    /// Where the body was in one frame, in metres of its own.
    private struct Snapshot {
        var at: [Joint: V3] = [:]
        var toeL = V3.zero, toeR = V3.zero
        var head = Quat.identity
    }

    @MainActor
    static func hasMotion(_ scene: SCNScene) -> Bool { duration(scene) > 0 }

    @MainActor
    private static func duration(_ scene: SCNScene) -> Double {
        var longest = 0.0
        scene.rootNode.enumerateHierarchy { node, _ in
            for key in node.animationKeys { longest = max(longest, node.animationPlayer(forKey: key)?.animation.duration ?? 0) }
        }
        return longest
    }

    /// `scene` must have been loaded with animations on the scene's own clock.
    @MainActor
    init(scene: SCNScene, name: String) throws {
        let duration = min(Self.duration(scene), 90)
        guard duration > 0 else { throw Failure.noMotion }
        guard duration > 1.5 else { throw Failure.tooShort }
        let bones = try ModelRig.bones(in: scene.rootNode)
        func toe(_ foot: Joint) -> SCNNode? { bones[foot]!.childNodes.first { ModelRig.plainName($0.name ?? "").contains("toe") || $0.name?.lowercased().contains("ball") == true } ?? bones[foot]!.childNodes.first }
        let toes = (toe(.footL), toe(.footR))

        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = scene
        var shots: [Snapshot] = []
        for i in 0..<Int(duration * Self.rate) {
            let t = Double(i) / Self.rate
            renderer.sceneTime = t
            renderer.update(atTime: t)
            var s = Snapshot()
            for (joint, node) in bones { s.at[joint] = node.presentation.simdWorldPosition }
            s.toeL = toes.0?.presentation.simdWorldPosition ?? s.at[.footL]! + V3(0, 0, 0.1)
            s.toeR = toes.1?.presentation.simdWorldPosition ?? s.at[.footR]! + V3(0, 0, 0.1)
            let m = bones[.head]!.presentation.simdWorldTransform
            func axis(_ c: SIMD4<Float>) -> V3 { simd_normalize(V3(c.x, c.y, c.z)) }
            s.head = Quat(simd_float3x3(axis(m.columns.0), axis(m.columns.1), axis(m.columns.2))).normalized
            shots.append(s)
        }
        self = try Self.poses(shots, name: name)
    }

    private static func poses(_ shots: [Snapshot], name: String) throws -> RecordedDance {
        func median(_ v: [Float]) -> Float { v.sorted()[v.count / 2] }
        func frame(up: V3, left: V3) -> Quat {
            let y = simd_normalize(up), x = simd_normalize(left - y * dot(left, y))
            return Quat(simd_float3x3(x, y, cross(x, y))).normalized
        }
        // Body size, from bones that cannot stretch.
        let s0 = shots[0]
        func bone(_ s: Snapshot, _ a: Joint, _ b: Joint) -> Float { distance(s.at[a]!, s.at[b]!) }
        let leg = (bone(s0, .legL, .shinL) + bone(s0, .shinL, .footL) + bone(s0, .legR, .shinR) + bone(s0, .shinR, .footR)) / 2
        let arm = (bone(s0, .armL, .foreL) + bone(s0, .foreL, .handL) + bone(s0, .armR, .foreR) + bone(s0, .foreR, .handR)) / 2
        guard leg.isFinite, leg > 1e-4, arm > 1e-4 else { throw Failure.noMotion }
        let k = 0.72 / leg
        // The floor is where the feet spend their time.
        let ankles = shots.flatMap { [$0.at[.footL]!.y, $0.at[.footR]!.y] }.sorted()
        let floor = ankles[ankles.count / 20]
        func slope(_ ankle: V3, _ toe: V3) -> Float { asin(min(1, max(-1, (ankle.y - toe.y) / max(distance(ankle, toe), 1e-5)))) * 180 / .pi }
        let flat = median(shots.flatMap { s in
            [(s.at[.footL]!, s.toeL), (s.at[.footR]!, s.toeR)].filter { $0.0.y < floor + 0.02 / k }.map { slope($0.0, $0.1) }
        } + [slope(s0.at[.footL]!, s0.toeL)])

        // Which way the hips face, counting whole turns.
        var facing: [Float] = []
        for s in shots {
            let left = s.at[.legL]! - s.at[.legR]!
            let yaw = atan2(-left.z, left.x) * 180 / .pi
            facing.append(facing.last.map { $0 + remainder(yaw - $0, 360) } ?? yaw)
        }
        // "Front" is where the dancer faces most of the time.
        let toFront = atan2(facing.reduce(0) { $0 + sin($1 * .pi / 180) }, facing.reduce(0) { $0 + cos($1 * .pi / 180) }) * 180 / .pi

        // Dancers roam; the window does not. Follow the slow part of the travel and keep the rest.
        let path = shots.map { s -> SIMD2<Float> in let h = (s.at[.legL]! + s.at[.legR]!) / 2; return SIMD2(h.x, h.z) }
        let mean = path.reduce(.zero, +) / Float(path.count)
        let roams = path.contains { simd_distance($0, mean) * k > 0.32 }
        let reach = Int(rate * 1.2)
        func centre(_ i: Int) -> SIMD2<Float> {
            guard roams else { return mean }
            let r = max(0, i - reach)...min(path.count - 1, i + reach)
            return path[r].reduce(.zero, +) / Float(r.count)
        }

        // Heads are measured against the chest, relative to how they are held on average.
        var chests: [Quat] = [], hipFrames: [Quat] = []
        for s in shots {
            let waist = (s.at[.legL]! + s.at[.legR]!) / 2
            hipFrames.append(frame(up: s.at[.spine]! - waist, left: s.at[.legL]! - s.at[.legR]!))
            chests.append(frame(up: s.at[.neck]! - s.at[.spine]!, left: s.at[.armL]! - s.at[.armR]!))
        }
        let held = zip(shots, chests).map { ($1.inverse * $0.head).normalized }
        var sum = SIMD4<Float>.zero
        for q in held { sum += dot(q.vector, held[0].vector) < 0 ? -q.vector : q.vector }
        let usual = Quat(vector: simd_normalize(sum))
        // The same goes for the resting tilt of the hip bones.
        let tilt = median(hipFrames.map { q in let up = q.act(V3(0, 1, 0)), f = q.act(V3(0, 0, 1)); return atan2(dot(up, simd_normalize(V3(f.x, 0, f.z))), up.y) * 180 / .pi })

        var frames: [Pose] = []
        for (i, s) in shots.enumerated() {
            let turn = Quat.turn(yaw: -facing[i]), c = centre(i)
            func place(_ p: V3) -> V3 { turn.act(V3(p.x - c.x, p.y - floor, p.z - c.y) * k) + V3(0, Skeleton.ankleHeight, 0) }
            var p = Pose()
            p.spin = facing[i] - toFront
            p.hips = (turn * hipFrames[i] * .turn(pitch: -tilt)).normalized
            p.hipsPosition = place((s.at[.legL]! + s.at[.legR]!) / 2) + p.hips.act(V3(0, 0.04, 0))
            let chest = (turn * chests[i]).normalized
            // Shared between the two spine joints; `frame(_:)` uses it for both.
            p.spine = simd_slerp(.identity, (p.hips.inverse * chest).normalized, 0.5).normalized
            p.head = (held[i] * usual.inverse).normalized
            for (keyPath, side, shoulder, elbow, hand) in [
                (\Pose.armL, Float(1), Joint.armL, Joint.foreL, Joint.handL), (\Pose.armR, -1, .armR, .foreR, .handR),
            ] {
                let a = s.at[shoulder]!, e = s.at[elbow]!, h = s.at[hand]!, toChest = chests[i].inverse, mirror = V3(side, 1, 1)
                p[keyPath: keyPath].hand = toChest.act((h - a) / arm) * mirror
                let along = simd_normalize(h - a + V3(0, 1e-6, 0)), out = (e - a) - along * dot(e - a, along)
                // A straight arm has no elbow direction of its own; keep the last one.
                let bend = simd_length(out) / arm
                p[keyPath: keyPath].elbow = bend > 0.02 ? simd_normalize(toChest.act(out) * mirror) : frames.last?[keyPath: keyPath].elbow ?? ArmTarget.relaxedElbow
            }
            for (keyPath, ankle, toe) in [(\Pose.footL, s.at[.footL]!, s.toeL), (\Pose.footR, s.at[.footR]!, s.toeR)] {
                let d = turn.act(toe - ankle)
                let yaw = atan2(d.x, d.z) * 180 / .pi
                p[keyPath: keyPath] = FootTarget(position: place(ankle), rotation: .turn(pitch: slope(ankle, toe) - flat, yaw: yaw))
                p[keyPath: keyPath].position.y = max(p[keyPath: keyPath].position.y, Skeleton.ankleHeight)
            }
            frames.append(p)
        }

        // Ease the end into the beginning so it can loop.
        let seam = min(Int(rate * 0.5), frames.count / 4)
        for n in 0..<seam {
            let i = frames.count - seam + n, t = smooth(Float(n + 1) / Float(seam + 1))
            var first = frames[0]
            let spin = frames[i].spin
            first.spin = spin + remainder(first.spin - spin, 360)
            let end = first.spin
            first.spin = spin
            frames[i] = frames[i].mixed(first, t)
            frames[i].spin = spin + (end - spin) * t
        }

        let motion = rhythm(frames)
        return RecordedDance(id: "dance-\(UUID().uuidString)", name: name, bpm: motion.bpm, firstBeat: motion.firstBeat,
                             energy: motion.energy, data: frames.flatMap(pack))
    }

    /// Finds the dancer's own beat: the body sinks on it, over and over at even intervals.
    private static func rhythm(_ frames: [Pose]) -> (bpm: Double, firstBeat: Double, energy: Float) {
        let skeleton = Skeleton(p: Proportions()), n = frames.count
        let solved = frames.map { skeleton.solve($0) }
        var effort = [Float](repeating: 0, count: n), speed: Float = 0
        let limbs: [Joint] = [.handL, .handR, .footL, .footR, .hips, .head]
        for i in 1..<n {
            for j in limbs { effort[i] += distance(solved[i][j], solved[i - 1][j]) * Float(rate) / Float(limbs.count) }
            speed += effort[i] / Float(n)
        }
        // Drop slower than a second's trend is posture, not rhythm.
        let reach = Int(rate * 0.5)
        func detrend(_ v: [Float]) -> [Float] {
            v.indices.map { i in let r = max(0, i - reach)...min(n - 1, i + reach); return v[i] - v[r].reduce(0, +) / Float(r.count) }
        }
        func level(_ v: [Float]) -> [Float] { let e = (v.reduce(0) { $0 + $1 * $1 } / Float(n)).squareRoot(); return e > 1e-6 ? v.map { $0 / e } : v }
        let sink = level(detrend(solved.map { -$0[.hips].y })), pulse = level(detrend(effort.map { -$0 }))
        func score(_ lag: Double) -> Float {
            var sum: Float = 0, count = 0
            var i = 0
            while Double(i) + lag + 1 < Double(n) {
                let a = Double(i) + lag, j = Int(a), t = Float(a - Double(j))
                sum += sink[i] * (sink[j] * (1 - t) + sink[j + 1] * t) + 0.6 * pulse[i] * (pulse[j] * (1 - t) + pulse[j + 1] * t)
                count += 1; i += 1
            }
            return count > n / 4 ? sum / Float(count) : -9
        }
        var best = (bpm: 116.0, score: Float(-9))
        for step in 0...220 {
            let bpm = 70 + Double(step) * 0.5, lag = rate * 60 / bpm
            let s = (score(lag) + 0.5 * score(lag * 2)) * Float(exp(-0.5 * pow(log2(bpm / 112) / 0.6, 2)))
            if s > best.score { best = (bpm, s) }
        }
        let period = rate * 60 / best.bpm
        var phase = (offset: 0.0, score: -Float.infinity)
        for offset in stride(from: 0.0, to: period, by: 0.5) {
            var sum: Float = 0, at = offset, count: Float = 0
            while Int(at) < n { sum += sink[Int(at)]; at += period; count += 1 }
            if sum / count > phase.score { phase = (offset, sum / count) }
        }
        return (best.bpm, phase.offset / rate, min(1, max(0.1, speed / 1.9)))
    }
}

// MARK: Storage

extension ModelLibrary {
    private static var dances: URL { folder.deletingLastPathComponent().appending(path: "dances.plist") }

    static func loadDances() -> [RecordedDance] {
        (try? Data(contentsOf: dances)).flatMap { try? PropertyListDecoder().decode([RecordedDance].self, from: $0) } ?? []
    }

    static func save(_ all: [RecordedDance]) throws {
        try FileManager.default.createDirectory(at: dances.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(all).write(to: dances, options: .atomic)
    }
}
