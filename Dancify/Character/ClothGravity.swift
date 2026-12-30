import simd

/// The free part of a garment rolls around its attachment before hanging towards the floor.
/// Directions are in the solver's space (+Y up). The axis stays defined even at 180 degrees.
enum ClothGravity {
    /// Signed angular speed around the dancer's long axis. Measure rotation
    /// between frames, so crossing the 360 degree seam creates no impulse.
    struct Spin {
        private var previous: Quat?
        private(set) var speed: Float = 0

        mutating func step(_ orientation: Quat, dt: Float) {
            defer { previous = orientation }
            guard let previous, dt > 0, dt <= 0.12 else { speed = 0; return }
            let delta = previous.inverse * orientation
            let sign: Float = delta.real < 0 ? -1 : 1
            let yaw = 2 * atan2(sign * delta.imag.y, abs(delta.real))
            let rate = min(12, max(-12, yaw / dt))
            speed += (rate - speed) * (1 - exp(-10 * dt))
        }

        func sweep(down: V3, outward: V3) -> V3 {
            // Outward lift is even in speed, air drag changes sides on reversal.
            outward * (0.0035 * speed * speed) + cross(down, outward) * (0.027 * speed)
        }
    }

    static func release(_ down: V3, outward: V3) -> Float {
        // When horizontal, the lower panel drops first. The upper one rests
        // on the legs until the hips turn far enough for it to slide off.
        let start = -0.28 + 0.53 * outward.y
        return smooth((down.y - start) / (0.92 - start))
    }

    static func bend(_ amount: Float, down: V3, outward: V3, clearance: Float) -> Quat {
        let axis = simd_normalize(cross(down, outward))
        return Quat(angle: amount * (.pi - clearance), axis: axis)
    }

    struct Row {
        let position: V3
        let turn: Quat
    }

    /// Angle and distance along a hanging panel at which it clears the
    /// outermost knee. The fabric below that point is free of shin rotation.
    struct Support {
        var angle: Float = 0
        var reach: Float = 0

        init() {}

        init(seam: V3, down: V3, outward: V3, pose: SolvedPose) {
            let radius = min(0.09, distance(pose[.legL], pose[.legR]) * 0.44)
            for knee in [pose[.shinL], pose[.shinR]] {
                let d = knee - seam
                let along = dot(d, down)
                let across = dot(d, outward) + radius
                guard across > 0 else { continue }
                let a = atan2(across, max(0.01, along))
                if a > angle {
                    angle = a
                    reach = hypot(along, across)
                }
            }
        }
    }

    /// Walk the fabric at fixed intervals. Where it reaches the floor the remaining
    /// length lies along the ground, keeping the folds clear of the underside.
    static func drape(from seam: V3, down: V3, outward: V3, release: Float, length: Float, count: Int,
                      support: Support = .init(), sweep: V3 = .zero) -> [Row] {
        var point = seam
        var rows: [Row] = []
        let axis = simd_normalize(cross(down, outward))
        let slope = atan2(-outward.y, -down.y)
        for i in 0..<count {
            let depth = (Float(i) + 0.5) * length
            let contact = 1 - smooth((depth - support.reach) / max(2 * length, 0.08) + 0.4)
            let free = min(0.55, max(-0.12, slope)) * smooth((0.1 - down.y) / 0.55)
            let supported = max(free, support.angle * contact)
            let clearance: Float = 0.028 + 0.7 * exp(-Float(i) * 0.62)
            let share = Float(i + 1) / Float(count)
            var angle = supported * (1 - release) + release * (.pi - clearance)
            angle += dot(sweep, outward) * (1 - 2 * release) * share
            // Solve the circle/ground intersection in the plane of the panel.
            let available = max(0, point.y - 0.032)
            let reach = length * hypot(outward.y, down.y)
            if available < reach {
                let half = acos(available / reach)
                let delta = atan2(sin(angle - slope), cos(angle - slope))
                if abs(delta) < half {
                    // A horizontal panel lands pointing along its original
                    // length. In a squat the hem trails away from the legs.
                    angle += (down.y < -0.5 ? half : -half) - delta
                }
            }
            let floorFade = smooth((point.y - 0.032) / (2 * length))
            let drag = Quat(angle: -dot(sweep, axis) * share * cos(angle) * floorFade, axis: outward)
            let turn = drag * Quat(angle: angle, axis: axis)
            rows.append(Row(position: point, turn: turn))
            point += turn.act(down) * length
        }
        return rows
    }

    /// A damped hinge gives the hem time to drop and recover after a flip.
    struct Fold {
        private var fraction: Float?
        private var speed: Float = 0

        mutating func step(down: V3, outward: V3, travel: V3, dt: Float) -> Float {
            let target = ClothGravity.release(down, outward: outward)
            guard var current = fraction, dt > 0, dt <= 0.12, length(travel) < 0.45 else {
                fraction = target
                speed = 0
                return target
            }
            let steps = Int(ceil(dt * 120)), h = dt / Float(steps)
            for _ in 0..<steps {
                speed += ((target - current) * 196 - speed * 24) * h
                current += speed * h
                if current < 0 || current > 1 {
                    current = min(1, max(0, current))
                    speed = 0
                }
            }
            fraction = current
            return current
        }
    }
}
