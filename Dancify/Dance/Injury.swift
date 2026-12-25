import simd

/// Hands up and a step back, for when somebody runs into them. Laid over whatever the dancer is doing.
struct Defence: Sendable {
    /// +1 when the other one is on the right of the screen, -1 on the left.
    let side: Float
    /// Points to back away.
    let shove: Double
    private(set) var time: Float = 0
    static let length: Float = 2.2
    private static let retreat: Float = 0.38

    init(side: Float, shove: Double) {
        self.side = side
        self.shove = shove
    }

    var isOver: Bool { time >= Self.length }
    /// Squares up to whoever it was.
    var facing: Float { side * 72 }
    var expression: Expression { time < 0.55 ? .scared : .neutral }

    /// Returns how far to move, in points.
    mutating func advance(_ dt: Float) -> Double {
        let before = smooth(time / Self.retreat)
        time += dt
        return -Double(side) * shove * Double(smooth(time / Self.retreat) - before)
    }

    func apply(to p: inout Pose, facing: Float) {
        let t = time, k = smooth(t / 0.13) * (1 - smooth((t - 1.7) / 0.5))
        let flinch = 1 - smooth((t - 0.40) / 0.35), bounce = sin(t * 13)
        var g = Pose()
        g.spin = facing
        // Low, one foot back, chin down behind the fists.
        g.hipsPosition = V3(0, 0.755 - 0.03 * flinch + 0.012 * bounce * (1 - flinch), -0.03 - 0.05 * flinch)
        g.spine = .turn(pitch: 11 - 20 * flinch)
        g.chest = .turn(yaw: 18 * (1 - flinch))
        g.head = .turn(pitch: 4 + 10 * flinch, yaw: -15 + 32 * flinch)
        let step = t < Self.retreat ? sin(.pi * t / Self.retreat) : 0
        g.footL = Pastime.foot(0.11, 0, 0.14, yaw: 8)
        g.footR = Pastime.foot(-0.11, 0.07 * step, -0.17, yaw: -28, pitch: 10)
        let fists = (l: ArmTarget(-0.06, 0.20 + 0.03 * bounce, 0.56, elbow: V3(0.4, -1, 0)), r: ArmTarget(-0.08, 0.16 - 0.03 * bounce, 0.42, elbow: V3(0.4, -1, 0)))
        // At first both arms simply cover the face.
        g.armL = fists.l.mixed(ArmTarget(-0.22, 0.48, 0.52, elbow: V3(0.7, -1, 0.2)), flinch)
        g.armR = fists.r.mixed(ArmTarget(-0.22, 0.40, 0.44, elbow: V3(0.7, -1, 0.2)), flinch)
        p = p.mixed(g, k)
    }
}

/// What a hard throw leaves behind: a bandage, and favouring the sore spot until it is better. No blood.
struct Injury: Equatable, Sendable {
    enum Part: CaseIterable, Sendable { case head, arm, leg }
    let part: Part
    /// +1 for the dancer's own left, -1 for their right.
    let side: Float
    /// 0…1
    let severity: Float
    /// Seconds until it is better.
    private(set) var left: Float

    init(part: Part, side: Float, severity: Float) {
        self.part = part
        self.side = side
        self.severity = min(max(severity, 0), 1)
        left = 14 + 16 * self.severity
    }

    var isHealed: Bool { left <= 0 }
    /// 0…1, easing off at the end.
    var amount: Float { smooth(left / 1.5) }
    /// Still seeing stars.
    var isDazed: Bool { part == .head && left > 11 + 10 * severity }
    /// Of the usual walking speed.
    var pace: Float { part == .leg ? 0.55 : part == .head ? 0.8 : 1 }

    mutating func heal(_ dt: Float) { left -= dt }

    /// `stride` counts walking cycles; nil while standing. `nod` keeps time while everybody else dances.
    /// `headSize` brings the hand in to a smaller head.
    func apply(to p: inout Pose, share: Float, life: Float, stride: Float?, nod: Float, headSize: Float = 1) {
        let k = amount * share, isLeft = side > 0
        guard k > 0.001 else { return }
        let hurt = isLeft ? \Pose.armL : \Pose.armR, other = isLeft ? \Pose.armR : \Pose.armL
        p.head = p.head * .turn(pitch: 6 * nod * k)
        switch part {
        case .head:
            // Unsteady, a hand on the sore spot now and then.
            let sway = sin(life * 1.7), rub = smooth(sin(life * 0.9) * 3 + 1.4) * (stride == nil ? 1 : 0)
            p.hipsPosition.x += 0.030 * sway * k
            p.spine = p.spine * .turn(roll: -5 * sway * k)
            p.head = p.head * .turn(pitch: 8 * k, roll: (side * 9 + 5 * sin(life * 1.7 + 1)) * k)
            let less = max(0, 1 - headSize)
            p[keyPath: hurt] = p[keyPath: hurt].mixed(ArmTarget(0.12 - 0.9 * less, 0.58 - 0.6 * less + 0.025 * sin(life * 11), 0.22, elbow: V3(1, -0.2, 0.3)), rub * k)
        case .arm:
            // Held against the body by the other hand.
            p[keyPath: hurt] = p[keyPath: hurt].mixed(ArmTarget(-0.30, -0.44, 0.40, elbow: V3(0.8, -1, -0.1)), k)
            if stride == nil { p[keyPath: other] = p[keyPath: other].mixed(ArmTarget(-0.34, -0.52, 0.46, elbow: V3(0.9, -0.8, -0.1)), k) }
            p.chest = p.chest * .turn(pitch: 6 * k, roll: -side * 4 * k)
            p.head = p.head * .turn(pitch: 9 * k, yaw: side * 10 * k)
        case .leg:
            let foot = isLeft ? \Pose.footL : \Pose.footR
            if let stride {
                // Off that foot as soon as possible: the body dips and leans over it.
                let u = stride + (isLeft ? 0 : 0.5), on = max(0, sin(2 * .pi * (u - u.rounded(.down)) + 0.5))
                p.hipsPosition.y -= 0.055 * on * k
                p.spine = p.spine * .turn(pitch: 9 * on * k, roll: -side * 11 * on * k)
                p.head = p.head * .turn(pitch: -5 * on * k, roll: side * 6 * on * k)
                p[keyPath: hurt] = p[keyPath: hurt].mixed(ArmTarget(0.10, -0.86, 0.22), k)
            } else {
                // All the weight on the other one, only the toes down.
                p.hipsPosition += V3(-side * 0.055, -0.012, 0) * k
                p.hips = p.hips * .turn(roll: side * 4 * k)
                p.spine = p.spine * .turn(pitch: 6 * k, roll: -side * 3 * k)
                p.head = p.head * .turn(pitch: 8 * k)
                p[keyPath: foot].position += V3(side * 0.03, 0.055, 0.06) * k
                p[keyPath: foot].rotation = p[keyPath: foot].rotation * .turn(pitch: 32 * k)
                p[keyPath: hurt] = p[keyPath: hurt].mixed(ArmTarget(0.05, -0.80, 0.26, elbow: V3(1, 0, -0.5)), k)
            }
        }
    }
}
