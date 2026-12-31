import Foundation
import Testing
import simd
@testable import Dancify

@Suite struct LimbHoldTests {
    private static let limbs: [Joint] = [.footL, .footR, .shinL, .shinR, .handL, .handR]
    private let skeleton = Skeleton(p: Proportions())

    private func dancer(facing: Float = 0) -> BodySim {
        var sim = BodySim(skeleton: skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(700, 0), seed: 5, facing: facing)
        for _ in 0..<30 { sim.step(1 / 60, .init()) }
        return sim
    }

    /// Pulled about in every way: never upside down, never in a jump, always in the hand.
    @Test(arguments: limbs, [Float(0), 60, 180, -90])
    func staysUprightAndSmooth(joint: Joint, facing: Float) {
        for way in 0..<8 {
            var sim = dancer(facing: facing), at = sim.screenPoint(skeleton.solve(sim.pose)[joint]), last: SolvedPose?, fastest: (Float, Int) = (0, 0)
            let start = at.y
            let angle = Double(way) * .pi / 4
            sim.grab(joint, at: at)
            for f in 0..<300 {
                if f > 20, f < 120 { at += SIMD2(cos(angle), sin(angle)) * 3 } else if f >= 150, f < 260 { at += SIMD2(9 * sin(Double(f - 150) / 11), 2) }
                sim.drag(to: at)
                sim.step(1 / 60, .init())
                let s = skeleton.solve(sim.pose)
                #expect(s[.head].y > s[.hips].y + 0.25, "\(joint) pulled \(way): upside down at \(f)")
                #expect(sim.position.y >= 0)
                if let last { for j in Joint.allCases { fastest = max(fastest, (distance(s[j], last[j]) * 60, f), by: { $0.0 < $1.0 }) } }
                last = s
                // Below the floor nobody can follow.
                if f > 200, at.y > start + 4 { #expect(distance(sim.screenPoint(s[joint]), at) < 12, "\(joint) slipped") }
            }
            #expect(fastest.0 < 7, "\(joint) facing \(facing) pulled \(way): \(fastest)")
        }
    }

    @Test(arguments: [Joint.footL, .footR]) func aLegGoesOutToTheSideWhileTheOtherStands(joint: Joint) {
        var sim = dancer(), at = sim.screenPoint(skeleton.solve(sim.pose)[joint])
        let out: Double = joint == .footL ? 1 : -1, other: Joint = joint == .footL ? .footR : .footL
        sim.grab(joint, at: at)
        for _ in 0..<30 { sim.step(1 / 60, .init()) }
        #expect(distance(sim.screenPoint(skeleton.solve(sim.pose)[joint]), at) < 2, "moved before the hand did")
        for _ in 0..<60 { at += SIMD2(out * 1.3, 0.5); sim.drag(to: at); sim.step(1 / 60, .init()) }
        let s = skeleton.solve(sim.pose)
        #expect(abs(s[joint].x - s[other].x) > 0.55 && s[other].y < 0.1)
        #expect(abs(sim.position.x - 700) < 12 && sim.position.y < 6, "\(sim.position)")
        // Let go: they put it down and carry on, without falling over.
        sim.release(.init())
        #expect(sim.state == .grounded)
        for _ in 0..<60 { sim.step(1 / 60, .init()) }
        #expect(skeleton.solve(sim.pose)[joint].y < 0.1 && sim.isFree)
    }

    @Test func withoutGravityTheyAreCarriedByALimbToo() {
        var sim = dancer(), world = BodySim.Surroundings()
        world.gravity = false
        var at = sim.screenPoint(skeleton.solve(sim.pose)[.footL])
        sim.grab(.footL, at: at)
        for _ in 0..<120 { at.y += 5; sim.drag(to: at); sim.step(1 / 60, world) }
        sim.release(world)
        for _ in 0..<60 { sim.step(1 / 60, world) }
        #expect(sim.state == .grounded && sim.position.y > 250)
    }

    @Test func theScreenIsMeasuredBothWays() {
        let camera = StageCamera(side: 420)
        for p in [V3(0.7, 1.2, 0.3), V3(-0.4, 0.1, -0.2)] {
            let back = camera.unproject(camera.project(p) - camera.floorPoint, depth: p.z)
            #expect(distance(back, SIMD2(p.x, p.y)) < 0.001)
        }
    }
}

private func max(_ a: (Float, Int), _ b: (Float, Int), by less: ((Float, Int), (Float, Int)) -> Bool) -> (Float, Int) { less(a, b) ? b : a }

@Suite struct ImpromptuTests {
    @Test func theyCallAndThenDanceAndThenRest() {
        var i = Impromptu(), called: [Double] = [], danced = 0.0, last: Float = 0, peak: Float = 0
        for f in 0..<(60 * 300) {
            if i.update(1 / 60, caller: "nova") == "nova" {
                called.append(Double(f) / 60)
                #expect(i.phase == .calling("nova") && Impromptu.lines.contains(i.line!))
            }
            if i.isDancing { danced += 1 / 60; peak = Swift.max(peak, i.energy); if danced < 30 { #expect(i.energy >= last); last = i.energy } }
        }
        #expect(called.count >= 2 && abs(called[0] - Impromptu.first) < 0.1)
        #expect(zip(called, called.dropFirst()).allSatisfy { $1 - $0 > Impromptu.pause.lowerBound })
        #expect(danced > 60 && peak > 0.9)
        #expect(Impromptu.lines[0] == "Let’s start dancing!")
    }

    @Test func nobodyCallsWhileTheyAreBusyAndMusicStartsOver() {
        var i = Impromptu()
        for _ in 0..<6000 { #expect(i.update(1 / 60, caller: nil) == nil) }
        #expect(i.update(1 / 60, caller: "a") == "a")
        i.rest()
        #expect(i.phase == .none && i.line == nil)
        #expect(i.update(1 / 60, caller: "a") == nil)
    }
}
