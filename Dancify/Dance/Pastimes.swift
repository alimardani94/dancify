import Foundation
import simd

/// What dancers do with themselves while no music is playing.
enum Pastime: Equatable, Sendable {
    case yawn, stretch
    /// Fetches a chair, sits, and nods off a little.
    case sit
    /// A real brawl, with knockdowns and a clear winner. `side` 0 stands on the left.
    case fight(side: Int, wins: Bool)
    case coffee, juggle, pushUps, starJumps, nap, meditate, knock
    /// Sits on the edge of a desktop icon.
    case dangle
    case chat(side: Int, starts: Bool), scare(side: Int, sneaks: Bool), kiss(side: Int, starts: Bool)
    /// Hand in hand, round and round.
    case whirl(side: Int)
    /// Things the viewer asks for.
    case highFive, wave, bow, perform(Move)
    /// Gets everybody up to dance.
    case invite

    /// For menus.
    var title: String {
        switch self {
        case .yawn: "Yawn"
        case .stretch: "Stretch"
        case .sit: "Sit Down"
        case .coffee: "Drink Coffee"
        case .juggle: "Juggle"
        case .pushUps: "Push-Ups"
        case .starJumps: "Star Jumps"
        case .nap: "Take a Nap"
        case .meditate: "Meditate"
        case .knock: "Knock on the Screen"
        case .dangle: "Sit on the Edge"
        case .highFive: "High Five"
        case .wave: "Wave"
        case .bow: "Take a Bow"
        case .invite: "Let’s Dance"
        case .fight: "Fight"
        case .chat: "Chat"
        case .scare: "Scare"
        case .kiss: "Blow a Kiss"
        case .whirl: "Spin Around Together"
        case let .perform(move): move.title
        }
    }

    struct Frame: Sendable {
        var pose = Pose()
        var expression = Expression.neutral
        /// 0…1, how far the chair has been pulled up.
        var chair: Float = 0
        var prop: Prop?
        /// Metres the whole body has sunk below what it stands on, to sit on the edge.
        var drop: Float = 0
    }

    var length: Float {
        switch self {
        case .yawn: 4.6
        case .stretch: 6.4
        case .sit: 21
        case .fight: Self.fightLength
        case .highFive: 2.6
        case .wave: 2.4
        case .bow: 3.0
        case .invite: 3.4
        case .perform: 8.2
        case .coffee: 12
        case .juggle: 11
        case .pushUps: 13
        case .starJumps: 9
        case .nap: 26
        case .meditate: 19
        case .knock: 6.8
        case .dangle: 16
        case .chat: 10.2
        case .scare: 9
        case .kiss: 8.6
        case .whirl: 9.8
        }
    }

    func frame(_ t: Float) -> Frame {
        switch self {
        case .yawn: Self.yawn(t)
        case .stretch: Self.stretch(t)
        case .sit: Self.sit(t, length)
        case let .fight(side, wins): Self.fight(t, wins, side)
        case .highFive: Self.highFive(t)
        case .wave: Self.wave(t)
        case .bow: Self.bow(t)
        case .invite: Self.invite(t, length)
        case let .perform(move): Self.perform(move, t, length)
        case .coffee: Self.coffee(t, length)
        case .juggle: Self.juggle(t, length)
        case .pushUps: Self.pushUps(t, length)
        case .starJumps: Self.starJumps(t, length)
        case .nap: Self.nap(t, length)
        case .meditate: Self.meditate(t, length)
        case .knock: Self.knock(t)
        case .dangle: Self.dangle(t, length)
        case let .chat(_, starts): Self.chat(t, starts)
        case let .scare(_, sneaks): Self.scare(t, sneaks)
        case let .kiss(_, starts): Self.kiss(t, starts)
        case let .whirl(side): Self.whirl(t, side)
        }
    }

    /// Rises around `from`, falls around `to`.
    static func span(_ t: Float, _ from: Float, _ to: Float, ease: Float = 0.6) -> Float {
        smooth((t - from) / ease) - smooth((t - to) / ease)
    }
    static func foot(_ x: Float, _ lift: Float = 0, _ z: Float = 0, yaw: Float = 0, pitch: Float = 0) -> FootTarget {
        FootTarget(position: V3(x, Skeleton.ankleHeight + lift, z), rotation: .turn(pitch: pitch, yaw: yaw))
    }

    static func standing(_ t: Float) -> Pose {
        var p = Pose()
        let sway = sin(t * 0.8), breath = sin(t * 1.9)
        p.hipsPosition = V3(0.022 * sway, 0.820 + 0.004 * breath, 0)
        p.hips = .turn(roll: 2.5 * sway)
        p.spine = .turn(pitch: 1.5 * breath, roll: -2.5 * sway)
        return p
    }

    private static let handOnMouth = ArmTarget(-0.31, 0.24, 0.46, elbow: V3(0.9, -0.7, 0))

    private static func yawn(_ t: Float) -> Frame {
        var f = Frame(pose: standing(t))
        let k = span(t, 0.3, 3.3, ease: 1), wide = span(t, 1.0, 2.9, ease: 0.5)
        f.pose.hipsPosition.y += 0.012 * wide
        f.pose.spine = f.pose.spine * .turn(pitch: -7 * k)
        f.pose.chest = .turn(pitch: -9 * k, roll: 5 * wide)
        f.pose.head = .turn(pitch: -12 * wide + 6 * span(t, 3.2, 4.0), roll: -6 * k)
        f.pose.armR = f.pose.armR.mixed(handOnMouth, k)
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.42, 0.80, -0.05, elbow: V3(1, 0, -0.3)), smooth(k * 1.1 - 0.1) * (0.7 + 0.3 * wide))
        if wide > 0.4 { f.expression = .yawning }
        return f
    }

    private static func stretch(_ t: Float) -> Frame {
        var f = Frame(pose: standing(t))
        let up = span(t, 0.2, 4.0, ease: 0.9)
        let bend = sin((t - 1.1) * 2 * .pi / 3.0) * span(t, 1.1, 3.7, ease: 0.4)
        f.pose.hipsPosition.x += -0.05 * bend
        f.pose.hipsPosition.y += 0.015 * up
        f.pose.hips = .turn(roll: 4 * bend)
        f.pose.spine = .turn(pitch: -4 * up, roll: 11 * bend)
        f.pose.chest = .turn(pitch: -5 * up, roll: 13 * bend)
        f.pose.head = .turn(pitch: -8 * up, roll: 6 * bend)
        f.pose.footL = foot(0.14, 0, 0, yaw: 14)
        f.pose.footR = foot(-0.14, 0, 0, yaw: -14)
        let high = ArmTarget(-0.16, 0.95, 0.02, elbow: V3(1, 0.1, -0.2))
        f.pose.armL = f.pose.armL.mixed(high, up)
        f.pose.armR = f.pose.armR.mixed(high, up)
        // Then loosen the shoulders.
        let loose = span(t, 4.7, 5.8, ease: 0.3)
        f.pose.chest = f.pose.chest * .turn(yaw: 7 * loose * sin(t * 11))
        f.pose.armL.hand += V3(0.05, 0.05 * sin(t * 22), 0) * loose
        f.pose.armR.hand += V3(0.05, -0.05 * sin(t * 22), 0) * loose
        if up > 0.9 { f.expression = .happy }
        return f
    }

    /// Hips on the seat, in the reference body; the chair is built to match.
    static let seat = V3(0, 0.50, -0.15)

    private static func sit(_ t: Float, _ length: Float) -> Frame {
        var f = Frame(pose: standing(t))
        f.chair = span(t, 0.25, length - 0.75, ease: 0.7)
        // Reach back for the chair, both when fetching it and when putting it away.
        let reach = span(t, 0.1, 0.8, ease: 0.35) + span(t, length - 0.95, length - 0.35, ease: 0.3)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.30, -0.72, -0.42, elbow: V3(0.4, 0, -1)), reach)
        f.pose.chest = .turn(yaw: -16 * reach)
        f.pose.head = .turn(pitch: 8 * reach, yaw: -30 * reach)

        let from: Float = 1.1, to = length - 1.9
        let down = span(t, from, to, ease: 0.85)
        let folding = 4 * down * (1 - down)
        var s = Pose()
        s.hipsPosition = seat
        s.hips = .turn(pitch: -5)
        s.spine = .turn(pitch: 6)
        s.chest = .turn(pitch: 2 + 1.2 * sin(t * 1.9))
        s.armL = ArmTarget(-0.02, -0.70, 0.53, elbow: V3(1, -0.2, -0.3))
        s.armR = s.armL
        s.footL = foot(0.13, 0, 0.21, yaw: 10)
        s.footR = foot(-0.13, 0, 0.21, yaw: -10)
        // Taps a foot, has a look around, yawns, then nods off and jolts awake.
        let bored = span(t, 2.4, 6.6), tap = max(0, sin(t * 7)) * bored
        s.footR.rotation = .turn(pitch: -15 * tap, yaw: -10)
        s.head = .turn(pitch: 2, yaw: 26 * sin((t - 2.4) * 1.1) * bored)
        let yawn = span(t, 7.2, 10.0, ease: 0.7)
        s.chest = s.chest * .turn(pitch: -9 * yawn)
        s.head = s.head * .turn(pitch: -13 * yawn)
        s.armR = s.armR.mixed(handOnMouth, yawn)
        let jolt: Float = 15.6, sleepy = smooth((t - 11.2) / 3.4) * (1 - smooth((t - jolt) / 0.22))
        s.head = s.head * .turn(pitch: 34 * sleepy + 3 * sleepy * sin(t * 1.6), roll: 12 * sleepy)
        s.chest = s.chest * .turn(pitch: 12 * sleepy)
        s.hipsPosition.y += 0.018 * span(t, jolt, jolt + 0.25, ease: 0.15)
        s.head = s.head * .turn(yaw: 24 * sin((t - jolt) * 9) * span(t, jolt + 0.1, jolt + 0.9, ease: 0.3))

        f.pose = f.pose.mixed(s, down)
        f.pose.spine = f.pose.spine * .turn(pitch: 26 * folding)      // lean forward to balance
        f.pose.head = f.pose.head * .turn(pitch: -14 * folding)
        if yawn > 0.7 { f.expression = .yawning } else if sleepy > 0.55 { f.expression = .asleep } else if t > jolt, t < jolt + 1 { f.expression = .scared }
        return f
    }

    // MARK: Fight

    enum Punch: Sendable { case straight, hook, gut, cross, kick, haymaker, uppercut }
    struct Blow: Sendable {
        /// When it lands, in seconds.
        let at: Float
        let byWinner: Bool
        let kind: Punch
        var lands = true
        /// How hard it shakes whoever takes it.
        var force: Float { kind == .uppercut || kind == .haymaker ? 5 : kind == .kick ? 3.5 : 2.2 }
        /// How far they step in for it, in metres.
        var lunge: Float { switch kind { case .kick: 0; case .straight: 0.14; case .cross: 0.18; case .hook: 0.22; case .gut: 0.20; case .haymaker: 0.22; case .uppercut: 0.24 } }
    }
    /// Trading blows, a comeback, then the one that ends it. No blood; it all shows in the bodies.
    static let blows: [Blow] = [
        Blow(at: 1.20, byWinner: true, kind: .straight), Blow(at: 1.58, byWinner: true, kind: .hook),
        Blow(at: 2.55, byWinner: false, kind: .gut), Blow(at: 2.98, byWinner: false, kind: .cross),
        Blow(at: 4.10, byWinner: true, kind: .kick),
        Blow(at: 5.75, byWinner: false, kind: .haymaker),
        Blow(at: 9.30, byWinner: false, kind: .haymaker, lands: false), Blow(at: 9.78, byWinner: true, kind: .gut),
        Blow(at: 10.22, byWinner: true, kind: .uppercut),
    ]
    /// When each of them is knocked off their feet, and when they start to get up again.
    static func knockdown(wins: Bool) -> (at: Float, up: Float) { wins ? (5.75, 7.0) : (10.22, 13.2) }
    static let flight: Float = 0.46
    /// How far each turns towards the other: nearly all the way, with a little of the face left for the viewer.
    static let squareUp: Float = 82
    /// How far a knockdown throws them along the floor, in metres of the reference body: fast at first, so their legs
    /// come up in front of the other one and not through them. The one who gets up to win steps back in.
    static func thrown(_ t: Float, wins: Bool) -> Float {
        let down = knockdown(wins: wins), x = min(max((t - down.at) / (flight + 0.30), 0), 1)
        return 0.86 * (1 - (1 - x) * (1 - x) - (wins ? smooth((t - down.up - 1.10) / 0.95) : 0))
    }

    private static func whip(_ t: Float, _ at: Float, _ out: Float = 0.13, _ back: Float = 0.30) -> Float { smooth((t - at + out) / out) - smooth((t - at - 0.05) / back) }
    private static func jerk(_ t: Float, _ at: Float, _ settle: Float) -> Float { smooth((t - at) / 0.09) * (1 - smooth((t - at - 0.10) / settle)) }

    /// Fists up, light on the feet, breathing harder as it goes on. Also what the blows so far have done to them, but not their own.
    private static func guarding(_ t: Float, _ wins: Bool) -> Pose {
        let bounce = sin(t * 13 + (wins ? 0 : 1.7))
        var p = Pose()
        p.hipsPosition = V3(0, 0.775 + 0.014 * bounce, 0)
        p.spine = .turn(pitch: 10 + 2 * sin(t * 6))
        p.chest = .turn(yaw: 18 + 3 * bounce)
        p.head = .turn(pitch: -5, yaw: -15)
        p.footL = foot(0.10, 0.014 * max(0, bounce), -0.15, yaw: 26, pitch: 12)
        p.footR = foot(-0.10, 0.014 * max(0, -bounce), 0.15, yaw: -4)
        p.armL = ArmTarget(-0.08, 0.06 + 0.03 * bounce, 0.44, elbow: V3(0.5, -1, 0))
        p.armR = ArmTarget(-0.02, 0.10 - 0.03 * bounce, 0.54, elbow: V3(0.5, -1, 0))

        /// How far they have been driven back, or have thrown themselves forward.
        func ground(_ t: Float) -> Float {
            blows.reduce(0) { z, b in
                if b.byWinner == wins {
                    // A kick needs room, so they hop back for it first.
                    if b.kind == .kick { return z - 0.05 * (smooth((t - b.at + 0.80) / 0.28) - smooth((t - b.at - 0.42) / 0.45)) }
                    return z + b.lunge * (smooth((t - b.at + 0.24) / 0.22) - smooth((t - b.at - 0.14) / 0.36))
                }
                guard b.lands else { return z }
                let far: Float = switch b.kind { case .kick: 0.44; case .cross: 0.22; case .gut: 0.20; default: 0.09 }
                return z - far * (smooth((t - b.at) / 0.24) - smooth((t - b.at - 0.42) / 0.62))
            }
        }
        // The feet follow in quick steps, one after the other.
        p.hipsPosition.z += ground(t)
        for (foot, late) in [(\Pose.footL, Float(0.05)), (\Pose.footR, 0.12)] {
            let z = ground(t - late)
            p[keyPath: foot].position.z += z
            p[keyPath: foot].position.y += min(0.10, abs(ground(t - late + 0.05) - ground(t - late - 0.05)) * 1.1)
        }
        for b in blows where b.byWinner != wins && b.lands { p = take(p, b, t) }
        return p
    }

    private static let referenceBody = Skeleton(p: Proportions())

    /// Where each blow meets the other one's body, seen from whoever strikes: `[side of the striker][blow]`.
    static let contacts: [[V3]] = (0...1).map { side in
        blows.map { b in
            let s = referenceBody.solve(guarding(b.at, !b.byWinner)), head = s.rotation[Joint.head.rawValue]
            func face(_ x: Float, _ y: Float, _ z: Float) -> V3 { s[.head] + head.act(V3(x, y, z)) }
            func belly(_ up: Float) -> V3 { mix(s[.hips], s[.chest], t: up) + V3(0, 0, 0.125) }
            // The left hand comes in from the other one's right, and the other way round.
            let spot = switch b.kind {
            case .straight: face(0, 0.10, 0.12)
            case .hook: face(-0.085, 0.09, 0.085)
            case .cross: face(-0.055, 0.07, 0.105)
            case .haymaker: b.lands ? face(0.085, 0.09, 0.085) : face(0, 0.16, 0.02)
            case .uppercut: face(0.02, 0.01, 0.10)
            case .gut: belly(0.60)
            case .kick: belly(0.52)
            }
            let turn = side == 0 ? squareUp : -squareUp, apart = 2 * Float(Meeting.fight.gap) + thrown(b.at, wins: true) + thrown(b.at, wins: false)
            let there = Quat.turn(yaw: -turn).act(spot) + V3(side == 0 ? apart : -apart, 0, 0)
            return Quat.turn(yaw: -turn).act(there)
        }
    }

    /// Reaches out so that the knuckles end on `goal`, from wherever the shoulder is now.
    private static func aim(_ p: Pose, _ left: Bool, at goal: V3, elbow: V3) -> ArmTarget {
        let s = referenceBody.solve(p), shoulder = s[left ? .armL : .armR], way = goal - shoulder
        let hand = s.rotation[Joint.chest.rawValue].inverse.act(way - normalize(way) * 0.11) / (referenceBody.upperArm + referenceBody.foreArm)
        return ArmTarget(left ? hand.x : -hand.x, hand.y, hand.z, elbow: elbow)
    }

    private static func fight(_ t: Float, _ wins: Bool, _ side: Int) -> Frame {
        var f = Frame()
        let down = knockdown(wins: wins)
        var p = guarding(t, wins)
        for (b, spot) in zip(blows, contacts[side]) {
            if b.byWinner == wins { p = strike(p, b, t, spot) } else if !b.lands {
                // Ducks right under it.
                let duck = whip(t, b.at - 0.02, 0.22, 0.32)
                p.hipsPosition.y -= 0.26 * duck
                p.hipsPosition.z -= 0.08 * duck
                p.spine = p.spine * .turn(pitch: 26 * duck)
                p.head = p.head * .turn(pitch: -18 * duck)
            }
        }

        // Walks it off in opposite moods.
        var after = standing(t)
        if wins {
            let pump = 0.10 * sin(t * 9)
            let arms = span(t, 11.2, 14.3, ease: 0.45)
            after.armL = after.armL.mixed(ArmTarget(0.30, 0.90 + pump, 0.10, elbow: V3(1, -0.2, 0)), arms)
            after.armR = after.armR.mixed(ArmTarget(0.30, 0.90 - pump, 0.10, elbow: V3(1, -0.2, 0)), arms)
            after.hipsPosition.y += 0.012 * sin(t * 18) * arms
            after.head = .turn(pitch: -12 * arms)
            after.spine = .turn(pitch: -5 * arms)
            p = p.mixed(after, smooth((t - 10.7) / 0.6))
        } else {
            let sway = sin(t * 4.5)
            after.spine = .turn(pitch: 14, roll: 6 * sway)
            after.head = .turn(pitch: 16, roll: 9 * sway)
            after.armL = after.armL.mixed(ArmTarget(-0.05, -0.36, 0.38, elbow: V3(1, -0.4, -0.2)), 0.9)
            p = p.mixed(after, smooth((t - 12) / 0.5))
        }
        p = p.mixed(standing(t), smooth((t - fightLength + 0.6) / 0.6))
        p = floored(p, t, down.at, down.up, lift: wins ? 0.10 : 0.24)
        // Close the hands as the guard comes up. Open them to break a fall and push back up.
        let guardUp = span(t, 0, 10.65, ease: 0.32) * (1 - span(t, down.at, down.up + 1.15, ease: 0.28))
        p.armL.fist = guardUp
        p.armR.fist = guardUp
        f.pose = p

        let isDown = t > down.at + 0.05 && t < down.up + 1.5
        let isHurt = blows.contains { $0.byWinner != wins && $0.lands && t > $0.at && t < $0.at + 0.45 }
        let isDucking = blows.contains { $0.byWinner != wins && !$0.lands && abs(t - $0.at) < 0.25 }
        f.expression = isDown ? .dizzy : isHurt || isDucking ? .scared : wins && t > 11 ? .happy : .neutral
        return f
    }
    private static let fightLength: Float = 16.2

    private static func strike(_ from: Pose, _ b: Blow, _ t: Float, _ spot: V3) -> Pose {
        guard t > b.at - 0.8, t < b.at + 0.9 else { return from }
        var p = from
        // Draw back, then let go.
        let swing: Float = b.kind == .haymaker ? 0.26 : b.kind == .uppercut ? 0.20 : 0.13
        let wind = smooth((t - b.at + swing + (b.kind == .haymaker ? 0.42 : 0.24)) / 0.24) * (1 - smooth((t - b.at + swing * 0.55) / (swing * 1.4))), hit = whip(t, b.at, swing)
        // The body turns into it first; then the fist goes from where that leaves the shoulder.
        func punch(_ left: Bool, from back: ArmTarget? = nil, elbow: V3) {
            // One that hits nothing carries on across, and takes the body with it.
            let past = b.lands ? 0 : smooth((t - b.at - 0.02) / 0.20), spot = spot + V3(0.42, 0.02, -0.12) * past
            let arm = left ? \Pose.armL : \Pose.armR
            if let back { p[keyPath: arm] = p[keyPath: arm].mixed(back, wind) }
            if hit > 0 { p[keyPath: arm] = p[keyPath: arm].mixed(aim(p, left, at: spot, elbow: elbow), hit) }
        }
        switch b.kind {
        case .straight:
            p.chest = p.chest * .turn(yaw: -10 * wind + 24 * hit)
            punch(false, elbow: V3(0.6, -0.8, 0))
        case .hook:
            p.chest = p.chest * .turn(yaw: 16 * wind - 52 * hit)
            punch(true, from: ArmTarget(0.50, 0.10, 0.15, elbow: V3(1, 0, -0.4)), elbow: V3(1, 0.2, 0))
        case .gut:
            p.chest = p.chest * .turn(pitch: 8 * hit, yaw: -14 * wind + 26 * hit)
            p.hipsPosition.y -= 0.09 * hit
            punch(false, from: ArmTarget(0.15, -0.45, -0.05, elbow: V3(0.6, -0.4, -1)), elbow: V3(0.8, -0.6, 0))
        case .cross:
            p.chest = p.chest * .turn(yaw: 14 * wind - 56 * hit)
            punch(true, from: ArmTarget(0.25, 0.05, -0.05, elbow: V3(1, -0.2, -0.8)), elbow: V3(0.9, -0.2, 0))
        case .kick:
            // Knee up, foot close to the body; the leg shoots out, stops on the belly, and folds up again before it comes down.
            let lifted = smooth((t - b.at + 0.42) / 0.24) - smooth((t - b.at - 0.30) / 0.34), push = whip(t, b.at, 0.15, 0.22)
            var k = p
            k.footR = FootTarget(position: V3(-0.07, 0.60, p.hipsPosition.z + 0.26), rotation: .turn(pitch: -14))
            // The sole lands flat, a foot's height in front of the ankle.
            k.footR = k.footR.mixed(FootTarget(position: spot - V3(0, 0, Skeleton.ankleHeight + 0.01), rotation: .turn(pitch: -80)), push)
            k.spine = .turn(pitch: 4 - 24 * push)
            k.head = .turn(pitch: 12 * push, yaw: -8)
            k.chest = .turn(yaw: 10 + 12 * push)
            k.hipsPosition.y = 0.80
            k.hipsPosition.z += 0.05 * push
            k.armL = ArmTarget(0.10, -0.06, 0.46, elbow: V3(0.7, -1, 0))
            k.armR = ArmTarget(0.42, -0.62, -0.18, elbow: V3(1, -0.2, -0.6))
            p = p.mixed(k, lifted)
        case .haymaker:
            p.chest = p.chest * .turn(yaw: -44 * wind + 46 * hit)
            p.spine = p.spine * .turn(pitch: -6 * wind + 10 * hit)
            punch(false, from: ArmTarget(0.60, 0.35, -0.55, elbow: V3(1, 0.1, -0.5)), elbow: V3(1, 0.2, 0))
        case .uppercut:
            p.hipsPosition.y += -0.16 * wind + 0.05 * hit
            p.chest = p.chest * .turn(pitch: 10 * wind - 14 * hit, yaw: -12 * wind + 26 * hit)
            punch(false, from: ArmTarget(0.12, -0.72, 0.15, elbow: V3(0.6, -0.2, -1)), elbow: V3(0.7, -0.6, 0))
        }
        return p
    }

    private static func take(_ from: Pose, _ b: Blow, _ t: Float) -> Pose {
        guard t > b.at, t < b.at + 1.3 else { return from }
        var p = from
        let snap = jerk(t, b.at, 0.36), reel = jerk(t, b.at, 0.8)
        func arms(_ to: ArmTarget, _ k: Float) { p.armL = p.armL.mixed(to, k); p.armR = p.armR.mixed(to, k) }
        switch b.kind {
        case .straight:
            p.head = p.head * .turn(pitch: -36 * snap, roll: 8 * snap)
            p.chest = p.chest * .turn(pitch: -12 * snap)
            arms(ArmTarget(0.20, -0.20, 0.50, elbow: V3(0.8, -0.8, 0)), 0.6 * reel)
        case .hook, .cross:
            let way: Float = b.kind == .hook ? -1 : 1
            p.head = p.head * .turn(pitch: -12 * snap, yaw: way * 48 * snap, roll: way * 20 * snap)
            p.chest = p.chest * .turn(yaw: way * 26 * snap, roll: way * 10 * snap)
            p.spine = p.spine * .turn(pitch: -10 * reel)
            arms(ArmTarget(0.52, -0.35, 0.28, elbow: V3(1, -0.5, -0.2)), 0.8 * reel)
        case .gut:
            // Doubles over.
            p.spine = p.spine * .turn(pitch: 24 * reel)
            p.chest = p.chest * .turn(pitch: 16 * reel)
            p.head = p.head * .turn(pitch: 12 * snap)
            p.hipsPosition.z -= 0.08 * reel
            p.hipsPosition.y -= 0.07 * reel
            arms(ArmTarget(-0.16, -0.40, 0.36, elbow: V3(1, -0.4, -0.2)), reel)
        case .kick:
            // Folds round the foot, is pushed off, and stumbles back holding the belly.
            p.spine = p.spine * .turn(pitch: 4 * snap + 16 * reel)
            p.head = p.head * .turn(pitch: 14 * snap)
            p.hipsPosition.z -= 0.13 * reel
            p.hipsPosition.y -= 0.05 * reel
            arms(ArmTarget(-0.05 + 0.40 * snap, -0.36 + 0.20 * snap, 0.40 + 0.20 * snap, elbow: V3(1, -0.4, -0.1)), reel)
        case .haymaker, .uppercut: break       // straight to the floor
        }
        return p
    }

    /// Thrown off their feet onto their back, a bounce, and later up again by way of sitting and crouching.
    private static func floored(_ standing: Pose, _ t: Float, _ at: Float, _ up: Float, lift: Float) -> Pose {
        guard t > at, t < up + 2.2 else { return standing }
        let k = min(1, (t - at) / flight), tip = -90 * pow(k, 1.35) - 16 * sin(.pi * k), landed = t - at - flight
        func laid(_ pitch: Float, _ hips: V3, spread: Float) -> Pose {
            var p = Pose()
            let q = Quat.turn(pitch: pitch)
            p.hipsPosition = hips
            p.hips = q
            for (foot, x, y, z) in [(\Pose.footL, Float(0.12), Float(-0.70), Float(0.02)), (\Pose.footR, -0.13, -0.60, 0.10)] {
                var a = hips + q.act(V3(x + (x > 0 ? 1 : -1) * 0.07 * spread, y, z))
                a.y = max(a.y, 0.075)
                p[keyPath: foot] = FootTarget(position: a, rotation: q)
            }
            return p
        }
        let hop = landed > 0 && landed < 0.42 ? 0.10 * sin(.pi * landed / 0.42) * (1 - landed / 0.42) : 0
        let place = V3(0, 0.79 + (0.14 - 0.79) * k * k + lift * 4 * k * (1 - k) + hop, -0.06 * k)
        var p = laid(tip, place, spread: k)
        // The head whips back at the blow, and again when it hits the floor.
        p.head = .turn(pitch: -34 * (1 - k) * smooth((t - at) / 0.07) + (landed > 0 ? 16 * exp(-9 * landed) : 0), yaw: landed > 0 ? 12 * sin(landed * 2) : 0)
        p.spine = .turn(pitch: -14 * sin(.pi * k))
        p.armL = ArmTarget(0.78, 0.30 + 0.35 * sin(.pi * k), 0.35 * (1 - k), elbow: V3(0.6, -0.4, -0.6))
        p.armR = ArmTarget(0.60, -0.55 + 0.8 * sin(.pi * k), 0.06 + 0.34 * (1 - k), elbow: V3(0.6, -0.4, -0.6 + 0.9 * k))
        p = standing.mixed(p, smooth((t - at) / 0.13))
        guard t > up else { return p }

        var sit = Pose()
        sit.hipsPosition = V3(0, 0.145, -0.10)
        sit.hips = .turn(pitch: -12)
        sit.spine = .turn(pitch: 18)
        sit.chest = .turn(pitch: 10)
        sit.head = .turn(pitch: 14, roll: 12 * sin(t * 7))
        sit.footL = foot(0.14, 0, 0.36, yaw: 10)
        sit.footR = foot(-0.13, 0, 0.46, yaw: -8)
        sit.armL = ArmTarget(0.30, -0.86, -0.25)
        sit.armR = ArmTarget(0.14, 0.58 + 0.03 * sin(t * 16), 0.20, elbow: V3(1, -0.2, 0.3))
        var crouch = Pose()
        crouch.hipsPosition = V3(0, 0.46, -0.16)
        crouch.hips = .turn(pitch: 36)
        crouch.spine = .turn(pitch: 18)
        crouch.head = .turn(pitch: -26)
        crouch.footL = foot(0.13, 0, -0.10, yaw: 16)
        crouch.footR = foot(-0.13, 0, 0.12, yaw: -10)
        crouch.armL = ArmTarget(0.14, -0.62, 0.34, elbow: V3(1, 0, -0.4))
        crouch.armR = crouch.armL
        p = p.mixed(sit, smooth((t - up) / 0.6))
        p = p.mixed(crouch, smooth((t - up - 0.85) / 0.55))
        return p.mixed(standing, smooth((t - up - 1.5) / 0.65))
    }

    // MARK: For the viewer

    private static func highFive(_ t: Float) -> Frame {
        var f = Frame(pose: standing(t), expression: .happy)
        let ready = span(t, 0.0, 1.5, ease: 0.35), slap = whip(t, 0.75, 0.14, 0.3), cheer = span(t, 1.3, 2.2, ease: 0.3)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.22, 0.80, 0.18, elbow: V3(1, -0.4, 0)), ready).mixed(ArmTarget(0.12, 0.52, 0.80, elbow: V3(1, -0.3, 0)), max(slap, 0))
        f.pose.chest = .turn(yaw: -10 * ready + 24 * slap)
        f.pose.spine = f.pose.spine * .turn(pitch: 8 * slap)
        f.pose.hipsPosition.z += 0.05 * slap
        f.pose.hipsPosition.y += 0.02 * ready - 0.03 * cheer * abs(sin(t * 9))
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.12, 0.10, 0.42, elbow: V3(0.8, -0.9, 0)), cheer)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.12, 0.10, 0.42, elbow: V3(0.8, -0.9, 0)), cheer)
        return f
    }

    private static func wave(_ t: Float) -> Frame {
        var f = Frame(pose: standing(t), expression: .happy)
        let k = span(t, 0.0, 2.0, ease: 0.4)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.36 + 0.17 * sin(t * 13), 0.78, 0.16, elbow: V3(1, -0.5, 0)), k)
        f.pose.head = .turn(pitch: -3 * k, roll: -8 * k)
        f.pose.chest = .turn(roll: 4 * k)
        return f
    }

    private static func bow(_ t: Float) -> Frame {
        var f = Frame(pose: standing(t), expression: .happy)
        let open = span(t, 0.1, 0.7, ease: 0.4), k = span(t, 0.7, 2.2, ease: 0.7)
        f.pose.hips = .turn(pitch: 34 * k)
        f.pose.hipsPosition += V3(0, -0.03, -0.11) * k
        f.pose.spine = .turn(pitch: 26 * k)
        f.pose.head = .turn(pitch: 14 * k)
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.80, 0.10, 0.20, elbow: V3(1, -0.3, 0)), open).mixed(ArmTarget(0.70, 0.20, -0.45, elbow: V3(1, 0, -0.5)), k)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(-0.20, -0.42, 0.42, elbow: V3(1, -0.3, -0.1)), max(open, k))
        return f
    }

    private static func perform(_ move: Move, _ t: Float, _ length: Float) -> Frame {
        let k = span(t, 0, length - 0.6, ease: 0.5)
        return Frame(pose: standing(t).mixed(move.pose(beat: Double(t) * 1.95, energy: 0.8), k), expression: .happy)
    }

    // MARK: Walking

    /// Distance covered by one full cycle, two steps, in the reference body.
    static let stride: Float = 0.84

    /// `phase` counts cycles. A planted foot moves back exactly as fast as the body goes forward.
    static func walking(_ phase: Float, amount: Float) -> Pose {
        func step(_ offset: Float, _ x: Float) -> FootTarget {
            var u = phase + offset
            u -= u.rounded(.down)
            let half = 0.3 * stride * amount
            if u < 0.6 {
                let v = u / 0.6
                return foot(x, 0.03 * smooth((v - 0.7) / 0.3) * amount, half * (1 - 2 * v),
                            yaw: x > 0 ? 5 : -5, pitch: (-14 * (1 - smooth(v / 0.18)) + 24 * smooth((v - 0.7) / 0.3)) * amount)
            }
            let v = (u - 0.6) / 0.4
            return foot(x, (0.03 * (1 - v) + 0.055 * sin(.pi * v)) * amount, half * (2 * smooth(v) - 1),
                        yaw: x > 0 ? 5 : -5, pitch: (24 - 38 * smooth(v)) * amount)
        }
        var p = Pose()
        let a = 2 * Float.pi * phase, s = cos(a)          // left foot in front at 0
        p.hipsPosition = V3(0.018 * sin(a) * amount, 0.805 - 0.012 * cos(2 * a) * amount, 0.01)
        p.hips = .turn(pitch: 2, yaw: -7 * s * amount, roll: 3 * sin(a) * amount)
        p.spine = .turn(pitch: 3, roll: -2 * sin(a) * amount)
        p.chest = .turn(yaw: 12 * s * amount)
        p.head = .turn(yaw: -5 * s * amount)
        p.footL = step(0, 0.075)
        p.footR = step(0.5, -0.075)
        p.armL = ArmTarget(0.16, -0.90, 0.10 - 0.34 * s * amount, elbow: V3(0.3, -0.3, -0.9))
        p.armR = ArmTarget(0.16, -0.90, 0.10 + 0.34 * s * amount, elbow: V3(0.3, -0.3, -0.9))
        return p
    }
}

/// Decides who does what while the music is off, and brings pairs together for a fight.
struct IdleDirector: Sendable {
    struct Dancer: Sendable {
        var id: String
        /// Where they stand on screen, and how many points make a metre at their size.
        var position: SIMD2<Double>
        var pointsPerMetre: Double
        /// On their feet with nothing to do.
        var isFree: Bool
        /// On their feet, dancing or not, without an errand.
        var isStanding: Bool
        /// Fighting, chatting, or otherwise in a scene for two.
        var isWithPartner: Bool
        /// On an errand given by this director.
        var isBusy: Bool
        /// Up on a desktop icon.
        var isPerched = false
        /// Only room to sit up there.
        var isCramped = false
        /// Icons this one could climb.
        var perches: [Perch] = []
    }
    enum Order: Equatable, Sendable { case walk(to: Double), start(Pastime), climb(Perch), hopDown, goHome, stop }

    /// `isAsked`: the viewer wanted this one, so it goes on even while music plays.
    private struct Pair { var a: String, b: String, kind: Pastime.Meeting, hasMet = false, isAsked = false }

    /// Calmer than usual, they keep to themselves.
    enum Temper: Sendable { case usual, sleepy, quiet }
    var temper = Temper.usual { didSet { if temper != oldValue { ahead = [:] } } }

    private var pair: Pair?
    private var wait: [String: Double] = [:]
    /// What each has yet to do before anything comes round again.
    private var ahead: [String: [Pastime]] = [:]
    private var meetings: [Pastime.Meeting] = []
    /// Who is on which icon, or on the way there.
    private var claims: [String: Perch] = [:]
    /// How many things somebody will still do on top of an icon.
    private var stay: [String: Int] = [:]
    private var sinceClimb: [String: Int] = [:]
    private var untilMeeting: Double
    private var random: SplitMix

    init(seed: UInt64) {
        random = SplitMix(state: seed)
        untilMeeting = 4
    }

    /// Whether a fight the viewer asked for is under way.
    var hasRequest: Bool { pair?.isAsked == true }

    /// Call when music starts: everything is dropped, except what the viewer asked for.
    mutating func reset() {
        if !hasRequest { pair = nil }
        wait = [:]
        untilMeeting = 6
    }

    /// The viewer wants this one to fight: sends them and the nearest other dancer to meet in the middle.
    mutating func fight(_ id: String, _ dancers: [Dancer]) -> [(id: String, order: Order)] { bring(id, .fight, dancers) }

    /// Nobody is meeting anybody right now.
    var isFree: Bool { pair == nil }

    /// The viewer wants this one to do something with the nearest other dancer, or with `other`.
    mutating func bring(_ id: String, _ kind: Pastime.Meeting, _ dancers: [Dancer], with other: String? = nil) -> [(id: String, order: Order)] {
        guard pair == nil, let me = dancers.first(where: { $0.id == id }) else { return [] }
        let rivals = dancers.filter { $0.id != id && (other == nil || $0.id == other) && ($0.isStanding || $0.isBusy) && abs($0.position.y - me.position.y) < 4 }
        guard let rival = rivals.min(by: { abs($0.position.x - me.position.x) < abs($1.position.x - me.position.x) }) else { return [] }
        let (a, b) = me.position.x <= rival.position.x ? (me, rival) : (rival, me)
        pair = Pair(a: a.id, b: b.id, kind: kind, isAsked: true)
        return meet(a, b, kind)
    }

    private func meet(_ a: Dancer, _ b: Dancer, _ kind: Pastime.Meeting) -> [(String, Order)] {
        let middle = (a.position.x + b.position.x) / 2, gap = kind.gap * (a.pointsPerMetre + b.pointsPerMetre) / 2
        return [(a.id, .walk(to: middle - gap)), (b.id, .walk(to: middle + gap))]
    }

    /// `isIdle` is false while music plays; then only a fight that was asked for goes on.
    mutating func update(_ dt: Double, _ dancers: [Dancer], isIdle: Bool = true) -> [(id: String, order: Order)] {
        var orders: [(String, Order)] = []
        untilMeeting -= dt
        let byID = Dictionary(uniqueKeysWithValues: dancers.map { ($0.id, $0) })

        if let p = pair {
            let a = byID[p.a], b = byID[p.b]
            if let a, let b, a.isStanding || a.isBusy, b.isStanding || b.isBusy {
                if p.hasMet, a.isWithPartner != b.isWithPartner {
                    // Something came between them, and nobody boxes the air.
                    orders.append((a.isWithPartner ? p.a : p.b, .stop))
                } else if a.isStanding, b.isStanding {
                    if !p.hasMet, abs(a.position.x - b.position.x) > (2 * p.kind.gap + 0.58) * a.pointsPerMetre {
                        // One was stopped on the way.
                        orders += [(p.a, .goHome), (p.b, .goHome)]
                        pair = nil
                    } else if p.hasMet {
                        orders += [(p.a, .goHome), (p.b, .goHome)]
                        pair = nil
                        untilMeeting = .random(in: 9...22, using: &random)
                    } else {
                        // Both have arrived.
                        let parts = p.kind.parts(leftLeads: .random(using: &random))
                        orders += [(p.a, .start(parts.0)), (p.b, .start(parts.1))]
                        pair!.hasMet = true
                    }
                }
            } else {
                // One was picked up or sent home; the other gives up.
                for d in [a, b] where d?.isBusy == true || d?.isStanding == true { orders.append((d!.id, .stop)); wait[d!.id] = 2 }
                pair = nil
            }
        }

        guard isIdle else { return orders }
        let taken = Set([pair?.a, pair?.b].compactMap { $0 })
        var free = dancers.filter { $0.isFree && !taken.contains($0.id) && !orders.map(\.0).contains($0.id) }
        let below = free.filter { !$0.isPerched }.sorted { $0.position.x < $1.position.x }
        if pair == nil, temper == .usual, untilMeeting <= 0, below.count >= 2 {
            let neighbours = zip(below, below.dropFirst()).filter { a, b in
                abs(a.position.y - b.position.y) < 4 && b.position.x - a.position.x < 8 * a.pointsPerMetre
            }
            if let (a, b) = neighbours.randomElement(using: &random) {
                // All kinds take turns, in no particular order.
                if meetings.isEmpty { meetings = Pastime.Meeting.allCases.shuffled(using: &random) }
                let kind = meetings.removeLast()
                orders += meet(a, b, kind)
                pair = Pair(a: a.id, b: b.id, kind: kind)
                free.removeAll { $0.id == a.id || $0.id == b.id }
            }
        }

        // With a meeting due, nobody settles into a chair while a neighbour is about to be free.
        let isGathering = temper == .usual && pair == nil && untilMeeting < 3 && dancers.count(where: { !$0.isPerched }) >= 2
        claims = claims.filter { id, _ in byID[id].map { $0.isPerched || $0.isBusy } ?? false }
        for d in free {
            let left = (wait[d.id] ?? .random(in: 1.5...6, using: &random)) - dt
            wait[d.id] = left
            guard left <= 0 else { continue }
            wait[d.id] = .random(in: 2.5...8, using: &random)
            if d.isPerched {
                let more = stay[d.id] ?? .random(in: 1...3, using: &random)
                stay[d.id] = more - 1
                if more <= 0 { stay[d.id] = nil; orders.append((d.id, .hopDown)); continue }
                // The view is what they came for.
                let next = d.isCramped || temper != .usual || more % 2 == 1 ? .dangle : Pastime.onPerch.filter { $0 != .dangle }.randomElement(using: &random)!
                orders.append((d.id, .start(next)))
                continue
            }
            let taken = dancers.filter { $0.isPerched || $0.isBusy }.map(\.position.x) + claims.values.map(\.x), room = d.perches.filter { p in taken.allSatisfy { abs($0 - p.x) > 0.8 * d.pointsPerMetre } }
            sinceClimb[d.id, default: 1] += 1
            if temper == .usual, !isGathering, sinceClimb[d.id]! > 2, let goal = room.randomElement(using: &random) {
                sinceClimb[d.id] = 0
                claims[d.id] = goal
                orders.append((d.id, .climb(goal)))
                continue
            }
            orders.append((d.id, .start(next(for: d.id, isBrief: isGathering))))
        }
        return orders
    }

    /// Everybody goes through everything once, in an order of their own, before anything comes round again.
    private mutating func next(for id: String, isBrief: Bool) -> Pastime {
        var list = ahead[id] ?? []
        if list.isEmpty { list = (temper == .quiet ? Pastime.quiet : temper == .sleepy ? Pastime.sleepy : Pastime.alone).shuffled(using: &random) }
        let i = isBrief ? list.lastIndex(where: Pastime.brief.contains) : list.count - 1
        let choice = i.map { list.remove(at: $0) } ?? Pastime.brief.randomElement(using: &random)!
        ahead[id] = list
        return choice
    }
}

private struct SplitMix: RandomNumberGenerator, Sendable {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
