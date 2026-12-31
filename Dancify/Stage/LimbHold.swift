import Foundation
import simd

/// Somebody has a dancer by an arm or a leg. The limb goes where the hand goes and the rest of the body makes up
/// for it: it stays on the other foot for as long as the limb is long enough, and is taken along after that.
/// Lifted well off the floor by a leg, the body slowly swings down until the head is lowest. No UI in here.
struct LimbHold: Sendable {
    let joint: Joint
    let isLeg: Bool
    /// +1 for the dancer's left.
    let side: Float
    /// Where the limb has to end up, in metres from the floor point.
    private(set) var target = V3.zero

    /// How the limb points on the screen: 0 is down, positive to the right.
    private var angle: Float?
    /// How far in front of the body it is.
    private var depth: Float
    private var hips: Spring
    private var tilt = Spring(value: .zero)
    private var clock: Float = 0
    /// 0 is upright, 1 hanging head down from a leg.
    private var over = Spring(value: .zero)
    private var overWay: Float = 1
    /// Radians the body has been turned over by.
    var turned: Float { overWay * over.value.x * (.pi - 0.2) }

    private struct Spring: Sendable {
        var value: V3
        var speed = V3.zero
        mutating func follow(_ goal: V3, _ w: Float, _ dt: Float) {
            for _ in 0..<2 {
                speed += ((goal - value) * w * w - speed * 2 * w) * (dt / 2)
                value += speed * (dt / 2)
            }
        }
    }

    /// nil for the parts that carry the whole body.
    init?(_ joint: Joint, pose: Pose, skeleton: Skeleton) {
        switch joint {
        case .footL, .shinL: isLeg = true; side = 1
        case .footR, .shinR: isLeg = true; side = -1
        case .handL, .foreL: isLeg = false; side = 1
        case .handR, .foreR: isLeg = false; side = -1
        default: return nil
        }
        self.joint = joint
        depth = skeleton.solve(pose)[joint].z
        target = skeleton.solve(pose)[joint]
        var p = pose
        p.applySpin()
        hips = Spring(value: p.hipsPosition)
    }

    /// What else is going on around the body.
    struct Around: Sendable {
        /// Metres off the floor.
        var lift: Float = 0
        /// Where the hand is, in metres above the floor.
        var hand: Float = 0
        /// Metres a second across the screen.
        var speed: Float = 0
        /// The body's weight pulls it down.
        var hasWeight = true
        var facing: Float = 0
        /// Radians, swinging from the hand.
        var swing: Float = 0
        var life: Float = 0
        /// What lags behind, in metres on the screen.
        var flop = SIMD2<Float>.zero
    }

    /// How far a limb goes in a direction, in radians: `out` from the body, `ahead` in front of it.
    private func limit(out: Float, ahead: Float) -> Float {
        let share = max(smooth(max(0, out) * 1.4), smooth(max(0, ahead) * 1.4), 0.5 * smooth(max(0, -ahead) * 1.4))
        return (isLeg ? 24 + 68 * share : 48 + 124 * share) * .pi / 180
    }

    /// `want` is where the hand has the joint, in metres from the floor point; its depth is up to the dancer.
    mutating func pose(want: SIMD2<Float>, _ around: Around, skeleton: Skeleton, _ dt: Float) -> Pose {
        clock += dt
        let scale = skeleton.hipHeight / Skeleton.referenceHipHeight, air = smooth(around.lift / scale / 0.14), floor = 1 - air
        let turn = Quat.turn(yaw: around.facing), life = around.life, brace = smooth(clock / 0.40)
        let ankle = V3(0, skeleton.ankle - Skeleton.ankleHeight * scale, 0)
        let w = V3(want.x, want.y, 0) / scale
        /// Wobbles for balance, less once they are used to it.
        let effort = 0.35 + 0.65 * exp(-clock * 0.6), wobble = sin(life * 5.1) * effort, wobble2 = sin(life * 3.7 + 1) * effort

        // The other foot takes the weight, a little further out. Off the floor it hangs, and swings.
        let across = around.flop.x * cos(around.facing * .pi / 180), ahead = around.flop.x * sin(around.facing * .pi / 180)
        let shuffle = min(1, abs(around.speed) / 1.2) * floor
        func standing(_ s: Float) -> FootTarget {
            let hurry = max(0, sin(life * 15 + (s > 0 ? 0 : .pi)))
            let down = FootTarget(position: V3(s * (0.11 + 0.07 * brace), Skeleton.ankleHeight + 0.03 * sin(.pi * brace) + 0.05 * hurry * shuffle, 0.01), rotation: .turn(yaw: 14 * s))
            let hangs = FootTarget(position: V3(s * 0.10 + across, 0.15 + max(-0.04, around.flop.y * 0.5) + 0.02 * wobble, 0.03 + ahead + 0.04 * wobble2), rotation: .turn(pitch: 26, yaw: 8 * s))
            return down.mixed(hangs, air)
        }
        // Which way the leg goes up is the way the body goes over.
        let right = turn.inverse.act(V3(1, 0, 0))
        let outward = limit(out: side * right.x, ahead: right.z), inward = limit(out: -side * right.x, ahead: -right.z)
        if over.value.x < 0.02 { overWay = outward >= inward ? 1 : -1 }
        // There has to be room for the whole body under the hand. It takes about a second, and less on the way back.
        let high = isLeg && around.hasWeight ? air * smooth((around.hand / scale - 1.15) / 0.60) : 0
        over.follow(V3(high, 0, 0), high >= over.value.x ? 3.4 : 6, dt)
        let u = min(max(over.value.x, 0), 1)

        var p = Pose()
        p.footL = standing(1)
        p.footR = standing(-1)
        let balance = ArmTarget(0.72, -0.18 + 0.12 * wobble, 0.26, elbow: V3(0.4, -0.7, -0.5)), other = ArmTarget(0.72, -0.18 - 0.12 * wobble, 0.26, elbow: V3(0.4, -0.7, -0.5))
        p.armL = balance
        p.armR = other
        p.armL.hand += V3(across, around.flop.y, ahead)
        p.armR.hand += V3(-across, around.flop.y, ahead)
        if u > 0 {
            // The arms fall past the head.
            p.armL = p.armL.mixed(ArmTarget(0.34 + across, 0.84 + 0.06 * wobble, 0.18), u)
            p.armR = p.armR.mixed(ArmTarget(0.34 - across, 0.84 - 0.06 * wobble, 0.18), u)
        }

        // Where the pelvis goes, seen on the screen.
        let stand = turn.act(V3(-side * (0.11 + 0.07 * brace), 0, 0)).x, lean: Float
        var centre = V3(0.012 * wobble2, 0.80, 0)
        if isLeg {
            let foot = joint == .footL || joint == .footR
            // A foot that slides out over the floor takes the hips down with it, like the start of the splits; a raised one leaves them over the other foot.
            let low = foot ? 1 - smooth((w.y - 0.12) / 0.45) : 0, reach: Float = 0.70
            centre.x += simd_mix(stand * 0.55, min(max((w.x + stand) / 2, -0.34), 0.34), low)
            func top(_ x: Float, _ y: Float) -> Float { y + 0.04 + max(0.02, reach * reach - (centre.x - x) * (centre.x - x)).squareRoot() }
            centre.y = max(0.46, min(centre.y, top(stand, Skeleton.ankleHeight), foot && w.y < 0.6 ? top(w.x, w.y) : 1))
            lean = max(0, abs(angle ?? 0) - 0.35) * 0.36 * ((angle ?? 0) < 0 ? -1 : 1)
        } else {
            let pull = w.x - centre.x, far = smooth((abs(pull) - 0.45) / 0.35) * (pull < 0 ? -1 : 1)
            centre.x += 0.07 * far
            centre.y -= 0.03 * abs(far)
            lean = -0.16 * far * floor
        }
        hips.follow(mix(centre, V3(0, 0.84 + 0.20 * u, 0), t: air), 15, dt)
        tilt.follow(V3(lean * (1 - u), 0, 0), 12, dt)
        p.hipsPosition = V3(0, hips.value.y, 0)
        let look = (angle ?? 0) * 12 * (1 - u)
        p.spine = .turn(roll: 2 * wobble)
        p.head = .turn(pitch: 8 * smooth(1 - w.y), yaw: look + 5 * sin(life * 1.7))
        p.spin = around.facing
        p.applySpin()
        p.hipsPosition.x += hips.value.x
        // Leans across the screen, whichever way they face, and keeps the head up.
        let axis = V3(0, 0, 1), swing = around.swing * air * (1 - 2 * u), roll = tilt.value.x + swing + turned
        p.hips = (Quat(angle: roll, axis: axis) * p.hips).normalized
        let upright = turn.inverse.act(axis)
        p.head = Quat(angle: -0.65 * tilt.value.x, axis: upright) * p.head
        if air > 0 || u > 0 {
            // The hanging leg swings along with the hips.
            // Head down, it falls open to the side with the knee bent.
            let q = Quat(angle: swing + 0.64 * turned, axis: axis), pivot = p.hipsPosition
            for foot in [\Pose.footL, \Pose.footR] {
                p[keyPath: foot].position = pivot + q.act(p[keyPath: foot].position - pivot) * (1 - 0.20 * u) + turn.act(V3(0, 0, 0.16 * u))
                p[keyPath: foot].rotation = (q * p[keyPath: foot].rotation).normalized
            }
        }

        // Now the limb itself.
        let solved = skeleton.solve(p), root = solved[isLeg ? (side > 0 ? .legL : .legR) : (side > 0 ? .armL : .armR)]
        let isEnd = [Joint.footL, .footR, .handL, .handR].contains(joint)
        let first = isLeg ? skeleton.thigh : skeleton.upperArm, second = isLeg ? skeleton.shin : skeleton.foreArm, whole = isEnd ? first + second : first
        let d = SIMD2(want.x - root.x, want.y - root.y)
        // Counted on from where it was, so that going round overhead doesn't throw it to the other side.
        let raw = length(d) > 0.02 ? atan2(d.x, -d.y) : angle ?? 0
        var a = angle.map { $0 + remainder(raw - $0, 2 * .pi) } ?? raw
        // Turned over, the leg points up to the hand.
        let most = overWay > 0 ? outward + (.pi - outward) * u : outward - (outward + 0.95 * .pi) * u
        let least = overWay > 0 ? -inward + (inward + 0.95 * .pi) * u : -inward - (.pi - inward) * u
        a = min(max(a, least), most)
        // The body sinks until it hangs from the limb.
        let sag = around.hasWeight ? air * (1 - exp(-dt * 5)) : 0
        a += ((overWay > 0 ? most : least) - a) * sag
        // The far end of a long drag can arrive in one go; the limb still takes a moment to get there.
        let quickest: Float = isLeg ? 8.5 : 12
        if let angle { a = angle + min(max(a - angle, -dt * quickest), dt * quickest) }
        angle = a

        // In front of the body when it crosses over, and otherwise beside it.
        let natural = root.z + turn.act(V3(0, 0, 0.05 + 0.22 * smooth(-a * side * (right.x < 0 ? -1 : 1) * 2.5))).z
        depth += (natural - depth) * (1 - exp(-dt * 5))
        let z = min(max(depth - root.z, -0.6 * whole), 0.6 * whole), longest = (0.985 * 0.985 * whole * whole - z * z).squareRoot()
        var far = isEnd ? min(max(length(d), 0.32 * whole), longest) : longest
        far += (longest - far) * sag
        let way = V3(sin(a), -cos(a), 0)
        target = root + way * far + V3(0, 0, z)
        guard isLeg else {
            pin(&p, skeleton)
            return p
        }
        // Nobody's foot goes through the floor.
        if around.hasWeight { target.y = max(target.y, (isEnd ? skeleton.ankle : skeleton.ankle + 0.1) - around.lift) }
        var end = target, hint = V3.zero, bent = a
        if !isEnd {
            // Held by the thigh, the rest hangs from the knee.
            let b = a * 0.42
            bent = b
            end = target + V3(sin(b), -cos(b), 0) * second
            if around.hasWeight { end.y = max(end.y, skeleton.ankle - around.lift) }
            hint = way * 5
        }
        let along = simd_normalize(end - root), raised = smooth(abs(a) * 1.3)
        let foot = FootTarget(position: (end - ankle) / scale, rotation: (Quat(from: V3(sin(bent), -cos(bent), 0), to: along) * Quat(angle: bent, axis: axis) * turn * .turn(pitch: 24 * raised, yaw: 10 * side)).normalized, knee: hint)
        if side > 0 { p.footL = foot } else { p.footR = foot }
        return p
    }

    /// Puts the limb exactly where the hand has it, whatever the rest of the body is still doing.
    func pin(_ p: inout Pose, _ skeleton: Skeleton) {
        p.applySpin()
        if isLeg {
            guard joint == .footL || joint == .footR else { return }
            let scale = skeleton.hipHeight / Skeleton.referenceHipHeight
            let at = (target - V3(0, skeleton.ankle - Skeleton.ankleHeight * scale, 0)) / scale
            if side > 0 { p.footL.position = at } else { p.footR.position = at }
            return
        }
        let arm = side > 0 ? \Pose.armL : \Pose.armR, root: Joint = side > 0 ? .armL : .armR, mirror = V3(side, 1, 1), reach = skeleton.upperArm + skeleton.foreArm
        // The shoulder moves with the arm, so this takes a few goes.
        for _ in 0..<4 {
            let s = skeleton.solve(p), chest = s.rotation[Joint.chest.rawValue].inverse
            p[keyPath: arm].hand = chest.act(target - s[root]) * mirror / reach
        }
        // Seen from the front, an elbow points down and out until the arm is up.
        let up = smooth(p[keyPath: arm].hand.y + 0.4)
        p[keyPath: arm].elbow = mix(V3(0.5, -0.8, -0.5), V3(1, 0, -0.3), t: up)
    }
}
