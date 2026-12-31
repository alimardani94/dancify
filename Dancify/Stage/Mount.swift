import simd

/// A place on somebody's body where another dancer can land and stay. Screen points, +Y up.
struct Mount: Equatable, Sendable {
    /// To sit on somebody who is lying down, or to stand on somebody's shoulders.
    enum Kind: Sendable { case back, shoulders }
    var id: String
    var kind: Kind
    /// On a back from the hips to the neck; on the shoulders both are the spot between them.
    var from: SIMD2<Double>
    var to: SIMD2<Double>
    /// The floor under the one who is carrying.
    var floor: Double
    /// Points in a metre at their size.
    var metre: Double
    /// Degrees the shoulders are turned, how far apart they are from the middle, and how much higher the left one is. In metres.
    var yaw: Float = 0
    var reach: Float = 0
    var tilt: Float = 0

    /// `along` is 0 at the hips and 1 at the neck.
    func point(_ along: Double) -> SIMD2<Double> { from + (to - from) * along }
    func nearest(_ x: Double) -> Double { abs(to.x - from.x) < 1 ? 0.5 : min(max((x - from.x) / (to.x - from.x), 0), 1) }
}

/// Being on top of somebody.
struct Ride: Sendable {
    var mount: Mount
    var along: Double
    /// Left over from the landing: how far they still are from the exact spot.
    var slip: SIMD2<Double>
    /// Turned with the shoulders below, without ever jumping from 180° to -180°.
    var yaw: Float
    var time: Float = 0
    /// How hard they came down, 0…1.
    var force: Float
    /// Sways behind when the one below moves, in metres.
    var lean: Float = 0
    private var leanSpeed: Float = 0
    private var last: Double

    /// Hip joints above what they sit on, in the reference body.
    static let seat: Float = 0.08

    init(_ mount: Mount, along: Double, slip: SIMD2<Double>, facing: Float, force: Float) {
        self.mount = mount
        self.along = along
        self.slip = slip
        self.force = force
        yaw = facing + remainder(mount.yaw - facing, 360)
        last = mount.point(along).x
    }

    mutating func follow(_ now: Mount, _ dt: Float) {
        mount = now
        time += dt
        slip *= exp(-13 * Double(dt))
        yaw += remainder(now.yaw - yaw, 360)
        let x = now.point(along).x, speed = Float((x - last) / now.metre) / max(dt, 1e-3)
        last = x
        let goal = min(max(-speed * 0.10, -0.12), 0.12)
        leanSpeed += ((goal - lean) * 120 - leanSpeed * 15) * dt
        lean += leanSpeed * dt
    }

    /// Bends the legs to fit whoever is below. What the arms, chest and head do is kept; `busy` 0…1 is how much they have to do.
    func apply(to p: inout Pose, size: Float, life: Float, busy: Float) {
        let dip = force * (time < 0.10 ? smooth(time / 0.10) : 1 - smooth((time - 0.10) / 0.45))
        // Moves on the floor make no sense up here; those have the hips low.
        let upright = smooth((p.hipsPosition.y - 0.50) / 0.18), bounce = min(max(p.hipsPosition.y - 0.82, -0.10), 0.02) * busy * upright
        p.palms = 0
        p.pole = Pole()
        p.hips = .identity
        p.spine = simd_slerp(.identity, p.spine, upright)
        p.chest = simd_slerp(.identity, p.chest, upright)
        let sway = sin(life * 1.7), rest = 1 - busy * upright
        switch mount.kind {
        case .back:
            let high = Float((mount.point(along).y - mount.floor) / mount.metre) * Float(mount.metre) / size, hips = max(0.10, high + Self.seat)
            p.hipsPosition = V3(0, hips, 0)
            p.hips = .turn(pitch: -4)
            p.spine = p.spine * .turn(pitch: 5 + 16 * dip, roll: 60 * lean)
            // Feet on the floor in front if it is near enough, or else hanging over the side.
            for (side, foot) in [(Float(1), \Pose.footL), (-1, \Pose.footR)] {
                let down = min(hips - 0.04 - Skeleton.ankleHeight, 0.62), out = max(0.24, max(0, 0.66 * 0.66 - down * down).squareRoot())
                let swing = hips - 0.04 - Skeleton.ankleHeight > 0.62 ? sin(life * 3.2 + side) : 0
                p[keyPath: foot] = FootTarget(position: V3(side * 0.13, hips - 0.04 - down + 0.12 * dip, min(out, 0.56) + 0.08 * swing), rotation: .turn(pitch: -12 * dip + 8 * swing, yaw: side * 10))
            }
            let hands = ArmTarget(0.34, -0.80, 0.04, elbow: V3(0.6, 0, -1))
            p.armL = p.armL.mixed(hands, rest).mixed(ArmTarget(0.85, 0.25, 0.10), dip)
            p.armR = p.armR.mixed(hands, rest).mixed(ArmTarget(0.85, 0.25, 0.10), dip)
        case .shoulders:
            let wide = min(max(mount.reach * Float(mount.metre) / size, 0.10), 0.26), tilt = min(max(mount.tilt * Float(mount.metre) / size, -0.14), 0.14)
            p.hipsPosition = V3(lean + 0.012 * sway, 0.79 + bounce - 0.24 * dip, -0.04 * dip)
            p.hips = .turn(pitch: 14 * dip, roll: 2 * sway)
            p.spine = p.spine * .turn(pitch: 12 * dip, roll: -2 * sway + 90 * lean)
            p.footL = FootTarget(position: V3(wide, Skeleton.ankleHeight + tilt / 2, 0), rotation: .turn(yaw: 14))
            p.footR = FootTarget(position: V3(-wide, Skeleton.ankleHeight - tilt / 2, 0), rotation: .turn(yaw: -14))
            // Arms out, to keep the balance.
            let wobble = 0.10 * sin(life * 2.3) + 1.6 * lean
            p.armL = p.armL.mixed(ArmTarget(0.90, 0.08 + wobble, 0.10, elbow: V3(0.2, -1, -0.3)), max(rest, dip))
            p.armR = p.armR.mixed(ArmTarget(0.90, 0.08 - wobble, 0.10, elbow: V3(0.2, -1, -0.3)), max(rest, dip))
        }
    }
}

extension Pastime {
    /// Can be done sitting or standing on somebody else.
    var isForRiders: Bool {
        switch self {
        case .coffee, .juggle, .stretch, .yawn, .invite, .wave, .highFive, .knock, .perform: true
        default: false
        }
    }

    /// Somebody can sit on them meanwhile.
    var isLying: Bool { self == .pushUps || self == .nap }

    /// Goes back a few seconds when the middle part is nearly over, without anybody noticing: nobody gets up with somebody on their back.
    func held(_ t: Float) -> Float {
        switch self {
        // Two push-ups, before the ones that are a struggle.
        case .pushUps: t >= 1.7 + 4 * 1.35 && t < 1.7 + 4 * 1.35 + 0.2 ? t - 2 * 1.35 : t
        // One breath.
        case .nap: t >= length - 3.7 && t < length - 3.4 ? t - 2 * .pi / 1.5 : t
        default: t
        }
    }
}
