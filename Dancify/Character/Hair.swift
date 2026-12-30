import SceneKit
import simd

/// Where hair is free to move: a few chains of points running from the scalp down to the tips,
/// as they hang when the head is upright. Each stretch between two points becomes a bone.
struct HairStrands: Sendable, Equatable {
    var chains: [[V3]]
    /// Directions of the chains around the head, for hair that hangs all the way round.
    private var angles: [Float] = []
    private var centre = V3.zero
    private var top: Float = 0
    private var drop: Float = 1

    var segments: Int { chains[0].count - 1 }
    var boneCount: Int { chains.count * segments }

    /// A single tail, like a ponytail.
    init(tail: [V3]) { chains = [tail] }

    /// Hair hanging around the head. `points` are its vertices, `top` is where it stops lying on the skull.
    init?(around centre: V3, top: Float, points: [V3]) {
        let low = points.filter { $0.y < top }
        guard low.count > 24 else { return nil }
        let ys = low.map(\.y).sorted(), bottom = ys[ys.count / 50]
        guard top - bottom > 0.05 else { return nil }
        self.centre = centre
        self.top = top
        drop = top - bottom
        func angle(_ p: V3) -> Float { atan2(p.x - centre.x, centre.z - p.z) }
        let all = low.map(angle).sorted()
        let from = all[all.count / 50], to = all[all.count - 1 - all.count / 50]
        let levels = drop > 0.30 ? 5 : drop > 0.14 ? 4 : 3
        angles = to - from < 0.5 ? [(from + to) / 2] : (0..<6).map { from + (to - from) * (Float($0) + 0.5) / 6 }
        let width = max(0.25, (to - from) / 6 * 0.75), tall = drop / Float(levels - 1) * 0.6
        var out: [[V3]] = []
        for a in angles {
            var chain: [V3] = []
            for level in 0..<levels {
                let y = top - drop * Float(level) / Float(levels - 1)
                let near = low.filter { abs($0.y - y) < tall && abs(angle($0) - a) < width }
                let r = near.isEmpty ? chain.last.map { length(V3($0.x - centre.x, 0, $0.z - centre.z)) } ?? 0.11
                    : near.reduce(0) { $0 + length(V3($1.x - centre.x, 0, $1.z - centre.z)) } / Float(near.count)
                chain.append(V3(centre.x + sin(a) * r, y, centre.z - cos(a) * r))
            }
            out.append(chain)
        }
        chains = out
    }

    /// How much each bone moves a point; whatever is left over stays with the head.
    func influences(at p: V3) -> [(bone: Int, weight: Float)] {
        var u: Float, sides: [(Int, Float)]
        if angles.isEmpty {
            (u, sides) = (along(chains[0], p), [(0, 1)])
        } else {
            u = (top - p.y) / drop * Float(segments)
            let a = atan2(p.x - centre.x, centre.z - p.z)
            let next = angles.firstIndex { $0 > a } ?? angles.count
            if next == 0 { sides = [(0, 1)] } else if next == angles.count { sides = [(next - 1, 1)] } else {
                let t = (a - angles[next - 1]) / (angles[next] - angles[next - 1])
                sides = [(next - 1, 1 - t), (next, t)]
            }
        }
        guard u > 0 else { return [] }
        let free = angles.isEmpty ? 1 : smooth(u / 0.6), at = u - 0.5, low = Int(at.rounded(.down)), t = smooth(at - Float(low))
        var out: [(Int, Float)] = []
        for (chain, share) in sides {
            for (segment, weight) in [(low, 1 - t), (low + 1, t)] where share * weight * free > 0.001 {
                if segment < 0, !angles.isEmpty { continue }
                out.append((chain * segments + min(max(segment, 0), segments - 1), share * weight * free))
            }
        }
        return out
    }

    /// Distance along a chain, in segments, of the nearest point on it.
    private func along(_ chain: [V3], _ p: V3) -> Float {
        var best = (Float.infinity, Float(0))
        for i in 0..<(chain.count - 1) {
            let d = chain[i + 1] - chain[i], t = min(max(dot(p - chain[i], d) / length_squared(d), 0), 1)
            let gap = distance(p, chain[i] + d * t)
            if gap < best.0 { best = (gap, Float(i) + t) }
        }
        return max(best.1, 0.001)
    }
}

/// Lets chains of points trail, swing and settle, the way hair and loose cloth follow a body.
/// Everything is in the dancer's own space, in metres.
struct HairMotion: Sendable {
    /// Where each stretch of a chain ends up: its upper end, and how far it has turned from rest.
    struct Placement: Sendable { var position: V3, turn: Quat }

    private let rest: [[V3]]
    private let lengths: [[Float]]
    /// How far each point keeps from the spine and the middle of the skull; hair never sinks into the body.
    private let fromSpine: [[Float]]
    private let fromSkull: [[Float]]
    /// Which side of the spine each point belongs on, with the chest facing forwards.
    private let side: [[V3]]
    private var points: [[V3]]
    private var before: [[V3]]
    private var goals: [[V3]]
    private var spine: [V3]
    private var skull: V3
    private var isSettled = false
    private var spin: [ClothGravity.Spin]
    private var lastStep: Float = 0
    /// The last so many chains are one head of hair.
    private let strandsTogether: Int
    /// Which way each chain leaves the head. Upside down, hair curves round that way on its way to the ground.
    private let outward: [V3]
    /// Cloth clears the waist and shoulders. Hair wraps around the skull.
    private let isHair: [Bool]

    /// `spine` runs from the hips to the neck, in the same resting position as the chains.
    init(rest: [[V3]], spine: [V3], skull: V3, together: Int, isHair: [Bool]? = nil) {
        spin = Array(repeating: .init(), count: rest.count)
        self.isHair = isHair ?? rest.map { _ in true }
        outward = rest.enumerated().map { i, c in
            let centre = isHair?[i] == false ? Self.nearest(c[0], spine).point : skull
            let d = V3(c[0].x - centre.x, 0, c[0].z - centre.z)
            return length(d) > 0.01 ? simd_normalize(d) : V3(0, 0, -1)
        }
        strandsTogether = together
        self.rest = rest
        self.spine = spine
        self.skull = skull
        lengths = rest.map { c in zip(c, c.dropFirst()).map { distance($0, $1) } }
        // A skirt tip below the pelvis is far from the spine vertically. Treating that
        // whole distance as a collision radius forces the hem out when the knees bend.
        fromSpine = rest.enumerated().map { i, chain in
            let limit: Float = isHair?[i] == false ? 0.12 : .infinity
            return chain.map { p in min(limit, distance(p, Self.nearest(p, spine).point) * 0.97) }
        }
        let directions = outward
        side = rest.enumerated().map { i, chain in
            if isHair?[i] == false { return Array(repeating: directions[i], count: chain.count) }
            return chain.map { p in simd_normalize(p - Self.nearest(p, spine).point + V3(0, 0, -1e-5)) }
        }
        fromSkull = rest.map { $0.map { p in min(distance(p, skull) * 0.97, 0.16) } }
        points = rest; before = rest; goals = rest
    }

    /// The nearest point on a line, and whether it is alongside rather than off one of the ends.
    private static func nearest(_ p: V3, _ line: [V3]) -> (point: V3, isBeside: Bool) {
        var best = (point: line[0], isBeside: false), gap = Float.infinity
        for i in 0..<(line.count - 1) {
            let a = line[i], d = line[i + 1] - a, t = dot(p - a, d) / max(length_squared(d), 1e-8)
            let q = a + d * min(max(t, 0), 1), g = distance_squared(p, q)
            if g < gap { gap = g; best = (q, (i > 0 || t > 0) && (i < line.count - 2 || t < 1)) }
        }
        return best
    }

    /// `anchors` say how the body part each chain hangs from has moved since rest. `travel` is how far
    /// the whole dancer was carried since the last frame. With `dt == 0` everything simply hangs still.
    mutating func update(anchors: [simd_float4x4], spine nextSpine: [V3], skull nextSkull: V3, chest: Quat = .identity, travel: V3, dt: Float) -> [[Placement]] {
        let turns = anchors.map { m in Quat(simd_float3x3(Self.unit(m.columns.0), Self.unit(m.columns.1), Self.unit(m.columns.2))).normalized }
        // Where each chain would come to hang: as at rest while upright, towards the ground as the head tilts.
        var lines: [[V3]] = [], next: [[V3]] = [], clear: [[Float]] = []
        for c in rest.indices {
            spin[c].step(turns[c], dt: dt)
            let root = anchors[c] * SIMD4(rest[c][0], 1), down = V3(0, -1, 0), tilt = down - turns[c].act(down)
            var chain = [V3(root.x, root.y, root.z)], along: [V3] = []
            // 0 for any ordinary nod, 1 when the head hangs upside down.
            let over = isHair[c] ? smooth((0.35 - dot(down, turns[c].act(down))) / 1.1) : 0, out = turns[c].act(outward[c])
            let sweep = spin[c].sweep(down: turns[c].act(down), outward: out)
            // At rest the tips are far below the skull. Upside down they may lie as close to it as the roots do.
            let close = max(fromSkull[c][0], 0.105)
            clear.append(fromSkull[c].map { $0 + (min($0, close) - $0) * over })
            // Short hair has little length to curve round in, so it turns down right away.
            let short = 2 * max(0, 0.30 - lengths[c].reduce(0, +))
            for i in lengths[c].indices {
                let hung = turns[c].act(simd_normalize(rest[c][i + 1] - rest[c][i]))
                let direction: V3
                if isHair[c] {
                    let fraction = Float(i) / Float(lengths[c].count)
                    let leaning = simd_normalize(hung + tilt * (0.55 + 0.35 * fraction) + V3(0, -1e-4, 0))
                    let share = min(1, 0.64 + 0.3 * Float(i) + short)
                    let falling = simd_normalize(hung * (1 - share) + down * share + out * (0.7 * (1 - share)) + V3(0, -1e-4, 0))
                    direction = simd_normalize(mix(leaning, falling, t: over) + out * (0.4 * over * (1 - over)))
                } else {
                    // The sewn edge rolls out first. Each subsequent link hangs more freely.
                    // Following an arc avoids a zero direction at the top of a flip.
                    let localDown = turns[c].act(down)
                    let fall = ClothGravity.release(localDown, outward: out)
                    let reach = Float(i) / Float(max(1, lengths[c].count - 1))
                    let clearance = (lengths[c].count == 1 ? Float(0.34) : 0.78) * (1 - reach) + 0.08
                    let arc = ClothGravity.bend(fall, down: localDown, outward: out, clearance: clearance)
                    let away = arc.act(localDown)
                    let line = mix(arc.act(hung), away, t: fall)
                    let across = down - localDown * dot(down, localDown)
                    let lateral = across - out * min(0, dot(across, out))
                    direction = simd_normalize(line + lateral * (0.36 * (1 - fall)) + V3(0, -1e-4, 0))
                }
                // Leave the attachment still, let the tips fan out and trail.
                let free = Float(i + 1) / Float(lengths[c].count)
                let swept = simd_normalize(direction + sweep * free)
                var p = chain[i] + swept * lengths[c][i]
                if over > 0 {       // round the skull, not through it
                    let k = p - nextSkull, kl = length(k)
                    if kl < clear[c][i + 1], kl > 1e-5 { p += k / kl * (clear[c][i + 1] - kl) * over }
                }
                along.append(simd_normalize(p - chain[i]))
                chain.append(chain[i] + along[i] * lengths[c][i])
            }
            next.append(chain); lines.append(along)
        }
        let jumped = dt > 0.12 || length(travel) > 1.5 || zip(goals, next).contains { distance($0[0], $1[0]) > 0.8 }
        if dt <= 0 || !isSettled || jumped {
            points = next; before = next; lastStep = 0
            isSettled = dt > 0
        } else {
            let steps = max(1, Int((min(dt, 0.1) * 90).rounded(.up))), h = min(dt, 0.1) / Float(steps)
            let follow = 1 - exp(-7 * h), shift = travel / Float(steps), widest = Float(cos(48 * Double.pi / 180))
            // Verlet displacement represents one substep of velocity. Rescale it
            // when the renderer changes frame rate mid-turn.
            let ratio = lastStep > 0 ? min(2, h / lastStep) : 1
            lastStep = h
            for step in 1...steps {
                let t = Float(step) / Float(steps)
                let line = zip(spine, nextSpine).map { $0 + ($1 - $0) * t }, ball = skull + (nextSkull - skull) * t
                for c in points.indices {
                    let last = points[c].count - 1
                    points[c][0] = goals[c][0] + (next[c][0] - goals[c][0]) * t
                    for i in 1...last {
                        let goal = goals[c][i] + (next[c][i] - goals[c][i]) * t
                        let old = points[c][i] - shift, was = before[c][i] - shift
                        // Firm near the scalp, loose towards the tips, and dragged along by the air and the hair around it.
                        let spring = 15 - 7 * Float(i) / Float(last), carried = (next[c][i] - goals[c][i]) / Float(steps) + shift
                        let prior = (old - was) * (step == 1 ? ratio : 1)
                        let speed = prior + (carried - prior) * follow
                        var p = old + speed + (goal - old) * spring * spring * h * h
                        for _ in 0..<2 {
                            let near = Self.nearest(p, line), s = p - near.point, sl = length(s), out = (isHair[c] ? chest : turns[c]).act(side[c][i])
                            if near.isBeside, sl < 0.25, dot(s, out) < 0 {
                                p = near.point + out * fromSpine[c][i]        // never through to the other side
                            } else if sl < fromSpine[c][i], sl > 1e-5 {
                                p += s / sl * (fromSpine[c][i] - sl)
                            }
                            let k = p - ball, kl = length(k)
                            if kl < clear[c][i], kl > 1e-5 { p += k / kl * (clear[c][i] - kl) }
                            p.y = max(p.y, 0.012)
                            let d = p - points[c][i - 1], l = length(d)
                            guard l > 1e-6 else { continue }
                            var way = d / l
                            // Heavy enough never to fly straight out.
                            let mid = lines[c][i - 1], lean = dot(way, mid)
                            if lean < widest {
                                let side = way - mid * lean, sl = length(side)
                                way = mid * widest + (sl > 1e-5 ? side / sl : .zero) * (1 - widest * widest).squareRoot()
                            }
                            p = points[c][i - 1] + way * lengths[c][i - 1]
                        }
                        before[c][i] = old
                        points[c][i] = p
                    }
                }
                mingle(next, t)
            }
        }
        goals = next; spine = nextSpine; skull = nextSkull

        return points.indices.map { c in
            (0..<(points[c].count - 1)).map { i in
                let hung = turns[c].act(simd_normalize(rest[c][i + 1] - rest[c][i])), now = simd_normalize(points[c][i + 1] - points[c][i])
                // The shortest way between opposite directions is anybody's guess, so go by way of the side the hair grows on.
                let radial = turns[c].act(outward[c])
                let back = smooth((-0.05 - dot(hung, now)) / 0.65)
                let tangent = radial - hung * dot(radial, hung)
                let around = length_squared(tangent) > 1e-6 ? simd_normalize(tangent) : turns[c].act(V3(0, -1, 0))
                let way = simd_normalize((hung + now) * (1 - back) + around * back + V3(0, 0, 1e-5))
                return Placement(position: points[c][i], turn: (Quat(from: way, to: now) * Quat(from: hung, to: way) * turns[c]).normalized)
            }
        }
    }

    /// Neighbouring strands of one head of hair share their movement, so it swings as a body.
    private mutating func mingle(_ next: [[V3]], _ t: Float) {
        guard strandsTogether > 1 else { return }
        let first = points.count - strandsTogether, count = points[first].count
        for i in 1..<count {
            let away = (first..<points.count).map { c in points[c][i] - (goals[c][i] + (next[c][i] - goals[c][i]) * t) }
            for k in away.indices {
                let around = (away[max(k - 1, 0)] + away[min(k + 1, away.count - 1)]) / 2
                points[first + k][i] += (around - away[k]) * 0.18
            }
        }
    }

    private static func unit(_ c: SIMD4<Float>) -> V3 { simd_normalize(V3(c.x, c.y, c.z)) }
}

@MainActor
extension HairMotion {
    static func spine(_ s: SolvedPose) -> [V3] { [s[.hips], s[.spine], s[.chest], s[.neck]] }
    static func skull(_ s: SolvedPose, _ skeleton: Skeleton) -> V3 {
        s[.head] + s.rotation[Joint.head.rawValue].act(V3(0, 0.12 * skeleton.headSize, 0))
    }

    /// One node per stretch of hair, hanging at rest.
    static func bones(for strands: HairStrands, in root: SCNNode) -> [[SCNNode]] {
        strands.chains.map { chain in
            chain.dropLast().map { p in
                let node = SCNNode()
                node.name = "strand"
                node.simdPosition = p
                root.addChildNode(node)
                return node
            }
        }
    }

    static func inverseBind(_ strands: HairStrands) -> [simd_float4x4] {
        strands.chains.flatMap { $0.dropLast().map { p in
            var m = matrix_identity_float4x4
            m.columns.3 = SIMD4(-p, 1)
            return m
        } }
    }
}
