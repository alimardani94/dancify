import Foundation
import simd

/// A quick response to being poked, laid over whatever the dancer is doing.
struct Reaction: Sendable {
    let joint: Joint
    /// +1 when poked on the dancer's own left, -1 on their right.
    let side: Float
    private(set) var time: Float = 0
    static let length: Float = 1.3

    init(joint: Joint, side: Float) {
        self.joint = joint
        self.side = side
    }

    var isOver: Bool { time >= Self.length }
    var expression: Expression {
        switch joint {
        case .head, .neck: time < 0.45 ? .scared : .happy
        default: .happy
        }
    }

    mutating func advance(_ dt: Float) { time += dt }

    func apply(to p: inout Pose) {
        let t = time, fade = 1 - smooth((t - 0.75) / 0.5)
        // The body gives way first, then springs back past its place and settles.
        let push = exp(-5 * t) * cos(13 * t) * min(1, t / 0.05), hold = smooth(t / 0.2) * fade
        switch joint {
        case .head, .neck:
            p.head = p.head * .turn(pitch: -9 * push, yaw: -side * 14 * hold, roll: side * 16 * push)
            p.chest = p.chest * .turn(roll: side * 5 * push)
            // Rubs the sore spot.
            let rub = ArmTarget(0.10, 0.60 + 0.03 * sin(t * 18), 0.20, elbow: V3(1, -0.2, 0.3))
            if side > 0 { p.armL = p.armL.mixed(rub, hold) } else { p.armR = p.armR.mixed(rub, hold) }
        case .handL, .foreL, .armL, .handR, .foreR, .armR:
            // Waves back.
            let isLeft = [.handL, .foreL, .armL].contains(joint)
            let wave = ArmTarget(0.32 + 0.16 * sin(t * 15), 0.72, 0.22, elbow: V3(1, -0.5, 0))
            if isLeft { p.armL = p.armL.mixed(wave, hold) } else { p.armR = p.armR.mixed(wave, hold) }
            p.head = p.head * .turn(yaw: (isLeft ? 10 : -10) * hold, roll: (isLeft ? 7 : -7) * hold)
        case .legL, .shinL, .footL, .legR, .shinR, .footR:
            // Hops off that foot.
            let up = 0.13 * hold * max(0, sin(min(t / 0.7, 1) * .pi)), isLeft = [.legL, .shinL, .footL].contains(joint)
            if isLeft { p.footL.position += V3(0.02, up, -0.05 * hold) } else { p.footR.position += V3(-0.02, up, -0.05 * hold) }
            p.hipsPosition += V3((isLeft ? -0.03 : 0.03) * hold, 0, 0)
            p.head = p.head * .turn(pitch: 14 * hold)
        default:
            // Ticklish: curls towards the poke and wriggles.
            let wriggle = sin(t * 24) * hold
            p.hipsPosition.x -= side * 0.05 * hold
            p.spine = p.spine * .turn(pitch: 7 * hold, yaw: 4 * wriggle, roll: -side * 9 * hold - side * 6 * push)
            p.head = p.head * .turn(pitch: -6 * hold, roll: side * 8 * hold)
            let guarding = ArmTarget(0.02, -0.34, 0.42, elbow: V3(1, -0.4, -0.2))
            if side > 0 { p.armL = p.armL.mixed(guarding, hold) } else { p.armR = p.armR.mixed(guarding, hold) }
        }
    }
}
