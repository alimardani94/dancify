import simd

/// Breaking, popping, locking, krump, swing, folk and classical Indian dances.
extension Move {
    // MARK: More hip-hop

    /// Fists together, stirring a big pot, one way and then the other.
    static func cabbagePatch(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let w = .pi * b, way = tanh(5 * sin(.pi * b / 8)), c = cos(w), s = sin(w) * way
        p.hipsPosition = V3(-0.045 * s * e, 0.775 - 0.028 * hit(b), -0.03 * c)
        p.hips = .turn(pitch: 5 + 3 * c, yaw: 10 * s, roll: -4 * s)
        p.spine = .turn(pitch: 6 + 5 * c, roll: 4 * s)
        p.chest = .turn(pitch: 3 * c, yaw: 14 * s, roll: 5 * s)
        p.head = .turn(pitch: -9 + 6 * hit(b), yaw: 5 * s, roll: 4 * s)
        p.footL = foot(0.15, 0.022 * max(0, s), 0, yaw: 18, pitch: 14 * max(0, s))
        p.footR = foot(-0.15, 0.022 * max(0, -s), 0, yaw: -18, pitch: 14 * max(0, -s))
        // Both hands on the same circle, so what is out for one is in for the other.
        p.armL = ArmTarget(0.02 + 0.22 * s, -0.24, 0.60 + 0.16 * c, elbow: V3(1, -0.3, -0.1))
        p.armR = ArmTarget(0.02 - 0.22 * s, -0.24, 0.60 + 0.16 * c, elbow: V3(1, -0.3, -0.1))
        return p
    }

    /// Shoulders popping back and forth in double time over a lazy step.
    static func harlemShake(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b / 2), shake = tanh(1.6 * sin(4 * .pi * b)) / tanh(1.6), lean = sin(.pi * b / 4)
        p.hipsPosition = V3(0.060 * s, 0.778 - 0.022 * hit(b), 0)
        p.hips = .turn(yaw: 5 * s, roll: 4 * s)
        p.spine = .turn(pitch: 5, roll: -7 * lean)
        p.chest = .turn(pitch: 2, yaw: 13 * shake * e, roll: 6 * shake * e - 4 * lean)
        p.head = .turn(pitch: 4 * hit(b) - 5, yaw: -10 * shake * e, roll: -4 * shake * e + 6 * lean)
        p.footL = foot(0.14, 0.024 * max(0, -s), 0, yaw: 20, pitch: 15 * max(0, -s))
        p.footR = foot(-0.14, 0.024 * max(0, s), 0, yaw: -20, pitch: 15 * max(0, s))
        p.armL = ArmTarget(0.36, -0.64 + 0.05 * shake, 0.32, elbow: V3(1, -0.2, -0.4))
        p.armR = ArmTarget(0.36, -0.64 - 0.05 * shake, 0.32, elbow: V3(1, -0.2, -0.4))
        return p
    }

    // MARK: More Latin

    /// The back foot slides behind and home again, a candle held high.
    static func cumbia(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 8)
        let right = steps(t, [(1, 1), (3, -1)]), left = steps(t, [(5, 1), (7, -1)]), side = right.moved - left.moved
        let s = swing(b, snap: 0.9)
        p.hipsPosition = V3(0.040 * side + 0.022 * s, 0.790 - 0.014 * hit(b), -0.04 * (left.moved + right.moved))
        p.hips = .turn(yaw: 17 * side, roll: 7 * s * e)
        p.spine = .turn(pitch: 3, yaw: -8 * side, roll: -7 * s * e)
        p.chest = .turn(pitch: -3, yaw: -8 * side, roll: -2 * s)
        p.head = .turn(pitch: -3, yaw: 8 * side, roll: 4 * s)
        p.footL = foot(0.10 - 0.06 * left.moved, 0.030 * left.lift + 0.020 * left.moved, 0.02 - 0.20 * left.moved, yaw: 14, pitch: 24 * left.moved)
        p.footR = foot(-0.10 + 0.06 * right.moved, 0.030 * right.lift + 0.020 * right.moved, 0.02 - 0.20 * right.moved, yaw: -14, pitch: 24 * right.moved)
        p.armR = ArmTarget(0.34, 0.76 + 0.03 * s, 0.24, elbow: V3(1, -0.3, -0.2), wrist: .turn(roll: 14 * s))
        p.armL = ArmTarget(0.46, -0.50, 0.30 + 0.12 * s, elbow: V3(0.9, -0.2, -0.5))
        return p
    }

    /// Bounce on every half beat, feet tapping back, arms swinging across.
    static func samba(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 0.9), quick = cos(4 * .pi * b), l = smooth(-1.2 * s), r = smooth(1.2 * s)
        p.hipsPosition = V3(0.040 * s, 0.782 + 0.014 * quick * e, 0)
        p.hips = .turn(pitch: 5 + 4 * quick * e, yaw: 13 * s, roll: 8 * s * e)
        p.spine = .turn(pitch: -2 - 3 * quick * e, yaw: -8 * s, roll: -7 * s * e)
        p.chest = .turn(pitch: -3, yaw: -12 * s)
        p.head = .turn(pitch: -3, yaw: 8 * s, roll: 4 * s)
        p.footL = foot(0.09, 0.050 * l, 0.03 - 0.15 * l, yaw: 12, pitch: 38 * l)
        p.footR = foot(-0.09, 0.050 * r, 0.03 - 0.15 * r, yaw: -12, pitch: 38 * r)
        p.armL = ArmTarget(0.42 - 0.34 * s, -0.10 + 0.12 * abs(s), 0.52, elbow: V3(0.8, -0.7, -0.3))
        p.armR = ArmTarget(0.42 + 0.34 * s, -0.10 + 0.12 * abs(s), 0.52, elbow: V3(0.8, -0.7, -0.3))
        return p
    }

    // MARK: Breaking

    /// Down on hands and feet, the legs kicking through in turn while the body goes round.
    static func footwork(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b), l = 0.5 + 0.5 * s, r = 1 - l, pass = 1 - s * s
        p.hipsPosition = V3(0.03 * s, 0.355 + 0.035 * pass, -0.10)
        p.hips = .turn(pitch: -34, roll: 7 * s)
        p.spine = .turn(pitch: 12, yaw: 8 * s)
        p.chest = .turn(pitch: 8, yaw: 10 * s)
        p.head = .turn(pitch: 14, yaw: -10 * s)
        p.footL = foot(0.13, 0.05 * pass + 0.03 * l, 0.22 + 0.36 * smooth(l), yaw: 12, pitch: -24 * l)
        p.footR = foot(-0.13, 0.05 * pass + 0.03 * r, 0.22 + 0.36 * smooth(r), yaw: -12, pitch: -24 * r)
        // Leaning back on both hands.
        p.armL = ArmTarget(0.34, -0.74, -0.52, elbow: V3(0.6, 0, -1))
        p.armR = p.armL
        p.palms = 1
        p.spin = 360 * b / 8
        return p
    }

    private static func tucked() -> Pose {
        var p = Pose()
        p.hipsPosition = V3(0, 0.40, -0.16)
        p.hips = .turn(pitch: 44)
        p.spine = .turn(pitch: 22)
        p.head = .turn(pitch: -28)
        p.footL = foot(0.14, 0.025, -0.10, yaw: 16, pitch: 22)
        p.footR = foot(-0.14, 0.025, -0.10, yaw: -16, pitch: 22)
        p.armL = ArmTarget(0.12, -0.62, 0.64, elbow: V3(1, 0, -0.4))
        p.armR = p.armL
        p.palms = 1
        return p
    }

    /// Onto the back, knees in, three times round, and up again.
    static func backspin(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 8), crouch = tucked()
        var sit = Pose()
        sit.hipsPosition = V3(0, 0.17, -0.05)
        sit.hips = .turn(pitch: -24)
        sit.spine = .turn(pitch: 16)
        sit.footL = foot(0.13, 0.02, 0.36, yaw: 10)
        sit.footR = foot(-0.13, 0.02, 0.36, yaw: -10)
        sit.armL = ArmTarget(0.34, -0.72, -0.42, elbow: V3(0.6, 0, -1))
        sit.armR = sit.armL
        var ball = Pose()
        let wide = by(t, 5.4, 1.2)
        ball.hipsPosition = V3(0, 0.19, 0.10)
        ball.hips = .turn(pitch: -104)
        ball.spine = .turn(pitch: 14)
        ball.chest = .turn(pitch: 12)
        ball.head = .turn(pitch: 24)
        // Tucked in to go faster, opening up to slow down.
        ball.footL = FootTarget(position: V3(0.09 + 0.14 * wide, 0.42 + 0.10 * wide, 0.46 + 0.08 * wide), rotation: .turn(pitch: -60))
        ball.footR = FootTarget(position: V3(-0.09 - 0.14 * wide, 0.38 + 0.10 * wide, 0.52 + 0.08 * wide), rotation: .turn(pitch: -60))
        ball.armL = ArmTarget(-0.12, -0.30, 0.46, elbow: V3(1, -0.4, 0)).mixed(ArmTarget(0.72, -0.20, 0.10), wide)
        ball.armR = ball.armL
        var p = crouch.mixed(sit, by(t, 0.9, 0.9)).mixed(ball, by(t, 2.1, 1.25)).mixed(sit, by(t, 7.0, 0.9)).mixed(crouch, by(t, 7.95, 0.9))
        p.spin = 1080 * smooth((t - 1.2) / 5.7)
        return p
    }

    /// Tips forward until only the hands touch the floor, and holds it with the legs folded in the air.
    static func handFreeze(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 8), crouch = tucked()
        let split = by(t, 3.0, 0.8) - by(t, 5.0, 0.8), pulse = 0.012 * hit(b) * e
        var up = Pose()
        up.hipsPosition = V3(0, 0.60 - pulse, -0.22)
        up.hips = .turn(pitch: 104, roll: 4 * sin(.pi * b / 4))
        up.spine = .turn(pitch: -8)
        up.head = .turn(pitch: -48)
        up.footL = FootTarget(position: V3(0.16 + 0.10 * split, 0.74 + 0.10 * split, -0.62 - 0.12 * split), rotation: .turn(pitch: 128))
        up.footR = FootTarget(position: V3(-0.14 - 0.08 * split, 0.60 + 0.20 * split, -0.72 + 0.08 * split), rotation: .turn(pitch: 122))
        up.armL = ArmTarget(0.10, -0.10, 0.98, elbow: V3(1, -0.6, 0))
        up.armR = up.armL
        up.palms = 1
        let k = by(t, 2.0, 1.3) - by(t, 7.4, 1.3)
        var p = crouch.mixed(up, k)
        // The feet slide out behind before they leave the floor.
        func swept(_ a: V3, _ b: V3) -> V3 { a * (1 - k) * (1 - k) + V3(b.x, 0.12, -0.80) * 2 * k * (1 - k) + b * k * k }
        p.footL.position = swept(crouch.footL.position, up.footL.position)
        p.footR.position = swept(crouch.footR.position, up.footR.position)
        p.spin = 62
        return p
    }

    // MARK: Popping, locking and krump

    private static let popPoses: [Pose] = {
        func make(_ x: Float, _ yaw: Float, _ head: Float, _ l: ArmTarget, _ r: ArmTarget) -> Pose {
            var p = Pose()
            p.hipsPosition = V3(x, 0.785, 0)
            p.hips = .turn(yaw: yaw * 0.4)
            p.chest = .turn(yaw: yaw)
            p.head = .turn(yaw: head)
            p.footL = foot(0.15, 0, 0.02, yaw: 18)
            p.footR = foot(-0.15, 0, 0, yaw: -18)
            p.armL = l
            p.armR = r
            return p
        }
        let side = V3(1, 0, -0.1)
        let up = ArmTarget(0.52, 0.44, 0.24, elbow: side), down = ArmTarget(0.52, -0.46, 0.24, elbow: side), front = ArmTarget(0.04, -0.14, 0.64, elbow: V3(0.8, -0.6, -0.2)), wide = ArmTarget(0.88, 0.04, 0.20)
        return [make(0.03, -14, 14, up, down), make(0, 0, 0, front, front), make(-0.03, 14, -14, down, up), make(0, 0, 0, wide, wide),
                make(0.03, 18, -20, front, wide), make(0, 0, 0, down, down), make(-0.03, -18, 20, wide, front), make(0, 0, 0, up, up)]
    }()

    /// Glides from shape to shape; every muscle snaps tight on the beat.
    static func popHits(_ b: Float, _ e: Float) -> Pose {
        let i = Int(b.rounded(.down)), u = bar(b, 1), poses = popPoses
        var p = poses[i % 8].mixed(poses[(i + 1) % 8], smooth((u - 0.22) / 0.7))
        // The hit: a jolt that rings for a moment.
        let ring = exp(-u * 9) * cos(u * 34) * smooth(u / 0.04) + (u < 0.04 ? 0 : 0)
        p.chest = p.chest * .turn(pitch: -9 * ring * e)
        p.head = p.head * .turn(pitch: 6 * ring * e)
        p.hipsPosition.y -= 0.016 * ring * e
        p.armL.hand.y += 0.05 * ring * e
        p.armR.hand.y += 0.05 * ring * e
        return p
    }

    /// Point, point, roll the wrists, and lock.
    static func lock(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 8), s = swing(b, snap: 1.4)
        func base(_ x: Float, _ low: Float) -> Pose {
            var p = Pose()
            p.hipsPosition = V3(x, 0.800 - low - 0.02 * hit(b), -0.10 * low)
            p.footL = foot(0.16, 0, 0.02, yaw: 20)
            p.footR = foot(-0.16, 0, 0.02, yaw: -20)
            return p
        }
        var left = base(0.05, 0), right = base(-0.05, 0), roll = base(0, 0), locked = base(0, 0.11)
        left.chest = .turn(yaw: 18, roll: -5); left.head = .turn(pitch: -5, yaw: 22)
        left.armL = ArmTarget(0.78, 0.52, 0.30, elbow: V3(0.4, -0.8, -0.3)); left.armR = .onHip
        right.chest = .turn(yaw: -18, roll: 5); right.head = .turn(pitch: -5, yaw: -22)
        right.armR = left.armL; right.armL = .onHip
        let w = 2 * Float.pi * b
        roll.chest = .turn(pitch: -6)
        roll.head = .turn(pitch: -6, roll: 5 * s)
        roll.armL = ArmTarget(0.40 + 0.06 * cos(w), 0.70 + 0.06 * sin(w), 0.24, elbow: V3(1, -0.2, 0), wrist: .turn(pitch: 40 * sin(w), roll: 30 * cos(w)))
        roll.armR = ArmTarget(0.40 + 0.06 * cos(w), 0.70 + 0.06 * sin(w), 0.24, elbow: V3(1, -0.2, 0), wrist: .turn(pitch: 40 * sin(w), roll: -30 * cos(w)))
        // Bent forward, forearms hanging square.
        let settle = exp(-max(0, bar(t, 4) - 3) * 5) * sin(max(0, bar(t, 4) - 3) * 16)
        locked.spine = .turn(pitch: 16 + 5 * settle * e)
        locked.chest = .turn(pitch: 8)
        locked.head = .turn(pitch: -16)
        locked.armL = ArmTarget(0.42, -0.38 + 0.04 * settle, 0.44, elbow: V3(1, 0.4, -0.2))
        locked.armR = locked.armL
        let q = bar(t, 4)
        var p = locked.mixed(t < 4 ? left : right, by(q, 0.55, 0.5)).mixed(t < 4 ? right : left, by(q, 1.4, 0.5)).mixed(roll, by(q, 2.3, 0.6)).mixed(locked, by(q, 3.1, 0.36))
        p.hipsPosition.x += 0.02 * s * (1 - by(q, 3.1, 0.4))
        return p
    }

    /// Stomp, chest out, and the arms thrown wide: anger let out in rhythm.
    static func krump(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 2)
        var p = Pose()
        let left = steps(t, [(1, 0)], length: 0.55).lift, right = steps(t, [(2, 0)], length: 0.55).lift
        let side = swing(b, snap: 1.1), burst = pow(hit(b), 2), chest = burst - 0.5 * hit(b + 0.35)
        p.hipsPosition = V3(0.045 * side, 0.735 - 0.040 * burst * e, -0.02)
        p.hips = .turn(pitch: 8, yaw: 10 * side)
        p.spine = .turn(pitch: 15 - 13 * chest * e, yaw: 4 * side)
        p.chest = .turn(pitch: 6 - 18 * chest * e, yaw: 14 * side, roll: 4 * side)
        p.head = .turn(pitch: -8 - 10 * chest * e, yaw: -8 * side)
        p.footL = foot(0.19, 0.17 * left * e, 0.04 * left, yaw: 24, pitch: 12 * left)
        p.footR = foot(-0.19, 0.17 * right * e, 0.04 * right, yaw: -24, pitch: 12 * right)
        let up = 0.5 + 0.5 * side
        let thrown = ArmTarget(0.70, 0.46, 0.34, elbow: V3(0.8, -0.5, -0.4)), pulled = ArmTarget(0.16, -0.20, 0.42, elbow: V3(1, -0.4, -0.5))
        p.armL = pulled.mixed(thrown, smooth(up))
        p.armR = pulled.mixed(thrown, smooth(1 - up))
        return p
    }

    // MARK: Swing

    /// Rock step, triple step, kick and through: loose, low and always bouncing.
    static func lindy(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 8)
        func kick(_ at: Float) -> Float { bump(t, at, of: 8, width: 0.85) }
        let back = steps(t, [(1, 1), (2, -1)]), triple = steps(t, [(3, 0), (4, 0)], length: 0.4), other = steps(t, [(3.5, 0), (7.5, 0), (8, 0)], length: 0.4)
        let front = kick(5) * e, behind = kick(6.5) * e, s = swing(b, snap: 0.9)
        p.hipsPosition = V3(0.030 * s - 0.03 * front, 0.772 - 0.030 * hit(b) + 0.02 * front, -0.06 * back.moved)
        p.hips = .turn(pitch: 6 - 8 * front + 8 * behind, yaw: 10 * s)
        p.spine = .turn(pitch: 10 - 4 * front + 4 * behind, roll: -3 * s)
        p.chest = .turn(yaw: -14 * s)
        p.head = .turn(pitch: -9 + 6 * hit(b), yaw: 6 * s, roll: 4 * s)
        p.footL = foot(0.10, 0.030 * triple.lift + 0.24 * front + 0.17 * behind, 0.02 + 0.36 * front - 0.30 * behind, yaw: 12, pitch: -26 * front + 46 * behind)
        p.footR = foot(-0.10, 0.030 * (back.lift + other.lift), 0.02 - 0.20 * back.moved, yaw: -12, pitch: 22 * back.moved)
        let sw = front - behind
        p.armL = ArmTarget(0.42, -0.36 + 0.10 * behind, 0.34 - 0.40 * sw + 0.10 * s, elbow: V3(0.8, -0.5, -0.5))
        p.armR = ArmTarget(0.42, -0.36 + 0.14 * front, 0.34 + 0.34 * sw - 0.10 * s, elbow: V3(0.8, -0.5, -0.5))
        return p
    }

    /// Heels and toes twist past each other, hands held together in front.
    static func suzieQ(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b), over = 0.5 + 0.5 * s
        p.hipsPosition = V3(0.030 * s, 0.778 - 0.024 * hit(b), 0)
        p.hips = .turn(yaw: 20 * s * e, roll: 4 * s)
        p.spine = .turn(pitch: 8, yaw: -11 * s)
        p.chest = .turn(pitch: 2, yaw: -16 * s, roll: -4 * s)
        p.head = .turn(pitch: -7 + 4 * hit(b), yaw: 8 * s, roll: 5 * s)
        p.footL = foot(0.10 - 0.10 * over, 0.030 * (1 - s * s) + 0.012, 0.03 + 0.12 * over, yaw: 30 * s, pitch: -10 * over)
        p.footR = foot(-0.10, 0.012, -0.03, yaw: 26 * s, pitch: 9)
        p.armL = ArmTarget(-0.18 - 0.20 * s, -0.18, 0.58, elbow: V3(1, -0.1, 0))
        p.armR = ArmTarget(-0.18 + 0.20 * s, -0.18, 0.58, elbow: V3(1, -0.1, 0))
        return alternating(b, every: 8, p)
    }

    /// Low walk with the knees rolling together from side to side, fingers pointing at the floor.
    static func shortyGeorge(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 0.9), l = max(0, -s), r = max(0, s)
        p.hipsPosition = V3(0.070 * s * e, 0.690 - 0.020 * hit(b), -0.09)
        p.hips = .turn(pitch: 14, yaw: 14 * s, roll: 8 * s)
        p.spine = .turn(pitch: 6, yaw: -7 * s, roll: -8 * s)
        p.chest = .turn(pitch: 2, yaw: -7 * s, roll: -4 * s)
        p.head = .turn(pitch: -14, yaw: 5 * s, roll: 7 * s)
        p.footL = foot(0.075, 0.034 * l, 0.05 + 0.05 * l, yaw: -6 - 12 * s, pitch: 26 * l)
        p.footR = foot(-0.075, 0.034 * r, 0.05 + 0.05 * r, yaw: 6 - 12 * s, pitch: 26 * r)
        p.armL = ArmTarget(0.44, -0.74 + 0.10 * s, 0.22, elbow: V3(1, 0, -0.4))
        p.armR = ArmTarget(0.44, -0.74 - 0.10 * s, 0.22, elbow: V3(1, 0, -0.4))
        return p
    }

    // MARK: Folk

    /// The Ukrainian and Russian squat: arms folded, one heel out after the other.
    static func hopak(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b), l = smooth(1.3 * s), r = smooth(-1.3 * s), pass = 1 - s * s
        p.hipsPosition = V3(-0.02 * s, 0.47 + 0.12 * pass * e, -0.12)
        p.hips = .turn(pitch: 8)
        p.spine = .turn(pitch: 4)
        p.chest = .turn(pitch: -5, yaw: 5 * s)
        p.head = .turn(pitch: -8, yaw: -5 * s)
        p.footL = foot(0.13 + 0.10 * l, 0.07 * pass + 0.05 * l, -0.02 + 0.42 * l, yaw: 22, pitch: 20 * (1 - l) - 30 * l)
        p.footR = foot(-0.13 - 0.10 * r, 0.07 * pass + 0.05 * r, -0.02 + 0.42 * r, yaw: -22, pitch: 20 * (1 - r) - 30 * r)
        // Folded, one forearm over the other.
        p.armL = ArmTarget(-0.34, 0.00, 0.44, elbow: V3(1, 0.1, 0.3))
        p.armR = ArmTarget(-0.34, -0.09, 0.52, elbow: V3(1, 0.1, 0.3))
        return p
    }

    /// Straight as a candle down to the hips, and fireworks below the knee.
    static func irishStep(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 4)
        func up(_ at: Float, _ length: Float = 0.46) -> Float { let u = (t - at + length) / length; return u > 0 && u < 1 ? sin(.pi * u) : 0 }
        let kick = up(1, 0.95), hop = up(2) + up(3), other = up(1.5) + up(2.5) + up(3.5), heel = up(4, 0.9)
        p.hipsPosition = V3(0, 0.818 + 0.030 * (kick + heel + 0.5 * other) * e, 0)
        p.spine = .turn(pitch: -2)
        p.chest = .turn(pitch: -4)
        p.head = .turn(pitch: -3)
        p.footL = foot(0.05 - 0.04 * kick, 0.02 + 0.07 * hop * e + 0.34 * kick * e + 0.20 * heel * e, 0.05 + 0.36 * kick - 0.20 * heel, yaw: 24, pitch: 16 + 24 * heel - 10 * kick)
        p.footR = foot(-0.05, 0.02 + 0.08 * other * e + 0.03 * (kick + heel) * e, -0.02, yaw: -24, pitch: 16)
        p.armL = ArmTarget(0.13, -0.97, 0.02)
        p.armR = p.armL
        return alternating(b, every: 8, p)
    }

    /// The Greek line: arms along the neighbours' shoulders, crossing slowly, with a deep bend.
    static func sirtaki(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 8)
        let across = by(t, 1, 0.7) - by(t, 3, 0.7), swing = bump(t, 5, of: 8, width: 1.1), bend = bump(t, 7, of: 8, width: 1.0)
        let step = steps(t, [(1, 0), (3, 0)], length: 0.7).lift
        p.hipsPosition = V3(-0.05 * across, 0.805 - 0.012 * hit(b) - 0.20 * bend * e, -0.05 * bend)
        p.hips = .turn(pitch: 6 * bend - 5 * swing, yaw: -14 * across)
        p.spine = .turn(pitch: 6 * bend, yaw: 7 * across)
        p.chest = .turn(pitch: -5, yaw: 7 * across, roll: 3 * sin(.pi * b / 4))
        p.head = .turn(pitch: -4 + 10 * bend, yaw: 12 * sin(.pi * b / 4))
        p.footL = foot(0.11 - 0.17 * across, 0.05 * step + 0.17 * swing * e, 0.02 + 0.14 * across + 0.28 * swing, yaw: 12, pitch: -14 * swing)
        p.footR = foot(-0.11, 0.010 * bend, -0.02 - 0.04 * bend, yaw: -12, pitch: 14 * bend)
        p.armL = ArmTarget(0.92, 0.16, 0.10, elbow: V3(0.2, -0.8, -0.4))
        p.armR = p.armL
        return alternating(b, every: 8, p)
    }

    // MARK: Classical Indian

    /// Bharatanatyam: knees out in a half sit, stamping, the arms drawing straight lines.
    static func aramandi(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 4), left = steps(t, [(1, 0), (3, 0)], length: 0.6).lift, right = steps(t, [(2, 0), (4, 0)], length: 0.6).lift
        let side = tanh(4 * sin(.pi * b / 4))
        p.hipsPosition = V3(0, 0.650 - 0.010 * hit(b), 0)
        p.hips = .turn(pitch: -2)
        p.spine = .turn(pitch: -2, roll: -5 * side)
        p.chest = .turn(pitch: -5, roll: -5 * side)
        p.head = .turn(pitch: -2, yaw: 24 * side, roll: 4 * side)
        // Heels nearly together, toes turned right out.
        p.footL = foot(0.13, 0.13 * left * e, 0, yaw: 68, pitch: 14 * left)
        p.footR = foot(-0.13, 0.13 * right * e, 0, yaw: -68, pitch: 14 * right)
        let line = ArmTarget(0.94, 0.14, 0.16, elbow: V3(0.1, 0.4, -0.8), wrist: .turn(roll: 22)), heart = ArmTarget(-0.20, -0.06, 0.40, elbow: V3(1, 0.25, 0.1))
        p.armL = heart.mixed(line, smooth(0.5 + 0.5 * side))
        p.armR = heart.mixed(line, smooth(0.5 - 0.5 * side))
        p.armR.wrist = .turn(roll: -22 * smooth(0.5 - 0.5 * side))
        return p
    }

    /// Odissi: the body bent three ways, like a temple statue coming slowly to life.
    static func tribhanga(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = tanh(1.8 * cos(.pi * b / 4)) / tanh(1.8), flow = sin(.pi * b / 2)
        p.hipsPosition = V3(0.085 * s, 0.765 - 0.010 * hit(b), 0)
        p.hips = .turn(yaw: 8 * s, roll: 11 * s)
        p.spine = .turn(pitch: -2, roll: -17 * s)
        p.chest = .turn(pitch: -5, yaw: -8 * s, roll: -8 * s)
        p.head = .turn(pitch: -2, yaw: 12 * s, roll: 16 * s)
        p.footL = foot(0.10, 0.026 * max(0, -s), 0.02 + 0.09 * max(0, -s), yaw: 34, pitch: 20 * max(0, -s))
        p.footR = foot(-0.10, 0.026 * max(0, s), 0.02 + 0.09 * max(0, s), yaw: -34, pitch: 20 * max(0, s))
        let flute = ArmTarget(0.30, 0.34 + 0.03 * flow, 0.48, elbow: V3(1, 0, 0), wrist: .turn(roll: 26 + 16 * flow)), low = ArmTarget(0.42, -0.34 - 0.03 * flow, 0.44, elbow: V3(1, 0.1, -0.2), wrist: .turn(roll: -24))
        p.armL = low.mixed(flute, 0.5 + 0.5 * s)
        p.armR = flute.mixed(low, 0.5 + 0.5 * s)
        return p
    }

    /// Kathak: quick flat steps, then a chakkar, spinning on the heel into a sudden still pose.
    static func chakkar(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 8), beat = bar(b, 1)
        let left = sin(.pi * min(max(beat / 0.42, 0), 1)), right = sin(.pi * min(max((beat - 0.5) / 0.42, 0), 1)), quick = 1 - by(t, 4, 0.6) + by(t, 8, 0.6)
        var p = Pose()
        p.hipsPosition = V3(0, 0.800, 0)
        p.spine = .turn(pitch: -3)
        p.chest = .turn(pitch: -5, yaw: 6 * sin(.pi * b / 2) * quick)
        p.head = .turn(pitch: -2, yaw: spotting(360 * smooth((t - 4) / 1.5) + 360 * smooth((t - 5.4) / 1.5)))
        p.footL = foot(0.07, 0.055 * left * quick * e + 0.012 * (1 - quick), 0.02, yaw: 14, pitch: 8 * (1 - quick))
        p.footR = foot(-0.07, 0.055 * right * quick * e + 0.030 * (1 - quick), 0, yaw: -14, pitch: 14 * (1 - quick))
        let chest = ArmTarget(-0.14, -0.04, 0.46, elbow: V3(1, 0.2, 0.1)), reach = ArmTarget(0.86, 0.18, 0.26, elbow: V3(0.3, -0.5, -0.5), wrist: .turn(roll: 20)), high = ArmTarget(0.24, 0.86, 0.12, elbow: V3(1, 0, -0.1))
        let open = 0.5 - 0.5 * cos(.pi * b / 2), going = by(t, 4.2, 0.8) - by(t, 7.0, 0.7), still = by(t, 7.0, 0.7) - by(t, 8, 0.8)
        p.armL = chest.mixed(reach, open).mixed(reach, going).mixed(reach, still)
        p.armR = chest.mixed(chest, open).mixed(chest, going).mixed(high, still)
        p.spin = 360 * smooth((t - 4) / 1.5) + 360 * smooth((t - 5.4) / 1.5)
        return p
    }
}
