import Foundation
import simd

/// What kind of music a move suits.
struct MoveCharacter: Sendable {
    /// 0 = quiet passages, 1 = the biggest moment of the song.
    var energy: Float
    /// 0 = flowing, 1 = hard drums.
    var punch: Float
    /// Beats per minute at which it looks right.
    var tempo: ClosedRange<Double>
    /// The tradition it comes from.
    var style = MusicStyle.general
}

extension Move {
    var character: MoveCharacter {
        switch self {
        case .slowSway: MoveCharacter(energy: 0.10, punch: 0.1, tempo: 60...130)
        case .bodyWave: MoveCharacter(energy: 0.32, punch: 0.2, tempo: 60...118)
        case .hipSway: MoveCharacter(energy: 0.42, punch: 0.3, tempo: 70...122)
        case .groove: MoveCharacter(energy: 0.45, punch: 0.5, tempo: 75...135)
        case .snapStep: MoveCharacter(energy: 0.42, punch: 0.6, tempo: 80...126)
        case .salsa: MoveCharacter(energy: 0.55, punch: 0.4, tempo: 84...180)
        case .salsaTurn: MoveCharacter(energy: 0.60, punch: 0.4, tempo: 80...150)
        case .vogue: MoveCharacter(energy: 0.62, punch: 0.6, tempo: 96...130)
        case .moonwalk: MoveCharacter(energy: 0.55, punch: 0.7, tempo: 80...128)
        case .popTurn: MoveCharacter(energy: 0.70, punch: 0.8, tempo: 76...132)
        case .robot: MoveCharacter(energy: 0.50, punch: 0.9, tempo: 80...130)
        case .shimmy: MoveCharacter(energy: 0.66, punch: 0.4, tempo: 76...132)
        case .stepClap: MoveCharacter(energy: 0.55, punch: 0.6, tempo: 90...145)
        case .disco: MoveCharacter(energy: 0.68, punch: 0.6, tempo: 104...136)
        case .twist: MoveCharacter(energy: 0.62, punch: 0.5, tempo: 110...180)
        case .spin: MoveCharacter(energy: 0.66, punch: 0.5, tempo: 90...140)
        case .floss: MoveCharacter(energy: 0.72, punch: 0.8, tempo: 84...128)
        case .raiseRoof: MoveCharacter(energy: 0.82, punch: 0.8, tempo: 80...135)
        case .charleston: MoveCharacter(energy: 0.80, punch: 0.5, tempo: 112...190)
        case .handsUp: MoveCharacter(energy: 0.90, punch: 0.6, tempo: 100...160)
        case .runningMan: MoveCharacter(energy: 0.88, punch: 0.8, tempo: 98...136)
        case .shuffle: MoveCharacter(energy: 0.90, punch: 0.9, tempo: 118...150)
        case .airGuitar: MoveCharacter(energy: 0.92, punch: 0.9, tempo: 100...180)
        case .pogo: MoveCharacter(energy: 1.00, punch: 0.9, tempo: 118...180)
        case .serpentArms: MoveCharacter(energy: 0.30, punch: 0.2, tempo: 60...130, style: .arabic)
        case .hipAccents: MoveCharacter(energy: 0.60, punch: 0.6, tempo: 70...150, style: .arabic)
        case .dabke: MoveCharacter(energy: 0.88, punch: 0.8, tempo: 80...160, style: .arabic)
        case .persianArms: MoveCharacter(energy: 0.38, punch: 0.3, tempo: 60...150, style: .persian)
        case .babaKaram: MoveCharacter(energy: 0.62, punch: 0.5, tempo: 65...140, style: .persian)
        case .bandari: MoveCharacter(energy: 0.90, punch: 0.8, tempo: 80...170, style: .persian)
        case .bachata: MoveCharacter(energy: 0.36, punch: 0.4, tempo: 76...148)
        case .merengue: MoveCharacter(energy: 0.84, punch: 0.6, tempo: 90...180)
        case .chaCha: MoveCharacter(energy: 0.66, punch: 0.5, tempo: 90...136)
        case .toprock: MoveCharacter(energy: 0.86, punch: 0.9, tempo: 84...136)
        case .dougie: MoveCharacter(energy: 0.38, punch: 0.6, tempo: 66...112)
        case .armRoll: MoveCharacter(energy: 0.48, punch: 0.5, tempo: 96...136)
        case .monkey: MoveCharacter(energy: 0.78, punch: 0.6, tempo: 104...170)
        case .thumka: MoveCharacter(energy: 0.38, punch: 0.5, tempo: 66...140, style: .bollywood)
        case .lightBulb: MoveCharacter(energy: 0.64, punch: 0.6, tempo: 76...150, style: .bollywood)
        case .bhangra: MoveCharacter(energy: 0.90, punch: 0.8, tempo: 84...165, style: .bollywood)
        case .braceo: MoveCharacter(energy: 0.28, punch: 0.2, tempo: 60...140, style: .flamenco)
        case .palmas: MoveCharacter(energy: 0.60, punch: 0.6, tempo: 70...150, style: .flamenco)
        case .zapateado: MoveCharacter(energy: 0.90, punch: 0.8, tempo: 70...140, style: .flamenco)
        case .gwaraGwara: MoveCharacter(energy: 0.40, punch: 0.4, tempo: 70...130, style: .afrobeats)
        case .azonto: MoveCharacter(energy: 0.62, punch: 0.6, tempo: 80...140, style: .afrobeats)
        case .zanku: MoveCharacter(energy: 0.90, punch: 0.8, tempo: 80...130, style: .afrobeats)
        case .heartHands: MoveCharacter(energy: 0.44, punch: 0.5, tempo: 84...136)
        case .pointAndSweep: MoveCharacter(energy: 0.76, punch: 0.8, tempo: 84...134)
        case .cabbagePatch: MoveCharacter(energy: 0.52, punch: 0.6, tempo: 80...122)
        case .harlemShake: MoveCharacter(energy: 0.70, punch: 0.8, tempo: 80...116)
        case .cumbia: MoveCharacter(energy: 0.46, punch: 0.4, tempo: 76...120)
        case .samba: MoveCharacter(energy: 0.90, punch: 0.7, tempo: 84...150)
        case .footwork: MoveCharacter(energy: 0.80, punch: 0.8, tempo: 84...136, style: .breaking)
        case .backspin: MoveCharacter(energy: 0.90, punch: 0.8, tempo: 84...130, style: .breaking)
        case .handFreeze: MoveCharacter(energy: 0.96, punch: 0.9, tempo: 80...130, style: .breaking)
        case .popHits: MoveCharacter(energy: 0.50, punch: 0.8, tempo: 78...126, style: .popping)
        case .lock: MoveCharacter(energy: 0.70, punch: 0.7, tempo: 86...128, style: .popping)
        case .krump: MoveCharacter(energy: 0.95, punch: 1.0, tempo: 76...140, style: .popping)
        case .lindy: MoveCharacter(energy: 0.88, punch: 0.6, tempo: 100...190, style: .swing)
        case .suzieQ: MoveCharacter(energy: 0.62, punch: 0.5, tempo: 90...180, style: .swing)
        case .shortyGeorge: MoveCharacter(energy: 0.40, punch: 0.4, tempo: 80...170, style: .swing)
        case .hopak: MoveCharacter(energy: 0.94, punch: 0.8, tempo: 84...160, style: .folk)
        case .irishStep: MoveCharacter(energy: 0.76, punch: 0.6, tempo: 90...150, style: .folk)
        case .sirtaki: MoveCharacter(energy: 0.36, punch: 0.4, tempo: 60...130, style: .folk)
        case .aramandi: MoveCharacter(energy: 0.74, punch: 0.7, tempo: 66...140, style: .indian)
        case .tribhanga: MoveCharacter(energy: 0.26, punch: 0.2, tempo: 56...130, style: .indian)
        case .chakkar: MoveCharacter(energy: 0.60, punch: 0.5, tempo: 72...130, style: .indian)
        case .splits: MoveCharacter(energy: 0.82, punch: 0.5, tempo: 70...136)
        case .poleDance: MoveCharacter(energy: 0.56, punch: 0.3, tempo: 60...126)
        case .poleTricks: MoveCharacter(energy: 0.68, punch: 0.4, tempo: 60...126)
        case .hipCircles: MoveCharacter(energy: 0.50, punch: 0.4, tempo: 70...130)
        }
    }

    /// For music of no particular kind: the ones that look best come round more often than the jokes.
    var appeal: Double {
        switch self {
        case .groove, .bodyWave, .hipSway, .vogue, .popTurn, .salsaTurn, .spin, .shuffle, .handsUp, .snapStep, .shimmy: 0.22
        case .floss, .robot, .twist, .cabbagePatch, .harlemShake, .pogo, .monkey: -0.22
        default: 0
        }
    }

    /// Snappy moves keep their hard stops; everything else flows.
    var isSnappy: Bool { self == .robot }
    /// Beats of a routine that is worth seeing to the end; everything else can stop on any phrase.
    var routine: Double { switch self { case .poleDance, .poleTricks: 32; case .splits: 16; default: 0 } }
    /// Makes no sense when it is only hinted at: nobody hangs half on a pole.
    var isAllOrNothing: Bool { self == .poleDance || self == .poleTricks }
}

/// Picks a move for each stretch of music and steps from one into the next.
struct Choreographer: Sendable {
    private struct Part: Sendable {
        var move: Move
        /// Beat the move counts from, so every routine starts at its beginning.
        var origin = 0.0
        var isMirrored = false
        var dance: RecordedDance?
        var tempo = 116.0

        func pose(_ beat: Double, _ energy: Float) -> Pose {
            if let dance {
                let p = dance.pose(beat: beat - origin, tempo: tempo)
                return isMirrored ? p.mirrored : p
            }
            let p = move.pose(beat: beat - origin + 64 * (1 + ((origin - beat) / 64).rounded(.up)), energy: energy)
            return isMirrored ? p.mirrored : p
        }
    }

    var signature: Move
    private let seed: UInt64
    private var skips = 0
    private var current: Part
    private var previous: Part
    private var recent: [Move] = []
    private var recentDances: [String] = []
    private var cue: Int?
    private var changedAt = -10.0
    /// Whole turns to add to the new move so that a turn in progress ends the shortest way.
    private var turns: Float = 0
    private var skipDue = false
    private var asked: Move?
    /// Somebody is standing on their shoulders, so nothing upside down.
    var isCarrying = false { didSet { if isCarrying, !oldValue, current.move.isAllOrNothing { perform(.slowSway) } } }

    var move: Move { current.move }
    var dance: RecordedDance? { current.dance }

    init(signature: Move, seed: UInt64) {
        self.signature = signature
        self.seed = seed
        current = Part(move: signature)
        previous = current
    }

    mutating func nextMove() { skips += 1; skipDue = true }
    /// Dances this one next, starting now.
    mutating func perform(_ move: Move) { asked = move; skipDue = true }

    mutating func pose(beat: Double, cue new: Cue, feel: MusicFeel, dances: [RecordedDance] = [], inSync: Bool) -> Pose {
        // A recorded dance is performed from start to finish, unless the song takes off.
        let isMidDance = current.dance.map { beat < current.origin + $0.beats(at: current.tempo) - 4 && !new.isDrop && dances.contains($0) } ?? false
        // So is a routine, but dancing in sync everybody has to change at the same time.
        // Once it is over they wait for a fresh cue: taking up one from halfway through would mean changing twice in a row.
        let end = current.origin + current.move.routine
        // Big ones that can be left on any phrase don't go on into a breakdown.
        let isTooMuch = !current.move.isAllOrNothing && new.feel.intensity < 0.4
        let isMidRoutine = !inSync && !isTooMuch && cue != nil && current.dance == nil && current.move.routine > 0 && !new.isDrop && beat >= current.origin && (beat < end - 0.01 || new.start < end - 4)
        if new.index != cue && !isMidDance && !isMidRoutine || skipDue {
            let isFirst = cue == nil, isSkip = skipDue
            cue = new.index
            skipDue = false
            let wanted = asked ?? pick(new, inSync: inSync, isFirst: isFirst), next = isCarrying && wanted.isAllOrNothing ? .slowSway : wanted
            previous = current
            current = Part(move: next, origin: isSkip ? beat.rounded(.down) : new.start,
                           isMirrored: random(new.index, 77, inSync: inSync) > 0.5)
            if asked == nil, let dance = pickDance(new, from: dances, inSync: inSync) {
                current.dance = dance
                current.tempo = new.bpm
                recentDances = Array((recentDances + [dance.id]).suffix(max(1, dances.count / 2)))
            }
            asked = nil
            changedAt = isFirst ? beat - 10 : beat
            let mid = previous.pose(beat, feel.intensity).spin - current.pose(beat, feel.intensity).spin
            turns = 360 * (mid / 360).rounded()
            recent = Array((recent + [next]).suffix(4))
        }
        let energy = feel.intensity
        // Winding down into something calm takes longer than launching into something big.
        let t = Float((beat - changedAt) / (current.dance == nil && current.move.character.energy < 0.4 ? 2.6 : 1.7))
        var pose = current.pose(beat, energy)
        if t < 1 {
            // The old move runs out of momentum rather than carrying on underneath.
            let since = beat - changedAt
            var old = previous.pose(changedAt + 0.5 * (1 - exp(-since / 0.5)), energy)
            let spin = old.spin + (pose.spin + turns - old.spin) * smooth(t)
            old.spin = pose.spin
            pose = old.stepping(to: pose, t)
            pose.spin = spin
        }
        // In a quiet passage even a big move is only hinted at.
        let hush = 0.45 * smooth((0.38 - energy) / 0.38)
        if hush > 0, current.move != .slowSway, !current.move.isAllOrNothing, current.dance == nil {
            var sway = Move.slowSway.pose(beat: beat - current.origin + 64, energy: energy)
            sway.spin = pose.spin
            pose = pose.mixed(sway, hush)
        }
        return pose
    }

    func score(_ move: Move, for cue: Cue) -> Double {
        let c = move.character, feel = cue.feel
        let energy = cue.isDrop ? max(feel.intensity, 0.92) : feel.intensity
        var score = -2.6 * Double(abs(c.energy - energy)) - 0.9 * Double(abs(c.punch - feel.punch))
        if cue.bpm < c.tempo.lowerBound { score -= 3 * log2(c.tempo.lowerBound / cue.bpm) }
        if cue.bpm > c.tempo.upperBound { score -= 3 * log2(cue.bpm / c.tempo.upperBound) }
        if feel.style != .general {
            // Mostly its own dances, with a neighbouring move now and then.
            if feel.style.moves.contains(move) { score += 1.9 } else if !feel.style.neighbours.contains(move) { score -= 1.6 }
        } else if c.style != .general { score -= 2.4 } else { score += move.appeal }
        return score
    }

    private func pick(_ cue: Cue, inSync: Bool, isFirst: Bool) -> Move {
        func value(_ move: Move) -> Double {
            var v = score(move, for: cue)
            v += 0.75 * random(cue.index, Move.allCases.firstIndex(of: move)!, inSync: inSync)
            // In sync, everybody derives the same choice from the same cue, whatever they did before.
            if !inSync {
                if move == signature { v += 0.22 }
                // `recent` runs oldest to newest; the newer, the less welcome.
                if let i = recent.lastIndex(of: move) { v -= 1.4 - 0.3 * Double(recent.count - 1 - i) }
            }
            return v
        }
        return Move.allCases.max { a, b in value(a) < value(b) }!
    }

    /// Once there are recordings of real dancers, those are what everybody dances.
    private func pickDance(_ cue: Cue, from dances: [RecordedDance], inSync: Bool) -> RecordedDance? {
        let energy = cue.isDrop ? 1 : cue.feel.intensity
        // Nobody bursts into a routine over a whisper.
        guard energy > 0.22 else { return nil }
        let scored = dances.enumerated().map { i, d -> (RecordedDance, Double) in
            var v = -1.4 * Double(abs(d.energy - energy)) - 1.5 * abs(log2(d.speed(cue.bpm))) + 0.8 * random(cue.index, 1000 + i, inSync: inSync)
            if !inSync, let ago = recentDances.lastIndex(of: d.id) { v -= 1.2 - 0.2 * Double(recentDances.count - 1 - ago) }
            return (d, v)
        }
        return scored.max { $0.1 < $1.1 }?.0
    }

    /// 0…1, the same every time for the same cue.
    private func random(_ cue: Int, _ salt: Int, inSync: Bool) -> Double {
        var h = UInt64(bitPattern: Int64(cue &* 131 &+ salt &+ skips &* 7919)) &* 0x9E37_79B9_7F4A_7C15
        if !inSync { h ^= seed &* 0xBF58_476D_1CE4_E5B9 }
        h ^= h >> 31; h = h &* 0x94D0_49BB_1331_11EB; h ^= h >> 29
        return Double(h % 10_000) / 10_000
    }
}

private extension Pose {
    /// Crosses over to another pose, moving one foot at a time and picking it up on the way.
    func stepping(to o: Pose, _ t: Float) -> Pose {
        var p = mixed(o, smooth(t))
        func foot(_ a: FootTarget, _ b: FootTarget, _ u: Float) -> FootTarget {
            let k = min(max(u, 0), 1)
            var f = a.mixed(b, smooth(k))
            let gap = simd_length(V2(b.position.x - a.position.x, b.position.z - a.position.z))
            f.position.y += min(0.06, gap * 0.45) * sin(.pi * k)
            return f
        }
        p.footL = foot(footL, o.footL, t / 0.55)
        p.footR = foot(footR, o.footR, (t - 0.45) / 0.55)
        // The hands must release to pass from behind the dancer to in front.
        // Otherwise the upright torso sinks between the knees halfway through.
        let transfer = abs(armL.hand.z - o.armL.hand.z)
        let release = smooth((transfer - 0.45) / 0.60) * min(palms, o.palms)
        p.palms *= 1 - release * 4 * t * (1 - t)
        return p
    }
}

fileprivate typealias V2 = SIMD2<Float>
