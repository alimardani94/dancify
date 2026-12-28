import AppKit
import simd
import Testing
@testable import Dancify

/// Two dancers on a floor at 0, the second being put on top of the first.
private struct Pile {
    var below: BodySim, above: BodySim, world = BodySim.Surroundings(), time = 0.0
    let body: Skeleton, rider: Skeleton

    init(_ body: Skeleton = Skeleton(p: Proportions()), _ rider: Skeleton = Skeleton(p: Proportions()), seed: UInt64 = 3) {
        self.body = body
        self.rider = rider
        below = BodySim(skeleton: body, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(700, 0), seed: seed)
        above = BodySim(skeleton: rider, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(1000, 0), seed: seed + 2)
    }
    var metre: Double { below.camera.pointsPerMetre }

    mutating func run(_ seconds: Double, each: (Pile) -> Void = { _ in }) {
        for _ in 0..<Int(seconds * 60) {
            world.beat += 2.0 / 60
            below.isCarrying = above.ride != nil
            world.mounts = []
            below.step(1 / 60, world)
            world.mounts = below.mount("a").map { [$0] } ?? []
            above.step(1 / 60, world)
            if let landed = above.landedOn { below.carry(landed.force) }
            each(self)
        }
    }
    /// Carries the second one so that the hips are over `x`, `high` metres above the floor, and lets go.
    mutating func drop(at x: Double, high: Double) {
        above.grab(.hips, at: above.screenPoint(rider.solve(above.pose)[.hips]))
        for _ in 0..<60 { above.drag(to: SIMD2(x, high * metre)); run(1.0 / 60) }
        above.release(world)
    }
    /// Metres between the seat of the one on top and the middle of the back below.
    var gap: Double {
        let s = body.solve(below.pose), hips = above.screenPoint(rider.solve(above.pose)[.hips])
        let a = below.screenPoint(s[.hips]), b = below.screenPoint(s[.neck]), t = min(max((hips.x - a.x) / (b.x - a.x), 0), 1)
        return (hips.y - (a.y + (b.y - a.y) * t)) / metre
    }
}

@Suite struct MountTests {
    private static let long = Skeleton(p: Proportions(leg: 1.25, torso: 1.2, arm: 1.2)), short = Skeleton(p: Proportions(leg: 0.75, torso: 0.8, arm: 0.8))

    /// They sit down on the back, go up and down with it, and are still there much later, music or not.
    @Test(arguments: [0, 1, 2]) func sitsOnTheBackOfSomebodyDoingPushUps(build: Int) {
        var pile = [Pile(), Pile(Self.long, Self.short), Pile(Self.short, Self.long)][build]
        pile.below.begin(.pastime(.pushUps), asked: false)
        pile.run(1.8)
        let spine = pile.body.solve(pile.below.pose), middle = pile.below.screenPoint((spine[.hips] + spine[.neck]) / 2)
        pile.drop(at: middle.x, high: 1.5)
        pile.run(1)
        #expect(pile.above.ride?.mount.kind == .back && pile.above.state == .grounded)
        var seats: [Double] = [], gaps: [Double] = []
        pile.run(20) { p in seats.append(p.above.screenPoint(p.rider.solve(p.above.pose)[.hips]).y / p.metre); gaps.append(p.gap) }
        pile.world.isDancing = true
        pile.run(20) { p in seats.append(p.above.screenPoint(p.rider.solve(p.above.pose)[.hips]).y / p.metre); gaps.append(p.gap) }
        #expect(pile.above.ride != nil && pile.below.errand == .pastime(.pushUps), "still at it")
        #expect(seats.max()! - seats.min()! > 0.12, "up and down with the back: \(seats.min()!)…\(seats.max()!)")
        #expect(gaps.allSatisfy { $0 > 0.08 && $0 < 0.30 }, "on the back, not in it or over it: \(gaps.min()!)…\(gaps.max()!)")
    }

    @Test func aNapOrAKnockoutIsAPlaceToSitToo() {
        var pile = Pile()
        pile.below.begin(.pastime(.nap), asked: true)
        pile.run(4)
        pile.drop(at: 690, high: 1.2)
        pile.run(60)
        #expect(pile.above.ride?.mount.kind == .back && pile.below.expression == .asleep)
    }

    /// Even from the top of the screen they don't crash, and nothing makes the one below step aside.
    @Test(arguments: [2.2, 5.0]) func standsOnTheShoulders(high: Double) {
        var pile = Pile()
        pile.run(0.5)
        pile.drop(at: 715, high: high)
        pile.run(1.5) { #expect($0.above.state != .crashed) }
        #expect(pile.above.ride?.mount.kind == .shoulders)
        pile.run(10) { p in
            let s = p.body.solve(p.below.pose), top = p.below.screenPoint((s[.armL] + s[.armR]) / 2), feet = p.rider.solve(p.above.pose)
            let sole = p.above.screenPoint((feet[.footL] + feet[.footR]) / 2)
            #expect(simd_distance(sole, top) / p.metre < 0.22, "feet on the shoulders")
        }
    }

    /// Whatever is danced below, there is no throwing them off, and no jumps.
    @Test func staysOnWhileTheyDance() {
        var pile = Pile(), last: SIMD2<Double>?, worst = 0.0
        pile.world.isDancing = true
        pile.run(1)
        pile.drop(at: 700, high: 2.3)
        pile.run(1.5)
        for move in Move.allCases {
            pile.below.ask(.perform(move), isDancing: true)
            pile.run(max(4, move.routine / 2)) { p in
                if let last { worst = max(worst, simd_distance(last, p.above.position) / p.metre) }
                last = p.above.position
            }
            #expect(pile.above.ride != nil, "\(move)")
            if pile.above.ride == nil { break }
        }
        #expect(worst < 0.12, "metres in one frame: \(worst)")
    }

    /// When the one below is picked up or gets up, they hop off and land next to them on both feet.
    @Test func hopsOffWhenTheOneBelowIsGone() {
        for isPickedUp in [true, false] {
            var pile = Pile()
            pile.below.begin(.pastime(.pushUps), asked: true)
            pile.run(1.8)
            pile.drop(at: 740, high: 1.3)
            pile.run(2)
            #expect(pile.above.ride != nil)
            let at = pile.above.position.x
            if isPickedUp { pile.below.grab(.chest, at: SIMD2(700, 60)); pile.below.drag(to: SIMD2(700, 60)) } else { pile.below.stopErrand() }
            pile.run(3) { #expect($0.above.state != .crashed) }
            #expect(pile.above.ride == nil && pile.above.state == .grounded && pile.above.position.y == 0)
            #expect(abs(pile.above.position.x - at) > 0.6 * pile.metre)
        }
    }

    @Test func besideSomebodyIsNotOnTop() {
        var pile = Pile()
        pile.run(0.5)
        pile.drop(at: 700 + pile.metre, high: 2)
        pile.run(3)
        #expect(pile.above.ride == nil && pile.above.position.y == 0)
        // And neither is putting them down right in front.
        var close = Pile()
        close.run(0.5)
        close.drop(at: 700, high: 1.1)
        close.run(3)
        #expect(close.above.ride == nil && close.above.position.y == 0)
    }

    @Test func gettingOffIsUpToThem() {
        var pile = Pile()
        pile.run(0.5)
        pile.drop(at: 700, high: 2.2)
        pile.run(1.5)
        pile.above.ask(.coffee, isDancing: false)
        pile.run(3)
        #expect(pile.above.ride != nil && pile.above.prop?.kind == .mug)
        pile.above.ask(.nap, isDancing: false)
        pile.run(6)
        #expect(pile.above.ride == nil && pile.above.expression == .asleep, "for a nap they come down first")
    }

    /// Being carried over somebody's head is no reason to put the hands up.
    @Test func overheadIsNotABump() {
        var bumps = Bumps()
        func update(_ x: Double, _ y: Double) -> [Bumps.Outcome] {
            bumps.update(1 / 60, [.init(id: "a", position: SIMD2(0, 0), metre: 160, footing: .feet), .init(id: "b", position: SIMD2(x, y), metre: 160, footing: .held)], canSpin: true)
        }
        for i in 0...40 { #expect(update(400 - Double(i) * 10, 200).isEmpty) }
        _ = update(400, 0)
        #expect((0...40).contains { !update(400 - Double($0) * 10, 40).isEmpty }, "lower down it still is")
    }
}

@MainActor @Suite struct PainterTests {
    /// Drawn all in one go, a dancer looks exactly the way SceneKit's own picture does.
    @Test func looksTheSameAsBefore() throws {
        let stage = StageScene(CharacterSculptor.build(CharacterSpec.roster[0])), canvas = StageCanvas(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        stage.update(Move.groove.pose(beat: 1.25, energy: 0.8), expression: .happy, squash: 0, height: 0, dt: 0)
        canvas.show(stage)
        func pixels(_ image: NSImage) throws -> [UInt8] {
            var out = [UInt8](repeating: 0, count: 400 * 400 * 4)
            let picture = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let c = CGContext(data: &out, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 1600, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.draw(picture, in: CGRect(x: 0, y: 0, width: 400, height: 400))
            return out
        }
        let new = try pixels(canvas.picture), old = try pixels(Snapshot.render(stage, side: 400))
        let off = zip(new, old).map { abs(Int($0) - Int($1)) }
        #expect(new.contains { $0 > 200 }, "somebody is there")
        #expect(off.reduce(0, +) < off.count / 2, "average difference \(Double(off.reduce(0, +)) / Double(off.count)) of 255")
    }
}
