import Foundation
import Observation

/// A stretch of work, or the break after it.
struct FocusClock: Equatable, Sendable {
    enum Phase: Sendable { case focus, rest }
    var phase: Phase, endsAt: Date
    /// Somebody who comes back later than this doesn't need to hear about it.
    static let stale = 600.0

    /// Never says 0 while it is still running.
    func minutesLeft(at now: Date, minute: Double = 60) -> Int { max(1, Int((endsAt.timeIntervalSince(now) / minute).rounded(.up))) }

    /// What is running now, and what has just come to an end.
    func next(at now: Date, rest: Double) -> (clock: FocusClock?, ended: Phase?) {
        guard now >= endsAt else { return (self, nil) }
        // The Mac may have slept through it.
        guard now.timeIntervalSince(endsAt) < Self.stale else { return (nil, nil) }
        return phase == .focus ? (FocusClock(phase: .rest, endsAt: now + rest), .focus) : (nil, .rest)
    }
}

/// Counts down while the user works, and then through their break.
@MainActor @Observable
final class FocusTimer {
    static let lengths = [15, 20, 25, 30, 45, 50, 60, 90], breaks = [5, 10, 15, 20]
    /// In minutes.
    var length: Int { didSet { Setting.save("focusLength", length) } }
    var rest: Int { didSet { Setting.save("focusBreak", rest) } }
    private(set) var phase: FocusClock.Phase?
    private(set) var minutesLeft = 0

    @ObservationIgnored private var clock: FocusClock?
    @ObservationIgnored private var alarm: Timer?
    /// Called when a stretch of work or a break starts, ends or is stopped. `ended` is nil unless it ran its course.
    @ObservationIgnored var onChange: (_ ended: FocusClock.Phase?) -> Void = { _ in }
    /// Shorter in trial runs.
    @ObservationIgnored var minute = 60.0

    init() {
        let d = UserDefaults.standard
        length = Self.lengths.contains(d.integer(forKey: "focusLength")) ? d.integer(forKey: "focusLength") : 25
        rest = Self.breaks.contains(d.integer(forKey: "focusBreak")) ? d.integer(forKey: "focusBreak") : 5
    }

    var isRunning: Bool { phase != nil }

    var message: String? {
        switch phase {
        case .focus: "Focusing. \(Self.minutes(minutesLeft)) to go."
        case .rest: "On a break for \(Self.minutes(minutesLeft))."
        case nil: nil
        }
    }

    static func minutes(_ n: Int) -> String { n == 1 ? "1 minute" : "\(n) minutes" }

    func start() { run(FocusClock(phase: .focus, endsAt: .now + Double(length) * minute), ended: nil) }
    func stop() { run(nil, ended: nil) }

    private func run(_ next: FocusClock?, ended: FocusClock.Phase?) {
        clock = next
        phase = next?.phase
        count()
        onChange(ended)
    }

    /// Once a minute, on the minute.
    private func count() {
        alarm?.invalidate()
        alarm = nil
        guard let clock else { minutesLeft = 0; return }
        let now = Date.now, left = clock.endsAt.timeIntervalSince(now)
        minutesLeft = clock.minutesLeft(at: now, minute: minute)
        let timer = Timer(timeInterval: max(0.05, left - Double(minutesLeft - 1) * minute), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        // Also while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        alarm = timer
    }

    private func look() {
        guard let clock else { return }
        let (next, ended) = clock.next(at: .now, rest: Double(rest) * minute)
        if next == clock { count() } else { run(next, ended: ended) }
    }
}
