import simd

/// The splits, dancing round a pole, and a dance that is all hips.
extension Move {
    // MARK: Splits

    /// Hip joint to ankle with the leg straight, in the reference body.
    private static let leg: Float = 0.715

    /// Slides down until both legs lie flat on the floor, 180° apart: to the sides first, then front and back.
    static func splits(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 16)
        return split(bar(t, 8), e, isSide: true).mixed(split(bar(t, 8), e, isSide: false), by(t, 8, 0.9) - by(t, 16, 0.9))
    }

    /// Down by beat 3, arms up on 4, over one leg and the other, and back on both feet a beat before the end.
    private static func split(_ t: Float, _ e: Float, isSide: Bool) -> Pose {
        var p = Pose()
        let down = by(t, 3, 2.2) - by(t, 7.1, 1.7), stand = 1 - down
        // Both legs stay straight, so how far they are apart decides how high the hips are.
        let angle = 12 + 78 * down, out = leg * sin(angle * .pi / 180), up = leg * cos(angle * .pi / 180), rest = 0.02 * down
        p.hipsPosition = V3(0, Skeleton.ankleHeight + rest + up + 0.04 - 0.03 * hit(t) * stand, 0)
        let lean = bump(t, 4.9, of: 8, width: 0.75) - bump(t, 5.8, of: 8, width: 0.75), raised = by(t, 4, 0.8) - by(t, 6.2, 0.8), nod = hit(t) * down
        if isSide {
            p.footL = FootTarget(position: V3(0.085 + out, Skeleton.ankleHeight + rest, 0), rotation: .turn(pitch: -65 * down, yaw: 12 * stand, roll: 90 * down))
            p.footR = FootTarget(position: V3(-0.085 - out, Skeleton.ankleHeight + rest, 0), rotation: .turn(pitch: -65 * down, yaw: -12 * stand, roll: -90 * down))
            p.spine = .turn(pitch: 5 * down, roll: -15 * lean * e)
            p.chest = .turn(pitch: -4, roll: -14 * lean * e)
            p.head = .turn(pitch: -4 + 5 * nod, roll: -8 * lean)
        } else {
            // Heel in front, instep behind.
            p.footL = FootTarget(position: V3(0.085, Skeleton.ankleHeight + rest, out), rotation: .turn(pitch: -65 * down, yaw: 6 * stand))
            p.footR = FootTarget(position: V3(-0.085, Skeleton.ankleHeight + rest + 0.02 * down, -out), rotation: .turn(pitch: 14 * stand + 158 * down, yaw: -6 * stand))
            p.spine = .turn(pitch: 3 * down + 10 * lean * e)
            p.chest = .turn(pitch: -5 + 8 * lean * e, yaw: -12 * down)
            p.head = .turn(pitch: -5 + 5 * nod, yaw: -34 * down)
            p.spin = 68
        }
        let balance = ArmTarget(0.88, 0.02, 0.18, elbow: V3(0.3, -0.7, -0.5)), high = ArmTarget(0.44, 0.84, 0.10, elbow: V3(0.9, 0, -0.3))
        let ready = ArmTarget(0.34, -0.62, 0.24, elbow: V3(0.8, -0.3, -0.5))
        p.armL = ready.mixed(balance, by(t, 1.6, 0.9) - by(t, 7.4, 0.9)).mixed(high, raised)
        p.armR = p.armL
        return p
    }

    // MARK: Pole

    /// Where the pole stands. The dancer steps a little to the other side, which leaves room to go all the way round.
    private static let poleSpot = V3(0.12, 0, 0)

    /// When a hand is on the pole and how high. It lets go for a moment to reach for the next place.
    private static func grip(_ t: Float, _ holds: [(from: Float, to: Float, height: Float)]) -> Pole.Grip {
        var amount: Float = 0, height: Float = 0
        for hold in holds {
            let w = by(t, hold.from, 0.55) - by(t, hold.to + 0.55, 0.55)
            amount += w
            height += w * hold.height
        }
        return amount > 1e-3 ? Pole.Grip(height: height / amount, amount: min(1, amount)) : Pole.Grip()
    }

    /// The arm that has nothing to hold: out to the side, softly bent.
    private static let freeArm = ArmTarget(0.88, 0.12, 0.20, elbow: V3(0.3, -0.7, -0.5), wrist: .turn(roll: -16))

    /// Walking round the pole, which is at the origin and to their left. `round` says how far they are, in degrees,
    /// `left` and `right` on which beats the feet land.
    private static func poleWalk(_ b: Float, _ e: Float, _ t: Float, left: [Float], right: [Float], round: (Float) -> Float) -> Pose {
        let turned = round(t)
        /// A foot stays where it was put down while the body goes on round.
        func planted(_ landings: [Float], _ far: Float) -> FootTarget {
            var at: Float = 0, lift: Float = 0
            for landing in landings where t < 10 {
                let u = min(max((t - landing + 0.8) / 0.8, 0), 1)
                at += (round(landing + 0.55) - at) * smooth(u)
                lift += sin(.pi * u)
            }
            let ahead = t < 10 ? at - turned : 0, q = Quat.turn(yaw: ahead)
            return FootTarget(position: q.act(V3(-far, 0, 0)) + V3(0, Skeleton.ankleHeight + 0.075 * lift, 0), rotation: q * .turn(pitch: 22 * lift))
        }
        var walk = Pose()
        let s = sin(.pi * b / 2)
        walk.hipsPosition = V3(-0.32, 0.790 - 0.014 * hit(b), 0)
        walk.hips = .turn(roll: 4 + 4 * s * e)
        walk.spine = .turn(pitch: -2, roll: 4 - 3 * s)
        walk.chest = .turn(pitch: -5, roll: 3)
        walk.head = .turn(pitch: -4, yaw: -14, roll: 4)
        walk.footL = planted(left, 0.25)
        walk.footR = planted(right, 0.40)
        walk.armR = freeArm
        return walk
    }

    /// A whole routine: a walk round the pole, Chair Spin, Fireman Spin, Basic Climb, Pole Sit, Cross Knee Release
    /// with nothing but the legs holding on, a slide down into the splits, and up again.
    static func poleDance(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 32)
        /// Degrees gone round the pole: once on foot, twice while spinning, once slowly while up there.
        func round(_ t: Float) -> Float { 360 * smooth(t / 6.5) + 720 * smooth((t - 5) / 8.5) + 360 * smooth((t - 12) / 14) }
        let turned = round(t)

        // Two pulls up the pole. The feet stay put while the body rises, then tuck up after it.
        let slide = smooth((t - 24.7) / 2.5)
        let high = 0.99 + 0.12 * by(t, 14, 0.85) + 0.12 * by(t, 15.7, 0.85) - 0.83 * slide
        let feet = 0.60 + 0.12 * by(t, 14.75, 0.65)

        // From here the pole is at the origin.
        let walk = poleWalk(b, e, t, left: [1, 3, 5], right: [2, 4], round: round), out = freeArm

        // Chair Spin: knees up beside the pole, held by the arms alone.
        var chair = Pose()
        chair.hipsPosition = V3(-0.235, 1.02, -0.05)
        chair.hips = .turn(pitch: -14, yaw: 10)
        chair.spine = .turn(pitch: 9, yaw: 6)
        chair.chest = .turn(pitch: 2, yaw: 12)
        chair.head = .turn(pitch: -6, yaw: -22, roll: 6)
        chair.footL = FootTarget(position: V3(-0.13, 0.66, 0.13), rotation: .turn(pitch: 56), knee: V3(0, 1.2, 1))
        chair.footR = FootTarget(position: V3(-0.27, 0.60, 0.15), rotation: .turn(pitch: 56), knee: V3(0, 1.2, 1))

        // Everything else faces the pole, which is straight ahead.
        /// Fireman Spin and Basic Climb: the pole between the knees, one shin in front of it and one behind.
        var clamp = Pose()
        let stretched = smooth((high - feet - 0.38) / 0.17), far = 0.27 - 0.09 * stretched
        clamp.hipsPosition = V3(0, high, -far)
        clamp.hips = .turn(pitch: -16 + 12 * stretched)
        clamp.spine = .turn(pitch: 12 - 6 * stretched)
        clamp.chest = .turn(pitch: 4 - 6 * stretched)
        clamp.head = .turn(pitch: -12 - 8 * stretched, yaw: -16)
        clamp.footL = FootTarget(position: V3(0.045, feet, 0.09), rotation: .turn(pitch: 48), knee: V3(0.75, 0.6, 1.2))
        clamp.footR = FootTarget(position: V3(-0.045, feet - 0.05, 0.05), rotation: .turn(pitch: 54), knee: V3(-0.75, 0.6, 1.2))
        clamp.armL = ArmTarget(-0.20, 0.20, 0.72, elbow: V3(0.7, -0.8, 0))
        clamp.armR = clamp.armL

        // Pole Sit: the thighs squeeze it, one leg over the other, leaning away on one arm.
        var sit = Pose()
        let lowest = Skeleton.ankleHeight + 0.03
        sit.hipsPosition = V3(0.01, high, -0.14)
        sit.hips = .turn(pitch: -14, yaw: -10, roll: 5)
        sit.spine = .turn(pitch: 3, roll: 6)
        sit.chest = .turn(pitch: -3, yaw: -12, roll: 5)
        sit.head = .turn(pitch: -5, yaw: -30, roll: -6)
        sit.footL = FootTarget(position: V3(-0.05, max(lowest, high - 0.36), 0.20), rotation: .turn(pitch: 52), knee: V3(0.35, 1.0, 1.2))
        sit.footR = FootTarget(position: V3(0.03, max(lowest, high - 0.45), 0.13), rotation: .turn(pitch: 60), knee: V3(-0.35, 0.8, 1.2))
        sit.armL = clamp.armL
        sit.armR = out

        // Cross Knee Release: upside down, the pole locked behind crossed knees, one leg stretched past it.
        var hang = Pose()
        let sway = sin(.pi * t / 2)
        hang.hipsPosition = V3(0, 1.28, -0.14)
        hang.hips = .turn(pitch: -163)
        hang.spine = .turn(pitch: -9, roll: 3 * sway)
        hang.chest = .turn(pitch: -13, roll: 3 * sway)
        hang.head = .turn(pitch: -16)
        hang.footL = FootTarget(position: V3(-0.07, 1.45, 0.25), rotation: .turn(pitch: 38), knee: V3(0.5, 2.6, 0))
        hang.footR = FootTarget(position: V3(0.03, 1.59, 0.45), rotation: .turn(pitch: 4), knee: V3(-0.5, 2.6, 0))
        // Arms fall open towards the floor.
        let wide = by(t, 22.4, 0.8) - by(t, 23.8, 0.7)
        hang.armL = ArmTarget(0.34, 0.86, 0.10, elbow: V3(0.9, 0, -0.3)).mixed(ArmTarget(0.92, 0.22, 0.06, elbow: V3(0.2, 0.6, -0.5)), wide)
        hang.armR = hang.armL

        // Splits on the floor next to the pole, one hand still on it.
        var split = Pose()
        let apart = 12 + 78 * (1 - by(t, 31.2, 1.7)), down = (apart - 12) / 78
        split.hipsPosition = V3(0, Skeleton.ankleHeight + 0.02 * down + leg * cos(apart * .pi / 180) + 0.04, -0.17)
        split.footL = FootTarget(position: V3(0.095, Skeleton.ankleHeight + 0.02 * down, -0.17 + leg * sin(apart * .pi / 180)), rotation: .turn(pitch: -65 * down))
        split.footR = FootTarget(position: V3(-0.085, Skeleton.ankleHeight + 0.04 * down, -0.17 - leg * sin(apart * .pi / 180)), rotation: .turn(pitch: 14 + 144 * down))
        let arch = bump(t, 29, of: 32, width: 1.0)
        split.spine = .turn(pitch: 2 - 9 * arch)
        split.chest = .turn(pitch: -5 - 10 * arch, yaw: -14 * down)
        split.head = .turn(pitch: -5 - 10 * arch, yaw: -34 * down)
        split.armL = clamp.armL
        split.armR = out.mixed(ArmTarget(0.30, 0.90, 0.06, elbow: V3(0.9, 0, -0.3)), by(t, 29, 0.9) - by(t, 30.6, 0.9))

        // Clean ways from one into the next.
        let landing = by(t, 27.9, 1.6), sweep = sin(.pi * landing)
        var p = clamp.mixed(sit, by(t, 17.0, 1.2)).mixed(hang, by(t, 21.0, 1.9) - by(t, 24.7, 1.5)).mixed(split, landing)
        // The back leg goes round the side, or the knee would have to pass through the floor.
        p.hipsPosition.y += 0.05 * sweep
        p.footR.position += V3(-0.42, 0.03, 0) * sweep
        p.footR.knee += V3(-1.2, 1.6, 0) * sweep
        p.rotateWhole(.turn(yaw: 90), about: .zero)
        p = walk.mixed(chair, by(t, 6.6, 1.2)).mixed(p, by(t, 10.6, 1.4)).mixed(walk, by(t, 32, 1.5))
        // The left leg drops and comes up again on the other side of the pole.
        p.footL.position += V3(-0.10, -0.33, -0.08) * sin(.pi * by(t, 10.6, 1.4))

        p.pole.amount = 1
        p.pole.at = poleSpot
        p.pole.left = grip(t, [(-1, 6.5, 1.52), (7.1, 9.7, 1.66), (10.2, 12.9, 1.66), (13.5, 14.5, 1.78), (15.0, 16.0, 1.93), (16.6, 19.2, 1.66), (21.0, 21.6, 0.55), (24.7, 26.5, high + 0.42), (27.1, 30.8, 0.86), (31.5, 40, 1.52)])
        p.pole.right = grip(t, [(6.5, 9.7, 1.28), (10.2, 13.9, 1.42), (14.5, 15.8, 1.80), (21.0, 21.6, 0.67), (24.7, 26.6, high + 0.24)])
        // The turn itself goes into `spin`, so that other moves can be mixed in halfway round.
        p.translate(Quat.turn(yaw: -turned).act(poleSpot))
        p.spin = turned
        return p
    }

    /// The hard ones, mostly upside down: Martini Spin, Straddle Spin, Invert, Outside Leg Hang, Inverted Crucifix,
    /// a turn onto the front for the Superman, and a slide down with the back against the pole.
    static func poleTricks(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 32)
        func round(_ t: Float) -> Float { 240 * smooth(t / 5.2) + 840 * smooth((t - 4) / 8) + 360 * smooth((t - 11) / 18) }
        let turned = round(t)
        var walk = poleWalk(b, e, t, left: [1, 3], right: [2, 4], round: round)
        walk.armL = ArmTarget(0.35, 0.15, 0.75, elbow: V3(0.2, -0.5, 1))
        let sway = sin(.pi * t / 2), up = Skeleton.ankleHeight

        // The pole is at the origin, straight ahead of them.
        // Martini Spin: one leg wrapped round the pole, the other straight out past it.
        var martini = Pose()
        martini.hipsPosition = V3(0, 0.98, -0.21)
        martini.hips = .turn(pitch: -20, roll: 3)
        martini.spine = .turn(pitch: 6)
        martini.chest = .turn(pitch: 2, yaw: -8)
        martini.head = .turn(pitch: -8, yaw: -26, roll: -4)
        martini.footL = FootTarget(position: V3(-0.02, 0.62, 0.09), rotation: .turn(pitch: 58), knee: V3(1.6, 0.6, 1.0))
        martini.footR = FootTarget(position: V3(-0.17, 1.16, 0.46), rotation: .turn(pitch: -20), knee: V3(0, 1.5, 0))
        martini.armL = ArmTarget(-0.20, 0.20, 0.72, elbow: V3(0.2, -0.4, 1.2))
        martini.armR = ArmTarget(-0.20, 0.20, 0.72, elbow: V3(0.7, -0.8, 0))

        // Straddle Spin: sitting in the air, both legs straight and wide apart.
        var straddle = martini
        straddle.hipsPosition = V3(0, 1.00, -0.29)
        straddle.hips = .turn(pitch: -24)
        straddle.spine = .turn(pitch: 10)
        straddle.chest = .turn(pitch: 4)
        straddle.head = .turn(pitch: -8, yaw: -12)
        straddle.footL = FootTarget(position: V3(0.58, 1.14, 0.18), rotation: .turn(pitch: -14, yaw: 45), knee: V3(0, 1.5, 0))
        straddle.footR = FootTarget(position: V3(-0.58, 1.14, 0.18), rotation: .turn(pitch: -14, yaw: -45), knee: V3(0, 1.5, 0))

        // Invert: tipped back until the hips are above the head, legs in a wide V on both sides of the pole.
        var invert = martini
        invert.hipsPosition = V3(0, 1.22, -0.12)
        invert.hips = .turn(pitch: -130)
        invert.spine = .turn(pitch: 28)
        invert.chest = .turn(pitch: 28)
        invert.head = .turn(pitch: -4)
        invert.footL = FootTarget(position: V3(0.62, 1.60, 0.08), rotation: .turn(pitch: -60, yaw: 80), knee: V3(0, 1, -1.5))
        invert.footR = FootTarget(position: V3(-0.62, 1.60, 0.08), rotation: .turn(pitch: -60, yaw: -80), knee: V3(0, 1, -1.5))

        // Outside Leg Hang: the pole in the crook of one knee, the other leg straight out in front, both hands free.
        var hang = Pose()
        hang.hipsPosition = V3(-0.02, 1.24, -0.16)
        hang.hips = .turn(pitch: -168, roll: 4 * sway)
        hang.spine = .turn(pitch: -9, roll: 3 * sway)
        hang.chest = .turn(pitch: -12, roll: 3 * sway)
        hang.head = .turn(pitch: -14)
        hang.footL = FootTarget(position: V3(-0.20, 1.40, 0.10), rotation: .turn(pitch: 40, yaw: -80), knee: V3(1.0, 2.6, 1.6))
        hang.footR = FootTarget(position: V3(-0.24, 1.32, -0.82), rotation: .turn(pitch: 150), knee: V3(0, -2.5, 0))
        let wide = by(t, 15.0, 0.9)
        hang.armL = ArmTarget(0.20, 0.55, 0.74, elbow: V3(0.8, -0.7, 0)).mixed(ArmTarget(0.86, 0.30, 0.22, elbow: V3(0.3, -0.2, -1)), wide)
        hang.armR = hang.armL

        // Inverted Crucifix: one straight line, the legs squeezing the pole, arms like a cross.
        var cross = Pose()
        cross.hipsPosition = V3(0, 1.05, -0.13)
        cross.hips = .turn(pitch: -176)
        cross.spine = .turn(pitch: -3)
        cross.chest = .turn(pitch: -5)
        cross.head = .turn(pitch: -10)
        cross.footL = FootTarget(position: V3(0.045, 1.78, 0.03), rotation: .turn(pitch: -120), knee: V3(0.4, 0, -1.5))
        cross.footR = FootTarget(position: V3(-0.045, 1.74, 0.00), rotation: .turn(pitch: -120), knee: V3(-0.4, 0, -1.5))
        cross.armL = ArmTarget(0.97, 0.06, 0.06, elbow: V3(0.3, -0.2, -1))
        cross.armR = cross.armL

        // Turning over: hands on the pole one above the other, knees tucked in while the hips go round.
        var tuck = Pose()
        tuck.hipsPosition = V3(0.02, 1.16, -0.19)
        tuck.hips = .turn(yaw: 90, roll: -150)
        tuck.spine = .turn(pitch: 10)
        tuck.chest = .turn(pitch: 6, yaw: 40)
        tuck.footL = FootTarget(position: V3(-0.10, 1.00, -0.10), rotation: .turn(pitch: 60, yaw: 40), knee: V3(-1, -1.6, -1))
        tuck.footR = FootTarget(position: V3(0.13, 1.30, -0.08), rotation: .turn(pitch: 60, yaw: 20), knee: V3(1, 1.6, -1))
        tuck.armL = ArmTarget(0.2, 0.3, 0.7, elbow: V3(0.7, -0.6, 0))
        tuck.armR = tuck.armL

        // Superman: flying face down, the pole between the thighs and one hand on it behind the back.
        var superman = Pose()
        let fly = by(t, 24.4, 1.6)
        superman.hipsPosition = V3(0, 1.22, -0.122)
        superman.hips = .turn(pitch: 84, yaw: 180)
        superman.spine = .turn(pitch: -16 - 3 * fly, yaw: -8)
        superman.chest = .turn(pitch: -18 - 4 * fly, yaw: -14)
        superman.head = .turn(pitch: -24 - 6 * fly, yaw: 8)
        superman.footL = FootTarget(position: V3(-0.055, 1.24 + 0.04 * fly, 0.63), rotation: .turn(pitch: 160, yaw: 180), knee: V3(0, -1.6, 0))
        superman.footR = FootTarget(position: V3(0.055, 1.28 + 0.04 * fly, 0.61), rotation: .turn(pitch: 160, yaw: 180), knee: V3(0, -1.6, 0))
        superman.armL = ArmTarget(0.30, 0.30, 0.60, elbow: V3(0.9, 0, -0.3)).mixed(ArmTarget(0.42, 0.88, 0.10, elbow: V3(0.9, 0, -0.3)), fly)
        superman.armR = ArmTarget(0.5, -0.5, -0.5, elbow: V3(0.8, 0, -0.6))

        // Down with the back along the pole, both hands above the head, soft knees when the feet arrive.
        var slide = Pose()
        let slid = by(t, 29.0, 2.0), height = 1.12 - 0.38 * slid + 0.05 * by(t, 30.2, 1.1), feet = max(up, height - 0.62)
        slide.hipsPosition = V3(0, height, -0.15)
        slide.hips = .turn(pitch: 4, yaw: 180)
        slide.spine = .turn(pitch: -4)
        slide.chest = .turn(pitch: -6)
        slide.head = .turn(pitch: -4, yaw: 22)
        slide.footL = FootTarget(position: V3(-0.10, feet, -0.19), rotation: .turn(pitch: 50 * (1 - slid), yaw: 190))
        slide.footR = FootTarget(position: V3(0.10, feet, -0.19), rotation: .turn(pitch: 50 * (1 - slid), yaw: 170))
        slide.armL = ArmTarget(0.2, 0.9, -0.1, elbow: V3(0.9, 0, 0.3))
        slide.armR = slide.armL.mixed(freeArm, by(t, 30.6, 1.0))
        slide.armL = slide.armL.mixed(walk.armL, by(t, 30.7, 0.9))

        var p = martini.mixed(straddle, by(t, 8.8, 1.3)).mixed(invert, by(t, 11.2, 1.7)).mixed(hang, by(t, 13.9, 1.4)).mixed(cross, by(t, 17.6, 1.5))
        p = p.mixed(tuck, by(t, 20.8, 1.5)).mixed(superman, by(t, 22.8, 1.7)).mixed(slide, by(t, 27.2, 1.6))
        // Close to the pole while tipping over, or the arms would be too short.
        p.hipsPosition.z += 0.05 * sin(.pi * by(t, 11.2, 1.7)) + 0.022 * sin(.pi * by(t, 22.8, 1.7))
        // To get hold of the pole again they curl up to it, like in a sit-up.
        let curl = by(t, 16.0, 1.1) - by(t, 18.1, 1.1) + by(t, 19.5, 1.1) - by(t, 21.0, 1.5)
        p.spine *= .turn(pitch: 38 * curl)
        p.chest *= .turn(pitch: 40 * curl)
        // A leg goes round the pole on its way, never through it.
        p.footL.position += V3(0.30, -0.26, 0) * sin(.pi * by(t, 5.6, 1.4)) + V3(0.12, 0, 0.20) * sin(.pi * by(t, 17.6, 1.5))
        p.rotateWhole(.turn(yaw: 90), about: .zero)
        p = walk.mixed(p, by(t, 5.6, 1.4)).mixed(walk, by(t, 32, 1.5))

        p.pole.amount = 1
        p.pole.at = poleSpot
        p.pole.left = grip(t, [(-1, 4.2, 1.52), (4.8, 10.0, 1.62), (10.6, 13.3, 1.18), (15.9, 17.4, 1.04), (19.4, 21.9, 1.00), (26.9, 29.9, height + 0.70), (31.95, 40, 1.52)])
        p.pole.right = grip(t, [(5.6, 9.2, 1.32), (9.8, 13.8, 1.32), (15.8, 17.5, 1.18), (19.3, 20.8, 1.18), (21.4, 25.9, 1.36), (26.5, 29.4, height + 0.60)])
        p.translate(Quat.turn(yaw: -turned).act(poleSpot))
        p.spin = turned
        return p
    }

    // MARK: Hips

    /// Hands on the hips, which swing as far as they go on every beat, then draw whole circles.
    static func hipCircles(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 8), s = cos(.pi * b), forth = sin(.pi * b), circle = by(t, 4.6, 1.2) - by(t, 8, 1.0), swing = 1 - circle
        p.hipsPosition = V3((0.115 - 0.015 * circle) * s * e, 0.768 - 0.016 * hit(b) * swing, -0.085 * forth * circle * e)
        p.hips = .turn(pitch: 11 * forth * circle * e, yaw: 7 * forth * swing, roll: (15 - 3 * circle) * s * e)
        // The shoulders stay where they are, which is what makes it look like hips.
        p.spine = .turn(pitch: 2 - 10 * forth * circle * e, yaw: -5 * forth * swing, roll: -2 * s * e)
        p.chest = .turn(pitch: -3, roll: -9 * s * e)
        p.head = .turn(pitch: -3, yaw: 5 * s, roll: -2 * s)
        p.footL = foot(0.155, 0.024 * max(0, -s) * swing, 0, yaw: 18, pitch: 16 * max(0, -s) * swing)
        p.footR = foot(-0.155, 0.024 * max(0, s) * swing, 0, yaw: -18, pitch: 16 * max(0, s) * swing)
        // The hands go where the hips go.
        let ride = 0.05 * s * e, onHip = ArmTarget.onHip
        p.armL = ArmTarget(onHip.hand.x + ride, onHip.hand.y + 0.03 * s, onHip.hand.z - 0.12 * forth * circle, elbow: onHip.elbow)
        p.armR = ArmTarget(onHip.hand.x - ride, onHip.hand.y - 0.03 * s, onHip.hand.z - 0.12 * forth * circle, elbow: onHip.elbow)
        return alternating(b, every: 8, p)
    }
}
