import Foundation
import Testing
import simd
@testable import Dancify

private func dancer(at x: Double, spec: CharacterSpec? = nil, seed: UInt64 = 3) -> BodySim {
    BodySim(skeleton: Skeleton(p: spec?.proportions ?? Proportions()), signature: .groove, camera: StageCamera(side: 420), position: SIMD2(x, 0), seed: seed)
}

/// Two dancers who mind each other, the way the app runs them.
private struct Pair {
    var sims: [String: BodySim]
    var bumps = Bumps(), director = IdleDirector(seed: 2)
    var world = BodySim.Surroundings()
    var outcomes: [Bumps.Outcome] = []

    init(_ a: Double, _ b: Double) { sims = ["a": dancer(at: a), "b": dancer(at: b, seed: 8)] }
    init(crowd: [Double]) { sims = Dictionary(uniqueKeysWithValues: crowd.enumerated().map { (String(UnicodeScalar(UInt8(97 + $0))), dancer(at: $1, seed: UInt64($0 + 1))) }) }

    var everybody: [IdleDirector.Dancer] {
        sims.keys.sorted().map { id in
            let s = sims[id]!
            return .init(id: id, position: s.position, pointsPerMetre: s.camera.pointsPerMetre, isFree: s.isFree, isStanding: s.isStanding, isWithPartner: s.isWithPartner, isBusy: s.errand != nil)
        }
    }
    var bodies: [Bumps.Body] {
        sims.map { id, s in
            let footing: Bumps.Footing = switch s.state { case .grounded: .feet; case .held: .held; case .falling, .landing: .air; case .crashed, .gettingUp: .floor }
            return .init(id: id, position: s.position, metre: s.camera.pointsPerMetre, footing: footing, isWalking: s.walkingTo != nil, isGuarding: s.isGuarding, isWithPartner: s.isWithPartner, isHurt: s.injury != nil)
        }
    }
    mutating func follow(_ orders: [(id: String, order: IdleDirector.Order)]) {
        for (id, order) in orders {
            switch order {
            case let .walk(to): sims[id]!.begin(.walk(to: to), asked: true)
            case let .start(p): sims[id]!.begin(.pastime(p), asked: true)
            case .goHome: sims[id]!.goHome()
            case .stop: sims[id]!.stopErrand()
            default: break
            }
        }
    }
    mutating func run(_ seconds: Double, until done: (Pair) -> Bool = { _ in false }) {
        for _ in 0..<Int(seconds * 60) {
            world.beat += 2.0 / 60
            if director.hasRequest { follow(director.update(1 / 60, everybody, isIdle: false)) }
            for outcome in bumps.update(1 / 60, bodies, canSpin: director.isFree) {
                outcomes.append(outcome)
                switch outcome {
                case let .defend(id, side, shove, returns): sims[id]!.bump(from: side, shove: shove, returns: returns)
                case let .rebound(id, side): sims[id]!.rebound(from: side)
                case let .spin(a, b): follow(director.bring(a, .whirl, everybody, with: b))
                }
            }
            for id in sims.keys.sorted() { sims[id]!.step(1 / 60, world) }
            if done(self) { return }
        }
    }
    /// Picks `a` up by the chest and carries them somewhere, at a steady pace.
    mutating func carry(by way: SIMD2<Double>, over seconds: Double) {
        let from = sims["a"]!.screenPoint(Skeleton(p: Proportions()).solve(sims["a"]!.pose)[.chest])
        sims["a"]!.grab(.chest, at: from)
        let steps = Int(seconds * 60)
        for i in 1...steps { sims["a"]!.drag(to: from + way * Double(i) / Double(steps)); run(1.0 / 60) }
    }
}

@Suite struct ContactTests {
    // MARK: Injuries

    /// Swings a dancer up to `speed` points a second and lets go.
    private func fling(_ direction: SIMD2<Double>, speed: Double, by joint: Joint = .chest) -> BodySim {
        var sim = dancer(at: 900), world = BodySim.Surroundings()
        world.minX = -6000         // room to fly, with no wall to bounce off
        world.maxX = 6000
        sim.step(1 / 60, world)
        var at = sim.screenPoint(Skeleton(p: Proportions()).solve(sim.pose)[joint])
        sim.grab(joint, at: at)
        for i in 0..<120 { if i < 60 { at.y += 4 }; sim.drag(to: at); sim.step(1 / 60, world) }
        for _ in 0..<20 { at += simd_normalize(direction) * speed / 60; sim.drag(to: at); sim.step(1 / 60, world) }
        sim.release(world)
        for _ in 0..<(60 * 20) where sim.state != .crashed && sim.state != .grounded { sim.step(1 / 60, world) }
        return sim
    }

    @Test func onlyHardThrowsHurt() {
        #expect(fling(SIMD2(1, 0.1), speed: 900).injury == nil)
        let hard = fling(SIMD2(1, 0.1), speed: 2200), harder = fling(SIMD2(1, 0.1), speed: 2600)
        #expect(hard.injury?.part == .arm && hard.state == .crashed)
        #expect(harder.injury!.severity > hard.injury!.severity)
        #expect(fling(SIMD2(0.1, 1), speed: 2300).injury?.part == .leg)
        #expect(fling(SIMD2(1, 0.2), speed: 3000, by: .footL).injury?.part == .head)
        #expect(fling(SIMD2(-1, 0.1), speed: 2200).injury?.side == -1)
    }

    @Test func aFallFromAnyHeightIsNotAThrow() {
        var sim = dancer(at: 500)
        sim.position.y = 1500
        for _ in 0..<(60 * 8) { sim.step(1 / 60, .init()); #expect(sim.injury == nil) }
        #expect(sim.state == .grounded)
    }

    @Test func theInjuredSitOutADanceUntilTheyAreBetter() {
        var sim = fling(SIMD2(1, 0.1), speed: 2400), world = BodySim.Surroundings()
        world.maxX = 6000
        world.isDancing = true
        func run(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { world.beat += 2.0 / 60; sim.step(1 / 60, world) } }
        run(6)
        #expect(sim.state == .grounded && sim.injury != nil && !sim.isFree && sim.expression != .happy)
        let hand = Skeleton(p: Proportions()).solve(sim.pose)[.handL]
        #expect(hand.y > 0.9 && hand.z > 0.1, "the sore arm hangs at \(hand)")
        run(30)
        #expect(sim.injury == nil && sim.expression == .happy)
        world.isDancing = false
        run(2)
        #expect(sim.isFree)
    }

    @Test(arguments: Injury.Part.allCases)
    func limpingIsSmoothAndSlower(part: Injury.Part) {
        let skeleton = Skeleton(p: Proportions()), injury = Injury(part: part, side: 1, severity: 1)
        var last: SolvedPose?
        for i in 0..<600 {
            let t = Float(i) / 120
            var p = Pastime.walking(t * injury.pace, amount: 0.8)
            injury.apply(to: &p, share: 1, life: t, stride: t * injury.pace, nod: 0)
            let s = skeleton.solve(p)
            #expect(s[.footL].y > 0.05 && s[.footR].y > 0.05)
            if let last { for j in Joint.allCases { #expect(distance(s[j], last[j]) * 120 < 6, "\(j) at \(t) s") } }
            last = s
        }
    }

    // MARK: Bumping into each other

    @Test func somebodyCarriedIntoAnotherMakesThemDefendThemselves() {
        var p = Pair(400, 700)
        p.world.isDancing = true
        p.run(1)
        p.carry(by: SIMD2(300, 60), over: 1.2)
        #expect(p.outcomes.contains { if case .defend(id: "b", side: -1, _, _) = $0 { true } else { false } }, "\(p.outcomes)")
        p.run(0.5)
        let b = p.sims["b"]!, s = Skeleton(p: Proportions()).solve(b.pose)
        #expect(b.isGuarding && b.position.x > 720, "backed off to \(b.position.x)")
        #expect(min(s[.handL].y, s[.handR].y) > 1.05, "hands are up")
        #expect(b.facing < -40, "faces whoever it was")
        p.run(3)
        #expect(!p.sims["b"]!.isGuarding && p.sims["b"]!.expression == .happy)
    }

    @Test func putDownGentlyTheySpinAroundTogether() {
        for isDancing in [false, true] {
            var p = Pair(400, 700)
            p.world.isDancing = isDancing
            p.run(1)
            p.carry(by: SIMD2(240, 40), over: 1.2)
            p.run(0.4)
            p.sims["a"]!.release(p.world)
            p.run(12) { $0.sims.values.allSatisfy { $0.errand.map { if case .pastime(.whirl) = $0 { true } else { false } } ?? false } }
            #expect(p.sims.values.allSatisfy { $0.isWithPartner }, "\(p.outcomes)")
            #expect(p.sims.values.allSatisfy { $0.injury == nil })
            // Each is in front for part of every turn, never both.
            var front: [Bool: Int] = [:]
            p.run(9) { p in
                if let a = p.sims["a"]!.isInFront, let b = p.sims["b"]!.isInFront { front[a, default: 0] += 1; if a == b { Issue.record("both \(a)") } }
                return false
            }
            #expect(front[true, default: 0] > 60 && front[false, default: 0] > 60)
            p.run(8)
            #expect(p.sims.values.allSatisfy { $0.errand == nil } && !p.director.hasRequest)
        }
    }

    @Test func aThrownOneBouncesOffAndIsHurt() {
        var p = Pair(400, 800)
        p.world.maxX = 3000
        p.run(0.2)
        p.carry(by: SIMD2(0, 30), over: 0.4)
        let from = p.sims["a"]!.screenPoint(Skeleton(p: Proportions()).solve(p.sims["a"]!.pose)[.chest])
        for i in 1...6 { p.sims["a"]!.drag(to: from + SIMD2(Double(i) * 45, 0)); p.run(1.0 / 60) }
        p.sims["a"]!.release(p.world)
        p.run(1)
        #expect(p.outcomes.contains(.rebound(id: "a", side: 1)), "\(p.outcomes)")
        #expect(p.sims["a"]!.injury != nil && p.sims["a"]!.position.x < p.sims["b"]!.position.x)
        p.run(12)
        #expect(!p.sims.values.contains { $0.isWithPartner }, "nobody whirls the injured around")
    }

    @Test func walkersPutTheirHandsUpOnceAndCarryOn() {
        var p = Pair(300, 600)
        p.run(0.2)
        p.sims["a"]!.move(to: 1000)
        p.run(20) { $0.sims["a"]!.errand == nil }
        #expect(p.outcomes.count == 2 && abs(p.sims["a"]!.position.x - 1000) < 2, "\(p.outcomes), at \(p.sims["a"]!.position.x)")
        p.run(4)
        #expect(abs(p.sims["b"]!.position.x - 600) < 3, "back in their spot, at \(p.sims["b"]!.position.x)")
        // Coming back the same way, they take each other by the hand.
        p.run(3)
        p.sims["a"]!.move(to: 300)
        p.run(20) { $0.sims["a"]!.isWithPartner }
        #expect(p.sims["b"]!.isWithPartner)
    }

    /// One person crossing a full stage must not set everybody else pushing and shoving.
    @Test func aBumpInACrowdDoesNotSpread() {
        for isDancing in [false, true] {
            let spots = [100.0, 190, 280, 370, 460, 550, 640]
            var p = Pair(crowd: spots)
            p.world.maxX = 740
            p.world.isDancing = isDancing
            p.run(1)
            p.sims["a"]!.move(to: 640)
            p.run(40) { $0.sims["a"]!.isStanding }
            #expect(abs(p.sims["a"]!.position.x - 640) < 2, "stuck at \(p.sims["a"]!.position.x)")
            #expect(p.outcomes.count <= 4, "\(p.outcomes)")
            p.run(25)
            for (id, x) in zip(["b", "c", "d", "e", "f", "g"], spots.dropFirst()) { #expect(abs(p.sims[id]!.position.x - x) < 3, "\(id) ended up at \(p.sims[id]!.position.x)") }
        }
    }

    @Test func standingCloseIsNotABump() {
        var bumps = Bumps()
        let two = [0.0, 30].enumerated().map { Bumps.Body(id: "\($0)", position: SIMD2($1, 0), metre: 160, footing: .feet) }
        for _ in 0..<100 { #expect(bumps.update(1 / 60, two, canSpin: true).isEmpty) }
        // Nor is anything that happens to somebody up on an icon, or to a pair in a scene together.
        for change in [\Bumps.Body.isOutOfReach, \.isWithPartner] {
            var bumps = Bumps()
            for x in stride(from: 200.0, to: 0, by: -4) {
                let there = [0.0, x].enumerated().map { i, x in var b = Bumps.Body(id: "\(i)", position: SIMD2(x, 0), metre: 160, footing: .feet); b[keyPath: change] = true; return b }
                #expect(bumps.update(1 / 60, there, canSpin: true).isEmpty)
            }
        }
    }

    // MARK: Spinning around

    /// Hands stay together all the way round, whoever is dancing with whom, and everybody stays in their window.
    @Test func handsHoldAllTheWayRound() {
        let roster = CharacterSpec.roster, pairs = [(roster[0], roster[4]), (roster[0], roster[0]), (roster[1], roster[6])]
        for (one, two) in pairs {
            let gap = Pastime.whirlRadius
            var sims = [one, two].map { dancer(at: 600, spec: $0) }
            for i in 0...1 { sims[i].begin(.pastime(.whirl(side: i))) }
            for f in 0..<Int(6.4 * 60) {
                for i in 0...1 { sims[i].step(1 / 60, .init()) }
                let a = Skeleton(p: one.proportions).solve(sims[0].pose), b = Skeleton(p: two.proportions).solve(sims[1].pose)
                let widest = [a, b].flatMap { s in Joint.allCases.map { abs(s[$0].x) } }.max()!
                #expect(widest < 1.25)
                guard f > 75 else { continue }
                let apart = distance(a[.handL] - V3(gap, 0, 0), b[.handR] + V3(gap, 0, 0))
                #expect(apart < 0.22, "\(one.name) and \(two.name): \(apart) m at \(Float(f) / 60) s")
                let middle = (a[.hips] - V3(gap, 0, 0) + b[.hips] + V3(gap, 0, 0)) / 2
                #expect(abs(middle.x) < 0.06 && abs(middle.z) < 0.06, "off centre by \(middle)")
            }
        }
    }
}
