import Foundation
import simd

/// Where somebody was clicked. Finer than the joints, which only say what to hold on to.
enum Spot: CaseIterable, Sendable {
    case crown, face, shoulder, arm, hand, chest, belly, waist, back, hips, thigh, knee, foot

    /// `point` is on the screen, on or near the part that hangs from `joint`; `screen` says where a place on the body is seen.
    /// The side is +1 for the dancer's own left and -1 for their right.
    static func touched(_ joint: Joint, at point: SIMD2<Double>, body: SolvedPose, headSize: Float, screen: (V3) -> SIMD2<Double>) -> (spot: Spot, side: Float) {
        /// How far along from one place to another, 0…1.
        func along(_ a: V3, _ b: V3) -> Double {
            let from = screen(a), way = screen(b) - from
            return min(max(dot(point - from, way) / max(length_squared(way), 1e-6), 0), 1)
        }
        let isAway = body.rotation[Joint.chest.rawValue].act(V3(0, 0, 1)).z < -0.25
        // Seen from the side the shoulders are behind each other, and it is the nearer one that was clicked.
        let left = screen(body[.armL]), right = screen(body[.armR]), across = left - right, metre = length(screen(V3(0, 1, 0)) - screen(.zero))
        let out = dot(point - screen(body[.chest]), across) / max(length_squared(across), 1e-6)       // ±0.5 at the shoulders
        let side: Float = length(across) < 0.12 * metre ? (body[.armL].z >= body[.armR].z ? 1 : -1) : out >= 0 ? 1 : -1

        switch joint {
        case .neck, .head:
            let top = body[.head] + body.rotation[Joint.head.rawValue].act(V3(0, 0.30 * headSize, 0))
            return (isAway || along(body[.head], top) > 0.62 ? .crown : .face, side)
        case .armL: return (along(body[.armL], body[.foreL]) < 0.35 ? .shoulder : .arm, 1)
        case .armR: return (along(body[.armR], body[.foreR]) < 0.35 ? .shoulder : .arm, -1)
        case .foreL, .handL: return (.hand, 1)
        case .foreR, .handR: return (.hand, -1)
        case .legL, .shinL, .footL: return (leg(along(body[.legL], body[.shinL]), along(body[.shinL], body[.footL])), 1)
        case .legR, .shinR, .footR: return (leg(along(body[.legR], body[.shinR]), along(body[.shinR], body[.footR])), -1)
        case .hips, .spine, .chest:
            let up = along(body[.hips], body[.neck])
            if up < 0.15 { return (.hips, side) }
            if isAway { return (.back, side) }
            if up > 0.55 { return (.chest, side) }
            return (length(across) > 0.12 * metre && abs(out) < 0.24 ? .belly : .waist, side)
        }
    }

    private static func leg(_ thigh: Double, _ shin: Double) -> Spot { shin > 0.5 ? .foot : thigh > 0.72 ? .knee : .thigh }
}

/// A quick response to being clicked, laid over whatever the dancer is doing. Every part of the body has its own.
struct Reaction: Sendable {
    let spot: Spot
    /// +1 when clicked on the dancer's own left, -1 on their right.
    let side: Float
    private(set) var time: Float = 0
    /// 1…0 once something else has taken over.
    private var share: Float = 1
    private var isLeaving = false
    static let length: Float = 1.4

    init(_ spot: Spot, side: Float) {
        self.spot = spot
        self.side = side
    }

    var isOver: Bool { time >= Self.length || share <= 0 }
    var expression: Expression {
        switch spot {
        case .face, .chest, .back, .knee, .foot: time < 0.45 ? .scared : .happy
        default: .happy
        }
    }

    mutating func advance(_ dt: Float) {
        time += dt
        if isLeaving { share = max(0, share - dt / 0.4) }
    }

    /// Makes room for the next one without a jump.
    mutating func leave() { isLeaving = true }

    func apply(to p: inout Pose, on body: Skeleton) {
        let t = time, share = smooth(share), fade = (1 - smooth((t - 0.85) / 0.5)) * share
        // The body gives way first, then springs back past its place and settles.
        let push = 1.5 * exp(-5 * t) * sin(13 * t) * smooth(t / 0.08) * share, hold = smooth(t / 0.3) * fade
        /// The arm on the side that was clicked, and the other one.
        func near(_ arm: ArmTarget, _ k: Float) { if side > 0 { p.armL = p.armL.mixed(arm, k) } else { p.armR = p.armR.mixed(arm, k) } }
        func far(_ arm: ArmTarget, _ k: Float) { if side > 0 { p.armR = p.armR.mixed(arm, k) } else { p.armL = p.armL.mixed(arm, k) } }
        /// The wrist next to a place on the head, however long the arms are. In metres from the head joint of the reference body.
        func atHead(_ out: Float, _ up: Float, _ front: Float, elbow: V3, bend: Float = 0) -> ArmTarget {
            let at = (body.neck + body.head + V3(out, up, front) * body.headSize - body.shoulder) / (body.upperArm + body.foreArm)
            return ArmTarget(at.x, at.y, at.z, elbow: elbow, wrist: .turn(pitch: -bend))
        }
        /// Takes the clicked foot off the floor, as far as the other one is there to stand on.
        func lift(_ up: Float, front: Float, out: Float = 0, toes: Float = 0) {
            let other = side > 0 ? p.footR.position.y : p.footL.position.y
            let k = 1 - smooth((other - Skeleton.ankleHeight) / 0.08), by = V3(side * out, up, front) * k, turn = Quat.turn(pitch: toes * k)
            if side > 0 { p.footL.position += by; p.footL.rotation = p.footL.rotation * turn } else { p.footR.position += by; p.footR.rotation = p.footR.rotation * turn }
            p.hipsPosition.x -= side * 0.05 * hold * k
            p.spine = p.spine * .turn(roll: side * 3 * hold * k)
        }

        switch spot {
        case .crown:
            // Ducks, puts a hand on top of the head and looks up to see what that was.
            let up = smooth((t - 0.35) / 0.3) * fade
            p.hipsPosition.y -= 0.05 * hold * (1 - 0.6 * up)
            p.head = p.head * .turn(pitch: 12 * hold - 26 * up, roll: side * 5 * hold)
            near(atHead(0.17, 0.22 + 0.012 * sin(t * 16), 0.06, elbow: V3(1, 0, 0.2), bend: 70), hold)
        case .face:
            // Flinches, rubs the cheek and shakes the head.
            p.head = p.head * .turn(pitch: -10 * push - 3 * hold, yaw: -side * 8 * hold + 7 * sin(t * 13) * hold, roll: side * 14 * push)
            p.chest = p.chest * .turn(pitch: -5 * hold, roll: side * 4 * push)
            near(atHead(0.16, -0.03 + 0.014 * sin(t * 18), 0.13, elbow: V3(0.8, -0.9, 0.2)), hold)
        case .shoulder:
            // Somebody tapped them: looks round over that shoulder.
            p.chest = p.chest * .turn(yaw: side * 14 * hold, roll: -side * 9 * push)
            p.neck = p.neck * .turn(yaw: side * 12 * hold)
            p.head = p.head * .turn(pitch: 4 * hold, yaw: side * 30 * hold, roll: -side * 6 * hold)
            near(ArmTarget(0.34, -0.74, 0.22, elbow: V3(0.8, -0.3, -0.7)), 0.8 * hold)
        case .arm:
            // The other hand comes across and rubs it.
            p.spine = p.spine * .turn(roll: side * 5 * push)
            p.chest = p.chest * .turn(yaw: side * 8 * hold, roll: side * 4 * push)
            p.head = p.head * .turn(pitch: 12 * hold, yaw: side * 24 * hold)
            near(ArmTarget(0.16, -0.78, 0.34, elbow: V3(0.9, -0.4, -0.5)), hold)
            far(ArmTarget(-0.44, -0.32 + 0.05 * sin(t * 16), 0.52, elbow: V3(0.5, -0.8, 0.2)), hold)
        case .hand:
            // Waves back.
            near(ArmTarget(0.32 + 0.16 * sin(t * 15), 0.72, 0.22, elbow: V3(1, -0.5, 0)), hold)
            p.head = p.head * .turn(yaw: side * 10 * hold, roll: side * 7 * hold)
        case .chest:
            // Taken aback: a hand on the heart, the other one held up, and a shake of the head.
            p.spine = p.spine * .turn(pitch: -6 * hold - 5 * push)
            p.hipsPosition.z -= 0.03 * hold
            p.head = p.head * .turn(pitch: 6 * hold, yaw: 13 * sin((t - 0.3) * 11) * smooth((t - 0.3) / 0.2) * fade)
            near(ArmTarget(-0.22, -0.12, 0.42, elbow: V3(1, -0.2, 0.1)), hold)
            far(ArmTarget(0.16, -0.02, 0.74, elbow: V3(0.6, -0.9, 0), wrist: .turn(pitch: -50)), hold)
        case .belly:
            // Doubles up laughing with both hands on it.
            let laugh = sin(t * 22) * hold
            p.hipsPosition += V3(0, -0.03 * hold + 0.006 * laugh, -0.05 * hold)
            p.spine = p.spine * .turn(pitch: 15 * hold + 8 * push + 1.5 * laugh)
            p.chest = p.chest * .turn(pitch: 6 * hold)
            p.head = p.head * .turn(pitch: -8 * hold + 3 * laugh, roll: side * 6 * hold)
            let holding = ArmTarget(-0.18, -0.42, 0.44, elbow: V3(1, -0.4, -0.2))
            near(holding, hold); far(holding, hold)
        case .waist:
            // Ticklish: curls towards the hand and wriggles.
            let wriggle = sin(t * 24) * hold
            p.hipsPosition.x -= side * 0.05 * hold
            p.spine = p.spine * .turn(pitch: 7 * hold, yaw: 4 * wriggle, roll: -side * 9 * hold - side * 6 * push)
            p.head = p.head * .turn(pitch: -6 * hold, roll: side * 8 * hold)
            near(ArmTarget(0.04, -0.44, 0.40, elbow: V3(1, -0.4, -0.2)), hold)
        case .back:
            // Straightens up with a start and looks round.
            p.hipsPosition.z += 0.04 * hold
            p.spine = p.spine * .turn(pitch: -7 * hold - 7 * push)
            p.chest = p.chest * .turn(yaw: side * 20 * hold)
            p.neck = p.neck * .turn(yaw: side * 18 * hold)
            p.head = p.head * .turn(yaw: side * 46 * hold)
            near(.onHip, hold)
        case .hips:
            // Swings them out of the way, then back again with a hand on the hip.
            let swing = side * (0.08 * push + 0.055 * sin((t - 0.12) * 9) * hold)
            p.hipsPosition.x -= swing
            p.hips = p.hips * .turn(roll: 70 * swing)
            p.spine = p.spine * .turn(roll: -90 * swing)
            p.head = p.head * .turn(pitch: 10 * hold, yaw: side * 20 * hold)
            near(.onHip, hold)
        case .thigh:
            // Up comes the knee.
            let up = smooth((t - 0.02) / 0.3) * (1 - smooth((t - 0.6) / 0.4)) * share
            lift(0.30 * up, front: 0.10 * up, toes: 20 * up)
            p.head = p.head * .turn(pitch: 14 * hold, yaw: side * 8 * hold)
            let balance = ArmTarget(0.56, -0.60, 0.20, elbow: V3(0.5, -0.4, -0.7))
            near(balance, hold); far(balance, hold)
        case .knee:
            // What a doctor's hammer does: the lower leg kicks out by itself, and once more a little.
            func kick(_ at: Float, _ width: Float) -> Float { let x = (t - at) / width; return x > 0 && x < 1 ? pow(sin(x * .pi), 2) : 0 }
            let k = (kick(0.03, 0.55) + 0.45 * kick(0.5, 0.45)) * share
            lift(0.20 * k, front: 0.36 * k, toes: -25 * k)
            p.spine = p.spine * .turn(pitch: -5 * k)
            p.head = p.head * .turn(pitch: 16 * hold)
            let surprised = ArmTarget(0.42, -0.56, 0.42, elbow: V3(0.7, -0.6, -0.5))
            near(surprised, hold); far(surprised, hold)
        case .foot:
            // Ouch: takes it off the floor and shakes it.
            let up = hold * (1 - smooth((t - 0.7) / 0.35)), shake = sin(t * 26) * up
            lift(0.15 * up, front: -0.05 * up, out: 0.05 * up + 0.02 * shake, toes: 16 * up)
            p.spine = p.spine * .turn(pitch: 5 * hold)
            p.head = p.head * .turn(pitch: 18 * hold, yaw: side * 10 * hold)
            far(ArmTarget(0.62, -0.50, 0.16, elbow: V3(0.5, -0.4, -0.7)), hold)
        }
    }
}
