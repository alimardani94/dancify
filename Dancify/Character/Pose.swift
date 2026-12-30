import simd

/// Where a hand reaches, relative to its shoulder and in units of arm length.
/// `x` is always "away from the body", so left and right arms are authored identically.
struct ArmTarget: Sendable {
    static let relaxedElbow = V3(0.35, -0.6, -0.7)

    var hand: V3
    var elbow: V3
    var wrist: Quat
    /// A closed hand during a strike or guard. Grip and floor contact are handled separately.
    var fist: Float = 0

    init(_ out: Float, _ up: Float, _ front: Float, elbow: V3 = relaxedElbow, wrist: Quat = .identity) {
        hand = V3(out, up, front)
        self.elbow = elbow
        self.wrist = wrist
    }

    static let hanging = ArmTarget(0.20, -0.94, 0.08)
    static let onHip = ArmTarget(0.10, -0.62, 0.10, elbow: V3(1, 0, -0.5))
    /// Both arms at this target means the palms touch in front of the chest.
    static let clapped = ArmTarget(-0.24, -0.10, 0.66, elbow: V3(0.25, -1, -0.2))

    /// Hands swing round the shoulder instead of cutting straight past it.
    private static func arc(_ a: V3, _ b: V3, _ t: Float) -> V3 {
        let ra = length(a), rb = length(b)
        guard ra > 0.05, rb > 0.05 else { return mix(a, b, t: t) }
        let da = a / ra, db = b / rb
        // Going nearly the opposite way, pass in front and to the side of the body.
        let detour = smooth((-dot(da, db) - 0.1) / 0.7) * 4 * t * (1 - t)
        let d = mix(da, db, t: t) + V3(0.45, 0, 0.75) * detour
        let size = length(d)
        return size > 1e-3 ? d / size * (ra + (rb - ra) * t) : mix(a, b, t: t)
    }

    func mixed(_ o: ArmTarget, _ t: Float) -> ArmTarget {
        var r = self
        r.hand = Self.arc(hand, o.hand, t)
        r.elbow = mix(elbow, o.elbow, t: t)
        r.wrist = simd_slerp(wrist, o.wrist, t)
        r.fist += (o.fist - fist) * t
        return r
    }
}

struct FootTarget: Sendable {
    /// Ankle position; resting height is `Skeleton.ankleHeight`.
    var position: V3
    var rotation: Quat = .identity
    /// Pulls the knee this way, for when it isn't simply above the toes.
    var knee = V3.zero

    func mixed(_ o: FootTarget, _ t: Float) -> FootTarget {
        FootTarget(position: mix(position, o.position, t: t), rotation: simd_slerp(rotation, o.rotation, t), knee: mix(knee, o.knee, t: t))
    }
}

/// A pole to dance on, and how the hands hold it.
struct Pole: Sendable {
    struct Grip: Sendable {
        /// Metres above the floor, in the reference body.
        var height: Float = 1.3
        /// 1 keeps the hand on the pole, whatever the rest of the body does.
        var amount: Float = 0

        func mixed(_ o: Grip, _ t: Float) -> Grip {
            // A hand that isn't holding on has no height of its own.
            let a = amount * (1 - t), b = o.amount * t
            return Grip(height: a + b > 1e-4 ? (height * a + o.height * b) / (a + b) : height, amount: a + b)
        }
    }

    /// 0…1, how much of it is there.
    var amount: Float = 0
    /// Where it stands on the floor. Turning on the spot doesn't move it.
    var at = V3.zero
    /// Degrees the dancer faces by themself, which does take it along.
    var facing: Float = 0
    var left = Grip()
    var right = Grip()

    /// The spot on the floor in front of the viewer.
    var spot: V3 { Quat.turn(yaw: facing).act(at) }

    func mixed(_ o: Pole, _ t: Float) -> Pole {
        // It stays where it is while it comes and goes.
        let a = amount * (1 - t), b = o.amount * t, share = a + b > 1e-4 ? b / (a + b) : 0
        return Pole(amount: a + b, at: mix(at, o.at, t: share), facing: facing + remainder(o.facing - facing, 360) * share, left: left.mixed(o.left, t), right: right.mixed(o.right, t))
    }
}

/// A full-body pose. Hands and feet are goals solved with IK, so feet stay planted
/// and any two poses can be cross-faded.
struct Pose: Sendable {
    var hipsPosition = V3(0, 0.815, 0)
    var hips = Quat.identity
    var spine = Quat.identity
    var chest = Quat.identity
    var neck = Quat.identity
    var head = Quat.identity
    var armL = ArmTarget.hanging
    var armR = ArmTarget.hanging
    var footL = FootTarget(position: V3(0.11, Skeleton.ankleHeight, 0), rotation: .turn(yaw: 12))
    var footR = FootTarget(position: V3(-0.11, Skeleton.ankleHeight, 0), rotation: .turn(yaw: -12))

    /// Degrees the whole figure is turned on the spot. Kept apart from the rest so that poses
    /// can be mixed halfway through a turn without the legs passing through each other.
    var spin: Float = 0
    /// 1 puts the hands flat on the floor, however long the arms are.
    var palms: Float = 0
    var pole = Pole()

    static let standing = Pose()

    /// The pose characters are modelled in: straight limbs held clear of the body.
    static let bind: Pose = {
        var p = Pose()
        p.hipsPosition = V3(0, 0.84, 0)
        p.armL = ArmTarget(0.86, -0.5, 0)
        p.armR = p.armL
        p.footL = FootTarget(position: V3(0.15, Skeleton.ankleHeight, 0))
        p.footR = FootTarget(position: V3(-0.15, Skeleton.ankleHeight, 0))
        return p
    }()

    func mixed(_ o: Pose, _ t: Float) -> Pose {
        if t <= 0 { return self }
        if t >= 1 { return o }
        var r = Pose()
        r.hipsPosition = mix(hipsPosition, o.hipsPosition, t: t)
        r.hips = simd_slerp(hips, o.hips, t)
        r.spine = simd_slerp(spine, o.spine, t)
        r.chest = simd_slerp(chest, o.chest, t)
        r.neck = simd_slerp(neck, o.neck, t)
        r.head = simd_slerp(head, o.head, t)
        r.armL = armL.mixed(o.armL, t)
        r.armR = armR.mixed(o.armR, t)
        r.footL = footL.mixed(o.footL, t)
        r.footR = footR.mixed(o.footR, t)
        r.spin = spin + remainder(o.spin - spin, 360) * t
        r.palms = palms + (o.palms - palms) * t
        if pole.amount > 0 || o.pole.amount > 0 { r.pole = pole.mixed(o.pole, t) }
        return r
    }

    /// Rotates the entire figure, feet included, around a point.
    mutating func rotateWhole(_ q: Quat, about pivot: V3) {
        applySpin()
        hipsPosition = pivot + q.act(hipsPosition - pivot)
        hips = (q * hips).normalized
        footL.position = pivot + q.act(footL.position - pivot)
        footR.position = pivot + q.act(footR.position - pivot)
        footL.rotation = (q * footL.rotation).normalized
        footR.rotation = (q * footR.rotation).normalized
        footL.knee = q.act(footL.knee)
        footR.knee = q.act(footR.knee)
    }

    mutating func applySpin() {
        guard spin != 0 else { return }
        let q = Quat.turn(yaw: spin)
        spin = 0
        rotateWhole(q, about: .zero)
    }

    mutating func translate(_ d: V3) {
        hipsPosition += d
        footL.position += d
        footR.position += d
    }

    /// The same pose seen in a mirror.
    var mirrored: Pose {
        func flip(_ q: Quat) -> Quat { Quat(ix: q.imag.x, iy: -q.imag.y, iz: -q.imag.z, r: q.real) }
        func flip(_ v: V3) -> V3 { V3(-v.x, v.y, v.z) }
        func flip(_ f: FootTarget) -> FootTarget { FootTarget(position: flip(f.position), rotation: flip(f.rotation), knee: flip(f.knee)) }
        func flip(_ a: ArmTarget) -> ArmTarget { var a = a; a.wrist = flip(a.wrist); return a }
        var r = self
        r.hipsPosition = flip(hipsPosition)
        r.hips = flip(hips); r.spine = flip(spine); r.chest = flip(chest); r.neck = flip(neck); r.head = flip(head)
        r.armL = flip(armR); r.armR = flip(armL)
        r.footL = flip(footR); r.footR = flip(footL)
        r.spin = -spin
        r.pole = Pole(amount: pole.amount, at: flip(pole.at), facing: -pole.facing, left: pole.right, right: pole.left)
        return r
    }
}

func smooth(_ t: Float) -> Float {
    let x = min(max(t, 0), 1)
    return x * x * (3 - 2 * x)
}
