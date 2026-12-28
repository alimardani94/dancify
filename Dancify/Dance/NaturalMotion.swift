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

    private var handL: Spring?
    private var handR: Spring?
    private var elbowL = Elbow(.hanging)
    private var elbowR = Elbow(.hanging)
    private var chest = Quat.identity
    private var head = Quat.identity
    private var time: Float

    init(seed: UInt64) { time = Float(seed % 211) }

    /// Forgets the motion so far, for when something other than dancing moved the body.
    mutating func reset() { handL = nil; handR = nil }

    mutating func apply(_ target: Pose, feel: MusicFeel, isSnappy: Bool, isRecorded: Bool = false, _ dt: Float) -> Pose {
        time += dt
        var p = target
        // A real dancer already has weight and follow-through; only smooth the joins.
        if isRecorded { p.keepFeetDown(); return settle(p, hands: 60, damping: 1, elbows: 40, chest: 90, head: 60, dt) }

        // Knees give and the head nods on each kick; hats flick the shoulders.
        p.hipsPosition.y -= 0.020 * feel.kick
        p.spine = p.spine * .turn(pitch: 2.5 * feel.kick)
        p.head = p.head * .turn(pitch: 5 * feel.kick)
        p.armL.hand.y += 0.018 * feel.hat
        p.armR.hand.y += 0.018 * feel.hat

        // Nobody holds their head perfectly still or repeats a move exactly.
        let drift = sin(time * 0.61) * sin(time * 0.37 + 1), nod = sin(time * 0.83 + 2)
        p.head = .turn(pitch: 1.5 * nod, yaw: 7 * drift, roll: 1.5 * drift) * p.head
        p.chest = p.chest * .turn(yaw: 2 * drift, roll: 0.8 * nod)

        // The body leans over whichever foot is carrying it.
        let left = p.footL.position, right = p.footR.position
        let lifted = left.y - right.y
        // On a pole the hands carry it.
        let carry = smooth(abs(lifted) / 0.12) * 0.30 * (1 - max(p.pole.left.amount, p.pole.right.amount))
        let over = lifted > 0 ? right : left
        p.hipsPosition.x += (over.x - p.hipsPosition.x) * carry
        p.hipsPosition.z += (over.z - p.hipsPosition.z) * carry * 0.6
        p.keepFeetDown()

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
        p.armL.hand = handL!.value
        p.armR.hand = handR!.value
        p.armL.elbow = elbowL.follow(p.armL, stiffness: elbows, dt)
        p.armR.elbow = elbowR.follow(p.armR, stiffness: elbows, dt)
        chest = simd_slerp(chest, p.chest, 1 - exp(-dt * c)).normalized
        head = simd_slerp(head, p.head, 1 - exp(-dt * h)).normalized
        p.chest = chest
        p.head = head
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
