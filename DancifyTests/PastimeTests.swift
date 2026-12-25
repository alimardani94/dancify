import Foundation
import Testing
import simd
@testable import Dancify

/// Several dancers on one desktop, with music that can be switched on and off.
private struct Desktop {
    var sims: [String: BodySim] = [:]
    var director: IdleDirector
    var world = BodySim.Surroundings()
    let skeleton = Skeleton(p: Proportions())
    var seen: [String: [BodySim.Errand]] = [:]

    init(_ xs: [Double], seed: UInt64 = 4) {
        director = IdleDirector(seed: seed)
        for (i, x) in xs.enumerated() {
            sims["d\(i)"] = BodySim(skeleton: skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(x, 0), seed: UInt64(i + 1))
        }
    }

    var everybody: [IdleDirector.Dancer] {
        sims.keys.sorted().map { id in
            let s = sims[id]!
            return IdleDirector.Dancer(id: id, position: s.position, pointsPerMetre: s.camera.pointsPerMetre, isFree: s.isFree, isStanding: s.isStanding, isFighting: s.isFighting, isBusy: s.errand != nil)
        }
    }
    mutating func askFight(_ id: String) { for (id, order) in director.fight(id, everybody) { follow(id, order, asked: true) } }
    mutating func follow(_ id: String, _ order: IdleDirector.Order, asked: Bool) {
        switch order {
        case let .walk(to): sims[id]!.begin(.walk(to: to), asked: asked)
        case let .start(p): sims[id]!.begin(.pastime(p), asked: asked)
        case .goHome: sims[id]!.goHome()
        case .stop: sims[id]!.stopErrand()
        }
    }

    mutating func step() {
        let dt = 1.0 / 60
        world.beat += 2 * dt
        if world.isDancing { director.reset() }
        if !world.isDancing || director.hasRequest {
            for (id, order) in director.update(dt, everybody, isIdle: !world.isDancing) { follow(id, order, asked: director.hasRequest) }
        }
        for id in sims.keys.sorted() {
            sims[id]!.step(Float(dt), world)
            if let e = sims[id]!.errand, e != seen[id]?.last { seen[id, default: []].append(e) }
        }
    }
    mutating func run(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { step() } }
}

@Suite struct PastimeTests {
    @Test func neighboursMeetFightAndWalkHome() {
        var d = Desktop([400, 800])
        d.run(75)
        while d.sims.values.contains(where: { $0.errand != nil }) { d.step() }
        let fights = ["d0", "d1"].map { id in d.seen[id]!.compactMap { if case let .pastime(.fight(side, wins)) = $0 { (side, wins) } else { nil } } }
        #expect(fights[0].count > 0 && fights[0].count == fights[1].count && fights[0].allSatisfy { $0.0 == 0 } && fights[1].allSatisfy { $0.0 == 1 })
        #expect(zip(fights[0], fights[1]).allSatisfy { $0.1 != $1.1 }, "one winner each time")
        // Both are back where they started.
        #expect(abs(d.sims["d0"]!.position.x - 400) < 3 && abs(d.sims["d1"]!.position.x - 800) < 3)
    }

    @Test func onlyOneChairTripPerPersonAndNoFightsAlone() {
        var d = Desktop([500])
        d.run(120)
        #expect(!d.seen["d0"]!.contains { if case .pastime(.fight) = $0 { true } else { false } })
        #expect(d.seen["d0"]!.contains(.pastime(.sit)) && d.seen["d0"]!.contains(.pastime(.yawn)))
    }

    @Test func musicGetsEverybodyUpAndDancing() {
        // Try many moments: seated, walking, mid-fight.
        for seconds in stride(from: 3.0, through: 36, by: 3) {
            var d = Desktop([400, 800, 1200])
            d.run(seconds)
            d.world.isDancing = true
            d.run(1.2)
            for s in d.sims.values {
                #expect(s.errand == nil && s.chair < 0.02 && s.expression == .happy)
                #expect(d.skeleton.solve(s.pose)[.hips].y > 0.55, "still sitting after \(seconds) s")
            }
            d.run(4)
            #expect(abs(d.sims["d0"]!.position.x - 400) < 1 && abs(d.sims["d1"]!.position.x - 800) < 1)
        }
    }

    @Test func pickingOneUpEndsTheFight() {
        var d = Desktop([400, 800])
        while !d.sims["d0"]!.isFighting { d.step(); if d.world.beat > 200 { Issue.record("no fight"); return } }
        d.run(1)
        d.sims["d0"]!.grab(.chest, at: SIMD2(600, 200))
        d.run(0.2)
        #expect(d.sims["d1"]!.errand == nil && d.sims["d0"]!.chair < 0.5)
    }

    @Test(arguments: [Pastime.yawn, .stretch, .sit, .fight(side: 0, wins: true), .fight(side: 1, wins: false), .highFive, .wave, .bow, .perform(.salsa)])
    func pastimesAreSmooth(pastime: Pastime) {
        let skeleton = Skeleton(p: Proportions())
        var last: SolvedPose?, fastest: (Float, String) = (0, "")
        for i in 0...Int(pastime.length * 120) {
            let s = skeleton.solve(pastime.frame(Float(i) / 120).pose)
            #expect(s[.footL].y > 0.05 && s[.footR].y > 0.05)
            if let last {
                for j in Joint.allCases {
                    let v = distance(s[j], last[j]) * 120
                    if v > fastest.0 { fastest = (v, "\(j) at \(Float(i) / 120) s") }
                }
            }
            last = s
        }
        // A punch is allowed to be quick.
        let limit: Float = if case .fight = pastime { 15 } else { 8 }
        #expect(fastest.0 < limit, "\(pastime): \(fastest)")
    }

    @Test func theFightKnocksBothDownAndEndsOnTwoFeet() {
        let skeleton = Skeleton(p: Proportions())
        for wins in [true, false] {
            let fight = Pastime.fight(side: 0, wins: wins), down = Pastime.knockdown(wins: wins)
            func at(_ t: Float) -> SolvedPose { skeleton.solve(fight.frame(t).pose) }
            let flat = at(down.at + Pastime.flight + 0.5)
            #expect(flat[.hips].y < 0.3 && flat[.head].y < 0.45 && flat[.chest].y > 0.05, "not on the floor")
            #expect(fight.frame(down.at + 0.6).expression == .dizzy)
            #expect(at(fight.length)[.head].y > 1.2)
            // Everybody stays inside their window.
            for i in 0...Int(fight.length * 30) {
                let s = at(Float(i) / 30)
                let out = Joint.allCases.filter { abs(s[$0].z) > 1.2 || s[$0].y < 0.02 || s[$0].y > 1.95 }
                #expect(out.isEmpty, "\(out.map { ($0, s[$0]) }) at \(Float(i) / 30)")
            }
        }
        // Fists and feet that land reach the other's body, 72 cm away.
        for blow in Pastime.blows where blow.lands {
            let s = skeleton.solve(Pastime.fight(side: 0, wins: blow.byWinner).frame(blow.at + 0.02).pose), other = skeleton.solve(Pastime.fight(side: 1, wins: !blow.byWinner).frame(blow.at).pose)
            let limbs: [Joint] = blow.kind == .kick ? [.footR] : [.handL, .handR]
            let reach = limbs.map { s[$0].z }.max()!, target = 0.72 - max(other[.head].z, other[.chest].z)
            #expect(reach > target - 0.24, "\(blow.kind) stops \(target - reach) m short")
        }
    }

    @Test func aFightCanBeAskedForWhileMusicPlays() {
        var d = Desktop([400, 800, 1100])
        d.world.isDancing = true
        d.run(3)
        d.askFight("d1")
        for _ in 0..<(12 * 60) where !d.sims["d1"]!.isFighting { d.step() }
        #expect(d.sims["d1"]!.isFighting && d.sims["d2"]!.isFighting && d.sims["d0"]!.errand == nil)
        d.run(30)
        for (id, x) in [("d0", 400.0), ("d1", 800), ("d2", 1100)] { #expect(d.sims[id]!.errand == nil && abs(d.sims[id]!.position.x - x) < 1, "\(id) is at \(d.sims[id]!.position.x)") }
        #expect(!d.director.hasRequest)
    }

    @Test(arguments: [Pastime.highFive, .wave, .bow, .sit, .perform(.moonwalk)])
    func requestsAreDoneWithAndWithoutMusic(pastime: Pastime) {
        for isDancing in [false, true] {
            var d = Desktop([500])
            d.world.isDancing = isDancing
            d.run(0.5)
            d.sims["d0"]!.ask(pastime, isDancing: isDancing)
            d.run(1)
            if case let .perform(move) = pastime, isDancing { #expect(d.sims["d0"]!.move == move) } else { #expect(d.sims["d0"]!.errand == .pastime(pastime)) }
            d.run(Double(pastime.length) + 1)
            #expect(d.sims["d0"]!.errand != .pastime(pastime) || !isDancing)
        }
    }

    @Test func pointerGesturesAreToldApart() {
        func play(_ seconds: Double, onHead: Bool, _ path: (Double) -> SIMD2<Double>) -> (waves: Int, stroked: Bool) {
            var g = PointerGestures(), waves = 0, stroked = false
            for f in 0..<Int(seconds * 30) {
                if g.update(path(Double(f) / 30), metre: 170, isOnHead: onHead, isNear: true, 1 / 30) { waves += 1 }
                stroked = stroked || g.isStroking
            }
            return (waves, stroked)
        }
        let shake = play(2, onHead: false) { SIMD2(60 * sin($0 * 14), 0) }
        #expect(shake.waves == 1 && !shake.stroked)
        let rub = play(2, onHead: true) { SIMD2(12 * sin($0 * 9), 0) }
        #expect(rub.waves == 0 && rub.stroked)
        // Resting, passing by, or strolling back and forth means nothing.
        #expect(play(5, onHead: true) { _ in .zero } == (0, false))
        #expect(play(0.2, onHead: true) { SIMD2($0 * 180, 0) } == (0, false))
        #expect(play(8, onHead: false) { SIMD2(120 * sin($0 * 1.5), 0) } == (0, false))
    }

    @Test func walkingDoesNotSkate() {
        var sim = BodySim(skeleton: Skeleton(p: Proportions()), signature: .groove, camera: StageCamera(side: 420), position: SIMD2(100, 0), seed: 1)
        let skeleton = Skeleton(p: Proportions()), world = BodySim.Surroundings()
        sim.step(1 / 60, world)
        sim.begin(.walk(to: 900))
        var last: [Joint: SIMD2<Double>] = [:], slide = 0.0, time = 0.0
        for f in 0..<600 {
            sim.step(1 / 60, world)
            guard sim.errand != nil else { break }
            let s = skeleton.solve(sim.pose)
            for j in [Joint.footL, .footR] {
                let at = SIMD2(sim.position.x / sim.camera.pointsPerMetre + Double(s[j].x), Double(s[j].y))
                if f > 60, let before = last[j], at.y < 0.085, before.y < 0.085 { slide += abs(at.x - before.x); time += 1 / 60.0 }
                last[j] = at
            }
        }
        #expect(sim.errand == nil && abs(sim.position.x - 900) < 2, "stopped at \(sim.position.x)")
        #expect(slide / max(time, 0.1) < 0.12, "planted foot slides \(slide / time) m/s")
    }
}
