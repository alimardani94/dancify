import Foundation
import simd

/// Everything a dancer does on the desktop: standing, dancing, being carried, falling,
/// crashing and getting back up. Positions are in screen points with +Y up; no UI in here.
struct BodySim: Sendable {
    enum State: Equatable, Sendable {
        case grounded
        case held(Joint)
        /// `crash` is decided on release: long drops end flat out, short hops land on the feet.
        case falling(crash: Bool)
        case landing
        case crashed
        case gettingUp
    }

    struct Surroundings: Sendable {
        var beat = 0.0
        var isDancing = false
        var feel = MusicFeel()
        var cue = Cue()
        var bpm = 116.0
        var inSync = false
        /// Performances by real dancers, if the user has added any.
        var dances: [RecordedDance] = []
        var floorY = 0.0
        var minX = 0.0
        var maxX = 1440.0
        /// Off: dancers stay wherever they are put.
        var gravity = true
        /// Files and folders that can be climbed. One that goes away drops whoever stands on it.
        var perches: [Perch] = []
        /// Other dancers who can be landed on.
        var mounts: [Mount] = []
    }

    /// Something to do while there is no music.
    enum Errand: Equatable, Sendable { case walk(to: Double), pastime(Pastime), climb(Perch) }

    static let gravity = 2600.0
    /// Hitting the floor faster than this (pt/s) knocks a dancer over.
    static let crashSpeed = 1250.0
    /// Letting go faster than this (pt/s) is a throw that hurts. Just being dropped never does.
    static let hurtSpeed = 1600.0

    var camera: StageCamera
    /// Screen position of the floor point under the dancer.
    var position: SIMD2<Double>
    var velocity = SIMD2<Double>.zero
    private(set) var state: State = .grounded
    private(set) var pose = Pose.standing
    private(set) var expression = Expression.happy
    private(set) var squash: Float = 0
    /// Metres between the feet and the floor.
    private(set) var height: Float = 0

    private(set) var errand: Errand?
    /// The viewer asked for this errand, so music doesn't interrupt it.
    private(set) var isAsked = false
    /// Set while the pointer strokes the dancer's head.
    var isStroked = false
    private var comfort: Float = 0
    /// 0…1, how far a chair has been pulled up behind the dancer.
    private(set) var chair: Float = 0
    /// What they are holding.
    private(set) var prop: Prop?
    /// The icon they are standing or sitting on.
    private(set) var perch: Perch?
    /// Metres sunk below the edge of it while sitting there.
    private var drop: Float = 0
    /// Off the floor on the way up. Counts seconds, then metres climbed.
    private var ascent: Ascent?
    private struct Ascent { var from: Double, leap: Double, time: Float = 0, climbed: Float = 0 }
    /// Where they stood before climbing.
    private var below: Double?
    /// Set while they sit or stand on another dancer.
    private(set) var ride: Ride?
    /// Who they are falling towards.
    private var aim: (id: String, along: Double)?
    /// Just got off this one, so they don't land there again.
    private var leaving: String?
    /// Whom they came down on in this very step, and how hard.
    private(set) var landedOn: (id: String, force: Float)?
    /// Somebody is on top of them.
    var isCarrying = false
    private var load: Float = 0
    /// How far the screen goes, for getting off on the side with room.
    private var edges = (0.0, 1440.0)
    /// Asked for on top of an icon or of somebody, to be done down below.
    private var pending: Pastime?
    private var reaction: Reaction?
    /// The ones before it, on their way out.
    private var faded: [Reaction] = []
    /// Hands up against somebody who bumped into them.
    private var defence: Defence?
    private(set) var injury: Injury?
    /// 0…1, how much they can favour the sore spot in what they are doing.
    private var nursing: Float = 0
    /// How hard the throw was that they are flying from, 0…1; nil when it wasn't one.
    private var thrown: Float?
    /// Seconds flat out on the floor.
    private var daze: Float = 1.25
    /// Where the pointer is while it is close by, for a glance in its direction.
    var pointer: SIMD2<Double>?
    private var glance = SIMD2<Float>.zero
    private var flop = SIMD2<Float>.zero          // limbs lagging behind while carried, in metres
    private var flopSpeed = SIMD2<Float>.zero
    private var jolt = SIMD2<Double>.zero

    private var skeleton: Skeleton
    private var choreographer: Choreographer
    private var motion: NaturalMotion
    /// Degrees the dancer is turned: 0 faces the viewer, 90 faces the right of the screen.
    private(set) var facing: Float
    private var facingGoal: Float
    /// Overrides where the user has the dancer face, while walking or squaring up to somebody.
    private var attention: Float?
    private var errandClock: Float = 0
    private var stride: Float = 0             // walking cycles so far
    private var pace: Float = 0               // 0…1 of walking speed
    /// Where to return to after wandering off.
    private var home: Double?
    private var clock: Float = 0              // seconds in the current state
    private var life: Float
    private var blendFrom = Pose.standing
    private var blendTime: Float = 1
    private var blendLength: Float = 0.001
    private var roll: Float = 0               // radians, how far the body is tipped over
    private var rollSpeed: Float = 0
    private var rollAtRelease: Float = 0
    private var fallTime: Float = 1           // predicted seconds until impact
    private var tip: Float = 1                // +1: head lands on the viewer's left
    private var cursor = SIMD2<Double>.zero
    private var grabOffset = SIMD2<Double>.zero
    /// Set while they are held by an arm or a leg.
    private var limb: LimbHold?
    /// Where they were picked up, for when there is no floor to stand on.
    private var pickedUpAt = SIMD2<Double>.zero
    /// Thrown by a leg, they come down head first.
    private var tumbles = false
    private var squashSpeed: Float = 0
    private var restingY: Double?             // where the dancer was put with gravity off
    private var danceAmount: Float = 0

    init(skeleton: Skeleton, signature: Move, camera: StageCamera, position: SIMD2<Double>, seed: UInt64, facing: Float = 0) {
        self.skeleton = skeleton
        self.camera = camera
        self.position = position
        choreographer = Choreographer(signature: signature, seed: seed)
        motion = NaturalMotion(seed: seed)
        self.facing = facing
        facingGoal = facing
        life = Float(seed % 97)
    }

    // MARK: Input

    mutating func grab(_ joint: Joint, at point: SIMD2<Double>) {
        enter(.held(joint), blend: 0.32)
        // One way of saying how they are turned, so that the two poses can be mixed.
        blendFrom.applySpin()
        limb = LimbHold(joint, pose: pose, skeleton: skeleton)
        pickedUpAt = position
        tumbles = false
        roll = 0
        rollSpeed = 0
        velocity = .zero
        cursor = point
        grabOffset = screenPoint(skeleton.solve(pose)[joint]) - point
    }

    /// What exactly is under the pointer, given the part of the body it is on.
    func spot(_ joint: Joint, at point: SIMD2<Double>) -> (spot: Spot, side: Float) {
        Spot.touched(joint, at: point, body: skeleton.solve(pose), headSize: skeleton.headSize, screen: screenPoint)
    }

    private mutating func endReaction() {
        guard var old = reaction else { return }
        old.leave()
        faded.append(old)
        reaction = nil
    }

    /// A quick click rather than a drag. They answer according to where it was.
    mutating func poke(_ joint: Joint, at point: SIMD2<Double>) {
        guard state == .grounded else { return }
        let touch = spot(joint, at: point)
        endReaction()
        reaction = Reaction(touch.spot, side: touch.side)
        if case .pastime(.sit) = errand { return }
        if ascent != nil { return }
        stopErrand()
    }

    mutating func drag(to point: SIMD2<Double>) { cursor = point }

    mutating func release(_ world: Surroundings) {
        guard case .held = state else { return }
        velocity = simd_clamp(velocity, SIMD2(repeating: -2600), SIMD2(repeating: 2600))
        let speed = simd_length(velocity)
        thrown = world.gravity && speed > Self.hurtSpeed ? Float(min(1, (speed - Self.hurtSpeed) / 1000)) : nil
        tumbles = limb?.isLeg == true
        let turned = limb?.turned ?? 0
        if abs(turned) > 0.05 { roll = turned }
        // Still on the other foot: they only have to put this one down.
        if limb != nil, abs(turned) < 0.4, world.gravity, thrown == nil, position.y - world.floorY < 0.02 * camera.pointsPerMetre, velocity.y < 200 {
            velocity = .zero
            restingY = nil
            roll = 0
            enter(.grounded, blend: 0.5)
            return
        }
        // Without gravity they can still be put on top of somebody.
        if world.gravity || findMount(world) != nil {
            restingY = nil
            startFalling(world)
        } else {
            restingY = position.y
            velocity = .zero
            enter(.grounded, blend: 0.35)
        }
    }

    /// Somebody ran into them: up go the hands, and back a step. `side` is where they came from, +1 for the right.
    /// `returns` sends them back to their spot afterwards.
    mutating func bump(from side: Float, shove: Double, returns: Bool = false) {
        guard state == .grounded, ascent == nil, perch == nil, ride == nil, !isWithPartner else { return }
        if let defence, defence.time < 1 { return }
        endReaction()
        if case .pastime = errand { stopErrand() }      // somebody walking carries on afterwards
        if returns, errand == nil { home = home ?? position.x }
        defence = Defence(side: side, shove: shove)
    }

    /// Bounces off somebody in mid-air.
    mutating func rebound(from side: Float) {
        guard case .falling = state, velocity.x * Double(side) > 0 else { return }
        velocity.x *= -0.35
    }

    /// Drops the dancer in from wherever they are, landing on their feet.
    mutating func makeEntrance() {
        rollAtRelease = 0
        enter(.falling(crash: false), blend: 0.001)
    }

    mutating func nextMove() { choreographer.nextMove() }

    /// Carries on in another body, or with another favourite move.
    mutating func become(_ skeleton: Skeleton, signature: Move) {
        self.skeleton = skeleton
        choreographer.signature = signature
    }

    var move: Move { choreographer.move }
    var isTurning: Bool { abs(facingGoal - facing) > 1 && attention == nil }
    /// Where the dancer will face once they have finished turning, within ±180°.
    var restingFacing: Float { remainder(facingGoal, 360) }

    /// On their feet with nothing to do.
    var isFree: Bool { isStanding && danceAmount < 0.05 && injury == nil && defence == nil }
    var isGuarding: Bool { defence != nil }
    var isStanding: Bool { state == .grounded && errand == nil && ride == nil }
    /// Only standing about, or asleep: moving so slowly that fewer pictures a second do.
    var isCalm: Bool {
        guard state == .grounded, ride == nil, !isCarrying, blendTime > blendLength, danceAmount < 0.01, comfort < 0.01, reaction == nil, faded.isEmpty, defence == nil, pointer == nil,
              ascent == nil, abs(facingGoal - facing) < 0.5 || attention != nil, abs(squash) < 0.005 else { return false }
        return errand == nil || errand == .pastime(.nap) && errandClock > 4 && errandClock < Pastime.nap.length - 4
    }
    /// On the way down to somebody.
    var isAiming: Bool { aim != nil }
    /// On the floor, where nobody can run into them.
    var isLying: Bool { if state == .crashed { true } else if case let .pastime(p) = errand { p.isLying } else { false } }
    var isFighting: Bool { if case .pastime(.fight) = errand { true } else { false } }
    /// In the middle of something that takes two.
    var isWithPartner: Bool { if case let .pastime(p) = errand { p.side != nil } else { false } }
    /// While spinning around with somebody: whether this one is nearer to the viewer. In a fight, whoever strikes is.
    var isInFront: Bool? {
        if case let .pastime(.fight(_, wins)) = errand { return Pastime.blows.first { errandClock > $0.at - 0.45 && errandClock < $0.at + 0.2 }.map { $0.byWinner == wins } }
        guard case let .pastime(.whirl(side)) = errand else { return nil }
        let depth = sin(Pastime.whirled(errandClock) * .pi / 180) * (side == 0 ? 1 : -1)
        return abs(depth) > 0.05 ? depth > 0 : nil
    }
    var isPerched: Bool { perch != nil }
    var isClimbing: Bool { ascent != nil }

    mutating func begin(_ next: Errand, asked: Bool = false) {
        guard state == .grounded, ascent == nil else { return }
        if ride != nil {
            guard case let .pastime(pastime) = next, pastime.isForRiders else { return getOff() }
        }
        if perch != nil {
            // Down first; whoever wants them somewhere asks again.
            switch next { case .walk, .climb: hopDown(); return; case .pastime: break }
        }
        isAsked = asked
        if case .walk = next { home = home ?? position.x }
        if case .climb = next { below = home ?? position.x }
        attention = nil
        defence = nil
        if case let .pastime(pastime) = next { attention = pastime.facing(0) }
        errand = next
        errandClock = 0
        reblend(0.45)
    }

    /// Something the viewer wants to see. A move is worked into the dance while music plays.
    mutating func ask(_ pastime: Pastime, isDancing: Bool) {
        guard state == .grounded else { return }
        if case let .perform(move) = pastime, isDancing { stopErrand(); choreographer.perform(move); return }
        endReaction()
        if ride != nil, !pastime.isForRiders { getOff(); if pastime.side == nil { pending = pastime }; return }
        if perch != nil, !Pastime.onPerch.contains(pastime) {
            if pastime == .sit { begin(.pastime(.dangle), asked: true); return }
            if [.nap, .pushUps, .starJumps, .meditate].contains(pastime) { hopDown(); pending = pastime; return }
        }
        begin(.pastime(pastime), asked: true)
    }

    /// Jumps off the icon and lands on both feet, however far down that is.
    mutating func hopDown() {
        if ride != nil { return getOff() }
        guard perch != nil, state == .grounded else { return }
        velocity = SIMD2(0, 520)
        fallTime = 1
        rollAtRelease = 0
        enter(.falling(crash: false), blend: 0.16)
    }

    /// Hops off whoever they are on, and lands next to them.
    private mutating func getOff() {
        guard let ride, state == .grounded else { return }
        let metre = ride.mount.metre, high = ride.mount.kind == .back ? 0 : max(0, position.y - ride.mount.floor), up = 420.0
        let time = (up + (up * up + 2 * Self.gravity * high).squareRoot()) / Self.gravity, far = 0.85 * metre
        // Over the head of somebody lying down; the legs are longer.
        var side: Double = ride.mount.kind == .back ? (ride.mount.to.x >= ride.mount.from.x ? 1 : -1) : (Int(life) % 2 == 0 ? 1 : -1)
        if position.x + side * far < edges.0 + 0.4 * metre || position.x + side * far > edges.1 - 0.4 * metre { side = -side }
        leaving = ride.mount.id
        // Carries on from how the shoulders were turned, and then back to where they were facing.
        let goal = facingGoal
        if ride.mount.kind == .shoulders { facing = ride.yaw; facingGoal = facing + remainder(goal - facing, 360) }
        velocity = SIMD2(side * far / time, up)
        fallTime = Float(time)
        rollAtRelease = 0
        enter(.falling(crash: false), blend: 0.16)
    }

    /// Somebody came down on them. Whoever is on the floor stays there.
    mutating func carry(_ force: Float) {
        squashSpeed = max(squashSpeed, 3.5 * force)
        startled = 0.7
        if isLying, state == .grounded { isAsked = true }
    }
    private var startled: Float = 0

    /// Where somebody can land on them right now, if anywhere.
    func mount(_ id: String) -> Mount? {
        guard ascent == nil, defence == nil, !isWithPartner, state == .grounded || state == .crashed else { return nil }
        let s = skeleton.solve(pose), size = skeleton.hipHeight / Skeleton.referenceHipHeight, back = s[.neck] - s[.hips], up = back.y / max(length(back), 0.01)
        let floor = position.y, metre = camera.pointsPerMetre, soft = 1 - 0.3 * squash
        func place(_ p: V3) -> SIMD2<Double> { screenPoint(V3(p.x, p.y * soft, p.z)) }
        if isLying {
            guard abs(up) < 0.6, s[.hips].y < 0.62 * size else { return nil }
            let skin = V3(0, 0.095 * skeleton.bellySize * size, 0)
            return Mount(id: id, kind: .back, from: place(s[.hips] + back * 0.15 + skin), to: place(s[.hips] + back * 0.85 + skin), floor: floor, metre: metre)
        }
        // Once somebody is up there, it takes more to shake them off.
        guard state == .grounded, up > (isCarrying ? 0.3 : 0.75), s[.chest].y > (isCarrying ? 0.4 : 0.55) * size else { return nil }
        let across = s[.armL] - s[.armR], top = place((s[.armL] + s[.armR]) / 2 + V3(0, 0.05 * skeleton.limbSize * size, 0))
        return Mount(id: id, kind: .shoulders, from: top, to: top, floor: floor, metre: metre, yaw: atan2(-across.z, across.x) * 180 / .pi, reach: length(V3(across.x, 0, across.z)) / 2, tilt: across.y)
    }

    /// Whoever is below. The highest one, if there are several.
    private func findMount(_ world: Surroundings) -> (mount: Mount, along: Double)? {
        guard thrown == nil, !world.mounts.isEmpty else { return nil }
        let size = Double(skeleton.hipHeight / Skeleton.referenceHipHeight) * camera.pointsPerMetre, hips = screenPoint(skeleton.solve(pose)[.hips])
        return world.mounts.compactMap { m -> (mount: Mount, along: Double)? in
            guard m.id != leaving else { return nil }
            let along = m.nearest(hips.x), at = m.point(along)
            guard abs(at.x - hips.x) < 0.34 * m.metre else { return nil }
            // Sitting down only takes the hips to be above; the legs go in front.
            let isAbove = m.kind == .back ? hips.y > at.y - 0.12 * size : position.y > at.y - 0.45 * size
            return isAbove ? (m, along) : nil
        }.max { $0.mount.point($0.along).y < $1.mount.point($1.along).y }
    }

    /// Walks to a new place and stays there.
    mutating func move(to x: Double) {
        guard state == .grounded else { return }
        home = x
        begin(.walk(to: x), asked: true)
    }

    /// Changes the height the dancer was put at with gravity off.
    mutating func rest(at y: Double) {
        guard state == .grounded, restingY != nil else { return }
        restingY = y
        position.y = y
    }
    var isHeldUp: Bool { restingY != nil }
    var isGrounded: Bool { state == .grounded }
    var walkingTo: Double? { if case let .walk(x) = errand { x } else { nil } }

    mutating func goHome() {
        if let home, abs(home - position.x) > 8 { begin(.walk(to: home)) } else { stopErrand() }
    }

    mutating func stopErrand() {
        guard ascent == nil, errand != nil || attention != nil else { return }
        startled = 0
        errand = nil
        isAsked = false
        attention = nil
        pace = 0
        // From the floor it takes a moment longer.
        reblend(pose.hipsPosition.y < 0.4 ? 0.7 : 0.4)
    }

    private mutating func reblend(_ length: Float) {
        blendFrom = pose
        blendTime = 0
        blendLength = length
    }

    mutating func turn(by degrees: Float) { facingGoal += degrees }
    /// Turns the short way round.
    mutating func face(_ degrees: Float) { facingGoal = facing + remainder(degrees - facing, 360) }

    // MARK: Simulation

    mutating func step(_ dt: Float, _ world: Surroundings) {
        let dt = min(dt, 1 / 20)
        clock += dt
        life += dt
        blendTime += dt
        landedOn = nil
        edges = (world.minX, world.maxX)
        startled = max(0, startled - dt)
        load += ((isCarrying ? 1 : 0) - load) * (1 - exp(-dt * 6))
        if let now = ride?.mount {
            // Gone when the other one gets up, is picked up or goes home.
            if let mount = world.mounts.first(where: { $0.id == now.id && $0.kind == now.kind }) { ride!.follow(mount, dt) } else { getOff() }
        }
        if let injury { self.injury!.heal(dt); if injury.isHealed { self.injury = nil } }
        if let attention = heading {
            facing += remainder(attention - facing, 360) * (1 - exp(-dt * 7))
        } else {
            if errand == nil, abs(facingGoal - facing) > 180 { facing += 360 * ((facingGoal - facing) / 360).rounded() }
            facing += (facingGoal - facing) * (1 - exp(-dt * 9))
        }
        if let p = perch, !world.perches.contains(where: { $0.isSame(as: p) }) || !world.gravity { perch = nil }
        let size = Double(skeleton.hipHeight / Skeleton.referenceHipHeight) * camera.pointsPerMetre
        let floor = perch.map { $0.y - Double(drop) * size } ?? (world.gravity ? world.floorY : (restingY ?? world.floorY))

        var target: Pose
        switch state {
        case .grounded:
            target = pose
            if ascent == nil, ride == nil { settleOntoFloor(floor, world) }
            guard state == .grounded else { break }
            if world.isDancing, !isAsked { stopErrand() }
            if world.isDancing, let perch, !perch.canStand { hopDown(); break }
            // Back to where they were before they went climbing.
            if let spot = below, perch == nil, errand == nil { below = nil; if pending == nil { home = spot; goHome() } }
            if let next = pending, perch == nil, ride == nil { pending = nil; begin(.pastime(next), asked: true) }
            var chairWanted: Float = 0, held: Prop?, sunk: Float = 0
            danceAmount += ((world.isDancing && !isAsked && ascent == nil && injury == nil ? 1 : 0) - danceAmount) * min(1, dt * 5)
            target = idle()
            if let errand { target = run(errand, dt, world, &chairWanted, &held, &sunk) }
            // Whatever was in hand is put away quickly when something comes up.
            if let held { prop = held } else if prop != nil {
                prop!.amount -= dt * 5
                prop!.clock += dt
                if prop!.amount < 0.03 { prop = nil }
            }
            if perch != nil, sunk > 0 || errand != nil { drop = sunk } else { drop *= exp(-dt * 12) }
            chair += (chairWanted - chair) * (1 - exp(-dt * 14))
            if danceAmount > 0.01 {
                let moving = dance(world, dt)
                target.spin = moving.spin
                // With somebody on the shoulders they take it easier.
                target = target.mixed(moving, smooth(danceAmount) * (1 - 0.5 * load))
            }
            if let ride {
                let size = skeleton.hipHeight / Skeleton.referenceHipHeight * Float(camera.pointsPerMetre)
                ride.apply(to: &target, size: size, life: life, busy: errand == nil ? smooth(danceAmount) : 1)
                target.spin = ride.mount.kind == .back ? min(max(remainder(facing, 360), -50), 50) - facing : ride.yaw - facing
            } else { shuffleRound(&target) }
            nurse(&target, world, dt)
            look(&target, dt)
            comfort += ((isStroked && !isWithPartner && ascent == nil ? 1 : 0) - comfort) * (1 - exp(-dt * 4))
            if comfort > 0.01 {
                // Leans into the hand, and sways a little.
                let side: Float = (pointer.map { $0.x - screenPoint(V3(0, 1.5, 0)).x } ?? 0) >= 0 ? 1 : -1, purr = sin(life * 2.6)
                let share = comfort * (1 - 0.4 * danceAmount)
                target.head = simd_slerp(target.head, .turn(pitch: 7, roll: -13 * side + 4 * purr), share)
                target.spine = target.spine * .turn(roll: (-3 * side + 1.5 * purr) * share)
            }
            target.spin += facing
            target.pole.facing = facing
            if danceAmount > 0.5 { expression = .happy; if errand == nil, defence == nil { returnHome(dt) } } else if errand == nil { expression = .neutral }
            if errand == nil, let injury, injury.isDazed { expression = .dizzy }
            if comfort > 0.5 { expression = .happy }
            if startled > 0 { expression = .scared }
            if let ride, errand == nil, comfort <= 0.5 { expression = ride.time < 0.25 ? .scared : .happy }
            if defence != nil {
                position.x += defence!.advance(dt)
                keepOnScreen(world)
                defence!.apply(to: &target, facing: facing)
                expression = defence!.expression
                if defence!.isOver {
                    defence = nil
                    if errand == nil, home != nil, !world.isDancing { goHome() }
                }
            }
            for i in faded.indices {
                faded[i].advance(dt)
                faded[i].apply(to: &target, on: skeleton)
            }
            faded.removeAll(where: \.isOver)
            if reaction != nil {
                reaction!.advance(dt)
                reaction!.apply(to: &target, on: skeleton)
                expression = reaction!.expression
                if reaction!.isOver { reaction = nil }
            }
        case .held:
            target = limb == nil ? dangle(dt) : hang(floor, world, dt)
            expression = clock > 0.15 ? .scared : .happy
        case .falling:
            target = fall(dt, floor, world)
            expression = .scared
        case .landing:
            target = land()
            target.spin += facing
            expression = .happy
            if clock > 0.55 { enter(.grounded, blend: 0.35) }
        case .crashed:
            target = lyingDown()
            // Skid to a stop.
            position.x += velocity.x * Double(dt)
            velocity.x *= exp(-7 * Double(dt))
            keepOnScreen(world)
            expression = .dizzy
            if clock > daze + 5 * load { enter(.gettingUp, blend: 0.001) }
        case .gettingUp:
            target = getUp()
            expression = clock < 1.0 ? .dizzy : .happy
            if clock > Self.getUpLength { enter(.grounded, blend: 0.45) }
        }

        let t = smooth(blendTime / blendLength)
        pose = t < 1 ? blendFrom.mixed(target, t) : target
        if t < 1 { limb?.pin(&pose, skeleton) }
        height = ride == nil ? Float((position.y - floor) / camera.pointsPerMetre) + drop : 0

        // Impacts squash the body like a spring.
        squashSpeed += (-squash * 420 - squashSpeed * 22) * dt
        squash = min(max(squash + squashSpeed * dt, -0.12), 0.32)

        if case let .held(joint) = state { followCursor(joint, dt, floor: limb != nil && world.gravity ? floor : nil) }
        if state != .grounded { chair *= exp(-dt * 14); prop = nil; drop = 0 }
        if let ride { position = seat(ride) + ride.slip }
    }

    /// Where they have to be to touch whoever is below.
    private func seat(_ ride: Ride) -> SIMD2<Double> {
        let at = ride.mount.point(ride.along)
        return ride.mount.kind == .shoulders ? at : at - (camera.project(bottom(pose)) - camera.floorPoint)
    }
    /// What they sit on, in metres.
    private func bottom(_ pose: Pose) -> V3 { skeleton.solve(pose)[.hips] - V3(0, Ride.seat * skeleton.hipHeight / Skeleton.referenceHipHeight, 0) }

    private mutating func enter(_ next: State, blend: Float) {
        state = next
        clock = 0
        blendFrom = pose
        blendTime = 0
        blendLength = max(blend, 0.001)
        danceAmount = 0
        motion.reset()
        reaction = nil
        faded = []
        defence = nil
        nursing = 0
        glance = .zero
        if case .held = next { flop = .zero; flopSpeed = .zero; jolt = .zero }
        errand = nil
        isAsked = false
        attention = nil
        pace = 0
        comfort = 0
        if next != .grounded { home = nil }
        ascent = nil
        ride = nil
        aim = nil
        limb = nil
        if case .falling = next {} else { leaving = nil }
        switch next {
        case .held: thrown = nil; perch = nil; pending = nil; below = nil
        case .falling: perch = nil
        default: break
        }
    }

    func screenPoint(_ p: V3) -> SIMD2<Double> { position + camera.project(p) - camera.floorPoint }

    // MARK: Standing

    private mutating func settleOntoFloor(_ floor: Double, _ world: Surroundings) {
        keepOnScreen(world)
        if perch != nil {
            position.y = floor
        } else if position.y > floor + 6 {
            startFalling(world)         // the Dock hid, or the display changed
        } else {
            position.y = floor
        }
    }

    private mutating func keepOnScreen(_ world: Surroundings) {
        let margin = 0.35 * camera.pointsPerMetre
        let lo = world.minX + margin, hi = max(lo, world.maxX - margin)
        if position.x < lo { position.x = lo; velocity.x = abs(velocity.x) * 0.45 }
        if position.x > hi { position.x = hi; velocity.x = -abs(velocity.x) * 0.45 }
    }

    private mutating func dance(_ world: Surroundings, _ dt: Float) -> Pose {
        let beat = world.beat + NaturalMotion.lead * world.bpm / 60
        if choreographer.isCarrying != isCarrying { choreographer.isCarrying = isCarrying }
        let pose = choreographer.pose(beat: beat, cue: world.cue, feel: world.feel, dances: world.dances, inSync: world.inSync)
        return motion.apply(pose, feel: world.feel, isSnappy: choreographer.move.isSnappy, isRecorded: choreographer.dance != nil, dt)
    }

    private mutating func run(_ job: Errand, _ dt: Float, _ world: Surroundings, _ chair: inout Float, _ held: inout Prop?, _ sunk: inout Float) -> Pose {
        errandClock += dt
        switch job {
        case let .climb(to):
            if ascent != nil { return climb(to, dt, world) }
            guard abs(to.x - position.x) < 1.5 else { return walk(to: to.x, dt) }
            position.x = to.x
            let size = Double(skeleton.hipHeight / Skeleton.referenceHipHeight) * camera.pointsPerMetre
            // What they can't reach from the floor they jump for.
            ascent = Ascent(from: position.y, leap: max(0, min(to.base, to.y - 0.5 * size) - position.y - 1.35 * size))
            attention = 180
            reblend(0.3)
            return climb(to, dt, world)
        case let .walk(to): return walk(to: to, dt)
        case let .pastime(pastime):
            if isCarrying { errandClock = pastime.held(errandClock) }
            let frame = pastime.frame(errandClock)
            expression = frame.expression
            chair = frame.chair
            held = frame.prop
            if perch != nil { sunk = frame.drop }
            attention = pastime.facing(errandClock) ?? attention
            if let side = pastime.side {
                let moved = pastime.approach(errandClock) - pastime.approach(errandClock - dt)
                position.x += Double(moved * skeleton.hipHeight / Skeleton.referenceHipHeight) * camera.pointsPerMetre * (side == 0 ? 1 : -1)
            }
            if case let .fight(_, wins) = pastime {
                func passed(_ t: Float) -> Bool { errandClock >= t && errandClock - dt < t }
                for blow in Pastime.blows where blow.byWinner != wins && blow.lands && passed(blow.at) { squashSpeed = blow.force * 0.7 }
                if passed(Pastime.knockdown(wins: wins).at + Pastime.flight) { squashSpeed = 5 }
            }
            if errandClock >= pastime.length {
                errand = nil
                isAsked = false
                attention = nil
                reblend(0.4)
            }
            var pose = frame.pose
            // Their legs may be longer or shorter, but both turn around the same point.
            if case .whirl = pastime { Pastime.orbit(&pose, pose.spin, radius: Pastime.whirlRadius * (Skeleton.referenceHipHeight / skeleton.hipHeight - 1)) }
            return pose
        }
    }

    private mutating func walk(to: Double, _ dt: Float) -> Pose {
        if defence != nil { pace = 0; return idle() }
        let left = to - position.x, direction: Double = left > 0 ? 1 : -1
        attention = Float(90 * direction)
        // Set off once mostly turned, and ease in and out.
        let ready = abs(remainder(facing - Float(90 * direction), 360)) < 40
        let size = Double(skeleton.hipHeight / Skeleton.referenceHipHeight) * camera.pointsPerMetre
        let goal: Float = ready ? min(1, Float(abs(left) / (0.30 * size)) + 0.12) : 0
        pace += (goal - pace) * (1 - exp(-dt * 7))
        let ahead = min(abs(left), Double(1.05 * pace * (injury?.pace ?? 1) * dt) * size)
        position.x += ahead * direction
        stride += Float(ahead / size) / (Pastime.stride * max(0.35, min(1, pace)))
        expression = .neutral
        if abs(left) < 1 {
            // Only the end of the trip if nothing comes after it.
            if case .walk = errand { errand = nil; isAsked = false }
            attention = nil
            pace = 0
            if let home, abs(home - position.x) < 2 { self.home = nil }
            reblend(0.35)
        }
        return Pastime.walking(stride, amount: max(0.35, min(1, pace)) * smooth(pace * 4))
    }

    static let climbSpeed: Float = 0.95

    /// Hand over hand up the column of icons, back to the viewer, and a knee over the edge at the top.
    private mutating func climb(_ to: Perch, _ dt: Float, _ world: Surroundings) -> Pose {
        guard var a = ascent else { return idle() }
        guard world.gravity, world.perches.contains(where: { $0.isSame(as: to) }) else {
            // It was moved or covered in the meantime.
            ascent = nil
            errand = nil
            startFalling(world)
            return pose
        }
        defer { if ascent != nil { ascent = a } }
        a.time += dt
        expression = .happy
        let size = Double(skeleton.hipHeight / Skeleton.referenceHipHeight) * camera.pointsPerMetre
        let wind: Float = 0.42, up = Float((2 * a.leap / Self.gravity).squareRoot()), start = a.leap > 1 ? wind + up : 0.15
        var p = Pose()
        if a.time < start {
            // Winds up, and springs with both arms out for the lowest icon.
            let deep = span(a.time, 0, wind), flying = min(max((a.time - wind) / max(up, 0.01), 0), 1), rise = a.leap > 1 ? smooth((a.time - wind + 0.08) / 0.16) : 0
            position.y = a.from + a.leap * Double(1 - (1 - flying) * (1 - flying))
            p.hipsPosition = V3(0, 0.81 - 0.26 * deep, -0.05 * deep)
            p.hips = .turn(pitch: 16 * deep)
            p.spine = .turn(pitch: 14 * deep)
            p.head = .turn(pitch: -18)
            p.armL = ArmTarget(0.35, -0.62, -0.30 * deep).mixed(ArmTarget(0.12, 0.94, 0.18, elbow: V3(1, 0, -0.2)), max(rise, a.leap > 1 ? 0 : smooth(a.time / 0.15)))
            p.armR = p.armL
            p.footL = FootTarget(position: V3(0.11, Skeleton.ankleHeight + 0.05 * rise, 0), rotation: .turn(pitch: 34 * rise, yaw: 10))
            p.footR = FootTarget(position: V3(-0.11, Skeleton.ankleHeight + 0.12 * rise, 0), rotation: .turn(pitch: 34 * rise, yaw: -10))
            return p
        }
        // Rung by rung rather than at one pace.
        let phase = a.climbed / 0.74, left = Float((to.y - position.y) / size)
        let pace = Self.climbSpeed * (0.72 + 0.28 * cos(4 * .pi * phase)) * smooth((a.time - start) / 0.25 + 0.15) * (0.45 + 0.55 * smooth(left / 0.6))
        let step = min(max(left, 0), pace * dt)
        a.climbed += step
        position.y += Double(step) * size
        /// Holds on while the body passes, then reaches up: 1 at the top of its travel, 0 at the bottom.
        func grip(_ offset: Float) -> (at: Float, reaching: Float) {
            var u = phase + offset
            u -= u.rounded(.down)
            return u < 0.5 ? (1 - 2 * u, 0) : (smooth(2 * u - 1), sin(.pi * (2 * u - 1)))
        }
        let l = grip(0), r = grip(0.5)
        let sway = sin(2 * .pi * phase)
        p.hipsPosition = V3(0.035 * sway, 0.80, 0.02)
        p.hips = .turn(roll: 5 * sway)
        p.spine = .turn(pitch: 5, roll: -5 * sway)
        p.head = .turn(pitch: -22, yaw: 8 * sway)
        p.armL = ArmTarget(0.10, 0.12 + 0.80 * l.at, 0.40 - 0.14 * l.reaching, elbow: V3(1, -0.7, -0.1))
        p.armR = ArmTarget(0.10, 0.12 + 0.80 * r.at, 0.40 - 0.14 * r.reaching, elbow: V3(1, -0.7, -0.1))
        // The leg on the other side comes up with each hand.
        p.footL = FootTarget(position: V3(0.14, 0.10 + 0.37 * r.at, 0.20 - 0.10 * r.reaching), rotation: .turn(pitch: 24, yaw: 26))
        p.footR = FootTarget(position: V3(-0.14, 0.10 + 0.37 * l.at, 0.20 - 0.10 * l.reaching), rotation: .turn(pitch: 24, yaw: -26))
        // Over the top: feet on the edge, then straighten up.
        let over = smooth(1 - left / 0.42)
        if over > 0 {
            var top = Pose()
            top.hipsPosition = V3(0, 0.50 + 0.30 * smooth(1 - left / 0.16), -0.06)
            top.hips = .turn(pitch: 26 * smooth(left / 0.2))
            top.spine = .turn(pitch: 22 * smooth(left / 0.2))
            top.head = .turn(pitch: -20 * smooth(left / 0.2))
            top.armL = ArmTarget(0.30, -0.55, 0.45, elbow: V3(1, 0, -0.4))
            top.armR = top.armL
            top.footL = FootTarget(position: V3(0.12, Skeleton.ankleHeight + max(0, left), 0.03), rotation: .turn(yaw: 14))
            top.footR = FootTarget(position: V3(-0.12, Skeleton.ankleHeight + max(0, left), 0.03), rotation: .turn(yaw: -14))
            p = p.mixed(top, over)
        }
        if left < 0.004 {
            position.y = to.y
            ascent = nil
            errand = nil
            attention = nil
            isAsked = false
            perch = to
            home = nil
            drop = 0
            reblend(0.4)
            // Under a low ceiling there is only room to sit.
            if !to.canStand { begin(.pastime(.dangle)) }
        }
        return p
    }

    private func span(_ t: Float, _ from: Float, _ to: Float) -> Float { smooth((t - from) / 0.24) - smooth((t - to + 0.08) / 0.16) }

    /// When music starts while out for a wander, dance back to the old spot.
    private mutating func returnHome(_ dt: Float) {
        guard let home else { return }
        let left = home - position.x, step = 0.55 * camera.pointsPerMetre * Double(dt)
        if abs(left) <= step { position.x = home; self.home = nil } else { position.x += left > 0 ? step : -step }
    }

    /// Small steps on the spot while being turned, instead of rotating like a statue.
    private func shuffleRound(_ p: inout Pose) {
        if case .walk = errand { return }
        if ascent != nil || drop > 0.1 { return }
        let hurry = min(1, abs(heading.map { remainder($0 - facing, 360) } ?? facingGoal - facing) / 45) * (1 - chair)
        guard hurry > 0.02 else { return }
        let step = sin(life * 17)
        p.footL.position.y += 0.05 * hurry * max(0, step)
        p.footR.position.y += 0.05 * hurry * max(0, -step)
    }

    private func idle() -> Pose {
        var p = Pose()
        let breath = sin(life * 1.9), sway = sin(life * 0.7)
        p.hipsPosition = V3(0.022 * sway, 0.822 + 0.004 * breath, 0)
        p.hips = .turn(roll: 2.5 * sway)
        p.spine = .turn(pitch: 1.5 * breath, roll: -2.5 * sway)
        p.head = .turn(pitch: 2 * sin(life * 0.9), yaw: 20 * sin(life * 0.43) * sin(life * 0.29))
        p.armL = ArmTarget(0.20 + 0.015 * breath, -0.93, 0.10)
        p.armR = ArmTarget(0.20 + 0.015 * breath, -0.93, 0.10)
        return p
    }

    /// Which way they have to look for now, whatever the user chose.
    private var heading: Float? { defence?.facing ?? attention }

    /// Favours whatever hurts, while standing about or walking. Injured dancers sit a dance out, and nod along.
    private mutating func nurse(_ p: inout Pose, _ world: Surroundings, _ dt: Float) {
        var cycle: Float?, isWalking = false
        if case .walk = errand { isWalking = true; if pace > 0.05 { cycle = stride } }
        let canFavour = injury != nil && ascent == nil && ride == nil && (errand == nil || isWalking)
        nursing += ((canFavour ? 1 : 0) - nursing) * (1 - exp(-dt * 8))
        injury?.apply(to: &p, share: nursing, life: life, stride: cycle, nod: world.isDancing ? Float(cos(2 * .pi * world.beat)) : 0, headSize: skeleton.headSize)
    }

    /// Notices a pointer close by, the way anybody would. Dancers mostly mind their dancing.
    private mutating func look(_ p: inout Pose, _ dt: Float) {
        var goal = SIMD2<Float>.zero
        if let pointer, attention == nil, errand == nil, abs(remainder(facing, 360)) < 70 {
            let d = (pointer - screenPoint(V3(0, 1.45 * skeleton.hipHeight / Skeleton.referenceHipHeight, 0))) / camera.pointsPerMetre
            let near = Float(1 - min(1, max(0, (simd_length(d) - 0.9) / 0.6))) * (1 - 0.6 * danceAmount)
            goal = SIMD2(atan2(Float(d.x), 0.7) * 180 / .pi - remainder(facing, 360), -atan2(Float(d.y), 0.9) * 180 / .pi)
            goal = simd_clamp(goal, SIMD2(-52, -26), SIMD2(52, 26)) * near
        }
        glance += (goal - glance) * (1 - exp(-dt * 6))
        guard simd_length(glance) > 0.3 else { return }
        let share = min(1, simd_length(glance) / 25) * (1 - 0.6 * danceAmount)
        p.head = simd_slerp(p.head, .turn(pitch: glance.y, yaw: glance.x * 0.8), share)
        p.chest = p.chest * .turn(yaw: glance.x * 0.2)
    }

    // MARK: Carrying

    /// Arms and legs are heavy: they lag when the hand speeds up and swing on when it stops.
    private mutating func lag(_ dt: Float) {
        let pull = simd_clamp((velocity - jolt) / Double(max(dt, 1e-3)) / camera.pointsPerMetre, SIMD2(repeating: -45), SIMD2(repeating: 45))
        jolt = velocity
        for _ in 0..<2 {
            flopSpeed += (SIMD2(-Float(pull.x), -Float(pull.y)) * 0.55 - flop * 90 - flopSpeed * 6.5) * (dt / 2)
            flop = simd_clamp(flop + flopSpeed * (dt / 2), SIMD2(repeating: -0.26), SIMD2(repeating: 0.26))
        }
    }

    /// Held by an arm or a leg, which follows the pointer while the rest stays upright.
    private mutating func hang(_ floor: Double, _ world: Surroundings, _ dt: Float) -> Pose {
        lag(dt)
        let trail = Float(min(max(velocity.x / 1500, -1), 1)) * 0.5
        rollSpeed += ((trail - roll) * 70 - rollSpeed * 9) * dt
        roll += rollSpeed * dt
        let metre = camera.pointsPerMetre
        // Without gravity they stand on the air until they are pulled off the spot.
        let lift = world.gravity ? max(0, position.y - floor) : simd_length(position - pickedUpAt)
        let around = LimbHold.Around(lift: Float(lift / metre), hand: Float((cursor.y + grabOffset.y - floor) / metre), speed: Float(velocity.x / metre), hasWeight: world.gravity, facing: facing, swing: roll, life: life, flop: flop)
        return limb!.pose(want: camera.unproject(cursor + grabOffset - position, depth: limb!.target.z), around, skeleton: skeleton, dt)
    }

    private mutating func dangle(_ dt: Float) -> Pose {
        var p = Pose()
        // Struggles at first, then hangs there resignedly, wriggling now and then.
        let effort = 0.30 + 0.70 * exp(-clock * 0.55) + 0.35 * smooth(sin(life * 0.8) * 4 - 2.6)
        let kick = sin(life * 9) * effort, kick2 = sin(life * 7.3 + 1) * effort
        lag(dt)
        p.hipsPosition = V3(0, 0.84, 0)
        p.spine = .turn(roll: 4 * kick2)
        p.head = .turn(pitch: 10, yaw: 16 * sin(life * 2.2))
        p.footL = FootTarget(position: V3(0.12, 0.14 + 0.05 * kick, 0.10 * kick), rotation: .turn(pitch: 28))
        p.footR = FootTarget(position: V3(-0.12, 0.14 - 0.05 * kick, -0.10 * kick), rotation: .turn(pitch: 28))
        p.armL = ArmTarget(0.70, -0.15 + 0.22 * kick2, 0.25)
        p.armR = ArmTarget(0.70, -0.15 - 0.22 * kick2, 0.25)
        // Sideways on screen is only sideways for the body while it faces the viewer.
        let across = flop.x * cos(facing * .pi / 180), ahead = flop.x * sin(facing * .pi / 180)
        for foot in [\Pose.footL, \Pose.footR] { p[keyPath: foot].position += V3(across, max(-0.05, flop.y * 0.6), ahead) }
        p.armL.hand += V3(across * 1.2, flop.y * 1.3, ahead)
        p.armR.hand += V3(-across * 1.2, flop.y * 1.3, ahead)
        p.head = p.head * .turn(pitch: -40 * flop.y, roll: -55 * across)
        p.spin = facing
        // The body trails behind the cursor like a pendulum.
        let trail = Float(min(max(velocity.x / 1500, -1), 1)) * 0.95
        rollSpeed += ((trail - roll) * 70 - rollSpeed * 7) * dt
        roll += rollSpeed * dt
        p.rotateWhole(Quat(angle: roll, axis: [0, 0, 1]), about: V3(0, 0.84, 0))
        p.translate(V3(0, Self.headroom(roll), 0))
        return p
    }

    /// Lifts an upside-down body so its arms still fit in the window.
    private static func headroom(_ roll: Float) -> Float { 0.14 * (1 - cos(roll)) }

    /// `floor` keeps them from being pulled through it.
    private mutating func followCursor(_ joint: Joint, _ dt: Float, floor: Double?) {
        let old = position
        let goal = cursor + grabOffset
        position += goal - screenPoint(skeleton.solve(pose)[joint])
        if let floor { position.y = max(position.y, floor) }
        // Slide the body under the cursor, then keep it there. A limb stays held where it was taken, so nothing moves before the hand does.
        if limb == nil { grabOffset *= exp(-8 * Double(dt)) }
        let raw = (position - old) / Double(dt)
        velocity += (raw - velocity) * min(1, Double(dt) * 14)
    }

    // MARK: Falling

    private mutating func startFalling(_ world: Surroundings) {
        // Work with the shortest way round so an upside-down body tips the natural way.
        roll = remainder(roll, 2 * .pi)
        rollAtRelease = roll
        let drop = max(0, position.y - world.floorY)
        let impact = (velocity.y * velocity.y + 2 * Self.gravity * drop).squareRoot()
        let mount = findMount(world)
        let crash = thrown != nil || (mount == nil && (impact > Self.crashSpeed || (abs(roll) > 1.2 && (drop > 40 || tumbles))))
        tip = abs(roll) > 0.12 ? (roll > 0 ? 1 : -1) : (velocity.x > 0 ? 1 : -1)
        fallTime = Float(max(0.12, (velocity.y + impact) / Self.gravity))
        enter(.falling(crash: crash), blend: crash ? 0.18 : 0.12)
        aim = mount.map { ($0.mount.id, $0.along) }
    }

    private mutating func fall(_ dt: Float, _ floor: Double, _ world: Surroundings) -> Pose {
        velocity.y -= Self.gravity * Double(dt)
        position += velocity * Double(dt)
        keepOnScreen(world)

        var p = Pose()
        guard case let .falling(crash) = state else { return p }
        let below = crash ? nil : findMount(world)
        aim = below.map { ($0.mount.id, $0.along) }
        if let below {
            // Steers towards the right spot.
            position.x += (below.mount.point(below.along).x - screenPoint(skeleton.solve(pose)[.hips]).x) * (1 - exp(-10 * Double(dt)))
            velocity.x *= exp(-8 * Double(dt))
        }
        p.hipsPosition = V3(0, 0.84, 0)
        if crash {
            let a = life * 15
            p.spine = .turn(pitch: -10)
            p.head = .turn(pitch: -8, yaw: 18 * sin(a * 0.5))
            p.armL = ArmTarget(0.72, 0.45 + 0.35 * sin(a), 0.35 * cos(a), elbow: V3(0.6, -0.4, -0.6))
            p.armR = ArmTarget(0.72, 0.45 - 0.35 * sin(a), -0.35 * cos(a), elbow: V3(0.6, -0.4, -0.6))
            p.footL = FootTarget(position: V3(0.17, 0.20 + 0.08 * sin(a * 0.8), 0.20 * sin(a * 0.8)), rotation: .turn(pitch: 25))
            p.footR = FootTarget(position: V3(-0.17, 0.20 - 0.08 * sin(a * 0.8), -0.20 * sin(a * 0.8)), rotation: .turn(pitch: 25))
            let start = Quat(angle: rollAtRelease, axis: [0, 0, 1])
            let t = smooth(clock / fallTime)
            p.spin = remainder(facing, 360) * (1 - t)      // end up on their back, face to the viewer
            p.rotateWhole(simd_slerp(start, Self.flat(tip), t), about: V3(0, 0.84, 0))
            p.translate(V3(0, Self.headroom(rollAtRelease) * (1 - t), 0))
        } else {
            p.armL = ArmTarget(0.75, 0.35, 0.10)
            p.armR = p.armL
            p.footL = FootTarget(position: V3(0.13, 0.16, 0.03), rotation: .turn(pitch: 22, yaw: 10))
            p.footR = FootTarget(position: V3(-0.13, 0.12, 0.03), rotation: .turn(pitch: 22, yaw: -10))
            p.spin = facing
            if below?.mount.kind == .back {
                // Legs first, ready to sit, and out of the way of the floor.
                let ground = Float((floor - position.y) / camera.pointsPerMetre) / (skeleton.hipHeight / Skeleton.referenceHipHeight), high = max(0.42, ground + Skeleton.ankleHeight)
                p.footL = FootTarget(position: V3(0.13, high, 0.48), rotation: .turn(pitch: -10, yaw: 10))
                p.footR = FootTarget(position: V3(-0.13, high, 0.48), rotation: .turn(pitch: -10, yaw: -10))
            }
            let left = max(0, 1 - clock / min(fallTime, 0.25))
            p.rotateWhole(Quat(angle: rollAtRelease * left, axis: [0, 0, 1]), about: V3(0, 0.84, 0))
        }

        // Touch down when the lowest limb reaches the floor, not when the anchor does.
        var mixed = blendFrom.mixed(p, smooth(blendTime / blendLength))
        mixed.applySpin()
        let solved = skeleton.solve(mixed)
        if let below, velocity.y <= 0 {
            let at = below.mount.point(below.along), isSitting = below.mount.kind == .back
            let touching = isSitting ? screenPoint(bottom(mixed)).y : position.y + Double(min(solved[.footL].y, solved[.footR].y) - skeleton.ankle) * camera.pointsPerMetre
            if touching <= at.y { return settle(on: below.mount, along: below.along, mixed) }
            if isSitting { return p }       // the seat gets there first, whatever the feet do
        }
        let lowest = solved.position.map(\.y).min()! - 0.07
        let clearance = position.y - floor + Double(lowest) * camera.pointsPerMetre
        if velocity.y < 0, clearance <= 0 {
            let shift = Float((position.y - floor) / camera.pointsPerMetre)
            let speed = Float(min(1, -velocity.y / 2200))
            daze = 1.25 + 1.3 * (thrown ?? 0)
            if let force = thrown {
                // Upside down it is the head, sideways an arm, and otherwise a leg. Right on the screen is their own left.
                let part: Injury.Part = tumbles || abs(rollAtRelease) > 1.2 ? .head : abs(velocity.x) > -velocity.y ? .arm : .leg
                injury = Injury(part: part, side: velocity.x >= 0 ? 1 : -1, severity: force)
                thrown = nil
            }
            pose = mixed
            pose.translate(V3(0, shift / (skeleton.hipHeight / Skeleton.referenceHipHeight), 0))
            position.y = floor
            velocity.y = 0
            squashSpeed = 5.5 * speed
            enter(crash ? .crashed : .landing, blend: crash ? 0.10 : 0.07)
            if !crash { velocity.x = 0 }
            return pose
        }
        return p
    }

    /// Comes down on somebody, and stays there.
    private mutating func settle(on mount: Mount, along: Double, _ mixed: Pose) -> Pose {
        let force = Float(min(1, max(0.35, -velocity.y / 1100)))
        pose = mixed
        enter(.grounded, blend: 0.28)
        home = nil
        below = nil
        velocity = .zero
        squashSpeed = 3 * force
        var landed = Ride(mount, along: along, slip: .zero, facing: facing, force: force)
        landed.slip = position - seat(landed)
        ride = landed
        landedOn = (mount.id, force)
        return pose
    }

    /// Body orientation when flat on the back, head to one side, turned a little to the viewer.
    static func flat(_ tip: Float) -> Quat {
        let a: Float = 0.75
        let up = V3(-tip, 0, 0), front = V3(0, cos(a), sin(a))
        return Quat(simd_float3x3(cross(up, front), up, front)).normalized
    }

    private func land() -> Pose {
        var p = Pose()
        // Deep knee bend, then rise.
        let deep = clock < 0.10 ? smooth(clock / 0.10) : 1 - smooth((clock - 0.10) / 0.40)
        p.hipsPosition = V3(0, 0.81 - 0.30 * deep, -0.06 * deep)
        p.hips = .turn(pitch: 16 * deep)
        p.spine = .turn(pitch: 18 * deep)
        p.head = .turn(pitch: -26 * deep)
        p.footL.position.x = 0.15
        p.footR.position.x = -0.15
        p.armL = ArmTarget(0.62, -0.45, 0.20).mixed(.hanging, 1 - deep)
        p.armR = p.armL
        return p
    }

    // MARK: Flat out, and back up again

    private func lyingDown() -> Pose {
        var p = Pose()
        let q = Self.flat(tip)
        // A couple of small bounces before coming to rest.
        let bounce = clock < 0.5 ? abs(sin(clock * 2 * .pi * 2)) * 0.13 * pow(1 - clock / 0.5, 2) : 0
        p.hipsPosition = V3(0, 0.150 + bounce, 0)
        p.hips = q
        p.spine = .turn(pitch: -3)
        p.head = .turn(pitch: 4, yaw: 8 * sin(clock * 5))
        func foot(_ x: Float, _ y: Float, _ z: Float) -> FootTarget {
            var at = p.hipsPosition + q.act(V3(x, y, z))
            at.y = max(at.y, 0.07)
            return FootTarget(position: at, rotation: q)
        }
        p.footL = foot(0.20, -0.70, 0)
        p.footR = foot(-0.16, -0.60, 0.05)
        // The arm nearer the viewer rests along the body, the far one is flung out.
        p.armL = ArmTarget(0.85, 0.35, -0.05)
        p.armR = ArmTarget(0.22, -0.86, 0.22)
        return tip > 0 ? p : p.withArmsSwapped
    }

    static let getUpLength: Float = 2.15

    private func getUp() -> Pose {
        let sit = sitting(), crouch = crouching()
        let c = clock
        if c < 0.55 { return lyingDown().mixed(sit, smooth(c / 0.55)) }
        if c < 1.05 { return sit }
        if c < 1.50 { return sit.mixed(crouch, smooth((c - 1.05) / 0.45)) }
        return crouch.mixed(shakeItOff(), smooth((c - 1.50) / 0.50))
    }

    private func sitting() -> Pose {
        var p = Pose()
        let turn = Quat.turn(yaw: tip * 48)
        p.hipsPosition = V3(0, 0.145, 0)
        p.hips = turn * .turn(pitch: -10)
        p.spine = .turn(pitch: 14)
        p.chest = .turn(pitch: 8)
        p.head = .turn(pitch: 8, yaw: -tip * 18, roll: 14 * sin(clock * 7))
        for (side, reach) in [(Float(1), Float(0.46)), (-1, 0.58)] {
            let at = V3(0, 0, 0) + turn.act(V3(side * 0.13, 0, reach))
            let foot = FootTarget(position: V3(at.x, Skeleton.ankleHeight, at.z), rotation: turn)
            if side > 0 { p.footL = foot } else { p.footR = foot }
        }
        // One hand on the floor, the other rubbing a sore head.
        p.armL = ArmTarget(0.30, -0.86, -0.25)
        p.armR = ArmTarget(0.14, 0.60 + 0.03 * sin(clock * 16), 0.16, elbow: V3(1, -0.2, 0.3))
        return tip > 0 ? p : p.withArmsSwapped
    }

    private func crouching() -> Pose {
        var p = Pose()
        let turn = Quat.turn(yaw: tip * 22)
        p.hipsPosition = V3(0, 0.46, -0.10)
        p.hips = turn * .turn(pitch: 34)
        p.spine = .turn(pitch: 16)
        p.head = .turn(pitch: -34, roll: 6 * sin(clock * 8))
        p.footL = FootTarget(position: V3(0.15, Skeleton.ankleHeight, 0.02), rotation: .turn(yaw: 18 + tip * 14))
        p.footR = FootTarget(position: V3(-0.15, Skeleton.ankleHeight, 0.02), rotation: .turn(yaw: -18 + tip * 14))
        p.armL = ArmTarget(0.14, -0.62, 0.34, elbow: V3(1, 0, -0.4))
        p.armR = p.armL
        return p
    }

    private func shakeItOff() -> Pose {
        var p = idle()
        p.hipsPosition.y = 0.81
        p.head = .turn(yaw: 26 * sin((clock - 1.5) * 24) * max(0, 1 - (clock - 1.5) / 0.65))
        p.armL = ArmTarget(0.32, -0.80, 0.16)
        p.armR = p.armL
        p.spin = facing
        return p
    }
}

private extension Pose {
    var withArmsSwapped: Pose { var p = self; p.armL = armR; p.armR = armL; return p }
}
