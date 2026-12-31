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
            return IdleDirector.Dancer(id: id, position: s.position, pointsPerMetre: s.camera.pointsPerMetre, isFree: s.isFree, isStanding: s.isStanding, isWithPartner: s.isWithPartner, isBusy: s.errand != nil,
                                       isPerched: s.isPerched, isCramped: s.perch?.canStand == false, perches: world.perches)
        }
    }
    mutating func askFight(_ id: String) { for (id, order) in director.fight(id, everybody) { follow(id, order, asked: true) } }
    mutating func follow(_ id: String, _ order: IdleDirector.Order, asked: Bool) {
        switch order {
        case let .walk(to): sims[id]!.begin(.walk(to: to), asked: asked)
        case let .start(p): sims[id]!.begin(.pastime(p), asked: asked)
        case let .climb(p): sims[id]!.begin(.climb(p), asked: asked)
        case .hopDown: sims[id]!.hopDown()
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
        d.run(240)       // long enough for every kind of meeting
        while d.sims.values.contains(where: { $0.errand != nil }) { d.step() }
        let fights = ["d0", "d1"].map { id in d.seen[id]!.compactMap { if case let .pastime(.fight(side, wins)) = $0 { (side, wins) } else { nil } } }
        #expect(fights[0].count > 0 && fights[0].count == fights[1].count && fights[0].allSatisfy { $0.0 == 0 } && fights[1].allSatisfy { $0.0 == 1 })
        #expect(zip(fights[0], fights[1]).allSatisfy { $0.1 != $1.1 }, "one winner each time")
        // Both are back where they started.
        #expect(abs(d.sims["d0"]!.position.x - 400) < 3 && abs(d.sims["d1"]!.position.x - 800) < 3)
    }

    @Test func onlyOneChairTripPerPersonAndNoFightsAlone() {
        var d = Desktop([500])
        d.run(260)
        #expect(!d.seen["d0"]!.contains { if case let .pastime(p) = $0 { p.side != nil } else { false } })
        #expect(Pastime.alone.allSatisfy { d.seen["d0"]!.contains(.pastime($0)) })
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
        while !d.sims["d0"]!.isFighting { d.step(); if d.world.beat > 700 { Issue.record("no fight"); return } }
        d.run(1)
        d.sims["d0"]!.grab(.chest, at: SIMD2(600, 200))
        d.run(0.2)
        #expect(d.sims["d1"]!.errand == nil && d.sims["d0"]!.chair < 0.5)
    }

    @Test(arguments: Pastime.alone + [.dangle, .fight(side: 0, wins: true), .fight(side: 1, wins: false), .chat(side: 0, starts: true), .chat(side: 1, starts: false),
        .scare(side: 0, sneaks: true), .scare(side: 1, sneaks: false), .kiss(side: 0, starts: true), .kiss(side: 1, starts: false), .whirl(side: 0), .whirl(side: 1), .highFive, .wave, .bow, .invite, .perform(.salsa)])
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
    }

    /// Fists and feet stop where the other's body begins, and in between nobody passes through anybody.
    @Test func blowsLandOnTheBodyAndNotInOrBesideIt() {
        struct Part { var a: V3, b: V3, r: Float, name: String }
        func gap(_ p: Part, _ q: Part) -> Float {
            (0...12).map { i -> Float in
                let x = mix(p.a, p.b, t: Float(i) / 12), d = q.b - q.a, u = min(max(dot(x - q.a, d) / max(length_squared(d), 1e-6), 0), 1)
                return distance(x, q.a + d * u)
            }.min()! - p.r - q.r
        }
        let skeleton = Skeleton(p: Proportions())
        /// Everything in one space, with the middle between them at 0.
        func parts(_ side: Int, _ wins: Bool, _ t: Float) -> (body: [Part], limbs: [Part]) {
            let fight = Pastime.fight(side: side, wins: wins)
            var pose = fight.frame(t).pose
            pose.spin += fight.facing(t)!
            let s = skeleton.solve(pose), off = V3((side == 0 ? -1 : 1) * (Float(Pastime.Meeting.fight.gap) - fight.approach(t)), 0, 0), head = s.rotation[Joint.head.rawValue]
            func at(_ j: Joint, _ v: V3 = .zero) -> V3 { s[j] + s.rotation[j.rawValue].act(v) + off }
            let body = [Part(a: at(.hips), b: at(.chest), r: 0.12, name: "belly"), Part(a: at(.chest), b: at(.neck), r: 0.11, name: "chest"),
                        Part(a: s[.head] + head.act(V3(0, 0.08, 0.01)) + off, b: s[.head] + head.act(V3(0, 0.15, 0.01)) + off, r: 0.115, name: "head")]
            let arms = [(Joint.foreL, Joint.handL), (.foreR, .handR)].map { Part(a: at($0.0), b: at($0.1) + normalize(s[$0.1] - s[$0.0]) * 0.07, r: 0.04, name: "\($0.1)") }
            let legs = [(Joint.shinL, Joint.footL), (.shinR, .footR)].flatMap { [Part(a: at($0.0), b: at($0.1), r: 0.045, name: "\($0.0)"), Part(a: at($0.1, V3(0, -0.04, -0.03)), b: at($0.1, V3(0, -0.04, 0.13)), r: 0.035, name: "\($0.1)")] }
            return (body, arms + legs)
        }
        for leftWins in [true, false] {
            for i in 0...Int(Pastime.fight(side: 0, wins: true).length * 30) {
                let t = Float(i) / 30, l = parts(0, leftWins, t), r = parts(1, !leftWins, t)
                for (mine, theirs) in [(l, r), (r, l)] { for p in mine.limbs { for q in theirs.body {
                    let g = gap(p, q)
                    #expect(g > -0.05, "\(p.name) is \(-g) m inside the \(q.name) at \(t)")
                } } }
            }
            for blow in Pastime.blows where blow.lands {
                let l = parts(0, leftWins, blow.at), r = parts(1, !leftWins, blow.at), (mine, theirs) = blow.byWinner == leftWins ? (l, r) : (r, l)
                let g = mine.limbs.filter { $0.name.contains(blow.kind == .kick ? "footR" : "hand") }.flatMap { p in theirs.body.map { gap(p, $0) } }.min()!
                #expect(abs(g) < 0.04, "\(blow.kind) ends \(g) m from the body")
            }
        }
    }

    /// Palms touch in the high five, a kiss changes hands in mid-air, and the scarer never walks into the other one.
    @Test func scenesForTwoFitTogether() {
        let skeleton = Skeleton(p: Proportions())
        func at(_ p: Pastime, _ t: Float, _ joint: Joint, _ gap: Float) -> V3 {
            var pose = p.frame(t).pose
            pose.spin += p.facing(t)!
            return skeleton.solve(pose)[joint] + V3((p.side == 0 ? -1 : 1) * (gap - p.approach(t)), 0, 0)
        }
        let chat = Pastime.Meeting.chat.parts(leftLeads: true), palms = distance(at(chat.0, 9.0, .handR, 0.36), at(chat.1, 9.0, .handR, 0.36))
        #expect(palms < 0.24, "hands \(palms) m apart")
        let kiss = Pastime.Meeting.kiss.parts(leftLeads: true)
        for k in Pastime.kisses {
            var drawn = 0
            for i in 0...40 {
                let t = k.from + (k.to - k.from) * Float(i) / 40, both = [kiss.0, kiss.1].filter { $0.frame(t).prop?.kind == .heart }.count
                #expect(both == 1, "\(both) hearts at \(t)")
                drawn += both
            }
            #expect(drawn == 41)
        }
        let scare = Pastime.Meeting.scare.parts(leftLeads: false)
        for i in 0...270 {
            let t = Float(i) / 30, room = 1.4 - scare.0.approach(t) - scare.1.approach(t)
            #expect(room > 0.6 && room < 1.8)
        }
        #expect(scare.0.facing(1) == scare.1.facing(1), "the one about to be scared looks away")
    }

    @Test(arguments: [false, true])
    func climbsUpSitsAndHopsDown(isFar: Bool) {
        let icons = (isFar ? [560.0, 660] : [90, 200, 310]).map { CGRect(x: 968, y: $0, width: 64, height: 64) }
        let screen = (frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visible: CGRect(x: 0, y: 0, width: 1440, height: 870))
        var d = Desktop([500])
        let metre = d.sims["d0"]!.camera.pointsPerMetre
        d.world.perches = Perch.all(icons: icons, screens: [screen], windows: [], metre: metre)
        let goal = d.world.perches.max { $0.y < $1.y }!
        #expect(goal.y == icons.last!.maxY && goal.base == icons.first!.minY)
        d.sims["d0"]!.begin(.climb(goal))
        func own(_ seconds: Double, _ d: inout Desktop, until done: (BodySim) -> Bool) -> Bool {
            var last = d.sims["d0"]!.position
            for _ in 0..<Int(seconds * 60) {
                d.world.beat += 2.0 / 60
                d.sims["d0"]!.step(1 / 60, d.world)
                let now = d.sims["d0"]!.position
                #expect(distance(now, last) < 45, "jumps from \(last) to \(now)")
                last = now
                if done(d.sims["d0"]!) { return true }
            }
            return false
        }
        #expect(own(20, &d) { $0.isPerched })
        #expect(abs(d.sims["d0"]!.position.y - goal.y) < 1 && abs(d.sims["d0"]!.position.x - goal.x) < 2)
        // The feet of somebody sitting there hang below the edge, and the hips rest on it.
        if d.sims["d0"]!.errand == nil { d.sims["d0"]!.begin(.pastime(.dangle)) }
        _ = own(4, &d) { _ in false }
        let sim = d.sims["d0"]!, s = d.skeleton.solve(sim.pose)
        #expect(sim.isPerched && sim.screenPoint(s[.footL]).y < goal.y - 0.2 * metre && abs(sim.screenPoint(s[.hips]).y - goal.y) < 0.2 * metre)
        // Dancing up there, if there is room.
        d.world.isDancing = true
        _ = own(goal.canStand ? 3 : 10, &d) { _ in false }
        #expect(d.sims["d0"]!.isPerched == goal.canStand)
        d.world.isDancing = false
        // Tidied away: down they come, and walk back.
        d.world.perches = []
        _ = own(16, &d) { _ in false }
        #expect(!d.sims["d0"]!.isPerched && d.sims["d0"]!.position.y == 0 && abs(d.sims["d0"]!.position.x - 500) < 3)
    }

    @Test func onlySensibleIconsAreClimbed() {
        let screen = (frame: CGRect(x: 0, y: 0, width: 1352, height: 878), visible: CGRect(x: 0, y: 80, width: 1352, height: 769))
        func icon(_ y: Double, x: Double = 1307) -> CGRect { CGRect(x: x - 32, y: y - 32, width: 64, height: 64) }
        func found(_ icons: [CGRect], _ windows: [CGRect] = []) -> [Perch] { Perch.all(icons: icons, screens: [screen], windows: windows, metre: 172) }
        #expect(found([icon(810)]).isEmpty, "head through the ceiling")
        #expect(found([icon(660)]).map(\.canStand) == [false])
        #expect(found([icon(400)]).map(\.canStand) == [true])
        #expect(found([icon(100)]).isEmpty, "on the floor already")
        #expect(found([icon(400)], [CGRect(x: 1000, y: 300, width: 352, height: 400)]).isEmpty, "behind a window")
        #expect(DesktopIcons.read("64.0\n1307,102\n1307, 175\n", screenHeight: 878) == [CGRect(x: 1275, y: 744, width: 64, height: 64), CGRect(x: 1275, y: 671, width: 64, height: 64)])
    }

    /// Measured on a real desktop sorted by kind: seven icons, 64 points, spacing 14.
    @Test func sortedIconsAreWhereTheFinderPutsThem() {
        let found = DesktopIcons.sorted(7, size: 64, spacing: 14, frame: CGRect(x: 0, y: 0, width: 1352, height: 878), visible: CGRect(x: 0, y: 74, width: 1352, height: 775))
        #expect(found.count == 7)
        for (icon, y) in zip(found, [69.0, 177, 282, 388, 494, 599, 705]) {
            #expect(abs(icon.midX - 1307) < 2 && abs(878 - icon.midY - y) < 3, "\(icon) for \(y)")
        }
    }

    @Test func dancersFindTheIconsByThemselves() {
        var d = Desktop([400, 900])
        let screen = (frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visible: CGRect(x: 0, y: 0, width: 1440, height: 870))
        d.world.perches = Perch.all(icons: [120.0, 230, 340].map { CGRect(x: 1200, y: $0, width: 64, height: 64) }, screens: [screen], windows: [], metre: d.sims["d0"]!.camera.pointsPerMetre)
        var up = Set<String>(), crowded = false
        for _ in 0..<(300 * 60) {
            d.step()
            let there = d.sims.filter { $0.value.isPerched }
            up.formUnion(there.keys)
            crowded = crowded || there.count > 1
        }
        #expect(up == ["d0", "d1"] && !crowded, "\(up), crowded: \(crowded)")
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

    @Test(arguments: [Pastime.highFive, .wave, .bow, .invite, .sit, .perform(.moonwalk)])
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
