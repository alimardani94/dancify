import SceneKit
import simd

/// Reads the shape of a mesh, and tells which of its parts hang together.
struct MeshShape {
    var points: [V3]
    var triangles: [SIMD3<Int32>]

    /// `place` puts the mesh's own coordinates wherever they are wanted.
    init?(_ geometry: SCNGeometry, place: simd_float4x4) {
        guard let source = geometry.sources(for: .vertex).first, source.usesFloatComponents, source.bytesPerComponent == 4,
              source.componentsPerVector >= 3, source.vectorCount > 0, source.vectorCount < 1_000_000 else { return nil }
        points = source.data.withUnsafeBytes { raw in
            (0..<source.vectorCount).map { i -> V3 in
                let at = source.dataOffset + i * source.dataStride
                func f(_ c: Int) -> Float { raw.loadUnaligned(fromByteOffset: at + c * 4, as: Float.self) }
                let p = place * SIMD4(f(0), f(1), f(2), 1)
                return V3(p.x, p.y, p.z)
            }
        }
        triangles = []
        let count = points.count
        for element in geometry.elements {
            guard let list = Self.triangles(element, count: count) else { return nil }
            triangles += list
        }
    }

    /// The corners of an element's triangles, or nil when it holds something else or points past the end.
    static func triangles(_ element: SCNGeometryElement, count: Int) -> [SIMD3<Int32>]? {
        let size = element.bytesPerIndex, n = element.primitiveCount * 3
        guard element.primitiveType == .triangles, [2, 4].contains(size), element.indicesChannelCount == 1, n * size <= element.data.count else { return nil }
        var out: [SIMD3<Int32>] = []
        out.reserveCapacity(element.primitiveCount)
        return element.data.withUnsafeBytes { raw in
            func index(_ k: Int) -> Int32 {
                size == 2 ? Int32(raw.loadUnaligned(fromByteOffset: k * 2, as: UInt16.self)) : Int32(truncatingIfNeeded: raw.loadUnaligned(fromByteOffset: k * 4, as: UInt32.self))
            }
            for t in 0..<element.primitiveCount {
                let v = SIMD3(index(t * 3), index(t * 3 + 1), index(t * 3 + 2))
                guard v.min() >= 0, v.max() < count else { return nil }
                out.append(v)
            }
            return out
        }
    }

    /// Numbers the separate pieces a set of meshes is made of, one number per point, mesh after mesh.
    /// Points in the same place belong together, also across meshes: a face and a scalp are often two.
    static func pieces(_ meshes: [MeshShape]) -> [Int32] {
        var parent = welded(meshes)
        func top(_ i: Int32) -> Int32 {
            var a = i
            while parent[Int(a)] != a { parent[Int(a)] = parent[Int(parent[Int(a)])]; a = parent[Int(a)] }
            return a
        }
        var start: Int32 = 0
        for m in meshes {
            for t in m.triangles {
                let r = top(start + t.x)
                parent[Int(top(start + t.y))] = r
                parent[Int(top(start + t.z))] = top(r)
            }
            start += Int32(m.points.count)
        }
        return parent.indices.map { top(Int32($0)) }
    }

    /// For every point, the first point that lies in the same place.
    static func welded(_ meshes: [MeshShape]) -> [Int32] {
        let total = meshes.reduce(0) { $0 + $1.points.count }
        var low = V3(repeating: .infinity), high = -low
        for m in meshes { for p in m.points { low = simd_min(low, p); high = simd_max(high, p) } }
        let fine = 90_000 / max((high - low).max(), 1e-9)
        var first: [SIMD3<Int32>: Int32] = [:]
        first.reserveCapacity(total)
        var out: [Int32] = []
        out.reserveCapacity(total)
        for m in meshes {
            for p in m.points {
                let key = SIMD3<Int32>(((p - low) * fine).rounded(.toNearestOrEven)), me = Int32(out.count)
                if let j = first[key] { out.append(j) } else { first[key] = me; out.append(me) }
            }
        }
        return out
    }
}

/// Ties a body to a skeleton that came along without being attached to it.
///
/// Some exports keep every bone in the right place but lose which bone moves which bit of skin.
/// That is worked out again here: the body is filled with small cells, and each point follows
/// the bones that are nearest when measured through the body. A hand hanging beside a hip is
/// close to it in space, but a long way off through the arm, so the two don't pull on each other.
enum SkinBuilder {
    /// A bone that moves by itself, with the lines inside the body that belong to it.
    private struct Bone { var node: SCNNode, lines: [(a: V3, b: V3)] = [], reach: Float }

    /// Attaches every loose mesh in the scene. Does nothing when there is a skin already, or no human skeleton.
    static func attach(_ scene: SCNScene) {
        let root = scene.rootNode
        guard root.childNodes(passingTest: { n, stop in n.skinner != nil }).isEmpty, let found = try? ModelRig.findBones(in: root, skinned: []) else { return }
        let nodes = root.childNodes { n, _ in n.geometry != nil }
        func place(_ n: SCNNode) -> simd_float4x4 { root.simdConvertTransform(matrix_identity_float4x4, from: n) }
        func point(_ n: SCNNode) -> V3 { let c = place(n).columns.3; return V3(c.x, c.y, c.z) }
        var holders: [SCNNode] = [], shapes: [MeshShape] = []
        for n in nodes { if let s = MeshShape(n.geometry!, place: place(n)) { holders.append(n); shapes.append(s) } }
        guard !shapes.isEmpty else { return }

        // Files come in any unit; measure against a body to know how long a metre is.
        let neck = point(found.joints[.neck]!), feet = (point(found.joints[.footL]!) + point(found.joints[.footR]!)) / 2
        let metre = distance(neck, feet) / 1.38
        guard metre.isFinite, metre > 1e-6 else { return }

        let bones = bones(found, point: point, metre: metre)
        guard let body = Body(shapes, metre: metre) else { return }
        // A mesh far from its skeleton belongs to something else.
        guard body.contains(point(found.joints[.chest]!)), body.contains(point(found.joints[.legL]!)) || body.contains(point(found.joints[.shinL]!)) else { return }
        let paths = bones.map { body.distances(from: $0.lines, reach: $0.reach * metre) }

        var weights: [[SIMD4<Float>]] = [], indices: [[SIMD4<UInt16>]] = []
        var near = [Float](repeating: 0, count: bones.count)
        for s in shapes {
            var w: [SIMD4<Float>] = [], b: [SIMD4<UInt16>] = []
            w.reserveCapacity(s.points.count); b.reserveCapacity(s.points.count)
            for p in s.points {
                let corners = body.corners(p)
                var isReached = false
                for k in bones.indices {
                    let straight = bones[k].lines.reduce(Float.infinity) { min($0, gap(p, $1.a, $1.b)) }
                    var through: Float = 0, share: Float = 0
                    for c in corners where paths[k][c.cell].isFinite { through += paths[k][c.cell] * c.weight; share += c.weight }
                    guard share > 0 else { near[k] = -max(straight, 0.004 * metre); continue }
                    isReached = true
                    through /= share
                    // Steps from cell to cell overestimate a little; only a real detour counts.
                    let detour = smooth((through / (straight + 0.015 * metre) - 1.12) / 0.35)
                    near[k] = max(straight + (max(through, straight) - straight) * detour, 0.004 * metre)
                }
                // Bits that float free of the body, like a badge, go by plain distance.
                for k in bones.indices where near[k] < 0 { near[k] = isReached ? .infinity : -near[k] }
                let (i, v) = strongest(near)
                b.append(i); w.append(v)
            }
            weights.append(w); indices.append(b)
        }
        let pieces = MeshShape.pieces(shapes)
        holdTogether(shapes, pieces, &indices, &weights, metre: metre)
        fitUnderClothes(holders, shapes, pieces, &indices, &weights, bones.map(\.node), found, up: point(found.joints[.head]!) - neck, metre: metre)

        for (n, holder) in holders.enumerated() {
            let here = place(holder), w = weights[n], b = indices[n]
            let skinner = SCNSkinner(
                baseGeometry: holder.geometry, bones: bones.map(\.node),
                boneInverseBindTransforms: bones.map { NSValue(scnMatrix4: SCNMatrix4(place($0.node).inverse * here)) },
                boneWeights: SCNGeometrySource(data: w.withUnsafeBytes { Data($0) }, semantic: .boneWeights, vectorCount: w.count, usesFloatComponents: true,
                                               componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16),
                boneIndices: SCNGeometrySource(data: b.withUnsafeBytes { Data($0) }, semantic: .boneIndices, vectorCount: b.count, usesFloatComponents: false,
                                               componentsPerVector: 4, bytesPerComponent: 2, dataOffset: 0, dataStride: 8))
            holder.skinner = skinner
        }
    }

    // MARK: Bones

    private static func bones(_ found: ModelRig.Found, point: (SCNNode) -> V3, metre: Float) -> [Bone] {
        var out: [Bone] = [], owner: [ObjectIdentifier: Int] = [:]
        func add(_ n: SCNNode, reach: Float) {
            guard owner[ObjectIdentifier(n)] == nil else { return }
            owner[ObjectIdentifier(n)] = out.count
            out.append(Bone(node: n, reach: reach))
        }
        for n in found.spine { add(n, reach: 0.45) }
        for j in Joint.allCases { if let n = found.joints[j] { add(n, reach: 0.45) } }
        for n in found.collars.values { add(n, reach: 0.30) }
        for hand in [Joint.handL, .handR] {
            found.joints[hand]?.enumerateChildNodes { n, _ in
                let name = ModelRig.plainName(n.name ?? "")
                if n.geometry == nil, ["index", "mid", "ring", "pinky", "thumb"].contains(where: name.contains) { add(n, reach: 0.12) }
            }
        }
        for foot in [Joint.footL, .footR] { if let toes = ModelRig.toes(of: found.joints[foot]!) { add(toes, reach: 0.25) } }
        // Everything between and beyond (twist bones, jaw) goes along with the bone it hangs from.
        func visit(_ n: SCNNode, _ mine: Int, _ from: V3?) {
            let me = owner[ObjectIdentifier(n)] ?? mine, here = point(n)
            let children = n.childNodes.filter { $0.geometry == nil && !$0.childNodes.contains { $0.geometry != nil } }
            for c in children {
                let there = point(c)
                // A helper bone at the origin of the file would claim half the body.
                if distance(here, there) < 0.6 * metre { out[me].lines.append((here, there)) }
                visit(c, me, here)
            }
            if children.isEmpty, me != mine || out[me].lines.isEmpty {
                // Nothing tells where the last bone ends, so it carries on the way it was going.
                let way = from.map { here - $0 } ?? .zero, l = length(way)
                let long = me == owner[ObjectIdentifier(found.joints[.head]!)] ? 0.16 * metre : min(l * 0.8, 0.12 * metre)
                out[me].lines.append((here, l > 1e-6 ? here + way / l * long : here))
            }
        }
        visit(found.joints[.hips]!, owner[ObjectIdentifier(found.joints[.hips]!)]!, nil)
        // A chest is wide, and its bones all run down the middle. Without ribs, its sides would be nearer to the
        // upper arms, and go up with them like wings.
        let left = point(found.joints[.armL]!), right = point(found.joints[.armR]!), middle = (left + right) / 2, wide = (left - right) * 0.3
        for (i, n) in found.spine.enumerated() {
            let here = point(n), isTop = i == found.spine.count - 1, next = isTop ? here + (middle - here) * 0.6 : point(found.spine[i + 1])
            for side in [wide, -wide] { out[owner[ObjectIdentifier(n)]!].lines.append((here + side, next + side)) }
        }
        return out.filter { !$0.lines.isEmpty }
    }

    private static func gap(_ p: V3, _ a: V3, _ b: V3) -> Float {
        let d = b - a, l = length_squared(d)
        return distance(p, l > 1e-12 ? a + d * min(max(dot(p - a, d) / l, 0), 1) : a)
    }

    /// The four bones that matter most to a point, given its distance to each.
    private static func strongest(_ near: [Float]) -> (SIMD4<UInt16>, SIMD4<Float>) {
        var best = [(Int, Float)](repeating: (0, .infinity), count: 5)
        for (k, d) in near.enumerated() where d < best[4].1 {
            var i = 4
            while i > 0, best[i - 1].1 > d { best[i] = best[i - 1]; i -= 1 }
            best[i] = (k, d)
        }
        guard best[0].1.isFinite else { return (.zero, SIMD4(1, 0, 0, 0)) }
        func pull(_ d: Float) -> Float { let r = best[0].1 / d, r2 = r * r; return r2 * r2 * r2 }
        // Taking off the fifth lets a bone fade out before it drops off the list.
        let fifth = pull(best[4].1) * 0.999
        var i = SIMD4<UInt16>.zero, w = SIMD4<Float>.zero
        for k in 0..<4 where best[k].1.isFinite { i[k] = UInt16(best[k].0); w[k] = max(0, pull(best[k].1) - fifth) }
        return (i, w / w.sum())
    }

    /// Buttons, badges, nails and eyes are stiff: every point of a small piece moves the same way.
    private static func holdTogether(_ shapes: [MeshShape], _ pieces: [Int32], _ indices: inout [[SIMD4<UInt16>]], _ weights: inout [[SIMD4<Float>]], metre: Float) {
        struct Piece { var low = V3(repeating: .infinity), high = V3(repeating: -.infinity), pull: [UInt16: Float] = [:] }
        var all: [Int32: Piece] = [:]
        var at = 0
        for s in shapes {
            for p in s.points {
                var piece = all[pieces[at]] ?? Piece()
                piece.low = simd_min(piece.low, p); piece.high = simd_max(piece.high, p)
                all[pieces[at]] = piece
                at += 1
            }
        }
        all = all.filter { ($0.value.high - $0.value.low).max() < 0.16 * metre }
        at = 0
        for n in shapes.indices {
            for i in shapes[n].points.indices {
                if all[pieces[at]] != nil { for k in 0..<4 where weights[n][i][k] > 0 { all[pieces[at]]!.pull[indices[n][i][k], default: 0] += weights[n][i][k] } }
                at += 1
            }
        }
        let shared = all.mapValues { piece -> (SIMD4<UInt16>, SIMD4<Float>) in
            var i = SIMD4<UInt16>.zero, w = SIMD4<Float>.zero
            for (k, e) in piece.pull.sorted(by: { $0.value > $1.value }).prefix(4).enumerated() { i[k] = e.key; w[k] = e.value }
            return (i, w / w.sum())
        }
        at = 0
        for n in shapes.indices {
            for i in shapes[n].points.indices { if let s = shared[pieces[at]] { indices[n][i] = s.0; weights[n][i] = s.1 }; at += 1 }
        }
    }

    // MARK: Skin under clothes

    /// Takes away the skin that clothes cover, so it can't poke through them when the body bends.
    /// Skin near an opening, like a cuff or a collar, stays; so do the hands and the head. What stays under
    /// cloth moves the way the cloth does, or a neck would come out through its collar when the head goes down.
    private static func fitUnderClothes(_ holders: [SCNNode], _ shapes: [MeshShape], _ pieces: [Int32], _ indices: inout [[SIMD4<UInt16>]], _ weights: inout [[SIMD4<Float>]],
                                        _ bones: [SCNNode], _ found: ModelRig.Found, up: V3, metre: Float) {
        let head = found.joints[.head]!, hands = [found.joints[.handL]!, found.joints[.handR]!]
        func isIn(_ n: SCNNode, _ top: SCNNode) -> Bool { sequence(first: n, next: \.parent).contains { $0 === top } }
        let onHand = bones.map { b in hands.contains { isIn(b, $0) } }, onHead = bones.map { isIn($0, head) }
        let points = shapes.flatMap(\.points), above = simd_normalize(up)
        let main = zip(indices.joined(), weights.joined()).map { i, w in Int(i[w.indices.max { w[$0] < w[$1] }!]) }

        // The body is whatever has the hands on it.
        var fingers: [Int32: Int] = [:]
        for i in points.indices where onHand[main[i]] { fingers[pieces[i], default: 0] += 1 }
        guard let body = fingers.max(by: { $0.value < $1.value })?.key else { return }

        // Clothes are other big pieces that can't be seen through. What sits on top of the head is hair or a hat.
        var low: [Int32: V3] = [:], high: [Int32: V3] = [:]
        var tall: Set<Int32> = []
        let crown = dot(head.convertPosition(SCNVector3Zero, to: nil).simd, above) + 0.12 * metre
        for (i, p) in points.enumerated() where pieces[i] != body {
            low[pieces[i]] = simd_min(low[pieces[i]] ?? p, p); high[pieces[i]] = simd_max(high[pieces[i]] ?? p, p)
            if dot(p, above) > crown { tall.insert(pieces[i]) }
        }
        let clothes = Set(low.keys.filter { !tall.contains($0) && (high[$0]! - low[$0]!).max() > 0.16 * metre })
        guard !clothes.isEmpty else { return }

        let cell = 0.03 * metre
        func bin(_ p: V3) -> SIMD3<Int32> { SIMD3<Int32>((p / cell).rounded(.down)) }
        var bins: [SIMD3<Int32>: [Int32]] = [:], cloth: [(a: V3, u: V3, v: V3, corners: SIMD3<Int32>)] = []
        var at = 0
        let seams = MeshShape.welded(shapes)
        var normal = [V3](repeating: .zero, count: points.count), skin: [SIMD3<Int32>] = []
        for (n, s) in shapes.enumerated() {
            let isSolid = holders[n].geometry?.materials.allSatisfy { $0.shaderModifiers == nil && $0.transparency > 0.99 } ?? true
            for t in s.triangles {
                let a = s.points[Int(t.x)], u = s.points[Int(t.y)] - a, v = s.points[Int(t.z)] - a, piece = pieces[at + Int(t.x)]
                if piece == body {
                    let w = SIMD3<Int32>(seams[at + Int(t.x)], seams[at + Int(t.y)], seams[at + Int(t.z)]), c = cross(u, v)
                    skin.append(w)
                    for k in 0..<3 { normal[Int(w[k])] += c }
                } else if isSolid, clothes.contains(piece) {
                    let b0 = bin(simd_min(a, simd_min(a + u, a + v))), b1 = bin(simd_max(a, simd_max(a + u, a + v)))
                    for x in b0.x...b1.x { for y in b0.y...b1.y { for z in b0.z...b1.z { bins[SIMD3(x, y, z), default: []].append(Int32(cloth.count)) } } }
                    cloth.append((a, u, v, t &+ Int32(at)))
                }
            }
            at += s.points.count
        }
        /// The nearest cloth just outside this point of the skin, or a little inside it already: how far it is, and where on it.
        func cover(_ p: V3, _ n: V3, isAlong: Bool) -> (far: Float, cloth: Int, x: Float, y: Float)? {
            let from = p - n * 0.012 * metre, reach = 0.075 * metre
            var seen = Set<Int32>(), best: (far: Float, cloth: Int, x: Float, y: Float)?
            for step in 0...5 {
                for t in bins[bin(from + n * reach * Float(step) / 5)] ?? [] where seen.insert(t).inserted {
                    let (a, u, v, _) = cloth[Int(t)], h = cross(n, v), d = dot(u, h)
                    guard abs(d) > 1e-12 else { continue }
                    let s = from - a, x = dot(s, h) / d, q = cross(s, u), y = dot(n, q) / d, far = dot(v, q) / d
                    guard x >= -0.02, y >= -0.02, x + y <= 1.02, far >= 0, far <= reach, far < best?.far ?? .infinity else { continue }
                    // A chin has a collar below it, but isn't in it.
                    if isAlong { let c = cross(u, v), l = length(c); guard l > 0, abs(dot(c, n)) > 0.5 * l else { continue } }
                    best = (far, Int(t), x, y)
                }
            }
            return best
        }
        var covered = [Bool](repeating: false, count: points.count), tucked: [Int32: [Int: Float]] = [:]
        let allIndices = Array(indices.joined()), allWeights = Array(weights.joined())
        func pulls(_ i: Int) -> [Int: Float] {
            var out: [Int: Float] = [:]
            for k in 0..<4 where allWeights[i][k] > 0 { out[Int(allIndices[i][k]), default: 0] += allWeights[i][k] }
            return out
        }
        func mixed(_ parts: [([Int: Float], Float)]) -> [Int: Float] {
            var out: [Int: Float] = [:]
            for (pull, share) in parts { for (bone, w) in pull { out[bone, default: 0] += w * share } }
            return out
        }
        for i in points.indices where pieces[i] == body && seams[i] == Int32(i) && !onHand[main[i]] {
            let l = length(normal[i])
            guard l > 0 else { continue }
            if !onHead[main[i]] { covered[i] = cover(points[i], normal[i] / l, isAlong: false) != nil }
            if let c = cover(points[i], normal[i] / l, isAlong: true), c.far < 0.042 * metre {
                let at = cloth[c.cloth].corners, x = min(max(c.x, 0), 1), y = min(max(c.y, 0), 1 - x)
                tucked[Int32(i)] = mixed([(pulls(Int(at.x)), 1 - x - y), (pulls(Int(at.y)), x), (pulls(Int(at.z)), y)])
            }
        }
        // Folds can hide the cloth from a few points in the middle of a covered area. Such small gaps count as covered.
        var link = points.indices.map { Int32($0) }
        func top(_ i: Int32) -> Int32 {
            var a = i
            while link[Int(a)] != a { link[Int(a)] = link[Int(link[Int(a)])]; a = link[Int(a)] }
            return a
        }
        for t in skin { for (a, b) in [(t.x, t.y), (t.y, t.z)] where !covered[Int(a)] && !covered[Int(b)] { link[Int(top(a))] = top(b) } }
        var gaps: [Int32: (low: V3, high: V3)] = [:]
        for t in skin { for k in 0..<3 where !covered[Int(t[k])] {
            let g = top(t[k]), p = points[Int(t[k])], e = gaps[g] ?? (p, p)
            gaps[g] = (simd_min(e.low, p), simd_max(e.high, p))
        } }
        let small = Set(gaps.filter { ($0.value.high - $0.value.low).max() < 0.13 * metre }.keys)
        for t in skin { for k in 0..<3 where !covered[Int(t[k])] && small.contains(top(t[k])) && !onHand[main[Int(t[k])]] && !onHead[main[Int(t[k])]] { covered[Int(t[k])] = true } }
        // Keep a border, for looking up a sleeve.
        var hidden = covered
        for t in skin where !(covered[Int(t.x)] && covered[Int(t.y)] && covered[Int(t.z)]) { for k in 0..<3 { hidden[Int(t[k])] = false } }

        // Skin just outside an opening goes along less and less.
        var links: [Int32: Set<Int32>] = [:]
        for t in skin { for (a, b) in [(t.x, t.y), (t.y, t.z), (t.z, t.x)] where a != b { links[a, default: []].insert(b); links[b, default: []].insert(a) } }
        let fade = 0.035 * metre
        var way: [Int32: (far: Float, from: Int32)] = [:], edge = Array(tucked.keys)
        for i in edge { way[i] = (0, i) }
        while !edge.isEmpty {
            var next = Set<Int32>()
            for i in edge {
                let (far, from) = way[i]!
                for o in links[i] ?? [] where !onHand[main[Int(o)]] {
                    let d = far + distance(points[Int(i)], points[Int(o)])
                    if d < fade, d < way[o]?.far ?? .infinity { way[o] = (d, from); next.insert(o) }
                }
            }
            edge = Array(next)
        }
        at = 0
        for n in shapes.indices {
            for i in shapes[n].points.indices {
                if let (far, from) = way[seams[at]], pieces[at] == body {
                    let share = 1 - smooth(far / fade), four = mixed([(tucked[from]!, share), (pulls(at), 1 - share)]).sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(4)
                    var b = SIMD4<UInt16>.zero, w = SIMD4<Float>.zero
                    for (k, e) in four.enumerated() { b[k] = UInt16(e.key); w[k] = e.value }
                    indices[n][i] = b; weights[n][i] = w / w.sum()
                }
                at += 1
            }
        }

        at = 0
        for (n, s) in shapes.enumerated() {
            defer { at += s.points.count }
            guard let geometry = holders[n].geometry, s.triangles.contains(where: { hidden[Int(seams[at + Int($0.x)])] }) else { continue }
            var first = 0
            let elements = geometry.elements.map { e -> SCNGeometryElement in
                let kept = s.triangles[first..<(first + e.primitiveCount)].filter { t in !(0..<3).allSatisfy { hidden[Int(seams[at + Int(t[$0])])] } }
                first += e.primitiveCount
                return SCNGeometryElement(indices: kept.flatMap { [$0.x, $0.y, $0.z] }, primitiveType: .triangles)
            }
            let slim = SCNGeometry(sources: geometry.sources, elements: elements)
            slim.materials = geometry.materials
            slim.name = geometry.name
            holders[n].geometry = slim
        }
    }

    // MARK: The body as cells

    private struct Body {
        private let low: V3, cell: Float
        private let size: SIMD3<Int>
        /// Number of each filled cell, or -1 for air.
        private var number: [Int32]
        private var filled: [Int] = []

        init?(_ shapes: [MeshShape], metre: Float) {
            var low = V3(repeating: .infinity), high = -low
            for s in shapes { for p in s.points { low = simd_min(low, p); high = simd_max(high, p) } }
            var cell = 0.01 * metre
            guard (high - low).max().isFinite, (high - low).max() < 8 * metre else { return nil }
            while ((high - low) / cell + 5).x * ((high - low) / cell + 5).y * ((high - low) / cell + 5).z > 6_000_000 { cell *= 1.25 }
            low -= 2 * cell
            self.low = low; self.cell = cell
            let s = SIMD3<Int>(((high - low) / cell).rounded(.up)) &+ 3
            size = s

            // 1 is skin, 2 is outside, 0 is left over: the inside.
            var kind = [UInt8](repeating: 0, count: s.x * s.y * s.z)
            func index(_ p: V3) -> Int { let c = SIMD3<Int>(((p - low) / cell).rounded(.down)); return c.x + s.x * (c.y + s.y * c.z) }
            for shape in shapes {
                for t in shape.triangles {
                    let a = shape.points[Int(t.x)], u = shape.points[Int(t.y)] - a, v = shape.points[Int(t.z)] - a
                    let n = max(1, Int((max(length(u), length(v), length(u - v)) / (cell * 0.5)).rounded(.up)))
                    for i in 0...n { for j in 0...(n - i) { kind[index(a + u * (Float(i) / Float(n)) + v * (Float(j) / Float(n)))] = 1 } }
                }
            }
            var queue = [0]
            kind[0] = 2
            let steps = [1, -1, s.x, -s.x, s.x * s.y, -s.x * s.y]
            while let c = queue.popLast() {
                let x = c % s.x, y = c / s.x % s.y, z = c / (s.x * s.y)
                let isOpen = [x < s.x - 1, x > 0, y < s.y - 1, y > 0, z < s.z - 1, z > 0]
                for k in 0..<6 where isOpen[k] && kind[c + steps[k]] == 0 { kind[c + steps[k]] = 2; queue.append(c + steps[k]) }
            }
            number = [Int32](repeating: -1, count: kind.count)
            for i in kind.indices where kind[i] != 2 { number[i] = Int32(filled.count); filled.append(i) }
        }

        private func cellAt(_ p: V3) -> Int? {
            let c = SIMD3<Int>(((p - low) / cell).rounded(.down))
            guard c.min() >= 0, c.x < size.x, c.y < size.y, c.z < size.z else { return nil }
            let n = number[c.x + size.x * (c.y + size.y * c.z)]
            return n >= 0 ? Int(n) : nil
        }

        func contains(_ p: V3) -> Bool { cellAt(p) != nil }

        /// The filled cells around a point and how much each counts, for smooth reading between them.
        func corners(_ p: V3) -> [(cell: Int, weight: Float)] {
            let g = (p - low) / cell - 0.5, base = g.rounded(.down), t = g - base, b = SIMD3<Int>(base)
            var out: [(Int, Float)] = []
            for k in 0..<8 {
                let x = b.x + (k & 1), y = b.y + (k >> 1 & 1), z = b.z + (k >> 2)
                guard x >= 0, y >= 0, z >= 0, x < size.x, y < size.y, z < size.z else { continue }
                let n = number[x + size.x * (y + size.y * z)]
                let w = (k & 1 == 1 ? t.x : 1 - t.x) * (k >> 1 & 1 == 1 ? t.y : 1 - t.y) * (k >> 2 == 1 ? t.z : 1 - t.z)
                if n >= 0, w > 1e-4 { out.append((Int(n), w)) }
            }
            return out
        }

        /// How far every filled cell is from some lines, going only through the body.
        func distances(from lines: [(a: V3, b: V3)], reach: Float) -> [Float] {
            var out = [Int32](repeating: .max, count: filled.count)
            let most = Int(reach / cell * 10)
            var buckets = [[Int32]](repeating: [], count: most + 18)
            for l in lines {
                let n = max(1, Int(distance(l.a, l.b) / (cell * 0.5)))
                for i in 0...n { if let c = cellAt(l.a + (l.b - l.a) * (Float(i) / Float(n))), out[c] != 0 { out[c] = 0; buckets[0].append(Int32(c)) } }
            }
            var steps: [(Int, Int32)] = []
            for z in -1...1 { for y in -1...1 { for x in -1...1 where (x, y, z) != (0, 0, 0) {
                steps.append((x + size.x * (y + size.y * z), [0, 10, 14, 17][abs(x) + abs(y) + abs(z)]))
            } } }
            for d in 0...most {
                var i = 0
                while i < buckets[d].count {
                    let c = Int(buckets[d][i])
                    i += 1
                    guard out[c] == d else { continue }
                    // The grid has a margin of air all round, so neighbours always exist.
                    for (step, far) in steps {
                        let n = number[filled[c] + step]
                        guard n >= 0, out[Int(n)] > Int32(d) + far else { continue }
                        out[Int(n)] = Int32(d) + far
                        buckets[d + Int(far)].append(n)
                    }
                }
                buckets[d] = []
            }
            return out.map { $0 == .max ? .infinity : Float($0) / 10 * cell }
        }
    }
}

private extension SCNVector3 {
    var simd: V3 { V3(Float(x), Float(y), Float(z)) }
}
