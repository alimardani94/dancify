import simd

/// Something in a dancer's hands, or in the air between two of them.
struct Prop: Equatable, Sendable {
    enum Kind: CaseIterable, Sendable { case phone, mug, balls, heart }
    var kind: Kind
    /// 0…1, how much of it is there.
    var amount: Float
    /// Seconds, for what moves by itself.
    var clock: Float = 0
    /// Where a heart is, in front of the reference body.
    var at = V3.zero
}

// MARK: Alone

extension Pastime {
    /// What somebody can do alone, in the order of the menu.
    static let alone: [Pastime] = [.sit, .nap, .phone, .coffee, .juggle, .pushUps, .starJumps, .meditate, .knock, .stretch, .yawn]
    /// Over quickly, for when a neighbour is about to come by.
    static let brief: [Pastime] = [.yawn, .stretch, .knock, .starJumps]
    /// Nothing that draws the eye, while the user works.
    static let quiet: [Pastime] = [.sit, .nap, .meditate, .coffee]
    /// Late in the evening.
    static let sleepy: [Pastime] = [.nap, .yawn, .sit, .stretch, .nap, .yawn]
    /// Needs no more room than the top of a folder.
    static let onPerch: [Pastime] = [.dangle, .phone, .coffee, .juggle, .knock, .stretch, .yawn]

    /// Scrolls, laughs at something, then takes a picture of themselves.
    static func phone(_ t: Float, _ length: Float) -> Frame {
        var f = Frame(pose: standing(t))
        let k = span(t, 0.3, length - 1.2, ease: 0.6), selfie = span(t, 8.4, 12.2, ease: 0.7), laugh = span(t, 5.2, 7.2, ease: 0.4)
        f.prop = Prop(kind: .phone, amount: span(t, 0.45, length - 1.0, ease: 0.25))
        let reading = k * (1 - selfie), chuckle = laugh * sin(t * 19)
        f.pose.head = .turn(pitch: 17 * reading - 10 * laugh - 5 * selfie, yaw: 3 * reading - 8 * selfie, roll: -11 * selfie)
        f.pose.spine = f.pose.spine * .turn(pitch: 4 * reading - 5 * laugh, roll: 4 * selfie)
        f.pose.chest = .turn(pitch: 3 * reading + 1.6 * chuckle, yaw: 9 * selfie)
        f.pose.hipsPosition += V3(0.035 * selfie, 0.004 * chuckle, 0)
        f.pose.hips = f.pose.hips * .turn(roll: 6 * selfie)
        let scroll = pow(max(0, sin(t * 3.1)), 6)
        let hold = ArmTarget(-0.16, -0.10 + 0.01 * chuckle, 0.62, elbow: V3(0.8, -0.8, -0.2)), tap = ArmTarget(-0.18, -0.20 + 0.07 * scroll, 0.60, elbow: V3(0.9, -0.7, -0.2))
        f.pose.armR = f.pose.armR.mixed(hold, k).mixed(ArmTarget(0.28, 0.42, 0.84, elbow: V3(0.8, -0.8, 0)), selfie)
        f.pose.armL = f.pose.armL.mixed(tap, k * (1 - laugh)).mixed(ArmTarget(0.34, 0.24, 0.42, elbow: V3(0.9, -0.9, -0.2)), selfie)
        if laugh > 0.5 || selfie > 0.5 { f.expression = .happy }
        return f
    }

    /// Two sips from a mug, each with a contented look around.
    static func coffee(_ t: Float, _ length: Float) -> Frame {
        var f = Frame(pose: standing(t))
        let k = span(t, 0.3, length - 1.2, ease: 0.6), sip = span(t, 2.0, 3.7, ease: 0.7) + span(t, 6.8, 8.7, ease: 0.7), after = span(t, 4.0, 5.6) + span(t, 9.0, 10.4)
        f.prop = Prop(kind: .mug, amount: span(t, 0.45, length - 1.0, ease: 0.25))
        let hold = ArmTarget(-0.06, -0.34, 0.56, elbow: V3(0.9, -0.6, -0.3)), drink = ArmTarget(-0.30, 0.10, 0.56, elbow: V3(1, -0.5, 0))
        f.pose.armR = f.pose.armR.mixed(hold, k).mixed(drink, sip)
        f.pose.armL = f.pose.armL.mixed(.onHip, k)
        f.pose.head = .turn(pitch: -9 * sip - 4 * after, yaw: 22 * sin((t - 4) * 1.5) * after, roll: 5 * after)
        f.pose.chest = .turn(pitch: -3 * sip - 4 * after)
        f.pose.hipsPosition.x += 0.03 * k
        f.pose.hips = f.pose.hips * .turn(roll: 4 * k)
        if after > 0.4 { f.expression = .happy }
        return f
    }

    /// Seconds between two throws, and for how many of those a ball is in the air.
    static let throwTime: Float = 0.30, throwFlight: Float = 2.1

    /// Three balls, and a little bow at the end.
    static func juggle(_ t: Float, _ length: Float) -> Frame {
        var f = Frame(pose: standing(t), expression: .happy)
        let k = span(t, 0.1, length - 1.9, ease: 0.5), thanks = span(t, length - 1.6, length - 0.7, ease: 0.45)
        f.prop = Prop(kind: .balls, amount: span(t, 0.5, length - 2.0, ease: 0.3), clock: t)
        /// Each hand dips after a catch and comes up into the throw.
        func hand(_ late: Float) -> ArmTarget {
            let v = .pi * (t / throwTime - late)
            return ArmTarget(0.10 + 0.13 * sin(v), -0.44 + 0.10 * cos(v), 0.60, elbow: V3(0.7, -0.9, -0.4))
        }
        f.pose.armL = f.pose.armL.mixed(hand(0), k)
        f.pose.armR = f.pose.armR.mixed(hand(1), k)
        f.pose.head = .turn(pitch: -9 * k + 12 * thanks, yaw: 4 * sin(t * 10.5) * k)
        f.pose.hipsPosition.y -= 0.02 * k
        f.pose.spine = f.pose.spine * .turn(pitch: 20 * thanks)
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.75, -0.10, 0.30, elbow: V3(1, -0.4, 0)), thanks)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.75, -0.10, 0.30, elbow: V3(1, -0.4, 0)), thanks)
        return f
    }

    private static func crouched(_ hips: V3 = V3(0, 0.40, -0.18)) -> Pose {
        var p = Pose()
        p.hipsPosition = hips
        p.hips = .turn(pitch: 46)
        p.spine = .turn(pitch: 22)
        p.head = .turn(pitch: -34)
        p.footL = foot(0.12, 0.03, -0.16, yaw: 12, pitch: 26)
        p.footR = foot(-0.12, 0.03, -0.16, yaw: -12, pitch: 26)
        p.armL = ArmTarget(0.10, -0.62, 0.62, elbow: V3(1, 0, -0.4))
        p.armR = p.armL
        return p
    }

    /// Straight as a board on hands and toes; `down` is 0 with the arms stretched.
    private static func plank(_ down: Float) -> Pose {
        var p = Pose()
        let pitch = 70 + 13 * down, a = pitch * .pi / 180, toes = V3(0, 0.13, -0.62)
        p.hipsPosition = toes + V3(0, cos(a), sin(a)) * 0.755
        p.hips = .turn(pitch: pitch)
        p.head = .turn(pitch: -42)
        p.footL = FootTarget(position: toes + V3(0.09, 0, 0), rotation: .turn(pitch: 58))
        p.footR = FootTarget(position: toes + V3(-0.09, 0, 0), rotation: .turn(pitch: 58))
        // Straight down from the shoulders, whatever the slope of the body.
        let reach = (0.08 + 1.10 * cos(a)) / 0.46
        p.armL = ArmTarget(0.22, -cos(a) * reach, sin(a) * reach, elbow: V3(1, -0.7, -0.2))
        p.armR = p.armL
        p.palms = 1
        return p
    }

    static let pushUpCount = 6

    static func pushUps(_ t: Float, _ length: Float) -> Frame {
        var f = Frame(pose: standing(t))
        let begin: Float = 1.7, each: Float = 1.35, end = begin + each * Float(pushUpCount)
        var hands = crouched(); hands.palms = 1
        let u = min(max((t - begin) / each, 0), Float(pushUpCount)), n = u.rounded(.down)
        let down = 0.5 - 0.5 * cos(2 * .pi * (u - n))
        // The last one is a struggle.
        var low = plank(down), tired = n >= Float(pushUpCount - 2) ? 1.0 as Float : 0
        tired *= down
        low.hipsPosition.y += 0.006 * sin(t * 40) * tired
        let into = smooth((t - 0.95) / 0.6), out = smooth((t - end - 0.1) / 0.55)
        var p = hands.mixed(low, into).mixed(hands, out)
        for k in [into, out] { p.footL.position.y += 0.10 * k * (1 - k); p.footR.position.y += 0.10 * k * (1 - k) }
        f.pose = f.pose.mixed(p, span(t, 0.2, end + 0.8, ease: 0.7))
        let proud = span(t, end + 1.7, length - 0.7, ease: 0.4)
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.52, 0.34, 0.10, elbow: V3(1, 0.1, 0)), proud)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.52, 0.34, 0.10, elbow: V3(1, 0.1, 0)), proud)
        f.pose.chest = f.pose.chest * .turn(pitch: -6 * proud)
        if proud > 0.5 { f.expression = .happy }
        return f
    }

    static func starJumps(_ t: Float, _ length: Float) -> Frame {
        var f = Frame(pose: standing(t), expression: .happy)
        let k = span(t, 0.2, 6.1, ease: 0.3), w = 2 * Float.pi * (t - 0.2) / 0.86
        let open = 0.5 - 0.5 * cos(w), hop = abs(sin(w)) * 0.065 * k
        var p = Pose()
        p.hipsPosition = V3(0, 0.79 + hop, 0)
        p.head = .turn(pitch: -3)
        p.footL = foot(0.09 + 0.19 * open, hop, 0, yaw: 10, pitch: 160 * hop)
        p.footR = foot(-0.09 - 0.19 * open, hop, 0, yaw: -10, pitch: 160 * hop)
        let a = (-76 + 152 * open) * .pi / 180
        p.armL = ArmTarget(0.95 * cos(a), 0.95 * sin(a), 0.10, elbow: V3(0.2, 0, -1))
        p.armR = p.armL
        f.pose = f.pose.mixed(p, k)
        // Catches their breath with the hands on the knees.
        let puffed = span(t, 6.4, length - 0.8, ease: 0.45), pant = sin(t * 8)
        f.pose.hipsPosition += V3(0, -0.07, -0.08) * puffed
        f.pose.hips = f.pose.hips * .turn(pitch: 22 * puffed)
        f.pose.spine = f.pose.spine * .turn(pitch: (17 + 2 * pant) * puffed)
        f.pose.head = f.pose.head * .turn(pitch: -16 * puffed)
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.02, -0.74, 0.34, elbow: V3(1, 0, -0.2)), puffed)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.02, -0.74, 0.34, elbow: V3(1, 0, -0.2)), puffed)
        return f
    }

    /// Lies down across the screen, sleeps, wakes with a start and gets up.
    static func nap(_ t: Float, _ length: Float) -> Frame {
        var f = Frame(pose: standing(t))
        let wake = length - 3.4
        var crouch = Pose()
        crouch.hipsPosition = V3(0, 0.46, -0.10)
        crouch.hips = .turn(pitch: 34, yaw: 22)
        crouch.spine = .turn(pitch: 16)
        crouch.head = .turn(pitch: -24)
        crouch.footL = foot(0.15, 0, 0.02, yaw: 32)
        crouch.footR = foot(-0.15, 0, 0.02, yaw: -4)
        crouch.armL = ArmTarget(0.14, -0.62, 0.34, elbow: V3(1, 0, -0.4))
        crouch.armR = crouch.armL
        var sit = Pose()
        let turn = Quat.turn(yaw: 48)
        sit.hipsPosition = V3(0, 0.145, 0)
        sit.hips = turn * .turn(pitch: -10)
        sit.spine = .turn(pitch: 14)
        sit.chest = .turn(pitch: 8)
        sit.head = .turn(pitch: 4, yaw: -30)
        for (side, reach) in [(Float(1), Float(0.46)), (-1, 0.56)] {
            let at = turn.act(V3(side * 0.13, 0, reach)), foot = FootTarget(position: V3(at.x, Skeleton.ankleHeight, at.z), rotation: turn)
            if side > 0 { sit.footL = foot } else { sit.footR = foot }
        }
        sit.armL = ArmTarget(0.30, -0.86, -0.25)
        sit.armR = ArmTarget(0.20, -0.70, 0.40, elbow: V3(1, 0, -0.3))
        var lie = Pose()
        let flat = BodySim.flat(1), breath = sin(t * 1.5)
        lie.hipsPosition = V3(0, 0.150, 0)
        lie.hips = flat
        lie.spine = .turn(pitch: -3 + 1.6 * breath)
        lie.chest = .turn(pitch: 1.6 * breath)
        lie.head = .turn(pitch: 6, yaw: 10)
        func resting(_ x: Float, _ y: Float, _ z: Float) -> FootTarget {
            var at = lie.hipsPosition + flat.act(V3(x, y, z))
            at.y = max(at.y, 0.07)
            return FootTarget(position: at, rotation: flat)
        }
        lie.footL = resting(0.16, -0.70, 0)
        lie.footR = resting(-0.10, -0.56, 0.12)
        lie.armL = ArmTarget(0.30, 0.62, -0.05, elbow: V3(1, 0.2, 0))        // under the head
        lie.armR = ArmTarget(-0.16, -0.46, 0.42 + 0.03 * breath, elbow: V3(1, -0.2, 0))
        f.pose = f.pose.mixed(crouch, smooth((t - 0.2) / 0.8)).mixed(sit, smooth((t - 1.0) / 0.8)).mixed(lie, smooth((t - 2.0) / 1.1))
            .mixed(sit, smooth((t - wake) / 0.7)).mixed(crouch, smooth((t - wake - 1.5) / 0.7)).mixed(standing(t), smooth((t - wake - 2.2) / 0.8))
        let rub = span(t, wake + 0.6, wake + 1.5, ease: 0.3)
        f.pose.head = f.pose.head * .turn(roll: 9 * sin(t * 7) * rub)
        if t > 3.2, t < wake { f.expression = .asleep } else if t >= wake, t < wake + 1.1 { f.expression = .scared }
        return f
    }

    /// Legs crossed, eyes closed, and before long not quite touching the floor.
    static func meditate(_ t: Float, _ length: Float) -> Frame {
        var f = Frame(pose: standing(t))
        let down = span(t, 0.4, length - 1.6, ease: 1.1), floating = span(t, 5.0, length - 4.2, ease: 2.2), breath = sin(t * 1.3)
        var p = Pose()
        let up = 0.17 * floating + 0.022 * floating * sin(t * 1.7)
        p.hipsPosition = V3(0, 0.150 + up, -0.06)
        p.hips = .turn(pitch: -4)
        p.spine = .turn(pitch: 3)
        p.chest = .turn(pitch: -2 + 1.8 * breath)
        p.head = .turn(pitch: 3)
        // Ankles crossed in front; the knees fall outward.
        p.footL = FootTarget(position: V3(-0.09, 0.075 + up, 0.24), rotation: .turn(pitch: 34, yaw: 74))
        p.footR = FootTarget(position: V3(0.09, 0.075 + up, 0.17), rotation: .turn(pitch: 34, yaw: -74))
        p.armL = ArmTarget(0.30, -0.66, 0.42, elbow: V3(1, -0.2, -0.3), wrist: .turn(roll: 30))
        p.armR = ArmTarget(0.30, -0.66, 0.42, elbow: V3(1, -0.2, -0.3), wrist: .turn(roll: -30))
        f.pose = f.pose.mixed(p, down)
        f.pose.spine = f.pose.spine * .turn(pitch: 70 * down * (1 - down))
        f.pose.head = f.pose.head * .turn(pitch: -40 * down * (1 - down))
        if t > 2.0, t < length - 3.4 { f.expression = .asleep } else if t > length - 3.4 { f.expression = .happy }
        return f
    }

    /// Peers out of the screen, taps on the glass, and shrugs.
    static func knock(_ t: Float) -> Frame {
        var f = Frame(pose: standing(t))
        let peer = span(t, 0.2, 2.5, ease: 0.5), tap = span(t, 2.7, 4.5, ease: 0.4), shrug = span(t, 4.8, 6.0, ease: 0.35)
        let near = min(1, peer + tap), rap = pow(max(0, sin((t - 3.0) * 2 * .pi * 2.4)), 2) * span(t, 3.0, 4.25, ease: 0.1)
        f.pose.hipsPosition += V3(0, -0.02, 0.05) * near
        f.pose.hips = f.pose.hips * .turn(pitch: 7 * near)
        f.pose.spine = f.pose.spine * .turn(pitch: 7 * near)
        f.pose.head = .turn(pitch: -6 * near + 4 * shrug, yaw: 30 * sin((t - 0.4) * 2.4) * peer, roll: 14 * shrug)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(-0.12, 0.66, 0.38, elbow: V3(1, 0, 0), wrist: .turn(pitch: -30)), peer)
            .mixed(ArmTarget(-0.06, 0.24, 0.74 + 0.14 * rap, elbow: V3(0.8, -0.9, 0)), tap)
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.52, -0.30, 0.42, elbow: V3(0.6, -0.9, -0.4), wrist: .turn(roll: 60)), shrug)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.52, -0.30, 0.42, elbow: V3(0.6, -0.9, -0.4), wrist: .turn(roll: -60)), shrug)
        f.pose.hipsPosition.y += 0.012 * shrug
        if shrug > 0.4 { f.expression = .happy }
        return f
    }

    /// Sits on the edge of whatever they are standing on, legs swinging over the side.
    static func dangle(_ t: Float, _ length: Float) -> Frame {
        var f = Frame(pose: standing(t))
        let down = span(t, 0.2, length - 1.2, ease: 0.9), look = span(t, 2.5, length - 3)
        f.drop = (seat.y - 0.06) * down
        var p = Pose()
        p.hipsPosition = V3(0, seat.y, -0.02)
        p.hips = .turn(pitch: -4)
        p.spine = .turn(pitch: 5)
        p.chest = .turn(pitch: 1.5 * sin(t * 1.9), roll: 2 * sin(t * 1.1))
        p.head = .turn(pitch: 4 + 5 * sin(t * 0.7) * look, yaw: 26 * sin(t * 0.9) * look, roll: 5 * sin(t * 1.1))
        let a = sin(t * 3.2), b = sin(t * 3.2 + 2.2)
        p.footL = foot(0.10, 0.05 + 0.03 * a, 0.26 + 0.10 * a, yaw: 8, pitch: 14 - 16 * a)
        p.footR = foot(-0.10, 0.05 + 0.03 * b, 0.26 + 0.10 * b, yaw: -8, pitch: 14 - 16 * b)
        p.armL = ArmTarget(0.32, -0.84, 0.02, elbow: V3(0.6, 0, -1))
        p.armR = p.armL
        f.pose = f.pose.mixed(p, down)
        f.pose.spine = f.pose.spine * .turn(pitch: 70 * down * (1 - down))
        if look > 0.5 { f.expression = .happy }
        return f
    }
}

// MARK: Two together

extension Pastime {
    /// What two neighbours can get up to. `gap` is how far each stands from the middle, in metres.
    enum Meeting: CaseIterable, Sendable {
        case fight, chat, scare, kiss, whirl

        var gap: Double {
            switch self {
            case .fight: 0.46
            case .chat: 0.36
            case .scare: 0.70
            case .kiss: 0.72
            case .whirl: Double(Pastime.whirlRadius)
            }
        }
        /// The parts of the one on the left and the one on the right. `leftLeads` decides who wins, sneaks up or goes first.
        func parts(leftLeads: Bool) -> (Pastime, Pastime) {
            switch self {
            case .fight: (.fight(side: 0, wins: leftLeads), .fight(side: 1, wins: !leftLeads))
            case .chat: (.chat(side: 0, starts: leftLeads), .chat(side: 1, starts: !leftLeads))
            case .scare: (.scare(side: 0, sneaks: leftLeads), .scare(side: 1, sneaks: !leftLeads))
            case .kiss: (.kiss(side: 0, starts: leftLeads), .kiss(side: 1, starts: !leftLeads))
            case .whirl: (.whirl(side: 0), .whirl(side: 1))
            }
        }
    }

    /// 0 on the left, 1 on the right, nil when nobody else is involved.
    var side: Int? {
        switch self {
        case let .fight(side, _), let .chat(side, _), let .scare(side, _), let .kiss(side, _), let .whirl(side): side
        default: nil
        }
    }

    /// Which way they turn for it; nil leaves them as they stand.
    func facing(_ t: Float) -> Float? {
        switch self {
        case .highFive, .wave, .bow, .knock, .nap, .meditate, .dangle: return 0        // to the viewer
        case .pushUps: return 74
        // Whoever is about to be scared looks the other way.
        case let .scare(side, sneaks) where !sneaks && t < Self.boo + 0.35: return side == 0 ? -72 : 72
        case let .whirl(side): return side == 0 ? 90 : -90        // straight at each other
        case let .fight(side, _): return side == 0 ? Self.squareUp : -Self.squareUp
        default: return side.map { $0 == 0 ? 72 : -72 }
        }
    }

    /// Metres they have come towards the other one.
    func approach(_ t: Float) -> Float {
        switch self {
        case let .fight(_, wins): -Self.thrown(t, wins: wins)
        case .scare(_, true): 0.72 * Self.sneaking(t) - 0.12 * smooth((t - 3.6) / 0.5)
        case .scare(_, false): -0.30 * smooth((t - Self.boo - 0.04) / 0.42)
        default: 0
        }
    }

    /// First one talks, then the other; a joke, and a high five.
    static func chat(_ t: Float, _ starts: Bool) -> Frame {
        var f = Frame(pose: standing(t + (starts ? 0 : 2)))
        let mine = starts ? span(t, 0.4, 3.6) : span(t, 3.8, 7.0), theirs = starts ? span(t, 3.8, 7.0) : span(t, 0.4, 3.6)
        let laugh = span(t, 6.9, 8.3, ease: 0.4), shake = sin(t * 18) * laugh
        let one = sin(t * 5.1), two = sin(t * 3.7 + 1)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.26 + 0.14 * one, -0.22 + 0.16 * two, 0.56, elbow: V3(0.8, -0.8, -0.3), wrist: .turn(roll: -30 - 25 * one)), mine)
            .mixed(ArmTarget(0.02, -0.50, 0.34, elbow: V3(1, -0.2, -0.2)), max(theirs, laugh))
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.30 - 0.12 * two, -0.34 + 0.12 * one, 0.50, elbow: V3(0.8, -0.8, -0.3), wrist: .turn(roll: 30 + 25 * two)), mine * (0.5 + 0.5 * smooth(two + 0.5)))
            .mixed(ArmTarget(-0.10, -0.44, 0.36, elbow: V3(1, -0.2, -0.2)), laugh)
        // The listener nods along.
        f.pose.head = .turn(pitch: 4 * one * mine + 7 * max(0, sin(t * 6.2)) * theirs - 12 * laugh, yaw: 5 * two * mine, roll: 6 * theirs)
        f.pose.chest = .turn(pitch: 1.8 * shake, yaw: 5 * one * mine)
        f.pose.spine = f.pose.spine * .turn(pitch: 3 * mine - 7 * laugh)
        f.pose.hipsPosition.y += 0.004 * shake
        // Palms meet between the two, 36 centimetres from each.
        let ready = span(t, 8.3, 9.5, ease: 0.4), slap = smooth((t - 8.92) / 0.14) - smooth((t - 9.1) / 0.3)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.10, 0.76, 0.24, elbow: V3(1, -0.4, 0)), ready).mixed(ArmTarget(-0.34, 0.46, 0.84, elbow: V3(1, -0.3, 0)), slap)
        f.pose.chest = f.pose.chest * .turn(yaw: 14 * slap - 8 * ready)
        if laugh > 0.4 || ready > 0.4 || mine > 0.8 { f.expression = .happy }
        return f
    }

    /// When the shout comes.
    static let boo: Float = 3.1
    /// 0…1, how far the tiptoeing has got.
    static func sneaking(_ t: Float) -> Float { smooth((t - 0.5) / 2.3) }

    /// One tiptoes up behind the other, who jumps out of their skin and then has a word to say about it.
    static func scare(_ t: Float, _ sneaks: Bool) -> Frame {
        var f = Frame(pose: standing(t + (sneaks ? 0 : 3)))
        if sneaks {
            let creep = span(t, 0.3, 2.75, ease: 0.35), shout = span(t, boo - 0.08, boo + 0.75, ease: 0.22), laugh = span(t, boo + 0.9, 7.2, ease: 0.45)
            var p = walking(0.72 * sneaking(t) / stride * 1.9, amount: 0.52)
            p.hipsPosition.y -= 0.05
            p.spine = .turn(pitch: 17)
            p.head = .turn(pitch: -12)
            let paw = 0.03 * sin(t * 7)
            p.armL = ArmTarget(0.12, -0.02 + paw, 0.50, elbow: V3(0.9, -0.7, -0.3), wrist: .turn(pitch: 46))
            p.armR = ArmTarget(0.12, -0.02 - paw, 0.50, elbow: V3(0.9, -0.7, -0.3), wrist: .turn(pitch: 46))
            f.pose = f.pose.mixed(p, creep)
            f.pose.armL = f.pose.armL.mixed(ArmTarget(0.56, 0.60, 0.46, elbow: V3(1, -0.2, 0)), shout)
            f.pose.armR = f.pose.armR.mixed(ArmTarget(0.56, 0.60, 0.46, elbow: V3(1, -0.2, 0)), shout)
            f.pose.hipsPosition += V3(0, 0.02, 0.05) * shout
            f.pose.head = f.pose.head * .turn(pitch: -8 * shout)
            // Doubled up, slapping a knee.
            let shake = sin(t * 20) * laugh, slap = max(0, sin(t * 9)) * laugh
            f.pose.hipsPosition += V3(0, -0.05 + 0.006 * shake, -0.06) * laugh
            f.pose.hips = f.pose.hips * .turn(pitch: 14 * laugh)
            f.pose.spine = f.pose.spine * .turn(pitch: 16 * laugh + 2 * shake)
            f.pose.head = f.pose.head * .turn(pitch: -14 * laugh, roll: 5 * sin(t * 4) * laugh)
            f.pose.armL = f.pose.armL.mixed(ArmTarget(-0.16, -0.46, 0.34, elbow: V3(1, -0.2, -0.2)), laugh)
            f.pose.armR = f.pose.armR.mixed(ArmTarget(0.04, -0.62 + 0.18 * slap, 0.44, elbow: V3(1, 0, -0.2)), laugh)
            if t > 1 { f.expression = .happy }
            return f
        }
        // Humming away, and none the wiser.
        let calm = 1 - smooth((t - boo) / 0.08), since = t - boo - 0.05
        f.pose.head = .turn(pitch: -4 * calm, yaw: 14 * sin(t * 1.3) * calm, roll: 7 * sin(t * 2.6) * calm)
        f.pose.hipsPosition.x += 0.02 * sin(t * 2.6) * calm
        let air: Float = 0.46, u = min(max(since / air, 0), 1), leap = 4 * u * (1 - u) * 0.24, fright = span(t, boo + 0.02, boo + 1.0, ease: 0.24)
        f.pose.hipsPosition.y += leap - 0.05 * span(since, air, air + 0.25, ease: 0.12)
        f.pose.footL = f.pose.footL.mixed(foot(0.17, 0.05, 0, yaw: 14, pitch: 20), 4 * u * (1 - u))
        f.pose.footR = f.pose.footR.mixed(foot(-0.17, 0.05, 0, yaw: -14, pitch: 20), 4 * u * (1 - u))
        f.pose.footL.position.y += leap
        f.pose.footR.position.y += leap
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.66, 0.62 + 0.06 * sin(t * 30), 0.20, elbow: V3(1, -0.2, 0)), fright)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.66, 0.62 - 0.06 * sin(t * 30), 0.20, elbow: V3(1, -0.2, 0)), fright)
        f.pose.spine = f.pose.spine * .turn(pitch: -10 * fright)
        // A hand on the heart, then a finger wagged.
        let pant = span(t, boo + 1.1, boo + 2.6, ease: 0.4), scold = span(t, boo + 2.7, 8.2, ease: 0.4)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(-0.34, -0.22, 0.34, elbow: V3(1, -0.4, 0)), pant).mixed(ArmTarget(0.10 + 0.08 * sin(t * 12), 0.18, 0.62, elbow: V3(0.8, -0.9, 0)), scold)
        f.pose.armL = f.pose.armL.mixed(.onHip, max(pant * 0.5, scold))
        f.pose.chest = .turn(pitch: 5 * sin(t * 9) * pant)
        f.pose.head = f.pose.head * .turn(pitch: 6 * pant + 3 * scold, yaw: 7 * sin(t * 6) * scold)
        f.expression = fright > 0.3 || pant > 0.5 ? .scared : t < boo ? .happy : .neutral
        return f
    }

    /// When a kiss leaves the hand, and when it gets there.
    static let kisses: [(from: Float, to: Float)] = [(1.5, 2.9), (4.9, 6.3)]

    /// Each blows the other a kiss; whoever gets one catches it and holds it to the heart.
    static func kiss(_ t: Float, _ starts: Bool) -> Frame {
        var f = Frame(pose: standing(t + (starts ? 0 : 1.4)), expression: .happy)
        let mine = kisses[starts ? 0 : 1], theirs = kisses[starts ? 1 : 0]
        let gather = span(t, mine.from - 1.0, mine.from - 0.12, ease: 0.4), blow = span(t, mine.from - 0.05, mine.from + 0.75, ease: 0.3)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(-0.31, 0.26, 0.44, elbow: V3(0.9, -0.7, 0)), gather).mixed(ArmTarget(0.04, 0.12, 0.88, elbow: V3(0.8, -0.8, 0), wrist: .turn(pitch: -40)), blow)
        f.pose.head = .turn(pitch: -4 * blow, roll: -6 * gather)
        f.pose.spine = f.pose.spine * .turn(pitch: 7 * blow)
        f.pose.hipsPosition.z += 0.03 * blow
        // Reaches out as it arrives, and folds both hands over it.
        let reach = span(t, theirs.to - 0.6, theirs.to + 0.05, ease: 0.35), hold = span(t, theirs.to + 0.05, theirs.to + 1.5, ease: 0.4)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(-0.18, 0.02, 0.72, elbow: V3(0.9, -0.7, 0)), reach).mixed(ArmTarget(-0.36, -0.24, 0.32, elbow: V3(1, -0.4, 0)), hold)
        f.pose.armL = f.pose.armL.mixed(ArmTarget(-0.36, -0.30, 0.34, elbow: V3(1, -0.4, 0)), hold)
        // Bashful.
        f.pose.head = f.pose.head * .turn(pitch: 8 * hold, yaw: 8 * hold, roll: (9 + 4 * sin(t * 4)) * hold)
        f.pose.hipsPosition.x += 0.03 * sin(t * 4) * hold
        f.pose.hips = f.pose.hips * .turn(yaw: 10 * sin(t * 4) * hold)
        f.pose.footL.position.y += 0.05 * hold
        f.pose.footL.rotation = f.pose.footL.rotation * .turn(pitch: 30 * hold)
        // The heart is drawn by its sender for the first half of the way and by its receiver for the second.
        let middle: Float = 0.757
        for (way, isMine) in [(mine, true), (theirs, false)] {
            let u = (t - way.from) / (way.to - way.from), bob = 0.05 * sin(u * 9)
            if isMine, u >= 0, u < 0.5 {
                f.prop = Prop(kind: .heart, amount: smooth(u / 0.18), at: V3(0, 1.34 + 0.06 * u * 2 + bob, 0.42 + (middle - 0.42) * u * 2))
            } else if !isMine, u >= 0.5, u < 1.12 {
                let v = min(1, (u - 0.5) * 2)
                f.prop = Prop(kind: .heart, amount: 1 - smooth((u - 0.94) / 0.18), at: V3(0, 1.40 - 0.20 * v + bob * (1 - v), middle + (0.32 - middle) * v))
            }
        }
        return f
    }

    /// How far each is from the point they turn around, in metres.
    static let whirlRadius: Float = 0.38
    private static let whirling: (from: Float, to: Float, turns: Float) = (0.8, 6.8, 3)

    /// How far round they have got, in degrees.
    static func whirled(_ t: Float) -> Float { 360 * whirling.turns * smooth((t - whirling.from) / (whirling.to - whirling.from)) }

    /// Moves somebody who faces `radius` metres ahead round that point, without turning the pose itself.
    static func orbit(_ p: inout Pose, _ degrees: Float, radius: Float) {
        let centre = V3(0, 0, radius)
        p.translate(Quat.turn(yaw: -degrees).act(centre) - centre)
    }

    /// Takes the other by both hands, leans back, and round they go until both are dizzy.
    static func whirl(_ t: Float, _ side: Int) -> Frame {
        var f = Frame(pose: standing(t + (side == 0 ? 0 : 1.4)), expression: .happy)
        let hold = span(t, 0.1, whirling.to - 0.1, ease: 0.5), round = whirled(t)
        let speed = min(1, abs(whirled(t + 0.05) - whirled(t - 0.05)) / 0.1 / 270)
        var p = Pose()
        p.hipsPosition = V3(0, 0.79 + 0.010 * cos(round * .pi / 180 * 15), 0.01)
        p.hips = .turn(pitch: -9 * speed)
        p.spine = .turn(pitch: -1)
        p.head = .turn(pitch: -7 * speed, roll: 6 * speed)
        p.armL = ArmTarget(-0.02, -0.12 - 0.06 * speed, 0.86 + 0.08 * speed, elbow: V3(0.6, -1, 0))
        p.armR = p.armL
        // Quick sidesteps, each foot planted while the body passes over it.
        func step(_ offset: Float, _ x: Float, _ z: Float) -> FootTarget {
            var u = round / 48 + offset
            u -= u.rounded(.down)
            let half = 0.3 * whirlRadius * 48 * .pi / 180 * smooth(speed * 4)
            if u < 0.6 { return foot(x + half * (2 * u / 0.6 - 1), 0, z, yaw: x > 0 ? 8 : -8) }
            let v = (u - 0.6) / 0.4
            return foot(x + half * (1 - 2 * smooth(v)), 0.06 * sin(.pi * v) * smooth(speed * 4), z, yaw: x > 0 ? 8 : -8)
        }
        p.footL = step(0, 0.10, 0.09)
        p.footR = step(0.5, -0.10, 0.02)
        f.pose = f.pose.mixed(p, hold)
        // Lets go, and the room keeps turning.
        let dizzy = span(t, whirling.to - 0.1, 9.0, ease: 0.45), reel = sin(t * 4.6 + Float(side))
        f.pose.hipsPosition += V3(0.050 * reel, -0.03, 0) * dizzy
        f.pose.spine = f.pose.spine * .turn(pitch: 6 * dizzy, roll: -8 * reel * dizzy)
        f.pose.head = f.pose.head * .turn(pitch: 8 * cos(t * 4.6) * dizzy, roll: 13 * reel * dizzy)
        f.pose.armL = f.pose.armL.mixed(ArmTarget(0.72, -0.30 + 0.24 * reel, 0.20, elbow: V3(1, -0.4, -0.3)), dizzy)
        f.pose.armR = f.pose.armR.mixed(ArmTarget(0.72, -0.30 - 0.24 * reel, 0.20, elbow: V3(1, -0.4, -0.3)), dizzy)
        f.pose.footL.position.x += 0.04 * dizzy
        f.pose.footR.position.x -= 0.04 * dizzy
        if dizzy > 0.5 { f.expression = .dizzy }
        orbit(&f.pose, round, radius: whirlRadius)
        f.pose.spin = round
        return f
    }
}
