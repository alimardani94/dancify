import Foundation
import Testing
@testable import Dancify

/// A crude drum machine: decaying 60 Hz kicks on the beat, noise hats off the beat, and a pad.
private func drumLoop(bpm: Double, seconds: Double, rate: Double, hats: Bool = true) -> [Float] {
    var rng = SystemRandomNumberGenerator()
    let beat = 60 / bpm
    return (0..<Int(seconds * rate)).map { i in
        let t = Double(i) / rate
        let sinceKick = t.truncatingRemainder(dividingBy: beat)
        var x = 0.7 * sin(2 * .pi * 60 * sinceKick) * exp(-sinceKick * 18)
        if hats {
            let sinceHat = (t + beat / 2).truncatingRemainder(dividingBy: beat)
            x += 0.12 * Double.random(in: -1...1, using: &rng) * exp(-sinceHat * 60)
        }
        x += 0.05 * sin(2 * .pi * 220 * t) + 0.05 * sin(2 * .pi * 277 * t)
        return Float(x)
    }
}

private func run(_ samples: [Float], rate: Double) -> BeatTracker {
    var tracker = BeatTracker(sampleRate: rate)
    for start in stride(from: 0, to: samples.count, by: 471) {   // deliberately not the hop size
        tracker.process(Array(samples[start..<min(start + 471, samples.count)]))
    }
    return tracker
}

@Test(arguments: [84.0, 100, 120, 128, 140], [44100.0, 48000])
func findsTempoAndPhase(bpm: Double, rate: Double) throws {
    let seconds = 12.0
    let beat = try #require(run(drumLoop(bpm: bpm, seconds: seconds, rate: rate), rate: rate).beat)
    #expect(abs(beat.bpm - bpm) < 1.5, "heard \(beat.bpm)")

    // The predicted beat should land on a real kick, within 45 ms.
    let period = 60 / bpm
    let position = (seconds - beat.age) / period
    let error = abs(position - position.rounded()) * period
    #expect(error < 0.045, "off by \(error * 1000) ms")
}

@Test func silenceHasNoBeat() {
    let tracker = run([Float](repeating: 0, count: 48000 * 4), rate: 48000)
    #expect(tracker.beat == nil)
    #expect(tracker.silence > 1)
}

@Test func forgetsTheBeatWhenMusicStops() {
    let music = drumLoop(bpm: 120, seconds: 8, rate: 48000)
    #expect(run(music, rate: 48000).beat != nil)
    let tracker = run(music + [Float](repeating: 0, count: 48000 * 4), rate: 48000)
    #expect(tracker.beat == nil)
}
