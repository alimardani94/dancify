import simd

typealias V3 = SIMD3<Float>
typealias Quat = simd_quatf

/// Characters face +Z (towards the viewer) with +Y up, so their left side is +X.
enum Joint: Int, CaseIterable, Sendable {
    case hips, spine, chest, neck, head
    case armL, foreL, handL
    case armR, foreR, handR
    case legL, shinL, footL
    case legR, shinR, footR

    var parent: Joint? {
        switch self {
        case .hips: nil
        case .spine, .legL, .legR: .hips
        case .chest: .spine
        case .neck, .armL, .armR: .chest
        case .head: .neck
        case .foreL: .armL
        case .handL: .foreL
        case .foreR: .armR
        case .handR: .foreR
        case .shinL: .legL
        case .footL: .shinL
        case .shinR: .legR
        case .footR: .shinR
        }
    }
}

struct Proportions: Sendable {
    var leg: Float = 1
    var torso: Float = 1
    var arm: Float = 1
    /// Half the distance between the shoulders / hip joints, in metres.
    var shoulder: Float = 0.165
    var hip: Float = 0.085
    var head: Float = 1
    /// Limb and body thickness.
    var limb: Float = 1
    var belly: Float = 1
}

struct SolvedPose: Sendable {
    var position = [V3](repeating: .zero, count: Joint.allCases.count)
    var rotation = [Quat](repeating: .identity, count: Joint.allCases.count)
    /// How the left and the right collarbone are turned.
    var collars = [Quat](repeating: .identity, count: 2)

    subscript(_ joint: Joint) -> V3 { position[joint.rawValue] }

    func transform(_ joint: Joint) -> simd_float4x4 {
        var m = simd_float4x4(rotation[joint.rawValue])
        m.columns.3 = SIMD4(position[joint.rawValue], 1)
        return m
    }
}

struct Skeleton: Sendable {
    /// Ankle height poses are authored for; a body's own is `ankle`.
    static let ankleHeight: Float = 0.08
    /// Hip height of the reference body that poses are authored for.
    static let referenceHipHeight: Float = 0.84

    /// Bone lengths, and joint offsets from their parent when standing upright.
    /// `shoulder` and `hip` are for the left side; the right mirrors them.
    /// Wrist centre above the contact plane, at reference scale.
    var palmHeight: Float = 0.045
    var ankle: Float
    var thigh: Float
    var shin: Float
    var upperArm: Float
    var foreArm: Float
    var spine: V3
    var chest: V3
    var neck: V3
    var head: V3
    var shoulder: V3
    var hip: V3
    /// How far the shoulders rise when the arms go overhead.
    var shrug: Float
    /// Where the left collarbone starts, from the chest, in bodies that have one. It turns, and takes the shoulder up.
    var collar: V3?
    /// How far a collarbone turns when the arm goes straight up.
    private static let collarLift: Float = 26 * .pi / 180
    /// Sizes used for clicking on the body and placing things around the head.
    var headSize: Float
    var limbSize: Float
    var bellySize: Float

    var hipHeight: Float { ankle - hip.y + thigh + shin }

    init(p: Proportions) {
        ankle = Self.ankleHeight
        thigh = 0.36 * p.leg
        shin = 0.36 * p.leg
        upperArm = 0.24 * p.arm
        foreArm = 0.22 * p.arm
        spine = [0, 0.10 * p.torso, 0]
        chest = [0, 0.13 * p.torso, 0]
        neck = [0, 0.17 * p.torso, 0]
        head = [0, 0.06, 0]
        shoulder = [p.shoulder, 0.115 * p.torso, 0]
        hip = [p.hip, -0.04, 0]
        shrug = 0.035
        headSize = p.head
        limbSize = p.limb
        bellySize = p.belly
    }

    /// Measures a body from its joints, standing upright and facing +Z with the floor at 0.
    init(measuring at: [Joint: V3], collars: [Joint: V3] = [:]) {
        func p(_ j: Joint) -> V3 { at[j] ?? .zero }
        func length(_ a: (Joint, Joint), _ b: (Joint, Joint)) -> Float { (distance(p(a.0), p(b.0)) + distance(p(a.1), p(b.1))) / 2 }
        palmHeight = 0.026
        ankle = (p(.footL).y + p(.footR).y) / 2
        thigh = length((.legL, .legR), (.shinL, .shinR))
        shin = length((.shinL, .shinR), (.footL, .footR))
        upperArm = length((.armL, .armR), (.foreL, .foreR))
        foreArm = length((.foreL, .foreR), (.handL, .handR))
        spine = p(.spine) - p(.hips)
        chest = p(.chest) - p(.spine)
        neck = p(.neck) - p(.chest)
        head = p(.head) - p(.neck)
        let mirror = V3(-1, 1, 1)
        shoulder = ((p(.armL) - p(.chest)) + (p(.armR) - p(.chest)) * mirror) / 2
        hip = ((p(.legL) - p(.hips)) + (p(.legR) - p(.hips)) * mirror) / 2
        shrug = 0
        if let l = collars[.armL], let r = collars[.armR] {
            let start = ((l - p(.chest)) + (r - p(.chest)) * mirror) / 2
            // One that ends where it starts has nothing to turn.
            if shoulder.x - start.x > 0.04, distance(shoulder, start) < 0.35 { collar = start }
        }
        headSize = 0.8
        limbSize = 1.1
        bellySize = 1.1
    }

    func solve(_ unturned: Pose) -> SolvedPose {
        var pose = unturned
        // Tuck the knees on the way to and from the hands. In a low crouch
        // the toe direction alone can become parallel to the hip-to-ankle line.
        let tuck = 4 * pose.palms * (1 - pose.palms)
        pose.footL.knee += V3(0.5, 1.5, 0) * tuck
        pose.footR.knee += V3(-0.5, 1.5, 0) * tuck
        pose.applySpin()
        var out = SolvedPose()
        func set(_ j: Joint, _ pos: V3, _ rot: Quat) {
            out.position[j.rawValue] = pos
            out.rotation[j.rawValue] = rot
        }

        let scale = hipHeight / Self.referenceHipHeight
        let hipsRot = pose.hips
        let spineRot = (hipsRot * pose.spine).normalized
        let chestRot = (spineRot * pose.chest).normalized
        let reach = upperArm + foreArm
        let wristHeight = palmHeight * scale
        var hips = pose.hipsPosition * scale
        if pose.palms > 0 {
            // Short arms need a lower centre of mass in a freeze. Move the torso as
            // a unit before solving either leg, leaving a little reach for balance.
            let chestAt = hips + hipsRot.act(spine) + spineRot.act(chest)
            let left = chestAt + chestRot.act(shoulder)
            let right = chestAt + chestRot.act(shoulder * V3(-1, 1, 1))
            let excess = max(left.y, right.y) - wristHeight - 0.95 * reach
            hips.y -= min(max(0, hips.y - 0.12 * scale), max(0, excess)) * pose.palms
        }
        set(.hips, hips, hipsRot)
        let spinePos = hips + hipsRot.act(spine)
        set(.spine, spinePos, spineRot)
        let chestPos = spinePos + spineRot.act(chest)
        set(.chest, chestPos, chestRot)

        let neckPos = chestPos + chestRot.act(neck)
        let neckRot = (chestRot * pose.neck).normalized
        set(.neck, neckPos, neckRot)

        let headPos = neckPos + neckRot.act(head)
        set(.head, headPos, (neckRot * pose.head).normalized)

        for (side, target, grip, arm, fore, hand) in [
            (Float(1), pose.armL, pose.pole.left, Joint.armL, Joint.foreL, Joint.handL),
            (Float(-1), pose.armR, pose.pole.right, Joint.armR, Joint.foreR, Joint.handR),
        ] {
            let mirror = V3(side, 1, 1)
            // Shoulders rise a little as the arms go overhead.
            let lift = V3(0, shrug * max(0, target.hand.y), 0)
            var shoulder = chestPos + chestRot.act(self.shoulder * mirror + lift)
            func aim() -> V3 {
                var goal = shoulder + chestRot.act(target.hand * mirror * reach)
                if pose.palms > 0 {
                    // Spend reach on the vertical distance first, then the spread of the hands.
                    let dy = shoulder.y - wristHeight
                    let room = max(0, 0.997 * 0.997 * reach * reach - dy * dy).squareRoot()
                    let horizontal = (goal - shoulder) * V3(1, 0, 1)
                    var planted = shoulder + horizontal * min(1, room / max(0.0001, length(horizontal)))
                    planted.y = wristHeight
                    goal = mix(goal, planted, t: pose.palms)
                }
                return grip.amount > 0 ? mix(goal, hold(pose.pole, at: grip.height * scale, from: shoulder, scale), t: grip.amount) : goal
            }
            var goal = aim(), collarRot = chestRot
            if let collar {
                // Starts well below the horizontal, the way shoulders do.
                let up = chestRot.inverse.act(goal - shoulder).y / reach
                collarRot = (chestRot * Quat(angle: side * Self.collarLift * smooth((up + 0.35) / 1.3), axis: V3(0, 0, 1))).normalized
                shoulder = chestPos + chestRot.act(collar * mirror) + collarRot.act((self.shoulder - collar) * mirror)
                goal = aim()
            }
            out.collars[side > 0 ? 0 : 1] = collarRot
            let pole = chestRot.act(target.elbow * mirror)
            let ik = Self.twoBone(from: shoulder, to: goal, a: upperArm, b: foreArm, pole: pole)
            let upperRot = Self.limbRotation(from: shoulder, to: ik.mid, front: -ik.bend)
            let foreRot = Self.limbRotation(from: ik.mid, to: ik.end, front: -ik.bend)
            set(arm, shoulder, upperRot)
            set(fore, ik.mid, foreRot)
            set(hand, ik.end, (foreRot * target.wrist).normalized)
        }

        for (side, target, leg, shinJoint, foot) in [
            (Float(1), pose.footL, Joint.legL, Joint.shinL, Joint.footL),
            (Float(-1), pose.footR, Joint.legR, Joint.shinR, Joint.footR),
        ] {
            let hip = hips + hipsRot.act(self.hip * V3(side, 1, 1))
            var ankle = target.position * scale
            ankle.y = self.ankle + (target.position.y - Self.ankleHeight) * scale
            // Knees point between where the hips and the toes face.
            let forward = V3(0, 0, 1)
            let pole = hipsRot.act(forward + V3(side * 0.12, 0, 0)) + target.rotation.act(forward) * 0.8 + target.knee
            let ik = Self.twoBone(from: hip, to: ankle, a: thigh, b: shin, pole: pole)
            set(leg, hip, Self.limbRotation(from: hip, to: ik.mid, front: ik.bend))
            set(shinJoint, ik.mid, Self.limbRotation(from: ik.mid, to: ik.end, front: ik.bend))
            set(foot, ik.end, target.rotation)
        }
        return out
    }

    /// The wrist of a hand that holds the pole, as near to `height` as the arm can reach.
    private func hold(_ pole: Pole, at height: Float, from shoulder: V3, _ scale: Float) -> V3 {
        let spot = pole.spot * scale, away = V3(shoulder.x - spot.x, 0, shoulder.z - spot.z), far = length(away)
        // The palm is on the pole, so the wrist is next to it.
        let beside = min(far, 0.045)
        let reach = (upperArm + foreArm) * 0.985, span = max(0, reach * reach - (far - beside) * (far - beside)).squareRoot()
        let wrist = far > 1e-3 ? spot + away / far * beside : spot
        return V3(wrist.x, shoulder.y + min(max(height - shoulder.y, -span), span), wrist.z)
    }

    private static func twoBone(from s: V3, to t: V3, a: Float, b: Float, pole: V3)
        -> (mid: V3, end: V3, bend: V3)
    {
        let delta = t - s
        let raw = length(delta)
        let dir = raw > 1e-4 ? delta / raw : V3(0, -1, 0)
        let dist = min(max(raw, 0.25 * (a + b)), (a + b) * 0.998)
        var bend = pole - dir * dot(pole, dir)
        if length_squared(bend) < 1e-6 { bend = cross(dir, V3(1, 0, 0)) }
        if length_squared(bend) < 1e-6 { bend = V3(0, 0, 1) }
        bend = normalize(bend)
        let x = (a * a - b * b + dist * dist) / (2 * dist)
        let h = max(0, a * a - x * x).squareRoot()
        return (s + dir * x + bend * h, s + dir * dist, bend)
    }

    /// Orientation of a bone whose rest direction is -Y and whose front is +Z.
    static func limbRotation(from a: V3, to b: V3, front: V3) -> Quat {
        let y = normalize(a - b)
        var z = front - y * dot(front, y)
        z = length_squared(z) > 1e-8 ? normalize(z) : normalize(cross(V3(1, 0, 0), y))
        return Quat(simd_float3x3(cross(y, z), y, z)).normalized
    }
}

extension simd_quatf {
    static let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    /// Degrees. Pitch leans forward, yaw turns to the character's left, roll tips towards their right.
    static func turn(pitch: Float = 0, yaw: Float = 0, roll: Float = 0) -> simd_quatf {
        let d = Float.pi / 180
        return simd_quatf(angle: yaw * d, axis: [0, 1, 0])
            * simd_quatf(angle: pitch * d, axis: [1, 0, 0])
            * simd_quatf(angle: roll * d, axis: [0, 0, 1])
    }
}
