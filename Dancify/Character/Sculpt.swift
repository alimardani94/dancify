import simd

/// A signed-distance shape. Characters are sculpted by smoothly merging these, then meshed.
struct Shape: Sendable {
    enum Kind: Sendable {
        case capsule(V3, V3, Float, Float)
        /// Flat-ended tapered cylinder; good for sleeves and trouser legs.
        case tube(V3, V3, Float, Float, round: Float)
        /// Rounded at the first point, cut flat at the second; continues smoothly from a joint.
        case cuff(V3, V3, Float, Float)
        case ellipsoid(V3, V3, inverse: Quat)
        case box(V3, V3, round: Float, inverse: Quat)
    }

    var kind: Kind
    var blend: Float
    var carve = false

    static func capsule(_ a: V3, _ b: V3, _ ra: Float, _ rb: Float? = nil, blend: Float = 0.02) -> Shape {
        Shape(kind: .capsule(a, b, ra, rb ?? ra), blend: blend)
    }
    static func tube(_ a: V3, _ b: V3, _ ra: Float, _ rb: Float? = nil, round: Float = 0.008, blend: Float = 0.02) -> Shape {
        Shape(kind: .tube(a, b, ra, rb ?? ra, round: round), blend: blend)
    }
    static func cuff(_ a: V3, _ b: V3, _ ra: Float, _ rb: Float, blend: Float = 0.004) -> Shape {
        Shape(kind: .cuff(a, b, ra, rb), blend: blend)
    }
    static func ball(_ c: V3, _ r: V3, rot: Quat = .identity, blend: Float = 0.02) -> Shape {
        Shape(kind: .ellipsoid(c, r, inverse: rot.inverse), blend: blend)
    }
    static func box(_ c: V3, _ half: V3, round: Float = 0.01, rot: Quat = .identity, blend: Float = 0.005) -> Shape {
        Shape(kind: .box(c, half, round: round, inverse: rot.inverse), blend: blend)
    }

    /// Cuts this shape out of everything listed before it.
    var carved: Shape { var s = self; s.carve = true; return s }

    /// The same shape grown outwards by `e`.
    func grown(_ e: Float) -> Shape {
        var s = self
        switch kind {
        case let .capsule(a, b, ra, rb): s.kind = .capsule(a, b, ra + e, rb + e)
        case let .tube(a, b, ra, rb, r): s.kind = .tube(a, b, ra + e, rb + e, round: r)
        case let .cuff(a, b, ra, rb): s.kind = .cuff(a, b, ra + e, rb + e)
        case let .ellipsoid(c, r, q): s.kind = .ellipsoid(c, r + e, inverse: q)
        case let .box(c, h, r, q): s.kind = .box(c, h + e, round: r, inverse: q)
        }
        return s
    }

    @inline(__always)
    func distance(_ p: V3) -> Float {
        switch kind {
        case let .capsule(a, b, ra, rb):
            let pa = p - a, ba = b - a
            let h = min(max(dot(pa, ba) / max(dot(ba, ba), 1e-9), 0), 1)
            return length(pa - ba * h) - (ra + (rb - ra) * h)
        case let .tube(a, b, ra, rb, round):
            let ba = b - a, len = length(ba), axis = ba / len
            let t = dot(p - a, axis)
            let radius = ra + (rb - ra) * min(max(t / len, 0), 1)
            let q = SIMD2(length(p - a - axis * t) - radius + round, abs(t - len / 2) - len / 2 + round)
            return length(simd_max(q, .zero)) + min(max(q.x, q.y), 0) - round
        case let .cuff(a, b, ra, rb):
            let ba = b - a, len = length(ba), axis = ba / len
            let t = max(0, dot(p - a, axis))
            let side = length(p - a - axis * t) - (ra + (rb - ra) * min(t / len, 1))
            let end = t - len, h = max(0.010 - abs(side - end), 0) / 0.010
            return max(side, end) + h * h * 0.0025
        case let .ellipsoid(c, r, inverse):
            let q = inverse.act(p - c)
            let k0 = length(q / r), k1 = length(q / (r * r))
            return k1 < 1e-6 ? -r.min() : k0 * (k0 - 1) / k1
        case let .box(c, half, round, inverse):
            let q = abs(inverse.act(p - c)) - half + round
            return length(simd_max(q, .zero)) + min(q.max(), 0) - round
        }
    }

    var bounds: (V3, V3) {
        switch kind {
        case let .capsule(a, b, ra, rb), let .tube(a, b, ra, rb, _), let .cuff(a, b, ra, rb):
            let r = V3(repeating: max(ra, rb))
            return (simd_min(a, b) - r, simd_max(a, b) + r)
        case let .ellipsoid(c, r, inverse):
            let m = V3(repeating: inverse.real > 0.9999 ? 0 : r.max())
            return (c - simd_max(r, m), c + simd_max(r, m))
        case let .box(c, half, _, inverse):
            let m = V3(repeating: inverse.real > 0.9999 ? 0 : length(half))
            return (c - simd_max(half, m), c + simd_max(half, m))
        }
    }
}

struct Sculpt: Sendable {
    var shapes: [Shape]

    func distance(_ p: V3) -> Float {
        var d: Float = 1e3
        for s in shapes {
            let e = s.carve ? -s.distance(p) : s.distance(p)
            let k = max(s.blend, 1e-5)
            let h = max(k - abs(d - e), 0) / k
            d = s.carve ? max(d, e) + h * h * k * 0.25 : min(d, e) - h * h * k * 0.25
        }
        return d
    }

    func normal(_ p: V3) -> V3 {
        let e: Float = 0.002
        let g = V3(
            distance(p + V3(e, 0, 0)) - distance(p - V3(e, 0, 0)),
            distance(p + V3(0, e, 0)) - distance(p - V3(0, e, 0)),
            distance(p + V3(0, 0, e)) - distance(p - V3(0, 0, e)))
        return length_squared(g) > 1e-12 ? normalize(g) : V3(0, 1, 0)
    }

    /// Front-most surface depth at (x, y); used to stick facial features onto heads.
    func frontZ(x: Float, y: Float) -> Float {
        var z: Float = 0.6
        for _ in 0..<64 {
            let d = distance(V3(x, y, z))
            if d < 0.0005 || z < -0.3 { break }
            z -= d * 0.8
        }
        return z
    }
}

struct MeshData: Sendable {
    var positions: [V3] = []
    var normals: [V3] = []
    var indices: [UInt32] = []
}

extension Sculpt {
    /// Meshes the surface with naive surface nets.
    func mesh(cell: Float) -> MeshData {
        var lo = V3(repeating: .greatestFiniteMagnitude), hi = -lo
        for s in shapes where !s.carve {
            let b = s.bounds
            lo = simd_min(lo, b.0); hi = simd_max(hi, b.1)
        }
        let pad = V3(repeating: cell * 2.5)
        lo -= pad; hi += pad
        let nx = Int(((hi.x - lo.x) / cell).rounded(.up)) + 1
        let ny = Int(((hi.y - lo.y) / cell).rounded(.up)) + 1
        let nz = Int(((hi.z - lo.z) / cell).rounded(.up)) + 1

        var field = [Float](repeating: 0, count: nx * ny * nz)
        for z in 0..<nz {
            for y in 0..<ny {
                for x in 0..<nx {
                    field[x + nx * (y + ny * z)] = distance(lo + V3(Float(x), Float(y), Float(z)) * cell)
                }
            }
        }

        return MeshData(field: field, size: (nx, ny, nz), low: lo, cell: cell) { start in
            // Pull the vertex onto the true surface for smoother silhouettes.
            var p = start
            p -= normal(p) * min(max(distance(p), -cell * 0.5), cell * 0.5)
            return (p, normal(p))
        }
    }
}

extension MeshData {
    /// Surface nets through a grid of distances, x running fastest. Negative is inside.
    /// `settle` gives each vertex its final place and normal.
    init(field: [Float], size: (Int, Int, Int), low lo: V3, cell: Float, settle: (V3) -> (V3, V3)) {
        let (nx, ny, nz) = size
        var mesh = MeshData()
        var vertexOfCell = [Int32](repeating: -1, count: nx * ny * nz)
        let corners: [(Int, Int, Int)] = [(0,0,0),(1,0,0),(0,1,0),(1,1,0),(0,0,1),(1,0,1),(0,1,1),(1,1,1)]
        let edges: [(Int, Int)] = [(0,1),(2,3),(4,5),(6,7),(0,2),(1,3),(4,6),(5,7),(0,4),(1,5),(2,6),(3,7)]
        var v = [Float](repeating: 0, count: 8)
        for z in 0..<(nz - 1) {
            for y in 0..<(ny - 1) {
                for x in 0..<(nx - 1) {
                    var inside = 0
                    for i in 0..<8 {
                        let c = corners[i]
                        v[i] = field[(x + c.0) + nx * ((y + c.1) + ny * (z + c.2))]
                        if v[i] < 0 { inside += 1 }
                    }
                    if inside == 0 || inside == 8 { continue }
                    var sum = V3.zero, n: Float = 0
                    for (a, b) in edges where (v[a] < 0) != (v[b] < 0) {
                        let t = v[a] / (v[a] - v[b])
                        let ca = V3(Float(corners[a].0), Float(corners[a].1), Float(corners[a].2))
                        let cb = V3(Float(corners[b].0), Float(corners[b].1), Float(corners[b].2))
                        sum += ca + (cb - ca) * t
                        n += 1
                    }
                    let (p, normal) = settle(lo + (V3(Float(x), Float(y), Float(z)) + sum / n) * cell)
                    vertexOfCell[x + nx * (y + ny * z)] = Int32(mesh.positions.count)
                    mesh.positions.append(p)
                    mesh.normals.append(normal)
                }
            }
        }

        let stride = [1, nx, nx * ny]
        for z in 1..<(nz - 1) {
            for y in 1..<(ny - 1) {
                for x in 1..<(nx - 1) {
                    let i = x + nx * (y + ny * z)
                    let here = field[i] < 0
                    for axis in 0..<3 where here != (field[i + stride[axis]] < 0) {
                        let u = stride[(axis + 1) % 3], w = stride[(axis + 2) % 3]
                        let q = [vertexOfCell[i - u - w], vertexOfCell[i - w], vertexOfCell[i], vertexOfCell[i - u]]
                        if q.contains(-1) { continue }
                        let f = q.map { UInt32($0) }
                        mesh.indices += here
                            ? [f[0], f[1], f[2], f[0], f[2], f[3]]
                            : [f[0], f[2], f[1], f[0], f[3], f[2]]
                    }
                }
            }
        }
        self = mesh
    }
}
