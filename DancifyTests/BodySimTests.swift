import Foundation
import Testing
import simd
@testable import Dancify

private struct Stage {
    var sim: BodySim
    var world = BodySim.Surroundings()

    init(at position: SIMD2<Double> = SIMD2(700, 80), spec: CharacterSpec = CharacterSpec.roster[0]) {
        world.floorY = 80
        world.isDancing = true
        sim = BodySim(skeleton: Skeleton(p: spec.proportions), signature: spec.signature,
                      camera: StageCamera(side: 420), position: position, seed: 5)
    }

    /// Runs the simulation, returning each distinct state it passes through.
    mutating func run(_ seconds: Double) -> [BodySim.State] {
        var seen = [sim.state]
        for _ in 0..<Int(seconds * 60) {
            world.beat += 2.0 / 60
            sim.step(1 / 60, world)
            if sim.state != seen.last { seen.append(sim.state) }
        }
        return seen
    }

    mutating func carry(_ joint: Joint, up height: Double) {
        let grip = sim.screenPoint(Skeleton(p: CharacterSpec.roster[0].proportions).solve(sim.pose)[joint])
        sim.grab(joint, at: grip)
        for i in 1...30 { sim.drag(to: grip + SIMD2(0, height * Double(i) / 30)); _ = run(1.0 / 60) }
        _ = run(0.6)
    }
}

@Test func droppedFromTheTopCrashesGetsUpAndDances() {
    var s = Stage()
    _ = s.run(0.5)
    s.carry(.chest, up: 700)
    #expect(s.sim.state == .held(.chest))
    #expect(s.sim.position.y > 600)

    s.sim.release(s.world)
    let states = s.run(6)
    #expect(states == [.falling(crash: true), .crashed, .gettingUp, .grounded])
    #expect(s.sim.position.y == 80)
    #expect(s.sim.expression == .happy)
}

@Test func shortDropLandsOnFeet() {
    var s = Stage()
    _ = s.run(0.5)
    s.carry(.chest, up: 120)
    s.sim.release(s.world)
    #expect(s.run(3) == [.falling(crash: false), .landing, .grounded])
}

@Test func heldLimbStaysUnderTheCursor() {
    var s = Stage()
    _ = s.run(0.5)
    s.carry(.handL, up: 400)
    let grip = s.sim.screenPoint(Skeleton(p: CharacterSpec.roster[0].proportions).solve(s.sim.pose)[.handL])
    let cursor = SIMD2(700.0, 480)
    #expect(abs(grip.y - cursor.y) < 260)
    // Once settled, the grip must not drift.
    _ = s.run(0.5)
    let later = s.sim.screenPoint(Skeleton(p: CharacterSpec.roster[0].proportions).solve(s.sim.pose)[.handL])
    #expect(distance(grip, later) < 2)
}

@Test func withoutGravityDancersStayPut() {
    var s = Stage()
    s.world.gravity = false
    _ = s.run(0.5)
    s.carry(.chest, up: 400)
    s.sim.release(s.world)
    let y = s.sim.position.y
    #expect(s.run(2).last == .grounded)
    #expect(abs(s.sim.position.y - y) < 1)
    #expect(y > 300)
}

@Test func thrownDancersStayOnScreen() {
    var s = Stage()
    _ = s.run(0.2)
    s.carry(.chest, up: 500)
    s.sim.velocity = SIMD2(9000, 0)
    s.sim.release(s.world)
    for _ in 0..<300 {
        s.sim.step(1 / 60, s.world)
        #expect(s.sim.position.x >= s.world.minX && s.sim.position.x <= s.world.maxX)
    }
}

@Test(arguments: Move.allCases)
func movesAreContinuousAndGrounded(move: Move) {
    let skeleton = Skeleton(p: Proportions())
    var last: SolvedPose?
    for i in 0...(16 * 64) {
        let solved = skeleton.solve(move.pose(beat: Double(i) / 64, energy: 1))
        #expect(solved.position.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        #expect(solved[.footL].y > 0.05 && solved[.footR].y > 0.05)
        if let last {
            for j in Joint.allCases { #expect(distance(last[j], solved[j]) < 0.16, "\(move) \(j) jumps at beat \(Double(i) / 64)") }
        }
        last = solved
    }
}

@Test func mirroringSwapsSides() {
    let skeleton = Skeleton(p: Proportions())
    let pose = Move.disco.pose(beat: 0.3, energy: 0.8)
    let a = skeleton.solve(pose), b = skeleton.solve(pose.mirrored)
    let flip = V3(-1, 1, 1)
    #expect(distance(a[.handL] * flip, b[.handR]) < 0.001)
    #expect(distance(a[.footR] * flip, b[.footL]) < 0.001)
}
