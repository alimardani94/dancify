import CoreGraphics
import Foundation
import Vision
import simd

/// Makes a 3D person out of three drawings of them in a T-pose: from the front, the back and the side.
///
/// The front gives every part its outline, the side gives the body its depth, and arms are round.
/// Both are turned into one closed surface, and the drawings are painted onto it from where they were seen.
struct PhotoBody: Sendable {
    enum Failure: LocalizedError, Equatable {
        case noFigure(DancerPrompt.View), notTPose, badSide

        var errorDescription: String? {
            switch self {
            case let .noFigure(view): "OpenAI’s \(view.rawValue) drawing doesn’t show one clear person from head to toe. Try again, or use a photo that shows more of them."
            case .notTPose: "OpenAI didn’t draw the person with their arms straight out, which Dancify needs to find the joints. Try again."
            case .badSide: "OpenAI’s side drawing doesn’t match the front. Try again."
            }
        }
    }

    struct Bone: Sendable { var name: String, parent: Int?, at: V3 }

    var mesh = MeshData()
    /// Texture coordinates from the top left, one per vertex.
    var uv: [SIMD2<Float>] = []
    var bones: [Bone] = []
    var texture: CGImage

    /// Checks a drawing right after it arrives, before the next ones are paid for.
    static func check(front image: CGImage) throws { _ = try Front(image) }

    /// `cell` is how fine the surface is, in metres.
    init(front: CGImage, back: CGImage, side: CGImage, cell: Float = 0.007, pixelsPerMetre: Float = 1000) throws {
        let front = try Front(front), form = try Form(front, back: back, side: side)
        mesh = form.surface(cell: cell)
        guard mesh.positions.count > 500 else { throw Failure.badSide }
        (uv, texture) = try form.paint(&mesh, pixelsPerMetre: pixelsPerMetre)
        form.turnHands(&mesh)
        bones = form.bones()
    }

    // MARK: The front view

    /// The front drawing with the joints found in it. Everything is in metres, x towards the person's left.
    struct Front {
        var cutout: Cutout
        /// Shoulder, elbow, wrist and fingertip, for the person's left (+x) and right.
        var arms: [[SIMD2<Float>]] = []
        /// Hip, knee and ankle, likewise.
        var legs: [[SIMD2<Float>]] = []
        var neck: Float, skull: Float

        init(_ image: CGImage) throws {
            guard var c = Cutout(image) else { throw Failure.noFigure(.front) }
            let h = Cutout.height
            // The middle is where the head and the feet are; the hands may not reach equally far.
            func middle(_ range: ClosedRange<Float>) -> Float {
                let rows = stride(from: range.lowerBound, to: range.upperBound, by: 0.01).compactMap { y -> Float? in
                    let runs = c.across(y)
                    return runs.isEmpty ? nil : (runs.first!.lowerBound + runs.last!.upperBound) / 2
                }
                return rows.isEmpty ? 0 : rows.sorted()[rows.count / 2]
            }
            c.centre += (0.6 * middle(0.89 * h...0.97 * h) + 0.4 * middle(0.02 * h...0.10 * h)) / c.metresPerPixel
            cutout = c

            let seen = Self.landmarks(image, c)
            func pick(_ name: VNHumanBodyPoseObservation.JointName, _ other: VNHumanBodyPoseObservation.JointName, _ sign: Float, near guess: SIMD2<Float>, within reach: Float) -> SIMD2<Float> {
                // Vision may mix up left and right, so go by the side of the body.
                let found = [seen[name], seen[other]].compactMap { $0 }.filter { $0.x * sign > 0 && distance($0, guess) < reach }
                return found.min { distance($0, guess) < distance($1, guess) } ?? guess
            }
            for sign in [Float(1), -1] {
                let tip = abs(Float(sign > 0 ? c.high.x + 1 : c.low.x) - c.centre) * c.metresPerPixel
                guard tip > 0.33 * h, tip < 0.72 * h else { throw Failure.notTPose }
                /// Middle of the arm this far out.
                func level(_ x: Float) -> Float? { c.upwards(sign * x).last.map { ($0.lowerBound + $0.upperBound) / 2 } }
                guard let far = level(tip - 0.09 * h), let near = level(0.17 * h), far > 0.68 * h, far < 0.95 * h, near > 0.68 * h, near < 0.92 * h,
                      c.upwards(sign * 0.6 * tip).last.map({ $0.upperBound - $0.lowerBound < 0.25 * h }) == true else { throw Failure.notTPose }
                var shoulder = pick(.leftShoulder, .rightShoulder, sign, near: [sign * 0.105 * h, near], within: 0.05 * h)
                shoulder.x = sign * min(max(abs(shoulder.x), 0.075 * h), 0.135 * h)
                let wristGuess = SIMD2(sign * (tip - 0.105 * h), level(tip - 0.105 * h) ?? far)
                var wrist = pick(.leftWrist, .rightWrist, sign, near: wristGuess, within: 0.035 * h)
                wrist.y = level(abs(wrist.x)) ?? wrist.y
                var elbow = pick(.leftElbow, .rightElbow, sign, near: (shoulder + wrist) / 2, within: 0.05 * h)
                elbow.y = level(abs(elbow.x)) ?? elbow.y
                arms.append([shoulder, elbow, wrist, [sign * tip, level(tip - 0.02 * h) ?? far]])

                let hip = pick(.leftHip, .rightHip, sign, near: [sign * 0.052 * h, 0.52 * h], within: 0.045 * h)
                /// Middle of this leg, or a guess where a skirt hides it.
                func leg(_ y: Float, _ guess: Float) -> SIMD2<Float> {
                    let run = c.across(y).filter { ($0.lowerBound + $0.upperBound) * sign > 0 && $0.upperBound - $0.lowerBound < 0.14 * h && $0.lowerBound * sign > -0.03 && $0.upperBound * sign > -0.03 }
                        .min { abs(abs($0.lowerBound + $0.upperBound) / 2 - guess) < abs(abs($1.lowerBound + $1.upperBound) / 2 - guess) }
                    return [run.map { ($0.lowerBound + $0.upperBound) / 2 } ?? sign * guess, y]
                }
                let knee = pick(.leftKnee, .rightKnee, sign, near: leg(0.285 * h, 0.055 * h), within: 0.04 * h)
                let ankle = pick(.leftAnkle, .rightAnkle, sign, near: leg(0.05 * h, 0.055 * h), within: 0.03 * h)
                legs.append([[sign * min(max(abs(hip.x), 0.04 * h), 0.07 * h), hip.y], [leg(knee.y, abs(knee.x)).x, knee.y], [leg(ankle.y, abs(ankle.x)).x, min(max(ankle.y, 0.04 * h), 0.065 * h)]])
            }
            // Both sides of a person are about the same.
            let hip = (legs[0][0].y + legs[1][0].y) / 2, shoulders = (arms[0][0].y + arms[1][0].y) / 2
            for i in 0..<2 { legs[i][0].y = hip }
            neck = shoulders + 0.035 * h
            skull = max(neck + 0.025 * h, 0.875 * h)
        }

        private static func landmarks(_ image: CGImage, _ c: Cutout) -> [VNHumanBodyPoseObservation.JointName: SIMD2<Float>] {
            let request = VNDetectHumanBodyPoseRequest()
            guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil, let points = try? request.results?.first?.recognizedPoints(.all) else { return [:] }
            return points.filter { $0.value.confidence > 0.3 }.mapValues { c.place($0.location) }
        }

        /// How high the middle of the arm is, this far out.
        func arm(_ x: Float) -> Float {
            let line = arms[x > 0 ? 0 : 1], out = abs(x)
            for (a, b) in zip(line, line.dropFirst()) where out <= abs(b.x) {
                let t = (out - abs(a.x)) / max(abs(b.x) - abs(a.x), 1e-4)
                return a.y + (b.y - a.y) * min(max(t, 0), 1)
            }
            return line[3].y
        }
    }
}

// MARK: - The body in between the drawings

private struct Form {
    /// One stretch of body at some height: an oval, from above.
    struct Slab { var x: Float, wide: Float, z: Float, deep: Float, power: Float, nose: Float = 0 }
    /// A slice through an arm.
    struct Ring { var y: Float, high: Float, z: Float, deep: Float }

    let front: PhotoBody.Front, back: Cutout, side: Cutout
    /// z that counts as the middle of the body.
    let origin: Float
    let shoulders: Float
    /// Arms are left out of the slabs beyond this.
    let edge: Float
    private static let step: Float = 0.002
    private var depth: [(low: Float, high: Float, nose: Float)] = []
    /// Where the outline is in the front and the back drawing, every couple of millimetres.
    private var rows: [(front: [ClosedRange<Float>], back: [ClosedRange<Float>])] = []
    /// 1 when hair hangs down beside the face, 0 when the ears and cheeks are bare.
    private var longHair: Float = 0

    init(_ front: PhotoBody.Front, back: CGImage, side: CGImage) throws {
        guard var back = Cutout(back) else { throw PhotoBody.Failure.noFigure(.back) }
        guard var side = Cutout(side) else { throw PhotoBody.Failure.noFigure(.side) }
        let h = Cutout.height
        back.direction = -1
        do {   // Line up the middles, as for the front.
            let head = back.across(0.93 * h), feet = back.across(0.05 * h)
            guard let a = head.first, let b = head.last, let c = feet.first, let d = feet.last else { throw PhotoBody.Failure.noFigure(.back) }
            back.centre -= (0.6 * (a.lowerBound + b.upperBound) / 2 + 0.4 * (c.lowerBound + d.upperBound) / 2) / back.metresPerPixel
        }
        func extent(_ y: Float) -> (Float, Float)? { Self.extent(side, y) }
        // A profile is narrow. Anything else is another front view, or arms pointing the wrong way.
        guard Float(side.high.x - side.low.x) * side.metresPerPixel < 0.45 * h else { throw PhotoBody.Failure.badSide }
        // Toes point forward; if they point left, the drawing was mirrored.
        if let foot = extent(0.015 * h), let shin = extent(0.10 * h) {
            let middle = (shin.0 + shin.1) / 2
            if middle - foot.0 > foot.1 - middle { side.direction = -1 }
        }
        let shoulders = (front.arms[0][0].y + front.arms[1][0].y) / 2
        self.shoulders = shoulders
        edge = (abs(front.arms[0][0].x) + abs(front.arms[1][0].x)) / 2 + 0.015
        let hips = front.legs[0][0].y
        guard let middle = extent(hips) else { throw PhotoBody.Failure.badSide }
        let origin = (middle.0 + middle.1) / 2
        self.origin = origin

        // Depth at every height, smoothed. The nose is taken off first, or it would become a ridge around the head.
        let count = Int(h / Self.step) + 1
        var low = [Float](repeating: 0, count: count), high = low
        for i in 0..<count {
            let e = extent(min(max(Float(i) * Self.step, 0.002), h - 0.002))
            low[i] = e.map { $0.0 - origin } ?? (i > 0 ? low[i - 1] : 0); high[i] = e.map { $0.1 - origin } ?? (i > 0 ? high[i - 1] : 0)
        }
        func window(_ v: [Float], _ r: Int, _ f: ([Float]) -> Float) -> [Float] { v.indices.map { f(Array(v[max(0, $0 - r)...min(count - 1, $0 + r)])) } }
        func average(_ v: [Float]) -> Float { v.reduce(0, +) / Float(v.count) }
        let r = Int(0.026 / Self.step), flat = window(window(high, r) { $0.min()! }, r) { $0.max()! }
        let smoothFlat = window(flat, 5, average), smoothHigh = window(high, 3, average), smoothLow = window(low, 3, average)
        let face = Int((front.skull - 0.01) / Self.step)..<Int(0.96 * h / Self.step)
        for i in 0..<count {
            let nose = smoothHigh[i] - smoothFlat[i], isFace = face.contains(i) && nose > 0 && nose < 0.035
            depth.append((smoothLow[i], isFace ? smoothFlat[i] : smoothHigh[i], isFace ? nose : 0))
        }
        self.front = front; self.back = back; self.side = side
        for i in 0..<count {
            let y = min(max(Float(i) * Self.step, 0.002), h - 0.002)
            rows.append((trunk(front.cutout, y), trunk(back, y)))
        }
        longHair = hairBesideTheFace()
    }

    /// How much of the way from the chin to the eyes the front drawing shows hair, not skin, beside the face.
    private func hairBesideTheFace() -> Float {
        front.cutout.withPixels { f in
            func colour(_ x: Float, _ y: Float) -> V3 { front.cutout.colour(x, y, f) }
            func middle(_ c: [V3]) -> V3 { V3(c.map(\.x).sorted()[c.count / 2], c.map(\.y).sorted()[c.count / 2], c.map(\.z).sorted()[c.count / 2]) }
            let chin = front.skull + 0.02, across = stride(from: Float(-0.03), through: 0.03, by: 0.005)
            let face = middle(stride(from: chin + 0.03, to: chin + 0.08, by: 0.005).flatMap { y in across.map { colour($0, y) } })
            let hair = middle(across.map { colour($0, 0.98 * Cutout.height) })
            let reach = max(0.5 * distance(hair, face), 25)
            var beside = 0, all = 0
            for y in stride(from: chin, to: chin + 0.10, by: 0.004) {
                guard let a = rows[index(y)].front.first?.lowerBound, let b = rows[index(y)].front.last?.upperBound else { continue }
                // Ears and temples are thinner than this, seen from the front.
                for t in [Float(0.1), 0.9] {
                    all += 1
                    if distance(colour(a + (b - a) * t, y), face) > reach { beside += 1 }
                }
            }
            return smooth((Float(beside) / Float(max(all, 1)) - 0.6) / 0.25)
        }
    }

    private static func extent(_ c: Cutout, _ y: Float) -> (Float, Float)? {
        let r = c.across(y)
        return r.isEmpty ? nil : (r.first!.lowerBound, r.last!.upperBound)
    }
    private func index(_ y: Float) -> Int { min(max(Int(y / Self.step), 0), depth.count - 1) }
    /// Lowest point of a column that still belongs to the arm.
    private func armpit(_ x: Float) -> Float { front.arm(x) - 0.15 }

    /// A row of the drawing without the arms.
    private func trunk(_ c: Cutout, _ y: Float) -> [ClosedRange<Float>] {
        let runs = c.across(y)
        guard y > shoulders - 0.16, y < shoulders + 0.13 else { return runs }
        return runs.compactMap { r in
            // Below the arms the body can be wider than the shoulders; let it narrow gradually towards them.
            let wide = edge + max(0, shoulders - 0.10 - y) * 1.5
            let a = max(r.lowerBound, -wide), b = min(r.upperBound, wide)
            return b - a > 0.004 ? a...b : nil
        }
    }

    private func arm(_ c: Cutout, _ x: Float) -> ClosedRange<Float>? {
        let line = front.arm(x), all = c.upwards(x).filter { $0.upperBound > line - 0.15 && $0.lowerBound < line + 0.14 }
        guard let a = all.first, let b = all.last else { return nil }
        return max(a.lowerBound, line - 0.15)...max(min(b.upperBound, line + 0.14), max(a.lowerBound, line - 0.15) + 0.001)
    }

    // MARK: Shape

    private func slabs(_ y: Float) -> [Slab] {
        let d = depth[index(y)], h = Cutout.height
        let isHead = y > front.neck + 0.02, isFoot = y < 0.09 * h, isLeg = y < front.legs[0][0].y - 0.06
        return rows[index(y)].front.map { r in
            let wide = (r.upperBound - r.lowerBound) / 2
            var deep = (d.high - d.low) / 2
            // A thin strand can't be as deep as the whole head.
            if !isFoot { deep = min(deep, max(isHead ? 1.9 * wide : 1.5 * wide, 0.004)) }
            return Slab(x: (r.lowerBound + r.upperBound) / 2, wide: wide, z: (d.high + d.low) / 2, deep: deep, power: isHead || isLeg ? 2.1 : 2.4,
                        nose: abs(r.lowerBound + r.upperBound) < 0.08 ? d.nose : 0)
        }
    }

    private var armDepth: Float { let d = depth[index(shoulders)]; return d.low + 0.47 * (d.high - d.low) }

    private func rings(_ x: Float) -> [Ring] {
        let out = abs(x), line = front.arm(x), wrist = abs(front.arms[x > 0 ? 0 : 1][2].x)
        let hand = smooth((out - wrist + 0.03) / 0.05)
        return front.cutout.upwards(x).compactMap { r in
            let a = max(r.lowerBound, line - 0.15), b = min(r.upperBound, line + 0.14)
            guard b - a > 0.003 else { return nil }
            let high = (b - a) / 2
            // Sleeves hang lower than they are deep, and a hand seen from its palm is flat.
            let round = min(high, 0.085), flat = min(high, 0.0155)
            return Ring(y: (a + b) / 2, high: high, z: armDepth, deep: round + (flat - round) * hand)
        }
    }

    func surface(cell: Float) -> MeshData {
        let h = Cutout.height, pad = cell * 4, far = 0.035 as Float
        let reach = max(abs(front.arms[0][3].x), abs(front.arms[1][3].x), rows.flatMap(\.front).map { max(abs($0.lowerBound), abs($0.upperBound)) }.max() ?? 0)
        let low = V3(-reach - pad, -pad, depth.map(\.low).min()! - pad), high = V3(reach + pad, h + pad, depth.map { $0.high + $0.nose }.max()! + pad)
        let size = SIMD3<Int>(((high - low) / cell).rounded(.up)) &+ 1, nx = size.x, ny = size.y, nz = size.z

        let slabs = (0..<ny).map { j -> [Slab] in let y = low.y + Float(j) * cell; return y > 0 && y < h ? self.slabs(y) : [] }
        let rings = (0..<nx).map { i -> [Ring] in
            let x = low.x + Float(i) * cell
            return abs(x) > edge - 0.045 && abs(x) < abs(front.arms[x > 0 ? 0 : 1][3].x) ? self.rings(x) : []
        }
        @Sendable func oval(_ u: Float, _ v: Float, _ power: Float, _ least: Float) -> Float {
            guard u < 1.6, v < 1.6 else { return far }
            return min((pow(pow(u, power) + pow(v, power), 1 / power) - 1) * least, far)
        }
        var field = [Float](repeating: far, count: nx * ny * nz)
        field.withUnsafeMutableBufferPointer { raw in
            nonisolated(unsafe) let field = raw
            DispatchQueue.concurrentPerform(iterations: nz) { k in
                let z = low.z + Float(k) * cell
                for j in 0..<ny {
                    let y = low.y + Float(j) * cell
                    for i in 0..<nx {
                        let x = low.x + Float(i) * cell
                        var a = far, b = far
                        for s in slabs[j] {
                            var deep = s.deep
                            if s.nose > 0, z > s.z { let t = (x - s.x) / 0.013; deep += s.nose * exp(-t * t) }
                            a = min(a, oval(abs(x - s.x) / s.wide, abs(z - s.z) / deep, s.power, min(s.wide, deep)))
                        }
                        for r in rings[i] { b = min(b, oval(abs(y - r.y) / r.high, abs(z - r.z) / r.deep, 2.1, min(r.high, r.deep))) }
                        let blend = max(0.02 - abs(a - b), 0) / 0.02
                        field[i + nx * (j + ny * k)] = min(a, b) - blend * blend * 0.005
                    }
                }
            }
        }
        for _ in 0..<2 { Self.soften(&field, nx, ny, nz) }

        return MeshData(field: field, size: (nx, ny, nz), low: low, cell: cell) { p in
            func value(_ q: V3) -> Float {
                let g = simd_clamp((q - low) / cell, .zero, V3(Float(nx) - 1.001, Float(ny) - 1.001, Float(nz) - 1.001)), b = SIMD3<Int>(g), t = g - V3(b)
                let i = b.x + nx * (b.y + ny * b.z)
                func row(_ i: Int) -> Float { field[i] * (1 - t.x) + field[i + 1] * t.x }
                func sheet(_ i: Int) -> Float { row(i) * (1 - t.y) + row(i + nx) * t.y }
                return sheet(i) * (1 - t.z) + sheet(i + nx * ny) * t.z
            }
            let e = cell * 1.2
            let g = V3(value(p + V3(e, 0, 0)) - value(p - V3(e, 0, 0)), value(p + V3(0, e, 0)) - value(p - V3(0, e, 0)), value(p + V3(0, 0, e)) - value(p - V3(0, 0, e)))
            return (p, length_squared(g) > 1e-14 ? normalize(g) : V3(0, 1, 0))
        }
    }

    /// Averages every cell with its neighbours, which takes out the steps between one row of the drawing and the next.
    private static func soften(_ field: inout [Float], _ nx: Int, _ ny: Int, _ nz: Int) {
        for step in [1, nx, nx * ny] {
            let old = field
            field.withUnsafeMutableBufferPointer { raw in old.withUnsafeBufferPointer { source in
                nonisolated(unsafe) let out = raw, old = source
                DispatchQueue.concurrentPerform(iterations: nz - 2) { k in
                    let first = nx * ny * (k + 1)
                    for i in first..<(first + nx * ny) { out[i] = 0.25 * old[i - step] + 0.5 * old[i] + 0.25 * old[i + step] }
                }
            } }
        }
    }

    // MARK: Paint

    /// Where to look in the side drawing. The body's oval has the corner of the eye further back than a real face does,
    /// so from there up the temple is stretched forward a little. Otherwise the profile's eye shows beside the real one.
    private func beside(_ p: V3) -> Float {
        let d = depth[index(p.y)], from = d.low + 0.55 * (d.high - d.low)
        guard p.z > from, longHair < 1 else { return p.z }
        return p.z - (p.z - from) * 0.5 * smooth((p.y - 0.93 * Cutout.height + 0.055) / 0.03) * (1 - longHair)
    }

    /// The same spot in the back drawing, whose outline never matches the front exactly.
    private func behind(_ p: V3, isArm: Bool) -> SIMD2<Float> {
        if isArm {
            let i = p.x > 0 ? 0 : 1, sign: Float = p.x > 0 ? 1 : -1, tip = abs(front.arms[i][3].x)
            // The back drawing runs the other way, so its left edge is the person's left hand.
            let there = abs(Float(p.x > 0 ? back.low.x : back.high.x + 1) - back.centre) * back.metresPerPixel
            let x = sign * (edge + (abs(p.x) - edge) * max(there - edge, 0.05) / max(tip - edge, 0.05))
            guard let a = arm(front.cutout, p.x), let b = arm(back, x) else { return [x, p.y] }
            let t = (p.y - a.lowerBound) / max(a.upperBound - a.lowerBound, 0.002)
            return [x, b.lowerBound + min(max(t, 0), 1) * (b.upperBound - b.lowerBound)]
        }
        let row = rows[index(p.y)]
        guard let a0 = row.front.first, let a1 = row.front.last, let b0 = row.back.first, let b1 = row.back.last else { return [p.x, p.y] }
        var a = a0.lowerBound...a1.upperBound, b = b0.lowerBound...b1.upperBound
        if row.front.count == row.back.count, let k = row.front.indices.min(by: { gap(p.x, row.front[$0]) < gap(p.x, row.front[$1]) }) { a = row.front[k]; b = row.back[k] }
        let t = (p.x - a.lowerBound) / max(a.upperBound - a.lowerBound, 0.002)
        return [b.lowerBound + min(max(t, 0), 1) * (b.upperBound - b.lowerBound), p.y]
    }
    private func gap(_ x: Float, _ r: ClosedRange<Float>) -> Float { max(r.lowerBound - x, x - r.upperBound, 0) }

    private func isArm(_ p: V3) -> Bool { abs(p.x) > edge && p.y > armpit(p.x) && p.y < front.arm(p.x) + 0.15 }

    /// Lays the surface out flat on one picture, as seen from the front, the back, the left and the right, and paints it.
    /// Each spot mixes the drawings by how squarely they saw it, so the pieces match where they meet.
    func paint(_ mesh: inout MeshData, pixelsPerMetre: Float) throws -> ([SIMD2<Float>], CGImage) {
        var low = V3(repeating: .infinity), high = -low
        for p in mesh.positions { low = simd_min(low, p); high = simd_max(high, p) }
        let margin: Float = 8
        // Never larger than what every Mac can draw.
        let ppm = min(pixelsPerMetre, (8192 - 4 * margin) / (2 * (high.y - low.y)), (8192 - 4 * margin) / (high.x - low.x + high.z - low.z))
        let tall = ((high.y - low.y) * ppm + 2 * margin).rounded(.up), wide = ((high.x - low.x) * ppm + 2 * margin).rounded(.up), thin = ((high.z - low.z) * ppm + 2 * margin).rounded(.up)
        let width = Int(wide + thin), height = Int(tall * 2)
        /// Pixel of a point in chart 0 front, 1 back, 2 left, 3 right.
        func spot(_ p: V3, _ chart: Int) -> SIMD2<Float> {
            let y = margin + (high.y - p.y) * ppm + (chart % 2 == 1 ? tall : 0)
            return chart < 2 ? [margin + (p.x - low.x) * ppm, y] : [wide + margin + (p.z - low.z) * ppm, y]
        }

        // Split the surface where it turns from one view to the next.
        var out = MeshData(), uv: [SIMD2<Float>] = [], charts = [[UInt32]](repeating: [], count: 4), known = [Int32](repeating: -1, count: mesh.positions.count * 4)
        for t in stride(from: 0, to: mesh.indices.count, by: 3) {
            let v = (0..<3).map { Int(mesh.indices[t + $0]) }, n = v.reduce(V3.zero) { $0 + mesh.normals[$1] } / 3, p = v.reduce(V3.zero) { $0 + mesh.positions[$1] } / 3
            // Seen from the side, the inside of one leg lies on top of the outside of the other, so it goes with the front or back.
            let chart = abs(n.x) > 0.75 * length(n) && p.x * n.x > 0 && !isArm(p) ? (n.x > 0 ? 2 : 3) : (n.z >= 0 ? 0 : 1)
            for i in v {
                if known[i * 4 + chart] < 0 {
                    known[i * 4 + chart] = Int32(out.positions.count)
                    out.positions.append(mesh.positions[i]); out.normals.append(mesh.normals[i])
                    uv.append(spot(mesh.positions[i], chart))
                }
                charts[chart].append(UInt32(known[i * 4 + chart]))
            }
        }
        out.indices = charts.flatMap { $0 }
        mesh = out

        var picture = [UInt8](repeating: 0, count: width * height * 4)
        let shape = out, places = uv, parts = charts
        front.cutout.withPixels { f in back.withPixels { b in side.withPixels { s in picture.withUnsafeMutableBufferPointer { raw in
            nonisolated(unsafe) let picture = raw, f = f, b = b, s = s
            DispatchQueue.concurrentPerform(iterations: 4) { chart in
                let list = parts[chart]
                for t in stride(from: 0, to: list.count, by: 3) {
                    let i = Int(list[t]), j = Int(list[t + 1]), k = Int(list[t + 2]), a = places[i], u = places[j] - a, v = places[k] - a
                    let area = u.x * v.y - u.y * v.x
                    guard abs(area) > 1e-3 else { continue }
                    let least = simd_min(a, simd_min(places[j], places[k])), most = simd_max(a, simd_max(places[j], places[k]))
                    for y in Int(least.y - 0.5)...Int(most.y + 0.5) {
                        for x in Int(least.x - 0.5)...Int(most.x + 0.5) {
                            let d = SIMD2(Float(x) + 0.5, Float(y) + 0.5) - a
                            let q = (d.x * v.y - d.y * v.x) / area, r = (u.x * d.y - u.y * d.x) / area
                            guard q > -0.01, r > -0.01, q + r < 1.01 else { continue }
                            let o = 1 - q - r
                            let c = colour(shape.positions[i] * o + shape.positions[j] * q + shape.positions[k] * r, shape.normals[i] * o + shape.normals[j] * q + shape.normals[k] * r, f, b, s)
                            let at = (y * width + x) * 4
                            for m in 0..<3 { picture[at + m] = UInt8(min(max(c[m], 0), 255)) }
                            picture[at + 3] = 255
                        }
                    }
                }
            }
        } } } }
        Self.fillGaps(&picture, width)

        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(picture) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw PhotoBody.Failure.badSide }
        return (uv.map { $0 / SIMD2(Float(width), Float(height)) }, image)
    }

    private func colour(_ p: V3, _ normal: V3, _ f: UnsafeBufferPointer<UInt8>, _ b: UnsafeBufferPointer<UInt8>, _ s: UnsafeBufferPointer<UInt8>) -> V3 {
        let n = normalize(normal), isArm = isArm(p)
        var ahead = pow(max(n.z, 0), 3), behind = pow(max(-n.z, 0), 3)
        if n.z >= 0 { ahead += 0.02 } else { behind += 0.02 }
        // In the side drawing an arm covers the shoulder.
        let covered = 1 - smooth((abs(p.y - shoulders) - 0.075) / 0.03)
        // Nor does it show the inside of the legs.
        var beside = isArm || p.x * n.x < 0 ? 0 : pow(abs(n.x), 3) * (1 - covered)
        var sum = V3.zero
        if ahead > 0.001 { sum += front.cutout.colour(p.x, p.y, f) * ahead }
        if behind > 0.001 { let q = self.behind(p, isArm: isArm); sum += back.colour(q.x, q.y, b) * behind }
        if beside > 0.001 {
            let c = side.colour(self.beside(p) + origin, p.y, s)
            if p.y > front.neck - 0.05, n.z > -0.35 {
                // Hair beside the face lies further out than the cheek the profile shows at the same depth.
                // Where the two disagree, the front is right. Without such hair the side is, as it saw this squarely.
                let apart = distance(c, front.cutout.colour(p.x, p.y, f)) / 45, square = smooth((abs(n.x) - 0.6) / 0.25) * (1 - longHair)
                let trust = max(smooth(-n.z / 0.35), square)
                beside *= trust + (1 - trust) * exp(-apart * apart)
            }
            sum += c * beside
        }
        return sum / (ahead + behind + beside)
    }

    /// Carries the colours a little past the edge of each piece, and paints the rest in their average, so no line shows along the seams.
    private static func fillGaps(_ picture: inout [UInt8], _ w: Int) {
        let h = picture.count / 4 / w
        var sum = SIMD3<Int>.zero, count = 0, edge: [Int] = []
        for i in 0..<(w * h) where picture[i * 4 + 3] == 255 {
            sum = sum &+ SIMD3(Int(picture[i * 4]), Int(picture[i * 4 + 1]), Int(picture[i * 4 + 2])); count += 1
            let x = i % w, y = i / w
            if x > 0, y > 0, x < w - 1, y < h - 1, picture[i * 4 - 1] == 0 || picture[i * 4 + 7] == 0 || picture[(i - w) * 4 + 3] == 0 || picture[(i + w) * 4 + 3] == 0 { edge.append(i) }
        }
        for _ in 0..<6 {
            var next: [Int] = []
            for i in edge {
                let x = i % w, y = i / w
                func reach(_ j: Int) {
                    guard picture[j * 4 + 3] == 0 else { return }
                    for k in 0..<4 { picture[j * 4 + k] = picture[i * 4 + k] }
                    next.append(j)
                }
                if x > 0 { reach(i - 1) }
                if x < w - 1 { reach(i + 1) }
                if y > 0 { reach(i - w) }
                if y < h - 1 { reach(i + w) }
            }
            edge = next
        }
        let mean = sum / max(count, 1)
        for i in 0..<(w * h) where picture[i * 4 + 3] == 0 { for k in 0..<3 { picture[i * 4 + k] = UInt8(mean[k]) }; picture[i * 4 + 3] = 255 }
    }

    // MARK: Skeleton

    /// The drawings show the palms, but arms are rigged with the palms down. The turn is spread along the forearm, as in a real one.
    func turnHands(_ mesh: inout MeshData) {
        for i in mesh.positions.indices {
            let p = mesh.positions[i]
            guard isArm(p) else { continue }
            let line = front.arms[p.x > 0 ? 0 : 1], from = abs(line[1].x), to = abs(line[2].x)
            let t = smooth((abs(p.x) - from) / max(to - from, 0.05))
            guard t > 0 else { continue }
            let turn = Quat(angle: t * .pi / 2, axis: V3(1, 0, 0)), middle = V3(p.x, front.arm(p.x), armDepth)
            mesh.positions[i] = middle + turn.act(p - middle)
            mesh.normals[i] = turn.act(mesh.normals[i])
        }
    }

    /// A skeleton with Mixamo's names, so other apps know it too.
    func bones() -> [PhotoBody.Bone] {
        func middle(_ y: Float) -> Float { let d = depth[index(y)]; return (d.low + d.high) / 2 }
        var out: [PhotoBody.Bone] = []
        func add(_ name: String, _ parent: Int?, _ at: V3) -> Int { out.append(.init(name: "mixamorig_" + name, parent: parent, at: at)); return out.count - 1 }
        let hip = front.legs[0][0].y, base = hip + 0.035, top = front.neck
        let hips = add("Hips", nil, [0, base, middle(base)])
        var chest = hips
        for (i, name) in ["Spine", "Spine1", "Spine2"].enumerated() {
            let y = base + (top - base) * [0.20, 0.43, 0.66][i]
            chest = add(name, chest, [0, y, middle(y) * 0.8])
        }
        // The spine runs down the back of the neck, not through the hair.
        let neck = add("Neck", chest, [0, top, armDepth]), head = add("Head", neck, [0, front.skull, armDepth + 0.01])
        _ = add("HeadTop_End", head, [0, Cutout.height - 0.01, armDepth + 0.015])
        for (i, side) in ["Left", "Right"].enumerated() {
            let arm = front.arms[i], leg = front.legs[i], sign: Float = i == 0 ? 1 : -1
            func at(_ p: SIMD2<Float>) -> V3 { V3(p.x, p.y, armDepth) }
            let collar = add(side + "Shoulder", chest, [sign * 0.045, arm[0].y + 0.01, armDepth])
            // The joint sits below the top of the shoulder.
            let upper = add(side + "Arm", collar, at([arm[0].x, front.arm(arm[0].x)])), fore = add(side + "ForeArm", upper, at(arm[1]))
            let hand = add(side + "Hand", fore, at(arm[2]))
            _ = add(side + "Hand_End", hand, at((arm[2] + arm[3]) / 2))

            let ankle = depth[index(0.10 * Cutout.height)], foot = depth[index(0.012 * Cutout.height)], z = (ankle.low + ankle.high) / 2
            let thigh = add(side + "UpLeg", hips, [leg[0].x, hip, middle(hip)]), shin = add(side + "Leg", thigh, [leg[1].x, leg[1].y, middle(leg[1].y)])
            let heel = add(side + "Foot", shin, [leg[2].x, leg[2].y, z]), ball = add(side + "ToeBase", heel, [leg[2].x, 0.02, z + 0.68 * (foot.high - z)])
            _ = add(side + "Toe_End", ball, [leg[2].x, 0.02, foot.high - 0.01])
        }
        return out
    }
}
