import Foundation

/// Dancing without any music: now and then somebody calls the others, and then everybody dances for a while.
struct Impromptu: Sendable {
    enum Phase: Equatable, Sendable { case none, calling(String), dancing }
    private(set) var phase = Phase.none
    /// Seconds until the current phase ends, or until the next call.
    private var left = Self.first
    private var calls = 0

    /// Not long after the desktop goes quiet, and then every minute or so.
    static let first = 10.0, pause = 45.0...90.0
    static let callLength = 2.4, length = 32.0...48.0
    static let lines = ["Let’s start dancing!", "Come on, let’s dance!", "Who needs music? Let’s dance!"]

    var isDancing: Bool { phase == .dancing }
    /// What the caller says, still up while the first steps are danced.
    private(set) var line: String?
    private var lineLeft = 0.0
    /// 0…1, builds up from an easy start to a big finish.
    private(set) var energy: Float = 0.5
    private var whole = 1.0

    /// `caller` is somebody with nothing to do, or nil when it isn't the moment. Returns whoever has to call the others now.
    mutating func update(_ dt: Double, caller: @autoclosure () -> String?) -> String? {
        left -= dt
        lineLeft -= dt
        if lineLeft <= 0 { line = nil }
        switch phase {
        case .none:
            guard left <= 0, let id = caller() else { return nil }
            call(id)
            return id
        case .calling:
            if left <= 0 {
                phase = .dancing
                whole = .random(in: Self.length)
                left = whole
                energy = 0.5
            }
        case .dancing:
            energy = 0.5 + 0.42 * Float(min(1, max(0, 1 - left / whole)))
            if left <= 0 { stop() }
        }
        return nil
    }

    /// Somebody calls right away.
    mutating func call(_ id: String) {
        phase = .calling(id)
        left = Self.callLength
        line = Self.lines[calls % Self.lines.count]
        lineLeft = Self.callLength + 1.6
        calls += 1
    }

    /// It is over, or something else came up.
    mutating func stop() {
        phase = .none
        line = nil
        left = .random(in: Self.pause)
    }

    /// Real music, or a call that was cut short: starts from the beginning before long.
    mutating func rest() {
        phase = .none
        line = nil
        left = Self.first
    }
}
