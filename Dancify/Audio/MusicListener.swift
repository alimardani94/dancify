import CoreAudio
import Foundation
import Observation
import QuartzCore

/// The beat clock every dancer follows.
@MainActor @Observable
final class MusicListener {
    enum Status: Equatable {
        case starting, silent, listening(bpm: Int)
        /// Sound is playing but macOS hands us only zeros.
        case needsPermission
        case failed(String)
    }

    private(set) var status = Status.starting
    /// Something the user has to sort out before anybody can dance to the music.
    var isProblem: Bool {
        switch status {
        case .needsPermission, .failed: true
        default: false
        }
    }

    /// Continuous beat count; whole numbers land on beats. Changes every frame, so not observed.
    @ObservationIgnored private(set) var beat = 0.0
    @ObservationIgnored private(set) var feel = MusicFeel()
    /// The stretch of music everybody is currently dancing to.
    var cue: Cue { phrases.cue }
    @ObservationIgnored private var phrases = PhraseClock()
    @ObservationIgnored private(set) var isPlaying = false
    /// Set when the user has picked a style rather than leaving it to the music.
    @ObservationIgnored var chosenStyle: MusicStyle?
    /// Set while they dance without music: how lively, 0…1.
    @ObservationIgnored var imagined: Float?
    /// What the rhythm sounds like, for the gallery.
    private(set) var heardStyle = MusicStyle.general

    @ObservationIgnored private var tap: SystemAudioTap?
    @ObservationIgnored private(set) var bpm = 116.0
    @ObservationIgnored private var output = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var nextCheck = 0.0
    @ObservationIgnored private var zerosSince: Double?

    func start() {
        tap?.stop()
        zerosSince = nil
        output = OutputDevice.current
        let new = SystemAudioTap()
        do {
            try new.start()
            tap = new
            status = .silent
        } catch {
            tap = nil
            status = .failed("\(error)")
        }
    }

    func stop() { tap?.stop(); tap = nil }

    /// Advances the clock by one display frame.
    func tick(_ dt: Double) {
        defer { phrases.advance(beat: beat, bpm: bpm, feel: feel) }
        let now = CACurrentMediaTime()
        if now > nextCheck {
            nextCheck = now + 1
            check(now)
        }
        guard let reading = tap?.reading else {
            isPlaying = false
            feel = imagine(sections: 0)
            beat += dt * bpm / 60
            return
        }
        isPlaying = reading.isAudible
        // Without music, dancers who dance all the time keep a steady, medium pace.
        feel = reading.isAudible ? reading.feel : imagine(sections: reading.feel.sections)
        if let chosenStyle { feel.style = chosenStyle }
        if let heard = reading.bpm, reading.isAudible {
            bpm += (heard - bpm) * min(1, dt * 4)
            // Nudge the phase towards the detected beat; never jump, or everyone would twitch.
            let expected = (now - reading.beatTime) * heard / 60
            var error = (expected - beat).truncatingRemainder(dividingBy: 1)
            if error > 0.5 { error -= 1 } else if error < -0.5 { error += 1 }
            let pull = error * min(1, dt * 3) * (0.3 + 0.7 * reading.confidence)
            beat += max(-dt * bpm / 60 * 0.6, pull)
        }
        beat += dt * bpm / 60
    }

    /// Counts the beat in their heads: a soft drum on each one, so they still bounce.
    private func imagine(sections: Int) -> MusicFeel {
        guard let imagined else { return MusicFeel(sections: sections) }
        let since = Float(beat - beat.rounded(.down))
        return MusicFeel(intensity: imagined, punch: 0.55, kick: 0.7 * exp(-since * 5), sections: sections, style: chosenStyle ?? .general)
    }

    private func check(_ now: Double) {
        guard let tap else {
            if OutputDevice.current != output { start() }
            return
        }
        // The tap follows one output device, so rebuild it when headphones come and go.
        if OutputDevice.current != output { start(); return }
        let reading = tap.reading
        let next: Status
        if reading.isAudible {
            next = .listening(bpm: Int((reading.bpm ?? 0).rounded()))
            if heardStyle != reading.feel.style { heardStyle = reading.feel.style }
        } else if reading.onlyZeros, OutputDevice.isRunning {
            zerosSince = zerosSince ?? now
            next = now - zerosSince! > 4 ? .needsPermission : status
        } else {
            zerosSince = nil
            next = .silent
        }
        if next != status { status = next }
    }
}
