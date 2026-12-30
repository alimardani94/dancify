import Foundation
import simd

/// Gives authored poses some body: weight over the standing foot, drums felt in the knees and
/// neck, and hands and head that trail a moment behind the hips instead of moving in lockstep.
struct NaturalMotion: Sendable {
    private struct Spring: Sendable {
        var value: V3
        var speed = V3.zero
        mutating func follow(_ target: V3, stiffness w: Float, damping z: Float, _ dt: Float) {
            let steps = max(1, Int((dt * w / 0.25).rounded(.up))), h = dt / Float(steps)
            for _ in 0..<steps {
                speed += ((target - value) * w * w - speed * 2 * z * w) * h
                value += speed * h
            }
        }
    }

    /// Swings an elbow round the line from shoulder to hand. Left to the pose alone, an elbow snaps
    /// to the other side whenever the arm passes through the direction it points in.
    private struct Elbow: Sendable {
        var bend: V3
        var speed: Float = 0

        init(_ arm: ArmTarget) { bend = Self.across(arm.elbow, simd_normalize(arm.hand + V3(0, 1e-4, 0))) ?? V3(0, 0, -1) }

        private static func across(_ v: V3, _ axis: V3) -> V3? {
            let flat = v - axis * dot(v, axis)
            return length_squared(flat) > 1e-5 ? simd_normalize(flat) : nil
        }

        mutating func follow(_ arm: ArmTarget, stiffness w: Float, _ dt: Float) -> V3 {
            let axis = simd_normalize(arm.hand + V3(0, 1e-4, 0))
            let now = Self.across(bend, axis) ?? Self.across(arm.elbow, axis) ?? bend
            // The nearer the wanted direction is to the arm itself, the less it means.
            let flat = arm.elbow - axis * dot(arm.elbow, axis)
            let say = min(1, simd_length(flat) / max(simd_length(arm.elbow), 1e-4) * 2)
            let goal = Self.across(arm.elbow, axis) ?? now
            let angle = atan2(dot(cross(now, goal), axis), dot(now, goal)) * say
            let steps = max(1, Int((dt * w / 0.25).rounded(.up))), h = dt / Float(steps)
            var turned: Float = 0
            for _ in 0..<steps {
                speed += ((angle - turned) * w * w - speed * 2 * w) * h
                turned += speed * h
            }
            bend = Quat(angle: turned, axis: axis).act(now)
            return bend
        }
    }

    /// Seconds to look ahead, so that what trails behind still lands on the beat.
    static let lead = 0.035

    /// Let a turn start at the hips. Use a direction rather than a yaw angle so a
    /// turn across 360 degrees doesn't kick the shoulders in the opposite direction.
    private var pelvis: Spring?
    private var facing: Spring?
    private var handL: Spring?
    private var handR: Spring?
    private var elbowL = Elbow(.hanging)
    private var elbowR = Elbow(.hanging)
    private var chest = Quat.identity
    private var head = Quat.identity
    private var time: Float

    init(seed: UInt64) { time = Float(seed % 211) }

    /// Forgets the motion so far, for when something other than dancing moved the body.
    mutating func reset() {
        handL = nil; handR = nil
        pelvis = nil; facing = nil
    }

    private mutating func counterbalance(_ p: inout Pose, support: Float, snappy: Bool, dt: Float) {
        let turn = Quat.turn(yaw: p.spin) * p.hips
        let forward = turn.act(V3(0, 0, 1))
        guard var centre = pelvis, var direction = facing, support > 0, dt > 0, dt < 0.12,
              distance(centre.value, p.hipsPosition) < 0.35 else {
            pelvis = Spring(value: p.hipsPosition)
            facing = Spring(value: forward)
            return
        }
        centre.follow(p.hipsPosition, stiffness: 25, damping: 0.84, dt)
        direction.follow(forward, stiffness: 31, damping: 0.86, dt)
        pelvis = centre
        facing = direction

        // Counter the lateral transfer with a small bend through the lower spine.
        // The head compensates for part of the lean, keeping the gaze steadier.
        let lag = p.hips.inverse.act(centre.value - p.hipsPosition)
        let gain: Float = support * (snappy ? 0.38 : 1)
        let roll = -gain * min(3.8, max(-3.8, lag.x * 58))
        let pitch = gain * min(2.6, max(-2.6, lag.z * 45))
        let twist = gain * min(6, max(-6, cross(forward, direction.value).y * 16))
        p.spine = p.spine * .turn(pitch: pitch, yaw: twist * 0.4, roll: roll)
        p.chest = p.chest * .turn(yaw: twist * 0.6)
        p.head = p.head * .turn(pitch: -pitch * 0.6, yaw: -twist * 0.35, roll: -roll * 0.65)
    }

    mutating func apply(_ target: Pose, feel: MusicFeel, isSnappy: Bool, isRecorded: Bool = false, _ dt: Float) -> Pose {
        time += dt
        var p = target
        // A real dancer already has weight and follow-through; only smooth the joins.
        if isRecorded {
            pelvis = nil; facing = nil
            p.keepFeetDown()
            return settle(p, hands: 60, damping: 1, elbows: 40, chest: 90, head: 60, dt)
        }

        // A freeze, inversion or pole hold gets its balance from the choreography.
        let up = p.hips.act(V3(0, 1, 0)).y
        let upright = smooth((up - 0.15) / 0.55) * (1 - max(p.palms, p.pole.amount))
        let planted = 1 - smooth((min(p.footL.position.y, p.footR.position.y) - Skeleton.ankleHeight - 0.025) / 0.08)
        let support = planted * upright
        p.hipsPosition.y -= 0.020 * feel.kick * support
        p.spine = p.spine * .turn(pitch: 2.5 * feel.kick * support)
        p.head = p.head * .turn(pitch: 5 * feel.kick * upright)
        p.armL.hand.y += 0.018 * feel.hat * upright
        p.armR.hand.y += 0.018 * feel.hat * upright

        // Nobody holds their head perfectly still or repeats a move exactly.
        let drift = sin(time * 0.61) * sin(time * 0.37 + 1) * upright, nod = sin(time * 0.83 + 2) * upright
        p.head = .turn(pitch: 1.5 * nod, yaw: 7 * drift, roll: 1.5 * drift) * p.head
        p.chest = p.chest * .turn(yaw: 2 * drift, roll: 0.8 * nod)

        // The body leans over whichever foot is carrying it.
        let left = p.footL.position, right = p.footR.position
        let lifted = left.y - right.y
        let carry = smooth(abs(lifted) / 0.12) * 0.30 * support
        let over = lifted > 0 ? right : left
        p.hipsPosition.x += (over.x - p.hipsPosition.x) * carry
        p.hipsPosition.z += (over.z - p.hipsPosition.z) * carry * 0.6
        if support > 0 { p.keepFeetDown() }
        counterbalance(&p, support: support, snappy: isSnappy, dt: dt)

        return isSnappy ? settle(p, hands: 70, damping: 1, elbows: 45, chest: 90, head: 90, dt)
            : settle(p, hands: 27, damping: 0.68, elbows: 20, chest: 38, head: 20, dt)
    }

    /// Lets hands, elbows, chest and head catch up with the pose, each at its own rate.
    private mutating func settle(_ target: Pose, hands w: Float, damping z: Float, elbows: Float, chest c: Float, head h: Float, _ dt: Float) -> Pose {
        var p = target
        guard handL != nil, handR != nil else {
            handL = Spring(value: p.armL.hand)
            handR = Spring(value: p.armR.hand)
            elbowL = Elbow(p.armL)
            elbowR = Elbow(p.armR)
            chest = p.chest
            head = p.head
            return p
        }
        handL!.follow(p.armL.hand, stiffness: w, damping: z, dt)
        handR!.follow(p.armR.hand, stiffness: w, damping: z, dt)
        p.armL.hand = mix(handL!.value, target.armL.hand, t: target.palms)
        p.armR.hand = mix(handR!.value, target.armR.hand, t: target.palms)
        p.armL.elbow = elbowL.follow(p.armL, stiffness: elbows, dt)
        p.armR.elbow = elbowR.follow(p.armR, stiffness: elbows, dt)
        chest = simd_slerp(chest, p.chest, 1 - exp(-dt * c)).normalized
        head = simd_slerp(head, p.head, 1 - exp(-dt * h)).normalized
        let anchored = max(target.palms, target.pole.amount)
        p.chest = simd_slerp(chest, target.chest, anchored)
        p.head = simd_slerp(head, target.head, anchored)
        return p
    }
}

private extension Pose {
    /// Bends the knees just enough that a planted foot is never pulled off the floor.
    mutating func keepFeetDown() {
        for (side, foot) in [(Float(1), footL), (-1, footR)] {
            let lift = foot.position.y - Skeleton.ankleHeight
            guard lift < 0.05 else { continue }
            let hip = hipsPosition + hips.act(V3(side * 0.09, -0.04, 0))
            let across = SIMD2(hip.x - foot.position.x, hip.z - foot.position.z)
            let reach: Float = 0.713
            let top = foot.position.y + max(0.1, reach * reach - simd_length_squared(across)).squareRoot()
            let excess = hip.y - top
            if excess > 0 { hipsPosition.y -= excess * smooth((0.05 - lift) / 0.03) }
        }
    }
}
