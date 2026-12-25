import simd

/// Recognises what the pointer does around a dancer without a button being pressed.
struct PointerGestures: Sendable {
    private var last: SIMD2<Double>?
    private var rub = 0.0
    private var clock = 0.0
    private var turnedAt: [Double] = []
    private var way = 0.0
    private var furthest = 0.0
    private var run = 0.0
    private var quietUntil = 0.0

    /// Being stroked over the head.
    private(set) var isStroking = false

    /// `metre` is a metre at the dancer's size, in points. True when the pointer has just been waved from side to side.
    mutating func update(_ point: SIMD2<Double>, metre: Double, isOnHead: Bool, isNear: Bool, _ dt: Double) -> Bool {
        clock += dt
        defer { last = point }
        let moved = (point - (last ?? point)) / metre
        // Going past once doesn't count; it takes a few strokes.
        rub = min(0.8, rub * exp(-1.0 * dt) + (isOnHead ? min(length(moved), 0.1) : 0))
        isStroking = rub > (isStroking ? 0.12 : 0.32)

        guard isNear, !isOnHead, clock > quietUntil else { turnedAt = []; way = 0; return false }
        let x = point.x / metre
        if way == 0 { way = moved.x > 0 ? 1 : moved.x < 0 ? -1 : 0; furthest = x; run = 0; return false }
        if (x - furthest) * way > 0 { run += abs(x - furthest); furthest = x }
        if (furthest - x) * way > 0.10 {
            // A shake of the hand is short and quick; wandering about is neither.
            if run > 0.12 { turnedAt.append(clock) }
            way = -way; run = abs(furthest - x); furthest = x
        }
        turnedAt.removeAll { clock - $0 > 1.5 }
        guard turnedAt.count >= 4 else { return false }
        turnedAt = []
        quietUntil = clock + 5
        return true
    }
}
