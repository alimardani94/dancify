import simd

/// Moves for the styles picked by name. Beats are counted within a bar or two, and every step lands on its beat.
extension Move {
    // MARK: Counting and stepping

    /// Where we are in a phrase of `n` beats.
    static func bar(_ b: Float, _ n: Float) -> Float { b - n * (b / n).rounded(.down) }

    /// 0 until just before beat `at`, 1 from then on.
    static func by(_ t: Float, _ at: Float, _ length: Float = 0.45) -> Float { smooth((t - at + length) / length) }

    /// A soft bump on beat `at` of a phrase of `n` beats.
    static func bump(_ t: Float, _ at: Float, of n: Float, width: Float = 0.4) -> Float {
        let d = (t - at) - n * ((t - at) / n).rounded()
        return abs(d) < width ? 0.5 + 0.5 * cos(.pi * d / width) : 0
    }

    /// How far a foot has come after all its steps so far, and how high it is in the middle of one.
    static func steps(_ t: Float, _ list: [(at: Float, move: Float)], length: Float = 0.45) -> (moved: Float, lift: Float) {
        list.reduce(into: (moved: 0, lift: 0)) { sum, step in
            let u = min(max((t - step.at + length) / length, 0), 1)
            sum.moved += step.move * smooth(u)
            sum.lift += sin(.pi * u)
        }
    }

    /// Does it one way for `n` beats and mirrored for the next, easing across during the last beat.
    static func alternating(_ b: Float, every n: Float, _ p: Pose) -> Pose {
        let change = smooth(bar(b, n) - (n - 1))
        return Int((b / n).rounded(.down)) % 2 == 0 ? p.mixed(p.mirrored, change) : p.mirrored.mixed(p, change)
    }

    // MARK: Latin

    /// Three steps to the side and a tap with a lift of the hip, then back again.
    static func bachata(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 8), d: Float = 0.12
        let left = steps(t, [(1, d), (3, d), (6, -d), (8, -d)]), right = steps(t, [(2, d), (4, d), (5, -d), (7, -d)])
        // 1 with the weight on the left foot, -1 on the right. The taps on four and eight take none.
        let w = -1 + 2 * (by(t, 1) - by(t, 2) + by(t, 3) - by(t, 5) + by(t, 6) - by(t, 7))
        let tapR = bump(t, 4, of: 8, width: 0.55), tapL = bump(t, 8, of: 8, width: 0.55), pop = tapL - tapR
        p.hipsPosition = V3((left.moved + right.moved) / 2 - d + 0.035 * w * e, 0.792 - 0.010 * hit(b), 0)
        p.hips = .turn(yaw: 8 * w, roll: (6 * w + 9 * pop) * e)
        p.spine = .turn(yaw: -5 * w, roll: -(6 * w + 6 * pop) * e)
        p.chest = .turn(pitch: -3, yaw: -5 * w, roll: -2 * w)
        p.head = .turn(pitch: -2, yaw: 7 * w, roll: 3 * w)
        p.footL = foot(0.085 - d + left.moved, 0.030 * left.lift + 0.022 * tapL, 0.02, yaw: 12, pitch: 8 * left.lift + 20 * tapL)
        p.footR = foot(-0.085 - d + right.moved, 0.030 * right.lift + 0.022 * tapR, 0.02, yaw: -12, pitch: 8 * right.lift + 20 * tapR)
        // One hand as if on a partner's shoulder, the other low and loose.
        p.armL = ArmTarget(0.34, -0.12 + 0.05 * w, 0.58, elbow: V3(0.9, -0.5, -0.2))
        p.armR = ArmTarget(0.40, -0.40 - 0.04 * w, 0.42, elbow: V3(0.8, -0.6, -0.4), wrist: .turn(roll: -20))
        return p
    }

    /// Marching on the spot, the hip settling with every step while the forearms roll along.
    static func merengue(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 0.8), turn = sin(.pi * b / 8)
        p.hipsPosition = V3(0.055 * s * e, 0.785 - 0.014 * hit(b), 0)
        p.hips = .turn(yaw: 10 * s, roll: 11 * s * e)
        p.spine = .turn(pitch: 3, yaw: -8 * s, roll: -10 * s * e)
        p.chest = .turn(yaw: -8 * s, roll: -4 * s)
        p.head = .turn(pitch: 3 * hit(b) - 3, yaw: 6 * s, roll: 4 * s)
        p.footL = foot(0.10, 0.070 * max(0, -s) * e, 0.03, yaw: 12, pitch: 26 * max(0, -s))
        p.footR = foot(-0.10, 0.070 * max(0, s) * e, 0.03, yaw: -12, pitch: 26 * max(0, s))
        p.armL = ArmTarget(0.22, -0.30 + 0.16 * s, 0.52, elbow: V3(0.8, -0.7, -0.4))
        p.armR = ArmTarget(0.22, -0.30 - 0.16 * s, 0.52, elbow: V3(0.8, -0.7, -0.4))
        p.spin = 32 * turn
        return p
    }

    /// Rock forward, back in place, cha-cha-cha to the side; then the same going back.
    static func chaCha(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 8), d: Float = 0.15
        let leftX = steps(t, [(3, 0.6 * d), (4, 0.4 * d), (7.5, -d)], length: 0.42), rightX = steps(t, [(3.5, d), (7, -0.6 * d), (8, -0.4 * d)], length: 0.42)
        let leftZ = steps(t, [(1, 0.17), (2.9, -0.17)]), rightZ = steps(t, [(5, -0.17), (6.9, 0.17)])
        let s = swing(b, snap: 0.9), rock = leftZ.moved + rightZ.moved
        // Quick little hips on "cha-cha-cha".
        let quick = (bump(t, 3.5, of: 8, width: 1) + bump(t, 7.5, of: 8, width: 1)) * sin(2 * .pi * b)
        p.hipsPosition = V3((leftX.moved + rightX.moved) / 2 - d / 2 + 0.035 * s * e, 0.795 - 0.012 * hit(b), 0.42 * rock)
        p.hips = .turn(yaw: 10 * s, roll: (7 * s + 5 * quick) * e)
        p.spine = .turn(pitch: 2, yaw: -6 * s, roll: -(7 * s + 4 * quick) * e)
        p.chest = .turn(pitch: -3, yaw: -8 * s, roll: -3 * s)
        p.head = .turn(pitch: -3, yaw: 6 * s, roll: 3 * s)
        p.footL = foot(0.09 - d / 2 + leftX.moved, 0.028 * leftX.lift + 0.03 * leftZ.lift, leftZ.moved, yaw: 12, pitch: 8 * leftZ.lift)
        p.footR = foot(-0.09 - d / 2 + rightX.moved, 0.028 * rightX.lift + 0.03 * rightZ.lift, rightZ.moved, yaw: -12, pitch: 8 * rightZ.lift - 100 * rightZ.moved)
        let open = by(t, 1, 0.8) - by(t, 3, 0.8)
        let front = ArmTarget(0.24, -0.34 + 0.06 * s, 0.50, elbow: V3(0.8, -0.7, -0.3)), wide = ArmTarget(0.80, 0.02, 0.26, elbow: V3(0.4, -0.7, -0.4))
        p.armL = front.mixed(wide, by(t, 5, 0.8) - by(t, 7, 0.8))
        p.armR = ArmTarget(0.24, -0.34 - 0.06 * s, 0.50, elbow: V3(0.8, -0.7, -0.3)).mixed(wide, open)
        return p
    }

    // MARK: Hip-hop

    /// The breaker's way in: a hop, one foot across in front with the arms flung open, and home with the arms crossed.
    static func toprock(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 4)
        let left = steps(t, [(3, 1), (4, -1)], length: 0.6), right = steps(t, [(1, 1), (2, -1)], length: 0.6)
        let out = left.moved + right.moved, side = left.moved - right.moved       // 1 with the left foot in front
        p.hipsPosition = V3(-0.030 * side, 0.790 - 0.040 * hit(b) * e + 0.018 * (left.lift + right.lift), 0.03 * out)
        p.hips = .turn(pitch: 3, yaw: -16 * side)
        p.spine = .turn(pitch: 9 - 5 * out, yaw: -5 * side, roll: 3 * side)
        p.chest = .turn(pitch: 4 - 8 * out, yaw: -10 * side)
        p.head = .turn(pitch: 6 * hit(b) - 5, yaw: 22 * side)
        p.footL = foot(0.13 - 0.15 * left.moved, 0.075 * left.lift * e, 0.20 * left.moved - 0.04 * right.moved, yaw: 14, pitch: -10 * left.lift)
        p.footR = foot(-0.13 + 0.15 * right.moved, 0.075 * right.lift * e, 0.20 * right.moved - 0.04 * left.moved, yaw: -14, pitch: -10 * right.lift)
        let crossed = ArmTarget(-0.10, -0.20, 0.50, elbow: V3(0.9, -0.5, 0)), open = ArmTarget(0.76, 0.06, 0.30, elbow: V3(0.4, -0.7, -0.4))
        p.armL = crossed.mixed(open, out)
        p.armR = p.armL
        p.armR.hand.y -= 0.10 * (1 - out)        // one forearm over the other
        return p
    }

    /// Laid back, leaning from side to side, a hand brushing past the hair.
    static func dougie(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b / 2), late = cos(.pi * (b - 0.4) / 2), dip = hit(b)
        p.hipsPosition = V3(0.075 * s * e, 0.782 - 0.026 * dip, 0)
        p.hips = .turn(yaw: 8 * s, roll: 5 * s)
        p.spine = .turn(pitch: -3, roll: -9 * late)
        p.chest = .turn(pitch: -3, yaw: 10 * late, roll: -5 * late)
        p.head = .turn(pitch: 5 * dip - 4, yaw: -10 * late, roll: -6 * late)
        p.footL = foot(0.14, 0.022 * max(0, -s), 0.02, yaw: 20, pitch: 14 * max(0, -s))
        p.footR = foot(-0.14, 0.022 * max(0, s), 0.02, yaw: -20, pitch: 14 * max(0, s))
        /// From in front of the brow, back past the side of the head.
        func brush(_ going: Float) -> ArmTarget { ArmTarget(0.26 + 0.10 * abs(going), 0.52 + 0.04 * going, 0.24 - 0.20 * going, elbow: V3(1, -0.1, 0.1), wrist: .turn(pitch: 18 * going)) }
        let low = ArmTarget(0.34, -0.60 + 0.05 * dip, 0.34, elbow: V3(0.8, -0.4, -0.5))
        let going = -sin(.pi * b / 2)
        p.armL = low.mixed(brush(going), smooth(0.5 + 0.9 * s))
        p.armR = low.mixed(brush(-going), smooth(0.5 - 0.9 * s))
        return p
    }

    // MARK: Retro

    /// Disco hands: the forearms roll round each other, up for four beats and down for four.
    static func armRoll(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 1.3), w = 2 * .pi * b, rise = 0.5 - 0.5 * cos(2 * .pi * b / 8)
        p.hipsPosition = V3(0.085 * s * e, 0.795 - 0.030 * hit(b), 0)
        p.hips = .turn(yaw: 10 * s, roll: 7 * s)
        p.spine = .turn(pitch: 7 - 9 * rise, roll: -6 * s)
        p.chest = .turn(pitch: 3 - 6 * rise, yaw: 8 * s, roll: -4 * s)
        p.head = .turn(pitch: 4 - 12 * rise, yaw: 5 * s, roll: 6 * s)
        p.footL = foot(0.13, 0.032 * max(0, -s), 0, yaw: 16, pitch: 20 * max(0, -s))
        p.footR = foot(-0.13, 0.032 * max(0, s), 0, yaw: -16, pitch: 20 * max(0, s))
        let height = -0.34 + 0.46 * rise
        func roll(_ v: Float) -> ArmTarget { ArmTarget(-0.06, height + 0.13 * sin(v), 0.52 + 0.12 * cos(v), elbow: V3(1, -0.35, 0)) }
        p.armL = roll(w)
        p.armR = roll(w + .pi)
        return p
    }

    /// The sixties: arms climbing in turn, the back and knees giving with every beat.
    static func monkey(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 1), dip = hit(b)
        p.hipsPosition = V3(0.030 * s, 0.775 - 0.040 * dip * e, -0.03)
        p.hips = .turn(pitch: 6, yaw: -9 * s, roll: 4 * s)
        p.spine = .turn(pitch: 6 + 7 * dip * e, roll: -3 * s)
        p.chest = .turn(pitch: 2 + 4 * dip, yaw: 14 * s, roll: 3 * s)
        p.head = .turn(pitch: -12 + 12 * dip, yaw: -6 * s, roll: 4 * s)
        p.footL = foot(0.13, 0.026 * max(0, -s), 0, yaw: 14, pitch: 18 * max(0, -s))
        p.footR = foot(-0.13, 0.026 * max(0, s), 0, yaw: -14, pitch: 18 * max(0, s))
        p.armL = ArmTarget(0.20, -0.14 - 0.34 * s, 0.62 + 0.06 * abs(s), elbow: V3(0.8, -0.6, -0.2))
        p.armR = ArmTarget(0.20, -0.14 + 0.34 * s, 0.62 + 0.06 * abs(s), elbow: V3(0.8, -0.6, -0.2))
        return p
    }

    // MARK: Bollywood

    /// Two sharp hips to the side, one arm curved overhead, and a wrist that finishes each one.
    static func thumka(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 4), out = bump(t, 0, of: 4, width: 0.45) + bump(t, 1, of: 4, width: 0.45) + bump(t, 2, of: 4, width: 0.45) + 0.4 * bump(t, 3, of: 4, width: 0.45)
        p.hipsPosition = V3(0.020 + 0.050 * out * e, 0.782 - 0.010 * hit(b), 0)
        p.hips = .turn(yaw: 14, roll: 2 + 12 * out * e)
        p.spine = .turn(yaw: -7, roll: -(3 + 9 * out * e))
        p.chest = .turn(pitch: -5, yaw: -10, roll: -3 * out)
        p.head = .turn(pitch: -3, yaw: 16, roll: 6 * sin(.pi * b / 2))
        p.footL = foot(0.11, 0, 0, yaw: 16)
        p.footR = foot(-0.09, 0.030, 0.10, yaw: -14, pitch: 22)
        p.armR = ArmTarget(0.22, 0.84, 0.16, elbow: V3(1, 0, -0.2), wrist: .turn(roll: 24 - 40 * out))
        p.armL = ArmTarget(0.70, -0.16 + 0.06 * out, 0.32, elbow: V3(0.5, -0.8, -0.4), wrist: .turn(roll: 34 - 30 * out))
        return alternating(b, every: 8, p)
    }

    /// Screw in the light bulb, pat the dog.
    static func lightBulb(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 1), turning = sin(2 * .pi * b), pat = hit(b)
        p.hipsPosition = V3(0.045 * s * e, 0.780 - 0.032 * hit(b), 0)
        p.hips = .turn(yaw: 6 * s, roll: 8 * s * e)
        p.spine = .turn(pitch: 2, roll: -6 * s + 5)
        p.chest = .turn(pitch: -4, yaw: -10, roll: 5)
        p.head = .turn(pitch: -8 + 5 * pat, yaw: -14, roll: 7 * s)
        p.footL = foot(0.13, 0.034 * max(0, -s), 0, yaw: 18, pitch: 20 * max(0, -s))
        p.footR = foot(-0.13, 0.034 * max(0, s), 0, yaw: -18, pitch: 20 * max(0, s))
        p.armR = ArmTarget(0.46 + 0.03 * turning, 0.78, 0.20 + 0.03 * cos(2 * .pi * b), elbow: V3(0.8, -0.5, -0.3), wrist: .turn(yaw: 50 * turning, roll: 14 * turning))
        p.armL = ArmTarget(0.52, -0.54 - 0.12 * pat, 0.40, elbow: V3(0.9, 0.1, -0.5), wrist: .turn(pitch: 30 - 24 * pat))
        return alternating(b, every: 4, p)
    }

    /// From Punjab: arms high, shoulders bouncing twice to the beat, hopping from one foot to the other.
    static func bhangra(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 1.1), hop = sin(.pi * bar(b, 1)), shrug = cos(4 * .pi * b)
        let kneeL = smooth(-s * 1.2), kneeR = smooth(s * 1.2)
        p.hipsPosition = V3(0.050 * s, 0.785 + 0.030 * hop * e, 0)
        p.hips = .turn(yaw: 6 * s, roll: -3 * s)
        p.spine = .turn(pitch: -2, roll: 4 * s)
        p.chest = .turn(pitch: -6, yaw: -8 * s, roll: 4 * s)
        p.head = .turn(pitch: -5 + 5 * hit(b), yaw: 6 * s, roll: -6 * s)
        p.footL = foot(0.11, 0.17 * kneeL * e, 0.10 * kneeL, yaw: 16, pitch: 16 * kneeL)
        p.footR = foot(-0.11, 0.17 * kneeR * e, 0.10 * kneeR, yaw: -16, pitch: 16 * kneeR)
        p.armL = ArmTarget(0.48 + 0.06 * s, 0.72 + 0.05 * shrug, 0.18, elbow: V3(1, -0.4, -0.2), wrist: .turn(roll: 26 * s))
        p.armR = ArmTarget(0.48 - 0.06 * s, 0.72 + 0.05 * shrug, 0.18, elbow: V3(1, -0.4, -0.2), wrist: .turn(roll: 26 * s))
        return p
    }

    // MARK: Flamenco

    /// The arms alone: rising past the face, opening overhead and sinking again, with a proud back.
    static func braceo(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b / 4), t = sin(.pi * b / 4)
        p.hipsPosition = V3(0.040 * s, 0.798 - 0.006 * hit(b), 0)
        p.hips = .turn(yaw: 16 * t, roll: 4 * s)
        p.spine = .turn(pitch: -5, yaw: -5 * t, roll: -5 * s)
        p.chest = .turn(pitch: -8, yaw: -12 * t, roll: -4 * s)
        p.head = .turn(pitch: -2, yaw: 20 * t, roll: -4 * s)
        p.footL = foot(0.08, 0.020 * max(0, -s), 0.05, yaw: 18, pitch: 14 * max(0, -s))
        p.footR = foot(-0.08, 0.020 * max(0, s), -0.03, yaw: -18, pitch: 14 * max(0, s))
        /// Up along the middle, down along the outside, over eight beats.
        func circle(_ v: Float, _ side: Float) -> ArmTarget {
            ArmTarget(0.42 - 0.26 * sin(v), 0.16 - 0.66 * cos(v), 0.38 - 0.16 * cos(v + 0.4), elbow: V3(1, -0.15, 0), wrist: .turn(roll: side * 36 * sin(2 * v)))
        }
        p.armL = circle(.pi * b / 4, 1)
        p.armR = circle(.pi * b / 4 + .pi, -1)
        return p
    }

    /// Claps at the side of the face, a stamp on the first and third beat, and a sharp turn of the head.
    static func palmas(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 4), stamp = steps(t, [(1, 1), (2, -1)], length: 0.5), other = steps(t, [(3, 1), (4, -1)], length: 0.5)
        // On the beat, and twice as fast at the end of the bar.
        let clap = [0, 1, 2, 3, 3.5].map { bump(t, $0, of: 4, width: 0.24) }.reduce(0, +)
        p.hipsPosition = V3(0.03, 0.785 - 0.022 * hit(b), 0)
        p.hips = .turn(yaw: 26, roll: 5)
        p.spine = .turn(pitch: -4, yaw: -4, roll: -5)
        p.chest = .turn(pitch: -7, yaw: -8 , roll: -4)
        p.head = .turn(pitch: -3 + 4 * hit(b), yaw: -8 - 10 * (stamp.moved - other.moved), roll: 4)
        p.footL = foot(0.09 + 0.02 * other.moved, 0.090 * other.lift * e, 0.02 + 0.04 * other.moved, yaw: 30, pitch: 14 * other.lift)
        p.footR = foot(-0.09, 0.090 * stamp.lift * e, 0.05 + 0.05 * stamp.moved, yaw: 6, pitch: 14 * stamp.lift)
        // Both hands meet out to the left at the height of the shoulder.
        let apart = 1 - min(1, clap)
        p.armL = ArmTarget(-0.14 + 0.16 * apart, 0.16 + 0.04 * apart, 0.62, elbow: V3(0.9, -0.5, 0))
        p.armR = ArmTarget(-0.34 + 0.16 * apart, 0.16 - 0.04 * apart, 0.62, elbow: V3(0.9, -0.5, 0))
        return alternating(b, every: 8, p)
    }

    /// The feet drum twice to the beat under a body that hardly moves.
    static func zapateado(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 1), left = sin(.pi * min(max(t / 0.42, 0), 1)), right = sin(.pi * min(max((t - 0.5) / 0.42, 0), 1))
        let slow = sin(.pi * b / 8)
        p.hipsPosition = V3(0.012 * (right - left), 0.770 + 0.006 * (left + right), 0)
        p.hips = .turn(yaw: 14 + 10 * slow, roll: 2 * (left - right))
        p.spine = .turn(pitch: -4, yaw: -6)
        p.chest = .turn(pitch: -8, yaw: -12, roll: -3)
        p.head = .turn(pitch: 2, yaw: 12, roll: 3 * slow)
        p.footL = foot(0.075, 0.075 * left * e, 0.03 - 0.03 * left, yaw: 12, pitch: 24 * left)
        p.footR = foot(-0.075, 0.075 * right * e, 0.01 - 0.03 * right, yaw: -12, pitch: 24 * right)
        p.armR = ArmTarget(0.20, 0.86, 0.18, elbow: V3(1, 0, -0.1), wrist: .turn(roll: 22 * sin(.pi * b / 2)))
        p.armL = ArmTarget(-0.02, -0.34, 0.50, elbow: V3(1, 0, 0), wrist: .turn(roll: 14 * sin(.pi * b / 2)))
        return alternating(b, every: 8, p)
    }

    // MARK: Afrobeats

    /// From Ghana: one foot swivels on its ball while the opposite hand acts something out.
    static func azonto(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 1.1), dip = hit(b), punch = 0.5 + 0.5 * swing(b, snap: 1.6)
        p.hipsPosition = V3(0.045, 0.765 - 0.022 * dip, 0)
        p.hips = .turn(pitch: 5, yaw: 16 * s * e, roll: 5)
        p.spine = .turn(pitch: 6, yaw: -9 * s, roll: -6)
        p.chest = .turn(pitch: 3, yaw: -12 * s, roll: -4)
        p.head = .turn(pitch: -6 + 7 * dip, yaw: 8 * s, roll: 6 * s)
        p.footL = foot(0.10, 0, 0, yaw: 16)
        p.footR = foot(-0.15, 0.040, 0.07, yaw: -8 + 32 * s * e, pitch: 26)
        // Punching forward and drawing back, like ironing a shirt.
        p.armL = ArmTarget(0.16, -0.34 + 0.24 * punch, 0.32 + 0.44 * punch, elbow: V3(0.6, -0.7, -0.6))
        p.armR = ArmTarget(0.30, -0.20 - 0.10 * punch, 0.48 - 0.16 * punch, elbow: V3(0.9, -0.5, -0.4))
        return alternating(b, every: 8, p)
    }

    /// The leg swings round in a circle and the arms roll over with it.
    static func gwaraGwara(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let w = .pi * b, c = cos(w), s = sin(w)          // once round in two beats
        p.hipsPosition = V3(-0.050 + 0.018 * c, 0.775 - 0.018 * hit(b), 0)
        p.hips = .turn(pitch: 4, yaw: 9 * s, roll: 6 * c * e)
        p.spine = .turn(pitch: 6 + 3 * s, roll: -6 * c)
        p.chest = .turn(pitch: 2, yaw: -9 * s, roll: -8 * c * e)
        p.head = .turn(pitch: -5 + 5 * hit(b), yaw: 5 * s, roll: 6 * c)
        p.footL = foot(0.17 + 0.06 * c, 0.045 + 0.040 * c * e, 0.05 + 0.09 * s, yaw: 14 + 14 * s, pitch: 18 + 8 * c)
        p.footR = foot(-0.10, 0, 0, yaw: -16)
        func roll(_ v: Float) -> ArmTarget { ArmTarget(0.50 + 0.16 * cos(v), -0.04 + 0.26 * sin(v), 0.46, elbow: V3(0.9, -0.5 + 0.4 * sin(v + 0.7), -0.3), wrist: .turn(pitch: 24 * cos(v))) }
        p.armL = roll(w)
        p.armR = roll(w + .pi)
        return alternating(b, every: 8, p)
    }

    /// Lagos legwork: low knees, quick stamps, and a flick of the foot to finish.
    static func zanku(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 4)
        func up(_ at: Float, _ length: Float = 0.46) -> Float { let u = (t - at + length) / length; return u > 0 && u < 1 ? sin(.pi * u) : 0 }
        let left = up(1) + up(2), right = up(0.5) + up(1.5) + up(2.5), flick = up(4, 1.1)
        p.hipsPosition = V3(-0.030 * flick + 0.012 * (right - left), 0.745 - 0.014 * hit(b * 2), -0.03)
        p.hips = .turn(pitch: 8, yaw: 7 * (left - right), roll: 3 * (left - right))
        p.spine = .turn(pitch: 11 - 9 * flick)
        p.chest = .turn(pitch: 3, yaw: -9 * (left - right) + 8 * flick, roll: -3 * flick)
        p.head = .turn(pitch: -12 + 5 * hit(b), yaw: 6 * sin(.pi * b / 2))
        p.footL = foot(0.13, 0.11 * left * e + 0.17 * flick, 0.02 + 0.05 * left + 0.24 * flick, yaw: 18, pitch: 12 * left - 16 * flick)
        p.footR = foot(-0.13, 0.11 * right * e, 0.02 + 0.05 * right, yaw: -18, pitch: 12 * right)
        p.armL = ArmTarget(0.34 + 0.24 * flick, -0.26 + 0.12 * right + 0.40 * flick, 0.50 - 0.10 * flick, elbow: V3(0.9, -0.5, -0.3))
        p.armR = ArmTarget(0.34, -0.26 + 0.12 * left, 0.50, elbow: V3(0.9, -0.5, -0.3))
        return alternating(b, every: 8, p)
    }

    // MARK: K-pop

    /// A little heart from each hand in turn, then a big one overhead.
    static func heartHands(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 8), s = swing(b, snap: 1.2)
        func body() -> Pose {
            var p = Pose()
            p.hipsPosition = V3(0.065 * s * e, 0.798 - 0.026 * hit(b), 0)
            p.hips = .turn(yaw: 7 * s, roll: 5 * s)
            p.spine = .turn(roll: -5 * s)
            p.chest = .turn(pitch: -3, yaw: -6 * s, roll: -4 * s)
            p.head = .turn(pitch: -2 + 4 * hit(b), yaw: 5 * s, roll: 9 * s)
            p.footL = foot(0.11, 0.030 * max(0, -s), 0, yaw: 12, pitch: 22 * max(0, -s))
            p.footR = foot(-0.11, 0.030 * max(0, s), 0, yaw: -12, pitch: 22 * max(0, s))
            return p
        }
        var small = body(), big = body()
        let home = ArmTarget(0.16, -0.36, 0.40, elbow: V3(0.9, -0.4, -0.3)), heart = ArmTarget(0.38, 0.22, 0.66, elbow: V3(0.7, -0.8, -0.1))
        small.armL = home.mixed(heart, by(t, 0.1, 0.5) - by(t, 1.1, 0.6) + by(t, 2.1, 0.5) - by(t, 3.1, 0.6) + by(t, 8.1, 0.5))
        small.armR = home.mixed(heart, by(t, 1.1, 0.5) - by(t, 2.1, 0.6) + by(t, 3.1, 0.5) - by(t, 4.1, 0.6))
        big.armL = ArmTarget(-0.06, 0.92 - 0.04 * hit(b), 0.10, elbow: V3(1, 0.3, -0.1), wrist: .turn(roll: 40))
        big.armR = ArmTarget(-0.06, 0.92 - 0.04 * hit(b), 0.10, elbow: V3(1, 0.3, -0.1), wrist: .turn(roll: -40))
        return small.mixed(big, by(t, 4.6, 0.9) - by(t, 7.7, 0.9))
    }

    private static let sweepPoses: [Pose] = {
        func make(x: Float, yaw: Float, roll: Float, head: (Float, Float), low: Float = 0, _ l: ArmTarget, _ r: ArmTarget) -> Pose {
            var p = Pose()
            p.hipsPosition = V3(x, 0.795 - low, 0)
            p.hips = .turn(yaw: yaw * 0.4, roll: roll)
            p.spine = .turn(pitch: low * 60, roll: -roll * 0.9)
            p.chest = .turn(pitch: -2, yaw: yaw, roll: -roll * 0.4)
            p.head = .turn(pitch: -3, yaw: head.0, roll: head.1)
            p.footL = foot(0.15, x < -0.02 ? 0.026 : 0, 0, yaw: 16, pitch: x < -0.02 ? 18 : 0)
            p.footR = foot(-0.15, x > 0.02 ? 0.026 : 0, 0, yaw: -16, pitch: x > 0.02 ? 18 : 0)
            p.armL = l
            p.armR = r
            return p
        }
        let out = V3(0.9, -0.5, -0.2)
        let point = ArmTarget(0.10, 0.10, 0.92, elbow: out), sky = ArmTarget(0.52, 0.80, 0.14, elbow: out), chest = ArmTarget(-0.10, -0.22, 0.48, elbow: V3(1, -0.3, 0))
        let wide = ArmTarget(0.90, 0.06, 0.20, elbow: V3(0.4, -0.8, -0.3)), shoulder = ArmTarget(-0.22, 0.10, 0.40, elbow: V3(0.9, -0.4, 0.2)), low = ArmTarget(0.40, -0.74, 0.24, elbow: out)
        return [
            make(x: 0.06, yaw: -12, roll: 5, head: (8, 5), .onHip, point),
            make(x: -0.06, yaw: 12, roll: -5, head: (-8, -5), point, .onHip),
            make(x: 0, yaw: 0, roll: 0, head: (0, 0), low: 0.05, chest, chest),
            make(x: 0.05, yaw: 0, roll: 4, head: (0, 6), wide, wide),
            make(x: 0.07, yaw: 16, roll: 6, head: (-10, 4), low, shoulder),
            make(x: -0.07, yaw: -16, roll: -6, head: (10, -4), shoulder, low),
            make(x: 0, yaw: -14, roll: 0, head: (-14, 0), low: 0.06, low, low),
            make(x: 0.06, yaw: 10, roll: 6, head: (14, 4), sky, .onHip),
        ]
    }()

    /// Clean lines, all together now: point, point, cross, open, brush, brush, drop, and up.
    static func pointAndSweep(_ b: Float, _ e: Float) -> Pose {
        let i = Int(b.rounded(.down)), u = bar(b, 1), poses = sweepPoses
        var p = poses[(i + poses.count - 1) % poses.count].mixed(poses[i % poses.count], smooth(u / 0.55))
        p.hipsPosition.y -= 0.020 * hit(b) * e
        return p
    }
}
