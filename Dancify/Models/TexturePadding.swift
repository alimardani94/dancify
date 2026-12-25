import CoreGraphics
import simd

/// Skin textures often sit on a white or black background. Seen from a distance that background
/// bleeds in along every seam as a thin line, so it is painted over with the colours next to it.
enum TexturePadding {
    /// `triangles` are the corners, in texture coordinates, of everything that uses the picture.
    /// `cleanEdges` says no background is mixed into the colours along the edges, so they are kept.
    static func fill(_ image: CGImage, triangles: [SIMD2<Float>], cleanEdges: Bool = false) -> CGImage? {
        let w = image.width, h = image.height
        guard w >= 512, h >= 512, w * h <= 2048 * 2048, triangles.count >= 3, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

        // 2 is used, 1 is close to an edge and may already be mixed with the background.
        var used = [UInt8](repeating: 0, count: w * h), specks = 0
        let size = SIMD2<Float>(Float(w), Float(h))
        for t in stride(from: 0, to: triangles.count - 2, by: 3) {
            var (a, b, c) = (triangles[t], triangles[t + 1], triangles[t + 2])
            guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite, c.x.isFinite, c.y.isFinite else { return nil }
            // Bodies are often spread over several tiles that repeat the same square.
            let tile = ((a + b + c) / 3).rounded(.down)
            a = (a - tile) * size; b = (b - tile) * size; c = (c - tile) * size
            let low = simd_min(a, simd_min(b, c)), high = simd_max(a, simd_max(b, c))
            guard low.min() > -4, high.x < size.x + 4, high.y < size.y + 4 else { return nil }   // a repeating pattern has no background
            let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x), turn: Float = area < 0 ? -1 : 1
            if abs(area) < 0.5 { specks += 1 }
            for y in max(0, Int(low.y - 0.5))...max(0, min(h - 1, Int(high.y + 0.5))) {
                for x in max(0, Int(low.x - 0.5))...max(0, min(w - 1, Int(high.x + 0.5))) {
                    let p = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
                    func side(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Bool { ((v.x - u.x) * (p.y - u.y) - (v.y - u.y) * (p.x - u.x)) * turn >= -0.01 }
                    if side(a, b), side(b, c), side(c, a) { used[y * w + x] = 2 }
                }
            }
            for v in [a, b, c] {
                let i = min(max(Int(v.y), 0), h - 1) * w + min(max(Int(v.x), 0), w - 1)
                if used[i] == 0 { used[i] = 1 }
            }
        }
        // Whole parts coloured by a single dot: this picture is a set of swatches, and dots must stay exact.
        guard specks * 3 * 50 < triangles.count else { return nil }
        let share = Float(used.count { $0 == 2 }) / Float(w * h)
        guard share > 0.05, share < 0.99 else { return nil }
        for _ in 0..<(cleanEdges ? 0 : 2) {
            let before = used
            for y in 1..<(h - 1) { for x in 1..<(w - 1) where before[y * w + x] == 2 {
                let i = y * w + x
                if before[i - 1] < 2 || before[i + 1] < 2 || before[i - w] < 2 || before[i + w] < 2 { used[i] = 1 }
            } }
        }

        // Average the used colours into ever smaller pictures, then fill the gaps back in from those.
        var levels: [(w: Int, h: Int, c: [SIMD4<Float>])] = [(w, h, (0..<(w * h)).map { i in
            let k: Float = used[i] == 2 ? 1 : used[i] == 1 ? 0.02 : 0
            return SIMD4(Float(bytes[i * 4]) * k, Float(bytes[i * 4 + 1]) * k, Float(bytes[i * 4 + 2]) * k, k)
        })]
        while levels.last!.w > 1 || levels.last!.h > 1 {
            let big = levels.last!, nw = (big.w + 1) / 2, nh = (big.h + 1) / 2
            var small = [SIMD4<Float>](repeating: .zero, count: nw * nh)
            for y in 0..<big.h { for x in 0..<big.w { small[y / 2 * nw + x / 2] += big.c[y * big.w + x] } }
            for i in small.indices where small[i].w > 1 { small[i] /= small[i].w }
            levels.append((nw, nh, small))
        }
        for l in stride(from: levels.count - 2, through: 0, by: -1) {
            let small = levels[l + 1]
            for y in 0..<levels[l].h { for x in 0..<levels[l].w {
                let i = y * levels[l].w + x, here = levels[l].c[i]
                if here.w < 1 { levels[l].c[i] = here + small.c[y / 2 * small.w + x / 2] * (1 - here.w) }
            } }
        }
        for i in 0..<(w * h) where used[i] != 2 {
            let c = levels[0].c[i]
            guard c.w > 0 else { continue }
            for k in 0..<3 { bytes[i * 4 + k] = UInt8(min(max(c[k] / c.w, 0), 255)) }
        }
        return context.makeImage()
    }
}
