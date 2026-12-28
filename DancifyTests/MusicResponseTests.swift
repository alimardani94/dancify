import Foundation
import Testing
import simd
@testable import Dancify

/// Verse (pad and soft hats) → drop (kick, bass, snare) → breakdown (pad only) → drop, eight bars each.
private func song(bpm: Double, rate: Double) -> [Float] {
    var rng = SystemRandomNumberGenerator()
    let beat = 60 / bpm
    return (0..<Int(32 * 4 * beat * rate)).map { i in
        let t = Double(i) / rate, bar = t / beat / 4, since = t.truncatingRemainder(dividingBy: beat)
        let noise = Double.random(in: -1...1, using: &rng)
        let offbeat = (t + beat / 2).truncatingRemainder(dividingBy: beat)
        let pad = [220.0, 277, 330].reduce(0) { $0 + sin(2 * .pi * $1 * t) } * 0.03
        switch bar {
        case ..<8: return Float(pad + 0.04 * noise * exp(-offbeat * 50))
        case 16..<24: return Float(pad * 1.2)
        default:
            return Float(pad * 1.6 + 0.6 * sin(2 * .pi * 55 * since) * exp(-since * 16) + 0.16 * noise * exp(-offbeat * 45)
                + 0.2 * noise * exp(-t.truncatingRemainder(dividingBy: 2 * beat) * 25) + 0.15 * sin(2 * .pi * 110 * t))
        }
    }
}

@Suite struct MusicResponseTests {
    @Test func followsTheSongsSections() {
        let rate = 44100.0, bpm = 124.0
        var tracker = BeatTracker(sampleRate: rate), clock = PhraseClock(), dancer = Choreographer(signature: .groove, seed: 7)
        let samples = song(bpm: bpm, rate: rate), step = Int(rate / 60), bar = 4 * 60 / bpm
        var intensity: [Int: [Float]] = [:], drops: [Double] = [], moves: [Int: [Move]] = [:], kicks = 0, up = false, cue = -1
        for (f, start) in stride(from: 0, to: samples.count - step, by: step).enumerated() {
            tracker.process(Array(samples[start..<start + step]))
            let time = Double(f) / 60, section = Int(time / bar / 8), into = time - Double(section) * bar * 8
            clock.advance(beat: time * bpm / 60, bpm: bpm, feel: tracker.feel)
            _ = dancer.pose(beat: time * bpm / 60, cue: clock.cue, feel: tracker.feel, inSync: false)
            if into > 4 { intensity[section, default: []].append(tracker.feel.intensity) }
            if clock.cue.index != cue {
                cue = clock.cue.index
                if clock.cue.isDrop { drops.append(time) }
                if into > 4 { moves[section, default: []].append(dancer.move) }
            }
            if section == 1, into > 4 { if tracker.feel.kick > 0.6, !up { kicks += 1 }; up = tracker.feel.kick > 0.35 }
        }
        func mean(_ s: Int) -> Float { intensity[s]!.reduce(0, +) / Float(intensity[s]!.count) }
        #expect(mean(0) < 0.6 && mean(1) > 0.8 && mean(2) < 0.25 && mean(3) > 0.8, "\((0..<4).map(mean))")
        // Both drops are noticed within a bar and a half.
        for at in [8, 24.0] { #expect(drops.contains { $0 > at * bar && $0 < (at + 1.5) * bar }, "drops at \(drops.map { $0 / bar })") }
        // One pulse per kick drum.
        #expect(abs(Double(kicks) - (8 * bar - 4) * bpm / 60) <= 2, "\(kicks) kicks")
        // Big moves for the drop, small ones for the breakdown.
        func size(_ s: Int) -> Float { moves[s]!.map(\.character.energy).reduce(0, +) / Float(moves[s]!.count) }
        #expect(size(1) > 0.75 && size(2) < 0.5, "\(moves)")
    }

    @Test func tempoDecidesTheMoves() {
        func used(_ bpm: Double, _ feel: MusicFeel) -> [Move] {
            var c = Choreographer(signature: .groove, seed: 3)
            return (0..<40).map { i in
                _ = c.pose(beat: Double(i * 8), cue: Cue(index: i, start: Double(i * 8), bpm: bpm, feel: feel), feel: feel, inSync: false)
                return c.move
            }
        }
        let ballad = used(70, MusicFeel(intensity: 0.25, punch: 0.15)), club = used(132, MusicFeel(intensity: 0.95, punch: 0.95))
        #expect(ballad.allSatisfy { $0.character.energy < 0.6 }, "\(Set(ballad))")
        #expect(club.allSatisfy { $0.character.energy > 0.55 }, "\(Set(club))")
        #expect(Set(ballad).isDisjoint(with: Set(club)))
        #expect(Set(club).count >= 5 && Set(ballad).count >= 4)
        #expect(zip(club, club.dropFirst()).allSatisfy { $0 != $1 })
    }

    @Test func everyMoveGetsUsedForSomeMusic() {
        var used = Set<Move>()
        for bpm in [72.0, 95, 118, 128, 160] {
            for intensity in [0.1, 0.35, 0.6, 0.85, 1] as [Float] {
                for punch in [0.15, 0.5, 0.9] as [Float] { for style in MusicStyle.allCases {
                    var c = Choreographer(signature: .groove, seed: 11)
                    for i in 0..<16 {
                        let feel = MusicFeel(intensity: intensity, punch: punch, style: style)
                        _ = c.pose(beat: Double(i * 8), cue: Cue(index: i, start: Double(i * 8), bpm: bpm, feel: feel), feel: feel, inSync: false)
                        used.insert(c.move)
                    }
                } }
            }
        }
        #expect(used.count == Move.allCases.count, "never used: \(Set(Move.allCases).subtracting(used))")
    }

    /// Drums played from a pattern of eighths (or of thirds of a beat), with a melody and a little human timing.
    private func drums(_ dum: [Double], _ tek: [Double], perBeat: Double, bpm: Double, melody: Bool, seconds: Double = 20, rate: Double = 44100) -> [Float] {
        var rng = SplitMixForTests(state: UInt64(bpm * 10) + UInt64(dum.count)), out = [Float](repeating: 0, count: Int(seconds * rate))
        let step = 60 / bpm / perBeat
        func play(_ at: Double, _ level: Double, _ sound: (Double) -> Double) {
            let start = Int((at + Double.random(in: -0.008...0.008, using: &rng)) * rate)
            for i in 0..<Int(0.2 * rate) where start + i >= 0 && start + i < out.count { out[start + i] += Float(level * sound(Double(i) / rate)) }
        }
        for k in 0..<Int(seconds / step) {
            let t = Double(k) * step
            if dum[k % dum.count] > 0 { play(t, 0.55 * dum[k % dum.count]) { sin(2 * .pi * 80 * $0) * exp(-$0 * 22) } }
            if tek[k % tek.count] > 0 { play(t, 0.22 * tek[k % tek.count]) { Double.random(in: -1...1, using: &rng) * exp(-$0 * 35) } }
            if melody, k % 3 != 1 { play(t, 0.05) { sin(2 * .pi * 330 * $0) * exp(-$0 * 6) } }
        }
        return out
    }

    @Test(arguments: [92.0, 104, 118, 130], [false, true])
    func rhythmsAreToldApart(bpm: Double, melody: Bool) {
        let g = 0.25        // soft fills between the main strokes
        let songs: [(String, MusicStyle, [Double], [Double], Double)] = [
            ("maqsum", .arabic, [1, 0, 0, 0, 1, 0, 0, 0], [0, 1, g, 1, 0, g, 1, g], 2),
            ("baladi", .arabic, [1, 1, 0, 0, 1, 0, 0, 0], [0, 0, 0, 1, 0, g, 1, 0], 2),
            ("saidi", .arabic, [1, 0, 0, 1, 1, 0, 0, 0], [0, 1, 0, 0, 0, 0, 1, g], 2),
            ("six-eight", .persian, [1, 0, 0, 1, 0, 0], [0, 0.6, 1, g, 0.6, 1], 3),
            ("six-eight, busier", .persian, [1, 0, 0, 0, 0, 1], [g, 0.8, 1, 1, 0.8, 0.5], 3),
            ("rock", .general, [1, 0, 0, 0, 1, 1, 0, 0], [g, g, 1, g, g, g, 1, g], 2),
            ("house", .general, [1, 0, 1, 0, 1, 0, 1, 0], [0, 1, 0.5, 1, 0, 1, 0.5, 1], 2),
            ("shuffle", .swing, [1, 0, 0, 0, 0, 0], [0.4, 0, 0.4, 1, 0, 0.4], 3),
            ("reggaeton", .latin, [1, 0, 0, 0, 1, 0, 0, 0], [0, 0, 0, 1, 0, 0, 1, 0], 4),
            ("four to the floor", .general, [1, 0, 1, 0, 1, 0, 1, 0], [0, 0, 1, 0, 0, 0, 1, 0], 2),
            ("sixteenth hats", .general, [1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 0], [0.4, g, 0.4, g, 1, g, 0.4, g, 0.4, g, 0.4, g, 1, g, 0.4, g], 4),
        ]
        for (name, style, dum, tek, perBeat) in songs {
            var tracker = BeatTracker(sampleRate: 44100)
            tracker.process(drums(dum, tek, perBeat: perBeat, bpm: bpm, melody: melody))
            #expect(tracker.feel.style == style, "\(name) at \(bpm), heard \(tracker.feel.style) at \(tracker.beat?.bpm ?? 0)")
        }
    }

    @Test func eachTraditionGetsItsOwnDances() {
        for style in MusicStyle.allCases {
            for intensity in [0.3, 0.6, 0.95] as [Float] {
                var c = Choreographer(signature: .groove, seed: 5), own = 0
                for i in 0..<40 {
                    let feel = MusicFeel(intensity: intensity, punch: 0.6, style: style)
                    _ = c.pose(beat: Double(i * 8), cue: Cue(index: i, start: Double(i * 8), bpm: 116, feel: feel), feel: feel, inSync: false)
                    if style.moves.contains(c.move) { own += 1 }
                }
                #expect(own >= 24, "\(style) at \(intensity): \(own) of 40")
            }
        }
    }

    @Test func rowsFitTheScreen() {
        #expect(AppModel.row(3, around: 700, from: 50, to: 1400, metre: 100) == [595, 700, 805])
        let tight = AppModel.row(9, around: 100, from: 50, to: 450, metre: 100)
        #expect(tight.first == 50 && tight.last == 450)
        #expect(AppModel.row(2, around: 60, from: 50, to: 1400, metre: 100).first == 50)
    }

    @Test func fullScreenIsToldFromMaximised() {
        let laptop = (size: CGSize(width: 1352, height: 878), notch: CGFloat(28.5)), desk = (size: CGSize(width: 1920, height: 1080), notch: CGFloat(0))
        let bar = PauseReason.Window(frame: CGRect(x: 0, y: 0, width: 1352, height: 29), layer: 24)
        func front(_ y: Double, _ w: Double, _ h: Double, x: Double = 0) -> PauseReason.Window { .init(frame: CGRect(x: x, y: y, width: w, height: h), isFront: true) }
        #expect(PauseReason.isFullScreen([front(0, 1352, 878), bar], screens: [laptop]))
        #expect(PauseReason.isFullScreen([front(28.5, 1352, 849.5)], screens: [laptop]))
        #expect(!PauseReason.isFullScreen([front(29, 1352, 849), bar], screens: [laptop]))
        #expect(!PauseReason.isFullScreen([front(29, 1352, 779), bar], screens: [laptop]))
        #expect(PauseReason.isFullScreen([front(0, 1920, 1080, x: 1352), bar], screens: [laptop, desk]))
        var behind = front(0, 1352, 878); behind.isFront = false
        #expect(!PauseReason.isFullScreen([behind, bar], screens: [laptop]))
    }

    @Test func inSyncEveryoneDoesTheSameMove() {
        var a = Choreographer(signature: .disco, seed: 1), b = Choreographer(signature: .robot, seed: 99)
        for i in 0..<20 {
            let cue = Cue(index: i, start: Double(i * 8), feel: MusicFeel(intensity: 0.7))
            // The second one joins late.
            _ = a.pose(beat: Double(i * 8), cue: cue, feel: cue.feel, inSync: true)
            if i > 5 {
                _ = b.pose(beat: Double(i * 8) + 1, cue: cue, feel: cue.feel, inSync: true)
                #expect(a.move == b.move)
            }
        }
    }

    /// Full performances, transitions and all: no jumps, no floating, no skating.
    @Test(arguments: [(UInt64(1), MusicStyle.general), (2, .general), (3, .general), (4, .general), (5, .general), (6, .general)]
          + MusicStyle.allCases.filter { $0 != .general }.map { (7, $0) })
    func dancingIsSmoothAndGrounded(seed: UInt64, style: MusicStyle) {
        let skeleton = Skeleton(p: Proportions()), dt: Float = 1 / 60, bpm = 120.0
        var sim = BodySim(skeleton: skeleton, signature: .groove, camera: StageCamera(side: 420), position: .zero, seed: seed)
        var world = BodySim.Surroundings(), clock = PhraseClock(), last: SolvedPose?, lastSpeed: [V3]?
        world.isDancing = true
        var skating: Float = 0, planted: Float = 0, worst: (Float, String) = (0, ""), fastest: (Float, String) = (0, "")
        for f in 0..<(60 * 90) {
            world.beat = Double(f) / 60 * bpm / 60
            world.feel = MusicFeel(intensity: 0.55 + 0.45 * sin(Float(f) / 400), punch: 0.6, kick: exp(-Float(world.beat.truncatingRemainder(dividingBy: 1)) * 4), style: style)
            world.bpm = bpm
            clock.advance(beat: world.beat, bpm: bpm, feel: world.feel)
            world.cue = clock.cue
            sim.step(dt, world)
            let s = skeleton.solve(sim.pose)
            if let last, f > 60 {
                let speed = Joint.allCases.map { (s[$0] - last[$0]) / dt }
                for j in Joint.allCases {
                    if length(speed[j.rawValue]) > fastest.0 { fastest = (length(speed[j.rawValue]), "\(sim.move) \(j) beat \(world.beat)") }
                    if let lastSpeed {
                        let a = length(speed[j.rawValue] - lastSpeed[j.rawValue]) / dt
                        if a > worst.0 { worst = (a, "\(sim.move) \(j) beat \(world.beat)") }
                    }
                }
                lastSpeed = speed
                let isGliding = [.moonwalk, .spin, .salsaTurn, .popTurn, .twist, .shuffle, .runningMan, .merengue, .azonto, .suzieQ, .shortyGeorge, .chakkar, .footwork, .backspin, .handFreeze, .splits].contains(sim.move)
                if !isGliding {
                    for foot in [Joint.footL, .footR] where s[foot].y < 0.09 && last[foot].y < 0.09 {
                        planted += dt
                        skating += distance(SIMD2(s[foot].x, s[foot].z), SIMD2(last[foot].x, last[foot].z))
                    }
                }
            }
            last = s
        }
        #expect(fastest.0 < 7.5, "\(fastest) m/s")
        // The robot's snap and the running man's stamp are the sharpest, at about 360.
        #expect(worst.0 < 400, "\(worst) m/s²")
        #expect(skating / max(planted, 1) < 0.05, "planted feet drift \(skating / planted * 100) cm/s")
    }

    /// Each move by itself, over and over: nothing flips, and nobody's head goes through the floor.
    @Test(arguments: Move.allCases)
    func everyMoveIsSmooth(move: Move) {
        let skeleton = Skeleton(p: Proportions()), dt: Float = 1 / 60
        var last: SolvedPose?, fastest: (Float, String) = (0, ""), lowest: Float = 9
        for f in 0..<(60 * 32) {
            let beat = Double(f) / 30, s = skeleton.solve(move.pose(beat: beat, energy: 1))
            lowest = min(lowest, s[.head].y)
            if let last {
                for j in Joint.allCases where distance(s[j], last[j]) / dt > fastest.0 { fastest = (distance(s[j], last[j]) / dt, "\(j) at beat \(beat)") }
            }
            last = s
        }
        #expect(fastest.0 < 9, "\(fastest) m/s")
        #expect(lowest > 0.15)
    }

    @Test func turningADancer() {
        var world = BodySim.Surroundings()
        let skeleton = Skeleton(p: Proportions())
        var sim = BodySim(skeleton: skeleton, signature: .groove, camera: StageCamera(side: 420), position: .zero, seed: 5)
        func run(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { world.beat += 2.0 / 60; sim.step(1 / 60, world) } }
        func front() -> V3 { skeleton.solve(sim.pose).rotation[Joint.hips.rawValue].act(V3(0, 0, 1)) }
        run(1)
        #expect(front().z > 0.8)
        sim.face(90)
        #expect(sim.isTurning)
        run(1.5)
        #expect(front().x > 0.8 && !sim.isTurning)
        sim.turn(by: 90)
        run(1.5)
        #expect(front().z < -0.8 && abs(sim.restingFacing) == 180)
        // Still facing away after a fall.
        sim.grab(.chest, at: sim.screenPoint(skeleton.solve(sim.pose)[.chest]))
        for i in 1...40 { sim.drag(to: SIMD2(0, Double(i) * 18)); run(1.0 / 60) }
        sim.release(world)
        run(6)
        #expect(sim.state == .grounded && front().z < -0.8)
    }
}

private struct SplitMixForTests: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// While the user works in another app, the dancers share out the two bottom corners.
@Test(arguments: [1, 2, 5, 20])
func cornersLeaveTheMiddleFree(count: Int) {
    let places = AppModel.corners(count, from: 100, to: 1540, metre: 60)
    #expect(places.count == count && places == places.sorted())
    #expect(places.allSatisfy { ($0 >= 130 && $0 < 100 + 0.3 * 1440) || ($0 <= 1510 && $0 > 1540 - 0.3 * 1440) })
}

@Test func onlyAWindowToWorkInSendsThemToTheCorners() {
    func window(_ w: Double, _ h: Double, layer: Int = 0, isFront: Bool = true) -> PauseReason.Window { .init(frame: CGRect(x: 0, y: 40, width: w, height: h), layer: layer, isFront: isFront) }
    #expect(PauseReason.isWorking([window(900, 700)]))
    #expect(!PauseReason.isWorking([]))                                 // its windows are on another desktop
    #expect(!PauseReason.isWorking([window(900, 700, isFront: false)])) // somebody else's window
    #expect(!PauseReason.isWorking([window(200, 60), window(900, 700, layer: 25)]))
}
