import Testing
import simd
@testable import Dancify

@Suite struct ShowMoveTests {
    /// Everybody's body: tall, short, round and thin.
    private static let bodies = CharacterSpec.roster.map { Skeleton(p: $0.proportions) }

    @Test func splitsAreAllTheWayDown() {
        for body in Self.bodies {
            for (beat, isSide) in [(4.0, true), (12.0, false)] {
                let s = body.solve(Move.splits.pose(beat: beat, energy: 1))
                let left = normalize(s[.footL] - s[.legL]), right = normalize(s[.footR] - s[.legR])
                #expect(acos(min(max(dot(left, right), -1), 1)) * 180 / .pi > 172)
                #expect(s[.hips].y < 0.18 && s[.footL].y < 0.15 && s[.footR].y < 0.15)
                // Straight legs, not a squat.
                #expect(distance(s[.footL], s[.legL]) > 0.97 * (body.thigh + body.shin) && distance(s[.footR], s[.legR]) > 0.97 * (body.thigh + body.shin))
                if isSide { #expect(abs(left.x) > 0.95) }
            }
            // Up on both feet in between.
            for beat in [0.0, 8, 16] { #expect(body.solve(Move.splits.pose(beat: beat, energy: 1))[.hips].y > 0.85 * body.hipHeight) }
        }
    }

    /// Everything that is danced on a pole.
    static let onThePole: [Move] = [.poleDance, .poleTricks]

    /// Calls `check` all the way through the routine, for everybody. `away` is how far a point is from the pole, seen from above.
    private func routine(_ move: Move, _ check: (_ beat: Double, _ pose: Pose, _ s: SolvedPose, _ size: Float, _ away: (V3) -> Float) -> Void) {
        for body in Self.bodies {
            let size = body.hipHeight / Skeleton.referenceHipHeight
            for i in 0..<Int(move.routine * 32) {
                let beat = Double(i) / 32, pose = move.pose(beat: beat, energy: 1), pole = pose.pole.spot * size
                check(beat, pose, body.solve(pose), size) { length(SIMD2($0.x - pole.x, $0.z - pole.z)) }
            }
        }
    }

    @Test(arguments: onThePole)
    func handsStayOnThePole(move: Move) {
        let spot = move.pose(beat: 0, energy: 1).pole.spot
        routine(move) { beat, pose, s, size, away in
            #expect(pose.pole.amount > 0.999 && distance(pose.pole.spot, spot) < 1e-4, "the pole itself never moves")
            if pose.pole.left.amount > 0.99 { #expect(away(s[.handL]) < 0.10, "left hand \(away(s[.handL])) m off at beat \(beat)") }
            if pose.pole.right.amount > 0.99 { #expect(away(s[.handR]) < 0.10, "right hand \(away(s[.handR])) m off at beat \(beat)") }
            for joint in [Joint.hips, .spine, .chest, .neck, .head] { #expect(away(s[joint]) > 0.09, "\(joint) goes through the pole at beat \(beat)") }
            // Nothing below the floor, and nobody's head on it.
            for joint in [Joint.shinL, .shinR, .hips, .handL, .handR] { #expect(s[joint].y > 0.03, "\(joint) at \(s[joint].y) m at beat \(beat)") }
            #expect(s[.head].y > 0.3, "head at \(s[.head].y) m at beat \(beat)")
        }
    }

    /// Something always holds them up there: both hands, or the legs with the pole between them.
    @Test(arguments: onThePole)
    func neverFloatsInTheAir(move: Move) {
        routine(move) { beat, pose, s, size, away in
            guard min(s[.footL].y, s[.footR].y) > 0.25 * size, beat > 1, beat < 30 else { return }
            let hands = max(pose.pole.left.amount, pose.pole.right.amount)
            // Halfway along the thigh, at the knee, or halfway down the shin.
            func grip(_ leg: Joint, _ shin: Joint, _ foot: Joint) -> Float { min(away((s[leg] + s[shin]) / 2), away(s[shin]), away((s[shin] + s[foot]) / 2)) }
            let legs = max(grip(.legL, .shinL, .footL), grip(.legR, .shinR, .footR))
            // Or it sits right in the crook of one knee.
            let crook = min(away(s[.shinL]), away(s[.shinR]))
            #expect(hands > 0.95 || legs < 0.17 || crook < 0.10, "\(move): nothing holds on at beat \(beat): hands \(hands), legs \(legs) m away")
        }
    }

    /// Spin, climb, sit, inversion and floorwork are all there.
    @Test func thePoleRoutineIsComplete() {
        let body = Skeleton(p: Proportions())
        func at(_ beat: Double) -> (pose: Pose, s: SolvedPose) { let p = Move.poleDance.pose(beat: beat, energy: 1); return (p, body.solve(p)) }
        #expect(min(at(9).s[.footL].y, at(9).s[.footR].y) > 0.4, "spinning off the floor")
        #expect(at(16).s[.hips].y > at(12.5).s[.hips].y + 0.2, "climbed")
        #expect(at(18.5).pose.pole.right.amount < 0.01 && at(18.5).pose.pole.left.amount > 0.99, "sitting on one arm")
        let hang = at(22.6)
        #expect(hang.s[.head].y < hang.s[.hips].y - 0.35 && hang.s[.shinL].y > hang.s[.hips].y + 0.15, "upside down")
        #expect(hang.pose.pole.left.amount < 0.01 && hang.pose.pole.right.amount < 0.01, "without hands")
        let floor = at(29), left = normalize(floor.s[.footL] - floor.s[.legL]), right = normalize(floor.s[.footR] - floor.s[.legR])
        #expect(dot(left, right) < -0.98 && floor.s[.hips].y < 0.2 && floor.pose.pole.left.amount > 0.99, "splits next to the pole")
    }

    /// Every trick of the second routine looks the way it is meant to.
    @Test func thePoleTricksAreAllThere() {
        for body in Self.bodies {
            func at(_ beat: Double) -> (pose: Pose, s: SolvedPose) { let p = Move.poleTricks.pose(beat: beat, energy: 1); return (p, body.solve(p)) }
            func leg(_ s: SolvedPose, _ hip: Joint, _ foot: Joint) -> V3 { normalize(s[foot] - s[hip]) }
            func angle(_ a: V3, _ b: V3) -> Float { acos(min(max(dot(a, b), -1), 1)) * 180 / .pi }
            func apart(_ s: SolvedPose) -> Float { angle(leg(s, .legL, .footL), leg(s, .legR, .footR)) }
            func handsFree(_ p: Pose) -> Bool { p.pole.left.amount < 0.01 && p.pole.right.amount < 0.01 }
            let straddle = at(9), invert = at(12), hang = at(15.1), cross = at(18.4), superman = at(25)
            #expect(apart(straddle.s) > 75 && abs(leg(straddle.s, .legL, .footL).y) < 0.35 && straddle.s[.head].y > straddle.s[.hips].y, "Straddle Spin: legs \(apart(straddle.s)), \(leg(straddle.s, .legL, .footL).y)")
            #expect(apart(invert.s) > 75 && invert.s[.head].y < invert.s[.hips].y && min(invert.s[.footL].y, invert.s[.footR].y) > invert.s[.hips].y, "Invert")
            #expect(handsFree(hang.pose) && hang.s[.head].y < hang.s[.hips].y - 0.25 && hang.s[.shinL].y > hang.s[.hips].y && abs(leg(hang.s, .legR, .footR).y) < 0.35, "Outside Leg Hang")
            #expect(handsFree(cross.pose) && leg(cross.s, .legL, .footL).y > 0.95 && leg(cross.s, .legR, .footR).y > 0.95 && normalize(cross.s[.head] - cross.s[.hips]).y < -0.95, "Inverted Crucifix")
            // Flat in the air, face down, legs together, held by one hand.
            let trunk = normalize(superman.s[.neck] - superman.s[.hips]), front = superman.s.rotation[Joint.hips.rawValue].act(V3(0, 0, 1))
            #expect(trunk.y < 0.55 && front.y < -0.8 && abs(leg(superman.s, .legL, .footL).y) < 0.35 && apart(superman.s) < 25, "Superman: trunk \(trunk.y), front \(front.y), legs \(apart(superman.s))")
            #expect(superman.pose.pole.left.amount < 0.01 && superman.pose.pole.right.amount > 0.99 && superman.s[.handL].y > superman.s[.armL].y, "Superman's arms")
        }
    }

    /// Arms and legs go round the pole, never through it.
    @Test(arguments: onThePole)
    func nothingPassesThroughThePole(move: Move) {
        let bones: [(Joint, Joint)] = [(.legL, .shinL), (.shinL, .footL), (.legR, .shinR), (.shinR, .footR), (.armL, .foreL), (.armR, .foreR)]
        for (n, body) in Self.bodies.enumerated() {
            let size = body.hipHeight / Skeleton.referenceHipHeight
            /// Which side of the pole a bone passes on, or nothing where it doesn't pass at all.
            var side = [Float?](repeating: nil, count: bones.count)
            for i in 0..<Int(move.routine * 32) {
                let pose = move.pose(beat: Double(i) / 32, energy: 1), pole = pose.pole.spot * size, s = body.solve(pose)
                for (k, bone) in bones.enumerated() {
                    let a = SIMD2(s[bone.0].x - pole.x, s[bone.0].z - pole.z), b = SIMD2(s[bone.1].x - pole.x, s[bone.1].z - pole.z), d = b - a, long = length_squared(d)
                    let u = long > 1e-6 ? -dot(a, d) / long : -1, crossed = a.x * b.y - a.y * b.x
                    guard u > 0.04, u < 0.92, long > 0.01 else { side[k] = nil; continue }
                    if let before = side[k], before * crossed < 0 { Issue.record("\(bone.0) goes through the pole at beat \(Double(i) / 32), body \(n)") }
                    side[k] = crossed
                }
            }
        }
    }

    /// Left to choose for themselves, dancers finish a routine before the next move.
    @Test(arguments: onThePole)
    func routinesAreDancedToTheEnd(move: Move) {
        var c = Choreographer(signature: .groove, seed: 3), moves: [Move] = []
        for i in 0..<56 {
            if i == 8 { c.perform(move) }
            let cue = Cue(index: i / 8, start: Double(i / 8 * 8), feel: MusicFeel(intensity: 0.6))
            _ = c.pose(beat: Double(i), cue: cue, feel: cue.feel, inSync: false)
            moves.append(c.move)
        }
        #expect(moves[8..<40].allSatisfy { $0 == move } && moves[40] != move)
    }

    /// The splits can be left halfway when the music calms down; nobody lets go of a pole for that.
    @Test(arguments: [Move.splits, .poleDance])
    func aBreakdownEndsTheSplits(move: Move) {
        var c = Choreographer(signature: .groove, seed: 3), moves: [Move] = []
        for i in 0..<32 {
            if i == 8 { c.perform(move) }
            let cue = Cue(index: i / 8, start: Double(i / 8 * 8), feel: MusicFeel(intensity: i < 16 ? 0.9 : 0.15))
            _ = c.pose(beat: Double(i), cue: cue, feel: cue.feel, inSync: false)
            moves.append(c.move)
        }
        #expect(moves[8..<16].allSatisfy { $0 == move } && moves[16..<24].allSatisfy { ($0 == move) == (move == .poleDance) }, "\(moves)")
    }

    /// Nobody's hand or foot is cut off at the edge of the window, whichever way they face.
    @Test func showMovesStayInThePicture() {
        let camera = StageCamera(side: 260)
        for body in Self.bodies {
            for move in [Move.splits, .poleDance, .poleTricks, .hipCircles] {
                for facing in stride(from: Float(0), to: 360, by: 45) {
                    for i in 0..<128 {
                        var pose = move.pose(beat: Double(i) / 4, energy: 1)
                        pose.spin += facing
                        pose.pole.facing = facing
                        let s = body.solve(pose), crown = camera.project(s[.head] + s.rotation[Joint.head.rawValue].act(V3(0, 0.30 * body.headSize, 0)))
                        #expect(crown.y > 4 && crown.y < 256, "\(move) hair at beat \(Double(i) / 4), facing \(facing): \(crown)")
                        for joint in Joint.allCases {
                            let at = camera.project(s[joint])
                            #expect(at.x > 8 && at.x < 252 && at.y > 0 && at.y < 245, "\(move) \(joint) at beat \(Double(i) / 4), facing \(facing): \(at)")
                        }
                    }
                }
            }
        }
    }

    @Test func hipsSwayAndShouldersDoNot() {
        let body = Skeleton(p: Proportions())
        var hips: [Float] = [], shoulders: [Float] = [], depth: [Float] = []
        for i in 0..<256 {
            let s = body.solve(Move.hipCircles.pose(beat: Double(i) / 16, energy: 1)), middle = (s[.armL] + s[.armR]) / 2
            hips.append(s[.hips].x); shoulders.append(middle.x); depth.append(s[.hips].z)
        }
        func width(_ a: [Float]) -> Float { a.max()! - a.min()! }
        #expect(width(hips) > 0.20 && width(shoulders) < 0.6 * width(hips) && width(depth) > 0.12)
    }

    /// The pole comes and goes with the dance, stays put on the way, and turns with the dancer.
    @Test(arguments: [Float(0), 90, 180])
    func thePoleComesAndGoes(facing: Float) {
        var sim = BodySim(skeleton: Skeleton(p: Proportions()), signature: .groove, camera: StageCamera(side: 420), position: .zero, seed: 4)
        var world = BodySim.Surroundings(), spots: [V3] = []
        world.isDancing = true
        world.feel.intensity = 0.2          // even in a quiet passage it is all there
        sim.face(facing)
        func run(_ seconds: Double) {
            for _ in 0..<Int(seconds * 60) {
                world.beat += 2.0 / 60
                sim.step(1 / 60, world)
                if sim.pose.pole.amount > 0.05 { spots.append(sim.pose.pole.spot) }
            }
        }
        run(2)
        #expect(sim.pose.pole.amount == 0)
        sim.ask(.perform(.poleDance), isDancing: true)
        run(3.3)
        #expect(sim.pose.pole.amount > 0.99)
        // Away again from the middle of a turn in the air.
        sim.ask(.perform(.groove), isDancing: true)
        run(3)
        #expect(sim.pose.pole.amount < 0.01)
        #expect(spots.count > 100 && spots.allSatisfy { distance($0, spots[0]) < 0.02 })
    }

    /// With drums in the knees and everything trailing a little, the way it is on the desktop.
    @Test(arguments: onThePole)
    func theGripHoldsWhileDancing(move: Move) {
        for (n, body) in Self.bodies.enumerated() {
            var sim = BodySim(skeleton: body, signature: .groove, camera: StageCamera(side: 420), position: .zero, seed: UInt64(n)), world = BodySim.Surroundings()
            let size = body.hipHeight / Skeleton.referenceHipHeight
            world.isDancing = true
            world.feel.intensity = 0.8
            sim.ask(.perform(move), isDancing: true)
            var gripped = 0
            for f in 0..<(60 * 17) {
                world.beat += 2.0 / 60
                world.feel.kick = exp(-Float(world.beat.truncatingRemainder(dividingBy: 1)) * 4)
                sim.step(1 / 60, world)
                guard f > 60 else { continue }
                let s = body.solve(sim.pose), pole = sim.pose.pole.spot * size
                for (hand, grip) in [(Joint.handL, sim.pose.pole.left), (.handR, sim.pose.pole.right)] where grip.amount > 0.99 {
                    gripped += 1
                    let away = length(SIMD2(s[hand].x - pole.x, s[hand].z - pole.z))
                    #expect(away < 0.10, "\(hand) \(away) m off at \(Double(f) / 60) s")
                }
            }
            #expect(gripped > 600)
        }
    }

    @Test func mirroringSwapsTheHands() {
        let pose = Move.poleDance.pose(beat: 2, energy: 1), m = pose.mirrored
        #expect(m.pole.at.x == -pose.pole.at.x && m.pole.right.amount == pose.pole.left.amount && m.pole.left.amount == pose.pole.right.amount)
    }
}
