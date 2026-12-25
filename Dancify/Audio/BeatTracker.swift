import Accelerate
import Foundation

/// Finds tempo and beat phase in a stream of mono samples.
///
/// Spectral flux gives an onset strength per 512-sample hop; autocorrelation of the last
/// eight seconds gives the tempo; a comb over recent onsets gives where the beat falls.
struct BeatTracker {
    struct Beat: Sendable, Equatable {
        var bpm: Double
        /// Seconds from the most recent beat to the newest sample.
        var age: Double
        /// 0…1, how strongly periodic the music is.
        var confidence: Double
    }

    private(set) var beat: Beat?
    var feel: MusicFeel {
        var f = feeling.feel
        f.style = rhythm.style
        return f
    }
    private var rhythm = RhythmStyle()
    /// Rises in the deep and the bright range, frame by frame alongside `onsets`.
    private var lows: [Float] = [], highs: [Float] = []
    private var feeling: FeelTracker
    /// Seconds since anything audible was heard.
    private(set) var silence: Double = .infinity

    private static let window = 1024, hop = 512
    private let sampleRate: Double
    private var frameRate: Double { sampleRate / Double(Self.hop) }
    private let fft: vDSP.FFT<DSPSplitComplex>
    private let hann = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: BeatTracker.window, isHalfWindow: false)
    private var pending: [Float] = []
    private var previous = [Float](repeating: 0, count: BeatTracker.window / 2)
    private var onsets: [Float] = []
    private let capacity: Int
    private var sinceAnalysis = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        fft = vDSP.FFT(log2n: vDSP_Length(log2(Double(Self.window))), radix: .radix2, ofType: DSPSplitComplex.self)!
        capacity = Int(8 * sampleRate / Double(Self.hop))
        feeling = FeelTracker(frameRate: sampleRate / Double(Self.hop))
    }

    mutating func process(_ samples: [Float]) {
        pending += samples
        var start = 0
        while pending.count - start >= Self.window {
            frame(Array(pending[start..<(start + Self.window)]))
            start += Self.hop
        }
        pending.removeFirst(start)
    }

    private mutating func frame(_ x: [Float]) {
        let rms = vDSP.rootMeanSquare(x)
        silence = rms > 0.0008 ? 0 : silence + 1 / frameRate
        if silence > 2 {
            if !onsets.isEmpty { onsets.removeAll(); lows.removeAll(); highs.removeAll(); beat = nil }
            previous = [Float](repeating: 0, count: previous.count)
            rhythm = RhythmStyle()
            feeling = FeelTracker(frameRate: frameRate)     // whatever comes next is another song
            return
        }

        onsets.append(flux(vDSP.multiply(x, hann), rms: rms))
        if onsets.count > capacity {
            let extra = onsets.count - capacity
            onsets.removeFirst(extra); lows.removeFirst(extra); highs.removeFirst(extra)
        }
        sinceAnalysis += 1
        if Double(sinceAnalysis) > frameRate / 4, Double(onsets.count) > frameRate * 2.5 {
            sinceAnalysis = 0
            analyse()
        }
    }

    /// Rise in log-magnitude since the last frame, with the kick-drum range weighted up.
    private mutating func flux(_ x: [Float], rms: Float) -> Float {
        let half = Self.window / 2
        var re = [Float](repeating: 0, count: half), im = re, mags = re
        re.withUnsafeMutableBufferPointer { r in
            im.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                x.withUnsafeBytes { vDSP.convert(interleavedComplexVector: Array($0.bindMemory(to: DSPComplex.self)), toSplitComplexVector: &split) }
                fft.forward(input: split, output: &split)
                vDSP.absolute(split, result: &mags)
            }
        }
        mags[0] = 0
        let lowBins = max(3, Int(180 / (sampleRate / Double(Self.window))))
        let highBin = Int(4000 / (sampleRate / Double(Self.window)))
        var low: Float = 0, all: Float = 0, high: Float = 0
        for k in 1..<half {
            let m = log1p(mags[k] * 0.5)
            let rise = max(0, m - previous[k])
            previous[k] = m
            all += rise
            if k >= highBin { high += rise }
            if k <= lowBins { low += rise }
        }
        low /= Float(lowBins)
        all /= Float(half)
        feeling.add(rms: rms, low: low, high: high / Float(half - highBin), all: all)
        lows.append(low); highs.append(high / Float(half - highBin))
        return low * 1.6 + all
    }

    private mutating func analyse() {
        // Remove the slow trend so only the rhythm is left.
        let n = onsets.count
        let reach = Int(frameRate * 0.35)
        var prefix = [Float](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + onsets[i] }
        var env = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let a = max(0, i - reach), b = min(n, i + reach)
            env[i] = max(0, onsets[i] - (prefix[b] - prefix[a]) / Float(b - a))
        }
        let energy = vDSP.sumOfSquares(env)
        guard energy > 1e-6 else { return }

        let maxLag = min(n - 1, Int(frameRate * 60 / 60 * 4) + 2)
        var ac = [Float](repeating: 0, count: maxLag + 1)
        for lag in 0...maxLag {
            var sum: Float = 0
            for i in lag..<n { sum += env[i] * env[i - lag] }
            ac[lag] = sum / energy * Float(n) / Float(n - lag)
        }
        func at(_ lag: Double) -> Double {
            let i = Int(lag)
            guard i + 1 <= maxLag else { return 0 }
            let f = lag - Double(i)
            return Double(ac[i]) * (1 - f) + Double(ac[i + 1]) * f
        }
        func score(_ bpm: Double) -> Double {
            let lag = frameRate * 60 / bpm
            let comb = at(lag) + 0.6 * at(lag * 2) + 0.4 * at(lag * 3) + 0.4 * at(lag * 4)
            // People tend to hear (and dance to) tempi around 120.
            let prior = exp(-0.5 * pow(log2(bpm / 118) / 0.55, 2))
            return comb * prior
        }
        var best = (bpm: 0.0, score: 0.0)
        for step in 0...260 {
            let bpm = 65 + Double(step) * 0.5
            let s = score(bpm)
            if s > best.score { best = (bpm, s) }
        }
        guard best.score > 0 else { return }
        // Stay with the current tempo unless another one is clearly better.
        if let now = beat, abs(now.bpm - best.bpm) > 3 {
            let local = stride(from: now.bpm - 2, through: now.bpm + 2, by: 0.25).map { ($0, score($0)) }.max { $0.1 < $1.1 }!
            if local.1 * 1.15 > best.score { best = (local.0, local.1) }
        }

        // Phase: slide a comb of beats back from "now" and keep the best offset.
        let period = frameRate * 60 / best.bpm
        var phase = (offset: 0.0, score: -1.0), total = 0.0, count = 0.0
        for offset in stride(from: 0.0, to: period, by: 0.5) {
            var sum = 0.0, weight = 1.0, position = Double(n - 1) - offset
            while position >= 1 {
                let i = Int(position), f = Float(position - Double(i))
                let here = env[i] * (1 - f) + (i + 1 < n ? env[i + 1] * f : 0)
                sum += Double(here) * weight
                weight *= 0.90
                position -= period
            }
            total += sum; count += 1
            if sum > phase.score { phase = (offset, sum) }
        }
        let contrast = phase.score / max(total / count, 1e-9)
        // An onset frame is centred half a window before its last sample.
        let age = (phase.offset * Double(Self.hop) + Double(Self.window) / 2) / sampleRate
        rhythm.listen(low: lows, high: highs, period: period, offset: phase.offset)
        beat = Beat(bpm: best.bpm, age: age, confidence: min(1, max(0, (contrast - 1) / 4)))
    }
}
