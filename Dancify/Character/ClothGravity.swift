import simd

/// The free part of a garment rolls around its attachment before hanging towards the floor.
/// Directions are in the solver's space (+Y up). The axis stays defined even at 180 degrees.
enum ClothGravity {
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

    /// Walk the fabric at fixed intervals. Where it reaches the floor the remaining
    /// length lies along the ground, keeping the folds clear of the underside.
    static func drape(from seam: V3, down: V3, outward: V3, release: Float, length: Float, count: Int) -> [Row] {
        var point = seam
        var rows: [Row] = []
        let axis = simd_normalize(cross(down, outward))
        let slope = atan2(-outward.y, -down.y)
        for i in 0..<count {
            let clearance: Float = 0.055 + 0.79 * exp(-Float(i) * 0.46)
            var angle = release * (.pi - clearance)
            // Solve the circle/ground intersection in the plane of the panel.
            let available = max(0, point.y - 0.032)
            let reach = length * hypot(outward.y, down.y)
            if available < reach {
                let half = acos(available / reach)
                let delta = atan2(sin(angle - slope), cos(angle - slope))
                if abs(delta) < half {
                    angle += (release > 0.75 ? half : -half) - delta
                }
            }
            let turn = Quat(angle: angle, axis: axis)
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
