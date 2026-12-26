import simd

/// Notices when dancers run into each other, and decides what comes of it: hands up,
/// or a spin around together. Positions are in screen points; no UI in here.
struct Bumps: Sendable {
    enum Footing: Sendable { case feet, held, air, floor }
    struct Body: Sendable {
        var id: String
        var position: SIMD2<Double>
        /// Points in a metre at their size.
        var metre: Double
        var footing: Footing
        /// On the way somewhere. They stop for a moment, but hold their ground.
        var isWalking = false
        /// Already has their hands up.
        var isGuarding = false
        /// In a scene for two, where being close is the point.
        var isWithPartner = false
        var isHurt = false
        /// Up on an icon, climbing or on the way to a corner: nobody bumps into them.
        var isOutOfReach = false
    }
    enum Outcome: Equatable, Sendable {
        /// `side` is where the other one is, +1 for the right; `shove` is how far to back off, in points.
        /// `returns` when it was only somebody passing, so they go back to their spot.
        case defend(id: String, side: Float, shove: Double, returns: Bool)
        /// Bounces off somebody in mid-air.
        case rebound(id: String, side: Float)
        case spin(String, String)
    }
    private struct Pair: Hashable { let a: String, b: String }

    /// Held or flying this many metres above somebody's feet is over their head, on the way to land on them.
    static let overhead = 0.8
    /// In metres: closer than `near` is a bump, and further than `apart` ends it.
    static let near = 0.45, apart = 0.62
    private var last: [String: SIMD2<Double>] = [:]
    private var touching: Set<Pair> = []
    /// Seconds until these two mind each other again.
    private var quiet: [Pair: Double] = [:]
    /// Seconds until somebody minds others who are on their feet again. In a crowd one bump would otherwise lead to the next.
    private var calm: [String: Double] = [:]
    /// Somebody was carried into somebody else. If they are put down there gently, the two make up.
    private var makingUp: Set<Pair> = []
    private var spinsNext = false

    /// `canSpin` is false while another pair is busy together.
    mutating func update(_ dt: Double, _ bodies: [Body], canSpin: Bool) -> [Outcome] {
        var out: [Outcome] = [], canSpin = canSpin
        defer { last = Dictionary(uniqueKeysWithValues: bodies.map { ($0.id, $0.position) }) }
        quiet = quiet.compactMapValues { $0 > dt ? $0 - dt : nil }
        calm = calm.compactMapValues { $0 > dt ? $0 - dt : nil }
        let here = Set(bodies.map(\.id))
        touching = touching.filter { here.contains($0.a) && here.contains($0.b) }
        makingUp = makingUp.filter { here.contains($0.a) && here.contains($0.b) }
        let sorted = bodies.sorted { $0.id < $1.id }
        for (i, a) in sorted.enumerated() {
            for b in sorted[(i + 1)...] {
                let pair = Pair(a: a.id, b: b.id)
                guard !a.isOutOfReach, !b.isOutOfReach else { touching.remove(pair); makingUp.remove(pair); continue }
                let metre = (a.metre + b.metre) / 2, gap = (b.position - a.position) / metre
                let far = abs(gap.x), high = abs(gap.y)

                if makingUp.contains(pair) {
                    if far > 1.3 || a.isHurt || b.isHurt || a.footing == .floor || b.footing == .floor { makingUp.remove(pair) }
                    else if a.footing == .feet, b.footing == .feet, !a.isGuarding, !b.isGuarding {
                        makingUp.remove(pair)
                        if canSpin, !a.isWithPartner, !b.isWithPartner { out.append(.spin(a.id, b.id)); calm[a.id] = 20; calm[b.id] = 20; canSpin = false }
                    }
                }

                if touching.contains(pair) {
                    if far > Self.apart || high > 1.5 { touching.remove(pair) }
                    continue
                }
                guard far < Self.near, high < 1.3 else { continue }
                let upper = gap.y > 0 ? b : a
                if high > Self.overhead, upper.footing == .held || upper.footing == .air { continue }
                touching.insert(pair)
                // Only if somebody moved: not when they arrive in the same spot, or only grew.
                guard let wasA = last[a.id], let wasB = last[b.id], dt > 0 else { continue }
                let speed = simd_length((a.position - wasA) - (b.position - wasB)) / metre / dt
                guard speed > 0.05, quiet[pair] == nil, !(a.isWithPartner && b.isWithPartner) else { continue }

                let standing = [a, b].filter { $0.footing == .feet }
                if standing.count == 2 {
                    // Somebody who is being pushed aside doesn't push the next one.
                    guard calm[a.id] == nil, calm[b.id] == nil, standing.allSatisfy({ !$0.isGuarding && !$0.isWithPartner }) else { continue }
                    calm[a.id] = 8
                    calm[b.id] = 8
                    let isReady = canSpin && standing.allSatisfy { !$0.isHurt }
                    if isReady {
                        spinsNext.toggle()
                        if !spinsNext { out.append(.spin(a.id, b.id)); calm[a.id] = 20; calm[b.id] = 20; canSpin = false; continue }
                    }
                } else {
                    quiet[pair] = 1
                    if a.footing == .held || b.footing == .held { makingUp.insert(pair) }
                }
                // Back off to an arm's length, further from somebody who came flying.
                let room = max(0, 0.78 - far) + min(0.35, max(0, speed - 4) * 0.04)
                let movable = standing.count { !$0.isWalking }
                let sideOfB: Float = gap.x >= 0 ? 1 : -1
                for (body, side) in [(a, sideOfB), (b, -sideOfB)] {
                    switch body.footing {
                    case .feet: out.append(.defend(id: body.id, side: side, shove: body.isWalking ? 0 : room * metre / Double(max(1, movable)), returns: standing.count == 2))
                    case .air: out.append(.rebound(id: body.id, side: side))
                    case .held, .floor: break
                    }
                }
            }
        }
        return out
    }
}
