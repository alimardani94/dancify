import Foundation

/// What the music feels like right now, beyond its beat.
struct MusicFeel: Sendable, Equatable {
    /// 0 = quiet and sparse, 1 = full on.
    var intensity: Float = 0.6
    /// 0 = smooth and flowing, 1 = hard-hitting drums.
    var punch: Float = 0.5
    /// Jumps up on each kick drum and fades within a fraction of a beat.
    var kick: Float = 0
    /// The same for hi-hats, snares and other bright sounds.
    var hat: Float = 0
    /// Counts the times the song has clearly changed: a drop, a breakdown, a chorus.
    var sections = 0
    /// The latest change went up in intensity.
    var isRising = false
    /// Which dances the rhythm asks for.
    var style = MusicStyle.general
}

/// Turns per-frame band levels into a `MusicFeel`, judged partly against music in general (a
/// ballad is gentle from the start) and partly against the same song so far (its own peaks).
struct FeelTracker {
    private(set) var feel = MusicFeel()
    private let dt: Float
    private var loud: Float = 0, loudest: Float = 0.01
    private var drive: Float = 0, strongest: Float = 0.01
    private var lowPeak: Float = 0.05, highPeak: Float = 0.02
    private var beat: Float = 0
    private var fast: Float = 0.5, slow: Float = 0.5
    private var heard: Float = 0, sinceChange: Float = 0

    init(frameRate: Double) { dt = Float(1 / frameRate) }

    /// - Parameters:
    ///   - low: rise of the kick-drum range since the last frame
    ///   - high: rise of the bright range
    ///   - all: rise across the whole spectrum
    mutating func add(rms: Float, low: Float, high: Float, all: Float) {
        func ease(_ v: inout Float, _ to: Float, _ seconds: Float) { v += (to - v) * (1 - exp(-dt / seconds)) }
        heard += dt
        sinceChange += dt

        // Drums: a hit is a rise that is large next to the biggest of the last few seconds.
        lowPeak = max(lowPeak * exp(-dt / 6), low, 0.05)
        highPeak = max(highPeak * exp(-dt / 6), high, 0.02)
        feel.kick *= exp(-dt / 0.13)
        feel.hat *= exp(-dt / 0.08)
        if low > lowPeak * 0.45 { feel.kick = max(feel.kick, low / lowPeak) }
        if high > highPeak * 0.45 { feel.hat = max(feel.hat, high / highPeak) }

        ease(&loud, rms, 0.7)
        loudest = max(loudest * exp(-dt / 70), loud, 0.002)
        ease(&drive, all, 0.9)
        strongest = max(strongest * exp(-dt / 70), drive, 0.002)
        ease(&beat, low, 2)
        // Both scales run over a factor of fifteen, measured on tracks from lullaby to club.
        func scale(_ v: Float, from low: Float) -> Float { min(1, max(0, log2(max(v, 1e-6) / low) / 3.9)) }
        feel.punch = scale(beat, from: 0.008)

        // Loudness in decibels below the song's peak, together with how busy the rhythm is.
        let level = min(1, max(0, 1 + 20 * log10(max(loud / loudest, 1e-3)) / 16))
        let busy = min(1, max(0, (drive / strongest - 0.15) / 0.75))
        let now = 0.65 * scale(drive, from: 0.006) + 0.35 * (0.5 * level + 0.5 * busy)
        ease(&feel.intensity, now, 0.35)

        // A section change is the last second standing out from the several before it.
        ease(&fast, now, 0.5)
        ease(&slow, now, heard < 5 ? 0.6 : 5)
        if heard > 5, sinceChange > 5, abs(fast - slow) > 0.17 {
            feel.sections += 1
            feel.isRising = fast > slow
            slow = fast
            sinceChange = 0
        }
    }
}

/// The stretch of music dancers do one move to.
struct Cue: Sendable, Equatable {
    var index = 0
    /// Beat it starts on; always a whole number.
    var start = 0.0
    var bpm = 116.0
    /// The feel as the cue began, so everybody chooses from the same information.
    var feel = MusicFeel()
    /// Starts on a drop: time for something big.
    var isDrop = false
}

/// Cuts the music into cues: every eight beats, or right on the next beat when the song changes.
struct PhraseClock: Sendable {
    private(set) var cue = Cue()
    private var phrase = 0
    private var sections = 0
    private var changeDue = false

    mutating func advance(beat: Double, bpm: Double, feel: MusicFeel) {
        if feel.sections != sections {
            // Counting restarts when the listener does.
            changeDue = feel.sections > sections
            sections = feel.sections
        }
        let whole = beat.rounded(.down), now = Int((beat / 8).rounded(.down))
        if changeDue, whole > cue.start {
            changeDue = false
            phrase = now
            begin(whole, bpm, feel, isDrop: feel.isRising)
        } else if now != phrase {
            phrase = now
            // Don't cut a move short that has only just begun.
            if whole - cue.start >= 4 || whole < cue.start { begin(Double(now * 8), bpm, feel, isDrop: false) }
        }
    }

    private mutating func begin(_ beat: Double, _ bpm: Double, _ feel: MusicFeel, isDrop: Bool) {
        cue = Cue(index: cue.index + 1, start: beat, bpm: bpm, feel: feel, isDrop: isDrop)
    }
}
