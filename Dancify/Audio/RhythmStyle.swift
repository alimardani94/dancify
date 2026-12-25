import Foundation

/// The family of dances a piece of music asks for.
enum MusicStyle: String, CaseIterable, Sendable { case general, arabic, persian }

/// Tells dance traditions apart by the pattern of deep and bright drum strokes, folded over the beat.
/// It knows nothing about melody or language, so it can be fooled by music that borrows a rhythm.
struct RhythmStyle: Sendable {
    private(set) var style = MusicStyle.general
    private var evidence: [MusicStyle: Float] = [:]

    /// Eight strokes to four beats. A deep "dum" in `dum`, a bright "tek" in `tek`.
    private struct Pattern { var dum: [Float], tek: [Float] }
    private static let arabic = [
        Pattern(dum: [1, 0, 0, 0, 1, 0, 0, 0], tek: [0, 1, 0, 1, 0, 0, 1, 0]),       // maqsum
        Pattern(dum: [1, 1, 0, 0, 1, 0, 0, 0], tek: [0, 0, 0, 1, 0, 0, 1, 0]),       // baladi
        Pattern(dum: [1, 0, 0, 1, 1, 0, 0, 0], tek: [0, 1, 0, 0, 0, 0, 1, 0]),       // saidi
    ]
    private static let others = [
        Pattern(dum: [1, 0, 0, 0, 1, 0, 0, 0], tek: [0, 0, 1, 0, 0, 0, 1, 0]),       // rock and pop
        Pattern(dum: [1, 0, 0, 1, 1, 0, 0, 0], tek: [0, 0, 1, 0, 0, 0, 1, 0]),
        Pattern(dum: [1, 0, 0, 0, 0, 1, 0, 0], tek: [0, 0, 1, 0, 0, 0, 1, 0]),
        Pattern(dum: [1, 0, 1, 0, 1, 0, 1, 0], tek: [0, 1, 0, 1, 0, 1, 0, 1]),       // house
        Pattern(dum: [1, 0, 1, 0, 1, 0, 1, 0], tek: [0, 0, 1, 0, 0, 0, 1, 0]),
        Pattern(dum: [1, 0, 0, 0, 1, 0, 0, 0], tek: [1, 1, 1, 1, 1, 1, 1, 1]),
        Pattern(dum: [1, 0, 0, 0, 1, 0, 0, 0], tek: [0, 0, 0, 1, 0, 0, 1, 0]),       // reggaeton
        Pattern(dum: [1, 0, 1, 0, 1, 0, 1, 0], tek: [0, 0, 0, 1, 0, 0, 0, 1]),
    ]

    /// `low` and `high` hold how much the deep and bright ranges rose in each frame. The last beat fell
    /// `offset` frames before the end, and they are `period` frames apart. Call four times a second.
    mutating func listen(low: [Float], high: [Float], period: Double, offset: Double) {
        guard low.count == high.count, Double(low.count) > period * 7 else { return }
        let l = Self.sharpen(low, reach: Int(period * 0.7)), h = Self.sharpen(high, reach: Int(period * 0.7))
        let isThreefold = Self.isThreefold(l, h, period, offset) && Self.goesInSixes(l, h, unit: period / 3)
            // The beat tracker sometimes counts six-eight in twos.
            || Self.hasOffbeats(l, h, period, offset) && Self.goesInSixes(l, h, unit: period / 2)
        let isArabic = !isThreefold && [1.0, 0.5, 2].contains { Self.isArabic(l, h, period * $0, offset) }
        for (kind, heard) in [(MusicStyle.persian, isThreefold), (.arabic, isArabic)] {
            evidence[kind, default: 0] += ((heard ? 1 : 0) - evidence[kind, default: 0]) * 0.09
        }
        let strongest = evidence.max { $0.value < $1.value }!
        // Settles in after a few seconds and doesn't flutter over a fill or a quiet verse.
        if strongest.value > 0.6 { style = strongest.key } else if evidence[style, default: 1] < 0.2 { style = .general }
    }

    /// Persian dance music mostly runs in six-eight: every beat falls into three, with both in-between strokes played.
    private static func isThreefold(_ low: [Float], _ high: [Float], _ period: Double, _ offset: Double) -> Bool {
        let bins = 24
        func at(_ v: [Float]) -> [Float] { fold(v, cycle: period, offset: offset, bins: bins) }
        let l = at(low), h = at(high), both = zip(l, h).map { $0 + $1 }
        func near(_ k: Int) -> Float { both[(k + bins - 1) % bins] + both[k % bins] + both[(k + 1) % bins] }
        let first = near(8), second = near(16), thirds = first + second, evens = near(6) / 2 + near(12) + near(18) / 2
        // A shuffle only plays the second of the two.
        return thirds > 2.2 * evens && min(first, second) > 0.3 * max(first, second) && thirds > 0.3 * near(0)
    }

    /// Repeats after six strokes, and not after four or eight as nearly everything else does.
    private static func goesInSixes(_ low: [Float], _ high: [Float], unit: Double) -> Bool {
        func again(_ strokes: Double) -> Float { alike(low, lag: unit * strokes) + alike(high, lag: unit * strokes) }
        let six = again(6)
        let other = max(again(4), again(8))
        return six > 0.4 && six > other + 0.07
    }

    private static func hasOffbeats(_ low: [Float], _ high: [Float], _ period: Double, _ offset: Double) -> Bool {
        let both = zip(fold(low, cycle: period, offset: offset, bins: 8), fold(high, cycle: period, offset: offset, bins: 8)).map { $0 + $1 }
        return both[4] + (both[3] + both[5]) / 2 > 0.4 * (both[0] + (both[1] + both[7]) / 2)
    }

    /// How much a rhythm looks like itself a while earlier, allowing for a frame or two of human timing.
    private static func alike(_ v: [Float], lag: Double) -> Float {
        var soft = v
        for i in 1..<(v.count - 1) { soft[i] = v[i] + 0.4 * (v[i - 1] + v[i + 1]) }
        let k = Int(lag.rounded()), energy = soft.reduce(0) { $0 + $1 * $1 }
        guard k > 1, k < v.count / 2, energy > 0 else { return 0 }
        // The tempo is only known to within half a beat a minute, which adds up over several strokes.
        return (k - 1...k + 1).map { k in
            var sum: Float = 0
            for i in k..<v.count { sum += soft[i] * soft[i - k] }
            return sum / energy * Float(v.count) / Float(v.count - k)
        }.max()!
    }

    private static func isArabic(_ low: [Float], _ high: [Float], _ period: Double, _ offset: Double) -> Bool {
        let l = fold(low, cycle: period * 4, offset: offset, bins: 32), h = fold(high, cycle: period * 4, offset: offset, bins: 32)
        // Eighths, each gathered from just around where it should fall.
        func eighths(_ v: [Float]) -> [Float] { (0..<8).map { v[($0 * 4 + 31) % 32] * 0.7 + v[$0 * 4] + v[$0 * 4 + 1] * 0.7 } }
        let teks = eighths(h)
        // A sharp stroke is heard across the whole range; what the bright side explains isn't a deep one.
        let dums = zip(eighths(l), teks).map { max(0, $0 - 0.5 * $1) }
        func best(_ patterns: [Pattern]) -> Float {
            patterns.flatMap { p in (0..<8).map { r in match(dums, p.dum, r) + match(teks, p.tek, r) } }.max()!
        }
        let mine = best(arabic)
        return mine > 1.15 && mine > best(others) + 0.10
            && alike(low, lag: period * 4) + alike(high, lag: period * 4) > alike(low, lag: period * 3) + alike(high, lag: period * 3)
    }

    /// Correlation, 1 for a perfect fit.
    private static func match(_ v: [Float], _ pattern: [Float], _ shift: Int) -> Float {
        let a = v.reduce(0, +) / 8, b = pattern.reduce(0, +) / 8
        var ab: Float = 0, aa: Float = 1e-9, bb: Float = 1e-9
        for i in 0..<8 {
            let x = v[(i + shift) % 8] - a, y = pattern[i] - b
            ab += x * y; aa += x * x; bb += y * y
        }
        return ab / (aa * bb).squareRoot()
    }

    /// Only what stands out from its surroundings.
    private static func sharpen(_ v: [Float], reach: Int) -> [Float] {
        var sums = [Float](repeating: 0, count: v.count + 1)
        for i in v.indices { sums[i + 1] = sums[i] + v[i] }
        let out = v.indices.map { i -> Float in
            let a = max(0, i - reach), b = min(v.count, i + reach + 1)
            return max(0, v[i] - 1.4 * (sums[b] - sums[a]) / Float(b - a))
        }
        // One loud stroke shouldn't outweigh all the others.
        let top = out.sorted()[Int(Double(out.count - 1) * 0.97)]
        return out.map { min($0, max(top, 1e-6)) }
    }

    private static func fold(_ v: [Float], cycle: Double, offset: Double, bins: Int) -> [Float] {
        var out = [Float](repeating: 0, count: bins)
        let zero = Double(v.count - 1) - offset
        for i in v.indices where v[i] > 0 {
            var u = (Double(i) - zero) / cycle
            u = (u - u.rounded(.down)) * Double(bins)
            let k = Int(u), f = Float(u - Double(k))
            out[k % bins] += v[i] * (1 - f)
            out[(k + 1) % bins] += v[i] * f
        }
        let sum = max(out.reduce(0, +), 1e-9)
        return out.map { $0 / sum }
    }
}
