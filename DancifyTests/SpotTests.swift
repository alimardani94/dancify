@testable import Dancify
import Foundation
import simd
import Testing

struct SpotTests {
    private func dancer(facing: Float = 0) -> BodySim {
        BodySim(skeleton: Skeleton(p: Proportions()), signature: .groove, camera: StageCamera(side: 420), position: SIMD2(700, 0), seed: 2, facing: facing)
    }
    private let skeleton = Skeleton(p: Proportions())

    private func click(_ spot: Spot, _ sim: inout BodySim) {
        let place = spot.example(on: skeleton.solve(sim.pose), headSize: skeleton.headSize)
        sim.poke(place.joint, at: sim.screenPoint(place.at))
    }

    @Test(arguments: Spot.allCases)
    func everyPartIsFoundWhereItIs(spot: Spot) {
        var sim = dancer(facing: spot == .back ? 180 : 0)
        for _ in 0..<20 { sim.step(1 / 60, .init()) }
        let place = spot.example(on: skeleton.solve(sim.pose), headSize: skeleton.headSize)
        let found = sim.spot(place.joint, at: sim.screenPoint(place.at))
        #expect(found.spot == spot && found.side == 1)
    }

    @Test func leftAndRightAreTheDancersOwn() {
        for facing in [Float(0), 180] {
            var sim = dancer(facing: facing)
            for _ in 0..<20 { sim.step(1 / 60, .init()) }
            let s = skeleton.solve(sim.pose), middle = (s[.hips] + s[.neck]) / 2
            #expect(sim.spot(.chest, at: sim.screenPoint(mix(middle, s[.armL], t: 0.5))).side == 1)
            #expect(sim.spot(.chest, at: sim.screenPoint(mix(middle, s[.armR], t: 0.5))).side == -1)
        }
    }

    /// No two parts are answered in the same way.
    @Test func everyPartHasItsOwnAnswer() {
        let answers = Spot.allCases.map { spot -> [V3] in
            var r = Reaction(spot, side: 1), all: [V3] = []
            for _ in 0..<5 {
                for _ in 0..<12 { r.advance(1 / 60) }
                var pose = Pose.standing
                r.apply(to: &pose, on: skeleton)
                all += skeleton.solve(pose).position
            }
            return all
        }
        for i in answers.indices { for j in answers.indices where j > i {
            let apart = zip(answers[i], answers[j]).map { distance($0, $1) }.max()!
            #expect(apart > 0.12, "\(Spot.allCases[i]) and \(Spot.allCases[j]) are only \(apart) m apart")
        } }
    }

    @Test(arguments: Spot.allCases)
    func answersAreSmoothHoweverOftenTheyAreClicked(spot: Spot) {
        for (isDancing, again) in [(false, [Int]()), (true, []), (false, [58, 72, 80])] {
            var sim = dancer(), calm = sim, world = BodySim.Surroundings(), last: [V3]?, speeds: [V3]?, fastest: Float = 0, jolt: Float = 0, jolted = "", lowest: Float = 1, moved: Float = 0
            world.isDancing = isDancing
            for f in 0..<190 {
                world.beat += 2.0 / 60
                if f == 40 { click(spot, &sim) }
                // Then other parts, before the first answer is over.
                if let n = again.firstIndex(of: f) { click(Spot.allCases[(Spot.allCases.firstIndex(of: spot)! + 5 * (n + 1)) % Spot.allCases.count], &sim) }
                sim.step(1 / 60, world); calm.step(1 / 60, world)
                let s = skeleton.solve(sim.pose).position, c = skeleton.solve(calm.pose).position
                if let last, f > 10 {
                    let now = zip(s, last).map { ($0 - $1) * 60 }
                    fastest = max(fastest, now.map { length($0) }.max()!)
                    if let speeds, !isDancing {
                        let jump = zip(now, speeds).map { distance($0, $1) }, most = jump.max()!
                        if most > jolt { jolt = most; jolted = "\(Joint(rawValue: jump.firstIndex(of: most)!)!) at frame \(f)" }
                    }
                    speeds = now
                }
                last = s
                moved = max(moved, zip(s, c).map { distance($0, $1) }.max()!)
                lowest = min(lowest, s[Joint.footL.rawValue].y, s[Joint.footR.rawValue].y)
                if f > 172 { #expect(zip(s, c).allSatisfy { distance($0, $1) < 0.01 }, "not back at \(f)") }
            }
            #expect(moved > 0.05 && fastest < 9 && jolt < 3 && lowest > 0.05, "moved \(moved), \(fastest) m/s, jolt \(jolt) m/s (\(jolted)), feet at \(lowest) m; dancing \(isDancing), again \(again)")
        }
    }
}
