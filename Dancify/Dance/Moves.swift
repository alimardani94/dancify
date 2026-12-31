import Foundation
import simd

/// Dance moves as pure functions of the beat. Beat 0, 1, 2 … land exactly on the music's beats.
enum Move: String, CaseIterable, Sendable {
    case groove, stepClap, handsUp, disco, twist, runningMan, floss, robot
    case bodyWave, pogo, charleston, spin, airGuitar, raiseRoof
    case slowSway, hipSway, snapStep, shimmy, salsa, salsaTurn, popTurn, moonwalk, shuffle, vogue
    case serpentArms, hipAccents, dabke          // Arabic
    case persianArms, babaKaram, bandari         // Persian
    case bachata, merengue, chaCha               // Latin
    case toprock, dougie                         // Hip-hop
    case armRoll, monkey                         // Retro
    case thumka, lightBulb, bhangra              // Bollywood
    case braceo, palmas, zapateado               // Flamenco
    case azonto, gwaraGwara, zanku               // Afrobeats
    case heartHands, pointAndSweep               // K-pop
    case cabbagePatch, harlemShake               // more hip-hop
    case cumbia, samba                           // more Latin
    case footwork, backspin, handFreeze          // Breaking
    case popHits, lock, krump                    // Popping, locking and krump
    case lindy, suzieQ, shortyGeorge             // Swing
    case hopak, irishStep, sirtaki               // Folk
    case aramandi, tribhanga, chakkar            // Classical Indian
    case splits, poleDance, poleTricks, hipCircles // Show dancing

    /// "salsaTurn" → "Salsa Turn"
    var title: String { rawValue.reduce(into: "") { $0 += $1.isUppercase ? " \($1)" : $0.isEmpty ? $1.uppercased() : String($1) } }

    func pose(beat: Double, energy: Float) -> Pose {
        let b = Float(beat.truncatingRemainder(dividingBy: 64))
        let e = 0.6 + 0.55 * min(max(energy, 0), 1)
        switch self {
        case .groove: return Self.groove(b, e)
        case .stepClap: return Self.stepClap(b, e)
        case .handsUp: return Self.handsUp(b, e)
        case .disco: return Self.disco(b, e)
        case .twist: return Self.twist(b, e)
        case .runningMan: return Self.runningMan(b, e)
        case .floss: return Self.floss(b, e)
        case .robot: return Self.robot(b)
        case .bodyWave: return Self.bodyWave(b, e)
        case .pogo: return Self.pogo(b, e)
        case .charleston: return Self.charleston(b, e)
        case .spin: return Self.spin(b, e)
        case .airGuitar: return Self.airGuitar(b, e)
        case .raiseRoof: return Self.raiseRoof(b, e)
        case .slowSway: return Self.slowSway(b, e)
        case .hipSway: return Self.hipSway(b, e)
        case .snapStep: return Self.snapStep(b, e)
        case .shimmy: return Self.shimmy(b, e)
        case .salsa: return Self.salsa(b, e)
        case .salsaTurn: return Self.salsaTurn(b, e)
        case .popTurn: return Self.popTurn(b, e)
        case .moonwalk: return Self.moonwalk(b, e)
        case .shuffle: return Self.shuffle(b, e)
        case .vogue: return Self.vogue(b, e)
        case .serpentArms: return Self.serpentArms(b, e)
        case .hipAccents: return Self.hipAccents(b, e)
        case .dabke: return Self.dabke(b, e)
        case .persianArms: return Self.persianArms(b, e)
        case .babaKaram: return Self.babaKaram(b, e)
        case .bandari: return Self.bandari(b, e)
        case .bachata: return Self.bachata(b, e)
        case .merengue: return Self.merengue(b, e)
        case .chaCha: return Self.chaCha(b, e)
        case .toprock: return Self.toprock(b, e)
        case .dougie: return Self.dougie(b, e)
        case .armRoll: return Self.armRoll(b, e)
        case .monkey: return Self.monkey(b, e)
        case .thumka: return Self.thumka(b, e)
        case .lightBulb: return Self.lightBulb(b, e)
        case .bhangra: return Self.bhangra(b, e)
        case .braceo: return Self.braceo(b, e)
        case .palmas: return Self.palmas(b, e)
        case .zapateado: return Self.zapateado(b, e)
        case .azonto: return Self.azonto(b, e)
        case .gwaraGwara: return Self.gwaraGwara(b, e)
        case .zanku: return Self.zanku(b, e)
        case .heartHands: return Self.heartHands(b, e)
        case .pointAndSweep: return Self.pointAndSweep(b, e)
        case .cabbagePatch: return Self.cabbagePatch(b, e)
        case .harlemShake: return Self.harlemShake(b, e)
        case .cumbia: return Self.cumbia(b, e)
        case .samba: return Self.samba(b, e)
        case .footwork: return Self.footwork(b, e)
        case .backspin: return Self.backspin(b, e)
        case .handFreeze: return Self.handFreeze(b, e)
        case .popHits: return Self.popHits(b, e)
        case .lock: return Self.lock(b, e)
        case .krump: return Self.krump(b, e)
        case .lindy: return Self.lindy(b, e)
        case .suzieQ: return Self.suzieQ(b, e)
        case .shortyGeorge: return Self.shortyGeorge(b, e)
        case .hopak: return Self.hopak(b, e)
        case .irishStep: return Self.irishStep(b, e)
        case .sirtaki: return Self.sirtaki(b, e)
        case .aramandi: return Self.aramandi(b, e)
        case .tribhanga: return Self.tribhanga(b, e)
        case .chakkar: return Self.chakkar(b, e)
        case .splits: return Self.splits(b, e)
        case .poleDance: return Self.poleDance(b, e)
        case .poleTricks: return Self.poleTricks(b, e)
        case .hipCircles: return Self.hipCircles(b, e)
        }
    }

    // MARK: Rhythm helpers

    private static func frac(_ x: Float) -> Float { x - x.rounded(.down) }
    /// 1 on every beat, 0 half-way between.
    static func hit(_ b: Float) -> Float { 0.5 + 0.5 * cos(2 * .pi * b) }
    /// +1 on even beats, -1 on odd beats. Higher `snap` holds the ends longer.
    static func swing(_ b: Float, snap: Float = 1.2) -> Float { tanh(snap * cos(.pi * b)) / tanh(snap) }
    private static func wave(_ b: Float, period: Float) -> Float { sin(2 * .pi * b / period) }
    static func foot(_ x: Float, _ lift: Float = 0, _ z: Float = 0, yaw: Float = 0, pitch: Float = 0) -> FootTarget {
        FootTarget(position: V3(x, Skeleton.ankleHeight + lift, z), rotation: .turn(pitch: pitch, yaw: yaw))
    }

    // MARK: Moves

    /// Picks the feet up while a phrase goes from one part into the next, `u` from 0 to 1.
    private static func stepOver(_ p: inout Pose, _ u: Float) {
        p.footL.position.y += 0.045 * sin(.pi * min(1, u / 0.6))
        p.footR.position.y += 0.045 * sin(.pi * max(0, (u - 0.4) / 0.6))
    }

    /// Four beats of loose steps from side to side, then a slow roll through the body under one rising arm. The next eight go the other way.
    private static func groove(_ b: Float, _ e: Float) -> Pose {
        let t = bar(b, 8), s = swing(b, snap: 1.4), dip = hit(b), late = swing(b - 0.10, snap: 1.2), moving = 1 - s * s
        var p = Pose()
        p.hipsPosition = V3(0.100 * s * e, 0.800 - 0.045 * dip * e, 0)
        p.hips = .turn(yaw: 12 * s, roll: 7 * s * e)
        p.spine = .turn(pitch: 4 + 3 * dip, roll: -7 * s)
        p.chest = .turn(yaw: -20 * late * e, roll: -6 * late)
        p.head = .turn(pitch: 8 * dip - 5, yaw: 12 * late, roll: 6 * late)
        // Weight goes onto one foot while the other closes in on its toes.
        p.footL = foot(0.130 + 0.055 * s, 0.030 * max(0, -s) + 0.030 * moving, 0, yaw: 16, pitch: 22 * max(0, -s))
        p.footR = foot(-0.130 + 0.055 * s, 0.030 * max(0, s) + 0.030 * moving, 0, yaw: -16, pitch: 22 * max(0, s))
        p.armL = ArmTarget(0.30 + 0.10 * late, -0.36 + 0.16 * late, 0.44 - 0.26 * late * e, elbow: V3(0.8, -0.6, -0.5))
        p.armR = ArmTarget(0.30 - 0.10 * late, -0.36 - 0.16 * late, 0.44 + 0.26 * late * e, elbow: V3(0.8, -0.6, -0.5))

        var roll = Pose()
        func ripple(_ delay: Float) -> Float { sin(2 * .pi * (t - 4 - delay) / 4) * e }
        let pop = bump(t, 6, of: 8) - bump(t, 7, of: 8), rise = by(t, 6.2, 1.8) - by(t, 8, 1.3)
        roll.hipsPosition = V3(-0.055 + 0.05 * pop, 0.780 - 0.020 * dip + 0.020 * ripple(0.6), 0.035 * ripple(0.8))
        roll.hips = .turn(pitch: -8 * ripple(0.8), yaw: -10, roll: -5 + 9 * pop * e)
        roll.spine = .turn(pitch: 9 * ripple(0.5), roll: 5 - 7 * pop * e)
        roll.chest = .turn(pitch: -11 * ripple(0.2) - 3, yaw: 14, roll: -7 * rise)
        roll.head = .turn(pitch: 7 * ripple(0) - 5 * rise, yaw: 16 * rise - 6, roll: 7 * rise)
        roll.footL = foot(0.175, 0, 0.04, yaw: 24)
        roll.footR = foot(-0.165, 0.020, -0.02, yaw: -20, pitch: 14)
        roll.armL = ArmTarget(0.46, -0.44, 0.40, elbow: V3(0.8, -0.5, -0.4)).mixed(ArmTarget(0.40, 0.84, 0.14, elbow: V3(0.9, -0.2, -0.3), wrist: .turn(roll: -22)), rise)
        roll.armR = .onHip
        let over = by(t, 4.4, 1.0) - by(t, 8, 1.0)
        p = p.mixed(roll, over)
        stepOver(&p, over)
        return alternating(b, every: 8, p)
    }

    /// Side steps with arms that open wide and clap on two and four: in front first, then over the head with a knee up.
    private static func stepClap(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 8), s = swing(b, snap: 1.6), travel = frac(b), lift = 0.075 * sin(.pi * travel) * e
        let toLeft = Int(b.rounded(.down)) % 2 != 0   // moving from -1 back to +1
        let high = by(t, 4.4, 1.2) - by(t, 8, 1.2)
        p.hipsPosition = V3(0.15 * s, 0.800 - 0.05 * hit(b), 0)
        p.hips = .turn(yaw: -8 * s, roll: 6 * s * e)
        p.spine = .turn(pitch: 5 - 4 * high, roll: -5 * s)
        p.chest = .turn(pitch: -5 * high, yaw: 16 * s, roll: -5 * s)
        p.head = .turn(pitch: 6 * hit(b) - 6 * high, yaw: 8 * s, roll: -7 * s)
        // The leading foot steps out early, the trailing foot closes late.
        let lead = swing(b + 0.12, snap: 2.4), trail = swing(b - 0.14, snap: 2.4), knee = 0.09 * high * e
        p.footL = foot(0.10 + 0.15 * (toLeft ? lead : trail), (toLeft ? lift : lift * 0.7) + knee * smooth(-s), 0.6 * knee * smooth(-s), yaw: 12, pitch: 130 * knee * smooth(-s))
        p.footR = foot(-0.10 + 0.15 * (toLeft ? trail : lead), (toLeft ? lift * 0.7 : lift) + knee * smooth(s), 0.6 * knee * smooth(s), yaw: -12, pitch: 130 * knee * smooth(s))
        let clap = pow(hit(b / 2 + 0.5), 3)
        let open = ArmTarget(0.80, -0.06, 0.34, elbow: V3(0.6, -0.8, -0.3)), above = ArmTarget(0.66, 0.60, 0.20, elbow: V3(0.9, -0.2, -0.3))
        p.armL = open.mixed(.clapped, clap).mixed(above.mixed(ArmTarget(-0.28, 0.88, 0.22, elbow: V3(1, 0, -0.1)), clap), high)
        p.armR = p.armL
        return p
    }

    /// Arms high and swaying, then down into the knees together and up again with a burst on the one.
    private static func handsUp(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 8), s = swing(b * 0.5, snap: 0.9), dip = hit(b), late = swing(b * 0.5 - 0.08, snap: 0.9)
        let sink = by(t, 6.8, 1.7) - by(t, 8, 0.75), burst = bump(t, 8.1, of: 8, width: 0.6)
        p.hipsPosition = V3(-0.095 * s * e, 0.805 - 0.05 * dip * e - 0.12 * sink, -0.04 * sink)
        p.hips = .turn(pitch: 9 * sink, roll: 8 * s)
        p.spine = .turn(pitch: 9 * sink, roll: -9 * s)
        p.chest = .turn(pitch: -6 - 6 * burst + 8 * sink, yaw: 9 * late, roll: -10 * late)
        p.head = .turn(pitch: -8 + 8 * dip - 6 * burst - 10 * sink, yaw: -7 * late, roll: -8 * late)
        p.footL = foot(0.16, 0.022 * max(0, s) * (1 - sink), 0, yaw: 20, pitch: 16 * max(0, s) * (1 - sink))
        p.footR = foot(-0.16, 0.022 * max(0, -s) * (1 - sink), 0, yaw: -20, pitch: 16 * max(0, -s) * (1 - sink))
        let y: Float = 0.88 - 0.10 * dip, low = ArmTarget(0.10, -0.24 - 0.06 * dip, 0.56, elbow: V3(0.9, -0.6, -0.2))
        p.armL = ArmTarget(0.20 + 0.34 * late, y, 0.12, elbow: V3(0.9, 0, -0.2), wrist: .turn(roll: -18 * late)).mixed(low, sink)
        p.armR = ArmTarget(0.20 - 0.34 * late, y, 0.12, elbow: V3(0.9, 0, -0.2), wrist: .turn(roll: -18 * late)).mixed(low, sink)
        return p
    }

    private static func disco(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 2.2)          // up on even beats, down on odd
        let up = 0.5 + 0.5 * s
        p.hipsPosition = V3(-0.075 * s * e, 0.800 - 0.04 * hit(b), 0)
        p.hips = .turn(yaw: 12 * s, roll: 9 * s)
        p.spine = .turn(roll: -8 * s)
        p.chest = .turn(pitch: 6 - 9 * up, yaw: -20 + 32 * up, roll: -6 * s)
        p.head = .turn(pitch: 6 - 16 * up, yaw: 10 - 34 * up)
        p.footL = foot(0.17, 0, 0.02, yaw: 22)
        p.footR = foot(-0.17, 0.03 * (1 - up), 0, yaw: -28, pitch: 16 * (1 - up))
        let high = ArmTarget(0.58, 0.80, 0.16, elbow: V3(0.3, -0.7, -0.6))
        let low = ArmTarget(-0.42, -0.62, 0.48, elbow: V3(0.9, -0.2, 0))
        p.armR = low.mixed(high, up)
        p.armR.hand += V3(0.10, 0, 0.55) * (4 * up * (1 - up))   // arc round the front of the body
        p.armL = .onHip
        // Change arms every eight beats, easing across during the last one.
        let change = smooth(b - 8 * (b / 8).rounded(.down) - 7)
        return Int(b / 8) % 2 == 0 ? p.mixed(p.mirrored, change) : p.mirrored.mixed(p, change)
    }

    private static func twist(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = sin(.pi * b + .pi / 2) * e
        let sink = 0.5 - 0.5 * cos(2 * .pi * b / 8)      // down over four beats and back up
        p.hipsPosition = V3(0.02 * s, 0.79 - 0.17 * sink, -0.05 * sink)
        p.hips = .turn(pitch: 10 * sink, yaw: 32 * s)
        p.spine = .turn(pitch: 10 * sink, yaw: -20 * s)
        p.chest = .turn(pitch: 6 * sink, yaw: -30 * s)
        p.head = .turn(pitch: -16 * sink, yaw: 14 * s)
        p.footL = foot(0.13, 0.012, 0.03, yaw: 8 + 34 * s, pitch: 8)
        p.footR = foot(-0.13, 0.012, 0.03, yaw: -8 + 34 * s, pitch: 8)
        p.armL = ArmTarget(0.18 + 0.30 * s, -0.30, 0.60 - 0.12 * s)
        p.armR = ArmTarget(0.18 - 0.30 * s, -0.30, 0.60 + 0.12 * s)
        return p
    }

    private static func runningMan(_ b: Float, _ e: Float) -> Pose {
        /// One foot over a two-beat cycle: knee up, stamp forward, slide back.
        func stepping(_ phase: Float, _ x: Float, yaw: Float) -> FootTarget {
            let t = frac(phase / 2)
            if t < 0.5 {
                let u = t / 0.5
                let up = sin(.pi * min(u * 1.05, 1))
                return foot(x, 0.27 * up * e, -0.17 + 0.32 * smooth(u), yaw: yaw, pitch: 25 * up * (1 - u))
            }
            let u = (t - 0.5) / 0.5
            return foot(x, 0, 0.15 - 0.32 * smooth(u), yaw: yaw, pitch: 14 * max(0, u - 0.6))
        }
        var p = Pose()
        let s = sin(.pi * b)
        p.hipsPosition = V3(0, 0.775 + 0.05 * sin(.pi * frac(b)) * e, 0)
        p.hips = .turn(pitch: 4, yaw: 6 * s)
        p.spine = .turn(pitch: 8)
        p.chest = .turn(pitch: 4, yaw: -14 * s)
        p.head = .turn(pitch: 6 * hit(b) - 8, yaw: 5 * s)
        p.footL = stepping(b, 0.10, yaw: 6)
        p.footR = stepping(b + 1, -0.10, yaw: -6)
        let elbow = V3(0.3, -0.5, -0.9)
        p.armL = ArmTarget(0.10, -0.32 - 0.22 * s, 0.42 - 0.38 * s, elbow: elbow)
        p.armR = ArmTarget(0.10, -0.32 + 0.22 * s, 0.42 + 0.38 * s, elbow: elbow)
        return p
    }

    private static func floss(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        // Arms swing on every half-beat and swap which one passes in front.
        let s = swing(b * 2, snap: 1.5)
        let front = tanh(2.5 * sin(.pi * b))      // swaps while the arms are out at the side
        let cross = 1 - abs(s)
        p.hipsPosition = V3(-0.085 * s * e, 0.790 - 0.02 * hit(b), 0)
        p.hips = .turn(roll: -8 * s)
        p.spine = .turn(roll: 6 * s)
        p.chest = .turn(roll: 4 * s)
        p.head = .turn(roll: -4 * s)
        p.footL = foot(0.15, 0, 0, yaw: 14)
        p.footR = foot(-0.15, 0, 0, yaw: -14)
        let depth: Float = 0.26 + 0.12 * cross
        p.armL = ArmTarget(0.16 + 0.50 * s, -0.80 + 0.08 * cross, depth * front, elbow: V3(0.8, -0.3, -0.5))
        p.armR = ArmTarget(0.16 - 0.50 * s, -0.80 + 0.08 * cross, -depth * front, elbow: V3(0.8, -0.3, -0.5))
        return p
    }

    private static let robotPoses: [Pose] = {
        let out = V3(0.2, -0.4, -1), side = V3(1, 0.1, -0.2)
        func make(_ yaw: Float, _ l: ArmTarget, _ r: ArmTarget, head: Float, lean: Float = 0, x: Float = 0) -> Pose {
            var p = Pose()
            p.hipsPosition = V3(x, 0.79, 0)
            p.hips = .turn(yaw: yaw * 0.3)
            p.spine = .turn(pitch: lean)
            p.chest = .turn(yaw: yaw)
            p.head = .turn(yaw: head)
            p.footL = foot(0.13, 0, 0, yaw: 10)
            p.footR = foot(-0.13, 0, 0, yaw: -10)
            p.armL = l
            p.armR = r
            return p
        }
        let forward = ArmTarget(0.05, -0.50, 0.50, elbow: out)
        let down = ArmTarget(0.14, -0.92, 0.05)
        let angledUp = ArmTarget(0.50, 0.46, 0.05, elbow: side)
        let angledDown = ArmTarget(0.50, -0.46, 0.05, elbow: side)
        return [
            make(0, forward, down, head: 0),
            make(28, forward, forward, head: 30),
            make(8, angledDown, forward, head: -25),
            make(-28, angledUp, angledDown, head: -30),
            make(0, angledUp, angledUp, head: 0, x: 0.04),
            make(0, angledDown, angledUp, head: 28, x: -0.04),
            make(0, angledDown, angledDown, head: 0, lean: 26),
            make(-24, down, forward, head: 20),
        ]
    }()

    private static func robot(_ b: Float) -> Pose {
        let i = Int((b * 1).rounded(.down)), t = frac(b)
        let poses = robotPoses
        // Snap to the next pose with a small mechanical overshoot, then freeze.
        let u = min(t / 0.28, 1)
        let settle = t < 0.50 ? 0.07 * sin((t - 0.28) / 0.22 * 2 * .pi) * (t > 0.28 ? 1 : 0) : 0
        var p = poses[(i + poses.count - 1) % poses.count].mixed(poses[i % poses.count], min(1, smooth(u)))
        p.chest = p.chest * .turn(pitch: settle * 40)
        p.head = p.head * .turn(pitch: settle * 60)
        p.hipsPosition.y -= 0.018 * max(0, 1 - t / 0.28)
        return p
    }

    private static func bodyWave(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        // A ripple runs from the left fingertips, through the chest, to the right.
        func ripple(_ delay: Float) -> Float { sin(2 * .pi * (b / 2 - delay)) * e }
        p.hipsPosition = V3(0.05 * ripple(0.45), 0.785 + 0.035 * ripple(0.55), -0.03 * ripple(0.6))
        p.hips = .turn(pitch: -7 * ripple(0.65), roll: 3 * ripple(0.45))
        p.spine = .turn(pitch: 9 * ripple(0.55), roll: -7 * ripple(0.30))
        p.chest = .turn(pitch: -12 * ripple(0.42), roll: -9 * ripple(0.30))
        p.neck = .turn(pitch: 6 * ripple(0.40))
        p.head = .turn(pitch: 7 * ripple(0.35), yaw: 24 * cos(2 * .pi * (b / 2)), roll: 6 * ripple(0.40))
        p.footL = foot(0.16, 0, 0, yaw: 20)
        p.footR = foot(-0.16, 0, 0, yaw: -20)
        p.armL = ArmTarget(0.88, 0.05 + 0.26 * ripple(0), 0.12, elbow: V3(0, 1.2 * ripple(0.12), -0.6),
                           wrist: .turn(roll: 28 * ripple(-0.08)))
        p.armR = ArmTarget(0.88, 0.05 + 0.26 * ripple(0.60), 0.12, elbow: V3(0, 1.2 * ripple(0.48), -0.6),
                           wrist: .turn(roll: -28 * ripple(0.68)))
        return p
    }

    private static func pogo(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = frac(b)
        // Land on the beat, absorb, then fly.
        let ground: Float = 0.34
        let air = t < ground ? 0 : 4 * ((t - ground) / (1 - ground)) * (1 - (t - ground) / (1 - ground))
        let crouch = t < ground ? sin(.pi * t / ground) : 0
        let y = 0.19 * air * e
        let s: Float = Int(b.rounded(.down)) % 2 == 0 ? 1 : -1
        p.hipsPosition = V3(0, 0.815 - 0.12 * crouch + y, -0.03 * crouch)
        p.spine = .turn(pitch: 12 * crouch)
        p.chest = .turn(yaw: 8 * s * air, roll: 3 * s * air)
        p.head = .turn(pitch: 14 * crouch - 6)
        let tuck = 0.10 * air * e
        p.footL = foot(0.11, y + tuck * (s > 0 ? 1 : 0.35), -0.10 * air, yaw: 8, pitch: 30 * air)
        p.footR = foot(-0.11, y + tuck * (s > 0 ? 0.35 : 1), -0.10 * air, yaw: -8, pitch: 30 * air)
        let pump = 0.55 + 0.35 * air
        p.armL = ArmTarget(0.22, pump, 0.22, elbow: V3(1, -0.2, 0.1))
        p.armR = p.armL
        return p
    }

    private static func charleston(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        // Four beats: left kicks front, steps; right kicks back, steps.
        let t = b - 4 * (b / 4).rounded(.down)
        func kick(_ centre: Float) -> Float {
            var d = abs(t - centre); d = min(d, 4 - d)
            return smooth(1 - d)
        }
        let front = kick(1) * e, back = kick(3) * e
        p.hipsPosition = V3(-0.05 * front + 0.05 * back, 0.790 + 0.025 * (front + back) - 0.03 * hit(b), 0)
        p.hips = .turn(pitch: -8 * front + 14 * back, yaw: -8 * front + 8 * back)
        p.spine = .turn(pitch: 4 - 2 * front + 6 * back)
        p.chest = .turn(yaw: 18 * front - 18 * back)
        p.head = .turn(pitch: -4 * back, yaw: -6 * front + 6 * back)
        p.footL = foot(0.10, 0.34 * front, 0.42 * front, yaw: 10, pitch: -32 * front)
        p.footR = foot(-0.10, 0.26 * back, -0.36 * back, yaw: -10, pitch: 55 * back)
        let sw = front - back
        p.armL = ArmTarget(0.34, -0.55 + 0.15 * back, 0.20 - 0.55 * sw, elbow: V3(0.7, -0.5, -0.6))
        p.armR = ArmTarget(0.34, -0.55 + 0.15 * front, 0.20 + 0.55 * sw, elbow: V3(0.7, -0.5, -0.6))
        return p
    }

    private static func spin(_ b: Float, _ e: Float) -> Pose {
        let t = b - 4 * (b / 4).rounded(.down)
        let ready = ArmTarget(0.80, 0.20, 0.25, elbow: V3(0.4, -0.7, -0.4))
        func turning(_ t: Float) -> Pose {
            var p = Pose()
            let u = min(t / 2, 1), going = sin(.pi * u)
            p.hipsPosition = V3(0, 0.80 + 0.02 * going, 0)
            p.head = .turn(pitch: -4, yaw: spotting(360 * smooth(u)))
            p.armL = ready.mixed(ArmTarget(-0.10, -0.12, 0.45, elbow: V3(0.9, -0.5, 0)), smooth(going * 1.2))
            p.armR = p.armL
            p.footL = foot(0.07, 0.02 * going, 0, yaw: 6, pitch: 14 * going)
            p.footR = foot(-0.07, 0.10 * going, -0.04 * going, yaw: -6, pitch: 24 * going)
            p.spin = 360 * smooth(u)
            return p
        }
        // Ta-da, with a bounce on the beat.
        var p = Pose()
        let dip = hit(b), s = swing(b)
        p.hipsPosition = V3(0.05, 0.785 - 0.04 * dip * e, 0)
        p.hips = .turn(yaw: -10, roll: 6 * s)
        p.chest = .turn(pitch: -6, yaw: 14, roll: -6 * s)
        p.head = .turn(pitch: -4 + 6 * dip, roll: 8 * s)
        p.footL = foot(0.17, 0, 0.02, yaw: 20)
        p.footR = foot(-0.15, 0.02, 0.10, yaw: -14, pitch: -10)
        p.armL = ArmTarget(0.62, 0.72, 0.12, elbow: V3(0.4, -0.6, -0.5))
        p.armR = .onHip
        return turning(t).mixed(p, smooth((t - 1.6) / 0.8)).mixed(turning(0), smooth((t - 3.2) / 0.8))
    }

    private static func airGuitar(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let dip = hit(b), strum = swing(b * 2, snap: 1)
        p.hipsPosition = V3(0, 0.735 - 0.03 * dip, 0.02)
        p.hips = .turn(pitch: -6, yaw: -18)
        p.spine = .turn(pitch: 4 + 14 * dip * e)
        p.chest = .turn(pitch: 4 + 8 * dip * e, roll: 5)
        p.neck = .turn(pitch: 14 * dip * e)
        p.head = .turn(pitch: -12 + 27 * dip * e, yaw: 14, roll: 5 * wave(b, period: 4))
        p.footL = foot(0.23, 0, 0.06, yaw: 24)
        p.footR = foot(-0.23, 0.025 * (1 - dip), -0.04, yaw: -28, pitch: 10 * (1 - dip))
        // Left hand slides along the neck, right hand strums at the hip.
        let slide = 0.08 * wave(b, period: 8)
        p.armL = ArmTarget(0.62 + slide, -0.10 + slide * 0.6, 0.44, elbow: V3(0.4, -1, -0.1))
        p.armR = ArmTarget(0.02, -0.52 + 0.13 * strum, 0.42, elbow: V3(1, -0.1, -0.5))
        return p
    }

    /// Both palms to the ceiling, then one after the other with the shoulders turning into it.
    private static func raiseRoof(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = bar(b, 8), push = hit(b), s = swing(b * 0.5, snap: 1.3), one = by(t, 4.3, 0.9) - by(t, 8, 0.9), side = swing(b, snap: 1.2)
        p.hipsPosition = V3((0.080 * s * (1 - one) + 0.085 * side * one) * e, 0.755 + 0.050 * push, 0)
        p.hips = .turn(yaw: 8 * side * one, roll: 6 * s * (1 - one) + 8 * side * one)
        p.spine = .turn(pitch: 5 - 7 * push, roll: -6 * s * (1 - one) - 7 * side * one)
        p.chest = .turn(yaw: 8 * s * (1 - one) - 20 * side * one * e, roll: -4 * s * (1 - one) - 6 * side * one)
        p.head = .turn(pitch: 4 - 12 * push * (1 - one) - 4 * one, yaw: 10 * side * one, roll: 5 * s)
        let l = max(0, -s) * (1 - one) + max(0, -side) * one, r = max(0, s) * (1 - one) + max(0, side) * one
        p.footL = foot(0.17, 0.03 * l, 0, yaw: 20, pitch: 16 * l)
        p.footR = foot(-0.17, 0.03 * r, 0, yaw: -20, pitch: 16 * r)
        // Palms flat to the ceiling.
        func arm(_ up: Float) -> ArmTarget { ArmTarget(0.36, 0.34 + 0.50 * up, 0.18, elbow: V3(1, -0.5, -0.1), wrist: .turn(pitch: -70)) }
        p.armL = arm(push * (1 - one) + (0.5 + 0.5 * side) * one)
        p.armR = arm(push * (1 - one) + (0.5 - 0.5 * side) * one)
        return p
    }

    // MARK: Turns

    /// Where the head looks during a full turn: it stays on the audience as long as it can,
    /// then whips round ahead of the body.
    static func spotting(_ angle: Float) -> Float {
        let u = frac(angle / 360)
        let hold = 62 * smooth(u / 0.30), whip = 124 * smooth((u - 0.38) / 0.24), home = 62 * smooth((u - 0.70) / 0.30)
        return -hold + whip - home
    }

    /// Winds up a little the other way, turns once, and settles.
    private static func fullTurn(_ t: Float, from start: Float, length: Float) -> Float {
        let wind = -16 * (smooth((t - start + 0.9) / 0.8) - smooth((t - start) / 0.5))
        return wind + 360 * smooth((t - start) / length)
    }

    private static func salsaSteps(_ t: Float, _ e: Float) -> Pose {
        /// How far a foot has stepped out, leaving just before beat `out` and home again on `back`.
        func step(_ out: Float, _ back: Float) -> (reach: Float, lift: Float) {
            let a = min(max((t - out + 0.45) / 0.45, 0), 1), b = min(max((t - back + 0.45) / 0.45, 0), 1)
            return (smooth(a) - smooth(b), 0.045 * (sin(.pi * a) + sin(.pi * b)))
        }
        var p = Pose()
        let left = step(1, 3), right = step(5, 7)
        let s = swing(t, snap: 0.9)
        p.hipsPosition = V3(0.045 * s * e, 0.798 - 0.012 * hit(t), 0.07 * left.reach - 0.07 * right.reach)
        p.hips = .turn(yaw: 12 * s, roll: 9 * s * e)
        p.spine = .turn(pitch: 2, yaw: -7 * s, roll: -8 * s * e)
        p.chest = .turn(yaw: -9 * s, roll: -4 * s)
        p.head = .turn(pitch: -2, yaw: 5 * s, roll: 3 * s)
        p.footL = foot(0.085, left.lift, 0.20 * left.reach, yaw: 12, pitch: 160 * left.lift)
        p.footR = foot(-0.085, right.lift, -0.20 * right.reach, yaw: -12, pitch: 160 * right.lift + 20 * right.reach)
        p.armL = ArmTarget(0.20, -0.40 + 0.05 * s, 0.50 - 0.16 * s, elbow: V3(0.7, -0.8, -0.3))
        p.armR = ArmTarget(0.20, -0.40 - 0.05 * s, 0.50 + 0.16 * s, elbow: V3(0.7, -0.8, -0.3))
        return p
    }

    private static func salsa(_ b: Float, _ e: Float) -> Pose { salsaSteps(b - 8 * (b / 8).rounded(.down), e) }

    /// Half a basic, then one smooth turn under a raised arm, finished with an open pose.
    private static func salsaTurn(_ b: Float, _ e: Float) -> Pose {
        let t = b - 8 * (b / 8).rounded(.down)
        let basic = salsaSteps(min(t, 4), e)
        var turn = Pose()
        let angle = fullTurn(t, from: 3.9, length: 2.1), going = sin(.pi * min(max((t - 3.9) / 2.1, 0), 1))
        turn.hipsPosition = V3(0.02, 0.80 + 0.018 * going, 0)
        turn.hips = .turn(roll: 4 * going)
        turn.chest = .turn(pitch: -4)
        turn.head = .turn(pitch: -3, yaw: spotting(max(0, angle)))
        turn.footL = foot(0.05, 0.028 * going, 0, yaw: 8, pitch: 16 * going)
        turn.footR = foot(-0.07, 0.07 * abs(sin(.pi * min(max((t - 3.9) / 1.05, 0), 2))), 0.03 * going, yaw: -8, pitch: 22 * going)
        turn.armR = ArmTarget(0.10, 0.95, 0.10, elbow: V3(1, 0, -0.2))
        turn.armL = ArmTarget(-0.06, -0.38, 0.42, elbow: V3(0.9, -0.4, 0))
        turn.spin = angle

        var finish = Pose()
        let s = swing(t, snap: 0.9)
        finish.hipsPosition = V3(0.075, 0.785 - 0.018 * hit(t), 0)
        finish.hips = .turn(yaw: -12, roll: 9 + 2 * s)
        finish.spine = .turn(roll: -8)
        finish.chest = .turn(pitch: -6, yaw: 12, roll: -5)
        finish.head = .turn(pitch: -5, yaw: 6, roll: 7)
        finish.footL = foot(0.10, 0, -0.02, yaw: 18)
        finish.footR = foot(-0.17, 0.025, 0.13, yaw: -14, pitch: 14)
        finish.armR = ArmTarget(0.78, 0.30, 0.22, elbow: V3(0.3, -0.8, -0.4))
        finish.armL = .onHip
        finish.spin = 360

        let p = basic.mixed(turn, smooth((t - 3) / 0.9)).mixed(finish, smooth((t - 5.7) / 0.8))
        return p.mixed(salsaSteps(0, e), smooth((t - 7.4) / 0.6))
    }

    /// Bounce, wind up, one fast tight turn, and freeze on the beat.
    private static func popTurn(_ b: Float, _ e: Float) -> Pose {
        let t = b - 8 * (b / 8).rounded(.down)
        let ready = snapStep(t, e)
        var turn = Pose()
        let angle = fullTurn(t, from: 2.7, length: 1.3), going = sin(.pi * min(max((t - 2.7) / 1.3, 0), 1))
        let coil = smooth((t - 1.9) / 0.6) - smooth((t - 2.6) / 0.4)
        turn.hipsPosition = V3(0, 0.80 - 0.07 * coil + 0.02 * going, 0)
        turn.spine = .turn(pitch: 6 * coil)
        turn.head = .turn(pitch: -2, yaw: spotting(max(0, angle)))
        turn.footL = foot(0.045, 0.034 * going, 0, yaw: 4, pitch: 20 * going)
        turn.footR = foot(-0.065, 0.12 * going, -0.03 * going, yaw: -4, pitch: 28 * going)
        let open = ArmTarget(0.70, -0.10, 0.35, elbow: V3(0.5, -0.8, -0.3))
        turn.armL = open.mixed(ArmTarget(-0.14, -0.16, 0.42, elbow: V3(0.9, -0.5, 0)), smooth(going * 1.7))
        turn.armR = turn.armL
        turn.spin = angle

        var freeze = Pose()
        let pop = exp(-max(0, t - 4) * 3.2) * sin(max(0, t - 4) * 11)       // a small rebound after the stop
        let nod = t > 5 ? hit(t) : 0
        freeze.hipsPosition = V3(-0.07, 0.755 - 0.03 * pop - 0.015 * nod, 0)
        freeze.hips = .turn(yaw: 14, roll: -7)
        freeze.spine = .turn(pitch: 5 + 5 * pop, roll: 5)
        freeze.chest = .turn(pitch: 3, yaw: -26, roll: 6)
        freeze.head = .turn(pitch: 6 + 6 * pop + 6 * nod, yaw: 18, roll: -6)
        freeze.footL = foot(0.20, 0, 0.05, yaw: 24)
        freeze.footR = foot(-0.14, 0, -0.04, yaw: -20)
        freeze.armL = ArmTarget(0.66, 0.42 - 0.05 * pop, 0.30, elbow: V3(0.3, -0.8, -0.4))
        freeze.armR = ArmTarget(0.04, -0.50, 0.28, elbow: V3(1, 0, -0.3))
        freeze.spin = 360

        let p = ready.mixed(turn, smooth((t - 1.6) / 0.8)).mixed(freeze, smooth((t - 3.7) / 0.45))
        return p.mixed(snapStep(t, e), smooth((t - 7.1) / 0.9))
    }

    // MARK: Smooth and Latin

    /// Barely moving: for quiet intros and breakdowns.
    private static func slowSway(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b / 2), late = cos(.pi * (b - 0.35) / 2)
        p.hipsPosition = V3(0.075 * s, 0.806 - 0.010 * hit(b), 0.012 * sin(.pi * b))
        p.hips = .turn(yaw: 6 * s, roll: 6 * s)
        p.spine = .turn(pitch: 2, roll: -6 * late)
        p.chest = .turn(pitch: -2, yaw: -9 * late, roll: -4 * late)
        p.head = .turn(pitch: 1 + 3 * hit(b), yaw: 9 * late, roll: 6 * late)
        p.footL = foot(0.12, 0.018 * max(0, -s), 0, yaw: 14, pitch: 11 * max(0, -s))
        p.footR = foot(-0.12, 0.018 * max(0, s), 0, yaw: -14, pitch: 11 * max(0, s))
        // One arm floats up to the side as the other comes down, the hand always a little behind.
        let low = ArmTarget(0.26, -0.80, 0.26, elbow: V3(0.7, -0.4, -0.6)), wide = ArmTarget(0.74, 0.12, 0.34, elbow: V3(0.4, -0.8, -0.4))
        func arm(_ delay: Float) -> ArmTarget {
            let up = 0.5 - 0.5 * cos(2 * .pi * (b - delay) / 8), going = sin(2 * .pi * (b - delay) / 8)
            var a = low.mixed(wide, up)
            a.wrist = .turn(roll: (delay > 0 ? 1 : -1) * 26 * going)
            return a
        }
        p.armL = arm(0)
        p.armR = arm(4)
        return p
    }

    /// Hips draw a figure of eight while the arms float up and down in turn.
    private static func hipSway(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b), forth = sin(2 * .pi * b), twist = sin(.pi * b)
        p.hipsPosition = V3(0.080 * s * e, 0.792 - 0.014 * hit(b), 0.022 * forth)
        p.hips = .turn(yaw: 13 * twist, roll: 10 * s * e)
        p.spine = .turn(pitch: 2, yaw: -8 * twist, roll: -9 * s * e)
        p.chest = .turn(pitch: -3, yaw: -5 * twist, roll: -5 * s)
        p.head = .turn(pitch: -3, yaw: 8 * twist, roll: 6 * s)
        p.footL = foot(0.10, 0.030 * max(0, -s), 0.02, yaw: 14, pitch: 20 * max(0, -s))
        p.footR = foot(-0.10, 0.030 * max(0, s), 0.02, yaw: -14, pitch: 20 * max(0, s))
        let low = ArmTarget(0.42, -0.62 + 0.05 * s, 0.30, elbow: V3(0.8, -0.4, -0.5), wrist: .turn(roll: 24))
        let high = ArmTarget(0.26, 0.74, 0.26, elbow: V3(1, 0, -0.2), wrist: .turn(roll: -20))
        func float(_ delay: Float) -> Float { smooth(0.5 - 0.5 * cos(2 * .pi * (b - delay) / 8)) }
        p.armL = low.mixed(high, float(0))
        p.armR = low.mixed(high, float(4))
        return p
    }

    private static func shimmy(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b / 2), lean = sin(.pi * b / 4), fast = sin(4 * .pi * b)
        p.hipsPosition = V3(0.055 * s, 0.782 - 0.012 * hit(b), -0.03 * lean)
        p.hips = .turn(pitch: 5 * lean, roll: 6 * s)
        p.spine = .turn(pitch: 9 * lean, roll: -5 * s)
        p.chest = .turn(pitch: 3 * lean, yaw: 9 * fast * e, roll: 2.5 * fast)
        p.head = .turn(pitch: -10 * lean, yaw: -7 * fast * e, roll: 5 * s)
        p.footL = foot(0.14, 0.022 * max(0, -s), 0, yaw: 18, pitch: 14 * max(0, -s))
        p.footR = foot(-0.14, 0.022 * max(0, s), 0, yaw: -18, pitch: 14 * max(0, s))
        p.armL = ArmTarget(0.62, -0.34 + 0.04 * fast, 0.36, elbow: V3(0.6, -0.8, -0.4), wrist: .turn(roll: 35))
        p.armR = ArmTarget(0.62, -0.34 - 0.04 * fast, 0.36, elbow: V3(0.6, -0.8, -0.4), wrist: .turn(roll: -35))
        return p
    }

    // MARK: Arabic

    /// Arms out to the sides, a wave running from one hand to the other, over slow figures of eight.
    private static func serpentArms(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let w = .pi * b / 2, s = sin(w), t = cos(w)
        p.hipsPosition = V3(0.050 * s * e, 0.790 - 0.008 * hit(b), 0.022 * sin(2 * w))
        p.hips = .turn(yaw: 9 * t, roll: 6 * s * e)
        p.spine = .turn(pitch: -2, yaw: -6 * t, roll: -7 * s * e)
        p.chest = .turn(pitch: -5, yaw: -3 * t, roll: -2 * s)
        p.head = .turn(pitch: -3, yaw: 12 * sin(w - 0.6), roll: -4 * s)
        p.footL = foot(0.09, 0.022 * max(0, -s), 0.05, yaw: 14, pitch: 16 * max(0, -s))
        p.footR = foot(-0.09, 0.022 * max(0, s), -0.03, yaw: -14, pitch: 16 * max(0, s))
        func arm(_ v: Float) -> ArmTarget {
            ArmTarget(0.84 - 0.06 * abs(sin(v)), 0.10 + 0.34 * sin(v), 0.24, elbow: V3(0.2, -0.55 + 0.75 * sin(v + 0.9), -0.45), wrist: .turn(roll: -34 * cos(v - 0.5)))
        }
        p.armL = arm(w)
        p.armR = arm(w + .pi)
        // The wrists turn over at the ends of the wave, mirrored like everything else about the arms.
        p.armR.wrist = .turn(roll: 34 * cos(w + .pi - 0.5))
        return p
    }

    /// The hip marks the drum's strokes: dum tek, tek dum, tek.
    private static func hipAccents(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let bar = b - 4 * (b / 4).rounded(.down)
        func stroke(_ at: Float) -> Float {
            var d = bar - at
            d -= 4 * (d / 4).rounded()
            return abs(d) < 0.27 ? 0.5 + 0.5 * cos(.pi * d / 0.27) : 0
        }
        let deep = stroke(0) + stroke(2), bright = stroke(0.5) + stroke(1.5) + stroke(3)
        // Eight beats to one side, eight to the other.
        let side = tanh(6 * sin(.pi * b / 8)), free = abs(side)
        p.hipsPosition = V3(-0.040 * side, 0.785 - 0.020 * deep, 0)
        p.hips = .turn(yaw: -10 * side, roll: side * (9 * bright - 5 * deep) * e)
        p.spine = .turn(yaw: 5 * side, roll: -side * (8 * bright - 4 * deep) * e)
        p.chest = .turn(pitch: -5, yaw: 4 * side)
        p.head = .turn(pitch: -3, yaw: 9 * side, roll: 3 * side)
        let near = max(0, side), far = max(0, -side)
        p.footL = foot(0.10, 0.028 * near + 0.022 * bright * near, 0.02 + 0.09 * near, yaw: 14, pitch: 24 * near)
        p.footR = foot(-0.10, 0.028 * far + 0.022 * bright * far, 0.02 + 0.09 * far, yaw: -14, pitch: 24 * far)
        let sway = 0.05 * sin(.pi * b / 2)
        let high = ArmTarget(0.24, 0.80 + sway, 0.16, elbow: V3(1, 0, -0.2)), wide = ArmTarget(0.82, 0.08 - sway, 0.26, elbow: V3(0.3, -0.6, -0.5))
        p.armL = wide.mixed(high, 0.5 + 0.5 * side)
        p.armR = high.mixed(wide, 0.5 + 0.5 * side)
        p.hipsPosition.y -= 0.01 * (1 - free)
        return p
    }

    /// The Levantine line dance: cross, step, cross, step, kick, stomp, with a bounce all the way through.
    private static func dabke(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let t = b - 8 * (b / 8).rounded(.down)
        /// Goes up before beat `at`, and is down again right on it.
        func swing(_ at: Float, _ length: Float = 0.8) -> Float {
            let d = (t - at + length) / length
            return d > 0 && d < 1 ? sin(.pi * d) : 0
        }
        func there(_ from: Float, _ to: Float) -> Float { smooth((t - from + 0.7) / 0.6) - smooth((t - to + 0.7) / 0.6) }
        let cross = there(1, 2) + there(3, 4), kick = swing(5.25, 1.0) + swing(7.25, 1.0), stomp = max(0, 1 - abs(t - 5.35) * 3) + max(0, 1 - abs(t - 7.35) * 3)
        let bounce = hit(b)
        p.hipsPosition = V3(-0.035 * cross + 0.02 * kick, 0.800 - 0.030 * bounce * e - 0.03 * stomp, 0.01)
        p.hips = .turn(yaw: -14 * cross)
        p.spine = .turn(pitch: 3 + 5 * stomp - 5 * kick, yaw: 10 * cross)
        p.chest = .turn(pitch: -4, yaw: 5 * cross)
        p.head = .turn(pitch: -4 + 5 * stomp, yaw: 7 * sin(.pi * b / 4))
        // Left foot crosses over in front, then kicks and stomps; the right one steps along.
        p.footL = foot(0.10 - 0.17 * cross, 0.05 * (swing(1) + swing(2) + swing(3) + swing(4)) + 0.20 * kick, 0.02 + 0.13 * cross + 0.30 * kick, yaw: 10, pitch: -14 * kick)
        p.footR = foot(-0.10, 0.035 * (swing(1.5) + swing(2.5) + swing(3.5) + swing(4.5)), 0, yaw: -10)
        let lift = 0.05 * bounce
        // Hands joined with the neighbours, or as if they were.
        p.armL = ArmTarget(0.74, -0.18 + lift, 0.20, elbow: V3(0.3, -1, -0.2))
        p.armR = p.armL
        return p
    }

    // MARK: Persian

    /// Hands drawing circles at the height of the face, wrists last, with soft shoulders and small steps.
    private static func persianArms(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let w = .pi * b / 2, s = sin(w), third = sin(2 * .pi * b * 3)
        p.hipsPosition = V3(0.045 * s * e, 0.795 - 0.012 * hit(b), 0)
        p.hips = .turn(yaw: 7 * cos(w), roll: 4 * s)
        p.spine = .turn(pitch: -1, roll: -4 * s)
        p.chest = .turn(pitch: -5, yaw: -8 * cos(w), roll: -3 * s + 0.8 * third * e)
        p.head = .turn(pitch: -2, yaw: 10 * cos(w), roll: 9 * sin(w + 0.5))
        p.footL = foot(0.08, 0.028 * max(0, -s), 0.02, yaw: 14, pitch: 18 * max(0, -s))
        p.footR = foot(-0.08, 0.028 * max(0, s), 0.02, yaw: -14, pitch: 18 * max(0, s))
        func circle(_ v: Float, _ mirror: Float) -> ArmTarget {
            ArmTarget(0.34 + 0.20 * cos(v), 0.40 + 0.24 * sin(v), 0.52, elbow: V3(0.9, -0.6, 0), wrist: .turn(pitch: 32 * sin(v - 0.9), roll: mirror * 40 * cos(v - 0.9)))
        }
        p.armL = circle(w * 1.0, 1)
        p.armR = circle(w * 1.0 + .pi, -1)
        return p
    }

    /// The swagger of baba karam: knees low, one hand behind the head, shoulders answering the drum in threes.
    private static func babaKaram(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 1.0), side = tanh(5 * sin(.pi * b / 4)), u = frac(b) * 3
        // The two in-between strokes of the six-eight.
        let flick = (u > 0.6 && u < 1.4 ? sin(.pi * (u - 0.6) / 0.8) : 0) - (u > 1.6 && u < 2.4 ? sin(.pi * (u - 1.6) / 0.8) : 0)
        p.hipsPosition = V3(0.060 * s * e, 0.760 - 0.022 * hit(b), 0)
        p.hips = .turn(pitch: 4, yaw: 8 * side, roll: 6 * s)
        p.spine = .turn(pitch: -8, roll: -5 * s)
        p.chest = .turn(pitch: -4, yaw: 7 * side, roll: 6 * flick * e)
        p.head = .turn(pitch: -2, yaw: -14 * side, roll: 7 * s)
        p.footL = foot(0.13, 0.030 * max(0, -s), 0.05 * side, yaw: 22, pitch: 18 * max(0, -s))
        p.footR = foot(-0.13, 0.030 * max(0, s), -0.05 * side, yaw: -22, pitch: 18 * max(0, s))
        let behind = ArmTarget(0.20, 0.52, -0.02, elbow: V3(1, 0.2, 0.1)), out = ArmTarget(0.72, 0.16 + 0.05 * flick, 0.34, elbow: V3(0.4, -0.8, -0.3), wrist: .turn(pitch: -26 * flick))
        p.armL = behind.mixed(out, 0.5 + 0.5 * side)
        p.armR = out.mixed(behind, 0.5 + 0.5 * side)
        return p
    }

    /// From the southern coast: shoulders shaking as fast as the drum, leaning in and out, always on the move.
    private static func bandari(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b), lean = sin(.pi * b / 4), shake = sin(2 * .pi * b * 3)
        p.hipsPosition = V3(0.060 * s, 0.775 - 0.024 * hit(b), -0.04 * lean)
        p.hips = .turn(pitch: 7 * lean, roll: 5 * s)
        p.spine = .turn(pitch: 11 * lean, roll: -4 * s)
        p.chest = .turn(pitch: 3 * lean, yaw: 8 * shake * e, roll: 2.5 * shake)
        p.head = .turn(pitch: -12 * lean, yaw: -6 * shake * e, roll: 7 * s)
        p.footL = foot(0.12 + 0.03 * min(0, s), 0.040 * max(0, -s), 0.03 * lean, yaw: 14, pitch: 18 * max(0, -s))
        p.footR = foot(-0.12 + 0.03 * max(0, s), 0.040 * max(0, s), 0.03 * lean, yaw: -14, pitch: 18 * max(0, s))
        p.armL = ArmTarget(0.48, 0.10 + 0.05 * shake + 0.16 * lean, 0.48, elbow: V3(0.9, -0.6, -0.2), wrist: .turn(roll: 24 * shake))
        p.armR = ArmTarget(0.48, 0.10 - 0.05 * shake + 0.16 * lean, 0.48, elbow: V3(0.9, -0.6, -0.2), wrist: .turn(roll: 24 * shake))
        return p
    }

    // MARK: Street

    /// Step to the side, touch, and snap the fingers on the beat.
    private static func snapStep(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = swing(b, snap: 1.4), late = swing(b - 0.08, snap: 1.2), moving = 1 - s * s, snap = pow(hit(b), 4)
        p.hipsPosition = V3(0.110 * s * e, 0.798 - 0.038 * hit(b), 0)
        p.hips = .turn(yaw: 10 * s, roll: 7 * s * e)
        p.spine = .turn(pitch: 4, roll: -7 * s)
        p.chest = .turn(yaw: 15 * late, roll: -5 * late)
        p.head = .turn(pitch: 7 * hit(b) - 4, yaw: 9 * late, roll: 6 * late)
        // The free foot closes in and only touches with its toes.
        p.footL = foot(0.125 + 0.055 * s, 0.030 * max(0, -s) + 0.030 * moving, 0, yaw: 14, pitch: 22 * max(0, -s))
        p.footR = foot(-0.125 + 0.055 * s, 0.030 * max(0, s) + 0.030 * moving, 0, yaw: -14, pitch: 22 * max(0, s))
        // The hand on the side they step to snaps up high, the other one low.
        let low = ArmTarget(0.22, -0.46 + 0.08 * snap, 0.48, elbow: V3(0.7, -0.8, -0.3), wrist: .turn(pitch: -20 * snap))
        let high = ArmTarget(0.62, 0.34 + 0.10 * snap, 0.36, elbow: V3(0.6, -0.9, -0.2), wrist: .turn(pitch: -30 * snap))
        p.armL = low.mixed(high, 0.5 + 0.5 * late)
        p.armR = low.mixed(high, 0.5 - 0.5 * late)
        return p
    }

    /// Glides on the spot, turned side-on so the feet can be seen.
    private static func moonwalk(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let z = cos(.pi * b), going = sin(.pi * b)
        /// 1 while that foot is the one up on its toes.
        func toes(_ g: Float) -> Float { smooth(0.5 + 1.3 * g) }
        let l = toes(-going), r = toes(going)
        p.hipsPosition = V3(0, 0.780 - 0.008 * hit(b), 0)
        p.hips = .turn(pitch: 6, yaw: 5 * z)
        p.spine = .turn(pitch: 7)
        p.chest = .turn(pitch: 3, yaw: -9 * z)
        p.neck = .turn(pitch: 5 * hit(b))
        p.head = .turn(pitch: -8 + 6 * hit(b), yaw: -26)
        p.footL = foot(0.075, 0.075 * l, 0.17 * z * e, yaw: 4, pitch: 38 * l)
        p.footR = foot(-0.075, 0.075 * r, -0.17 * z * e, yaw: -4, pitch: 38 * r)
        p.armL = ArmTarget(0.16, -0.72, 0.18 - 0.40 * z, elbow: V3(0.5, -0.4, -0.8))
        p.armR = ArmTarget(0.16, -0.72, 0.18 + 0.40 * z, elbow: V3(0.5, -0.4, -0.8))
        p.spin = 58
        return p
    }

    /// The T-step: one foot swivels heel and toe while the other kicks out and taps.
    private static func shuffle(_ b: Float, _ e: Float) -> Pose {
        var p = Pose()
        let s = cos(.pi * b), up = 0.5 - 0.5 * s        // knee up on odd beats
        p.hipsPosition = V3(0.045 - 0.02 * up, 0.785 + 0.022 * sin(.pi * frac(b)) * e, 0)
        p.hips = .turn(pitch: 3, yaw: 9 * s, roll: 4 * up)
        p.spine = .turn(pitch: 6, roll: -5 * up)
        p.chest = .turn(yaw: -15 * s)
        p.head = .turn(pitch: 5 * hit(b) - 4, yaw: 6 * s)
        p.footL = foot(0.06, 0.012, 0, yaw: 8 + 26 * s, pitch: 7)
        p.footR = foot(-0.24 + 0.13 * up, 0.012 + 0.19 * up * e, 0.03 + 0.05 * up, yaw: -30 + 34 * up, pitch: 22 * up)
        let elbow = V3(0.6, -0.6, -0.7)
        p.armL = ArmTarget(0.20, -0.38 + 0.14 * s, 0.42 - 0.24 * s, elbow: elbow)
        p.armR = ArmTarget(0.20, -0.38 - 0.14 * s, 0.42 + 0.24 * s, elbow: elbow)
        // Lead with the other foot every eight beats, easing across during the last one.
        let change = smooth(b - 8 * (b / 8).rounded(.down) - 7)
        return Int(b / 8) % 2 == 0 ? p.mixed(p.mirrored, change) : p.mirrored.mixed(p, change)
    }

    private static let voguePoses: [Pose] = {
        func make(x: Float, roll: Float, yaw: Float, head: (Float, Float), _ l: ArmTarget, _ r: ArmTarget) -> Pose {
            var p = Pose()
            p.hipsPosition = V3(x, 0.785, 0)
            p.hips = .turn(yaw: -yaw * 0.4, roll: roll)
            p.spine = .turn(roll: -roll * 0.8)
            p.chest = .turn(pitch: -4, yaw: yaw, roll: -roll * 0.5)
            p.head = .turn(pitch: -4, yaw: head.0, roll: head.1)
            p.footL = foot(0.14, x < 0 ? 0.028 : 0, x < 0 ? 0.08 : 0, yaw: 18, pitch: x < 0 ? 16 : 0)
            p.footR = foot(-0.14, x > 0 ? 0.028 : 0, x > 0 ? 0.08 : 0, yaw: -18, pitch: x > 0 ? 16 : 0)
            p.armL = l
            p.armR = r
            return p
        }
        let out = V3(1, 0.1, -0.2), down = V3(0.5, -0.9, -0.2)
        let up = ArmTarget(0.12, 0.94, 0.10, elbow: out), crown = ArmTarget(0.20, 0.74, 0.02, elbow: out)
        let frame = ArmTarget(0.62, 0.46, 0.20, elbow: down), side = ArmTarget(0.90, 0.12, 0.14, elbow: down)
        let across = ArmTarget(-0.14, -0.20, 0.50, elbow: out), hip = ArmTarget.onHip
        return [
            make(x: 0.07, roll: 8, yaw: -14, head: (16, 6), up, hip),
            make(x: 0.07, roll: 6, yaw: -20, head: (22, 4), crown, side),
            make(x: -0.07, roll: -8, yaw: 14, head: (-16, -6), hip, up),
            make(x: -0.07, roll: -6, yaw: 20, head: (-22, -4), side, crown),
            make(x: 0.05, roll: 5, yaw: 0, head: (0, 8), crown, frame),
            make(x: -0.05, roll: -5, yaw: 0, head: (0, -8), frame, crown),
            make(x: 0.07, roll: 8, yaw: 18, head: (-14, 5), side, across),
            make(x: -0.07, roll: -8, yaw: -18, head: (14, -5), across, side),
        ]
    }()

    private static func vogue(_ b: Float, _ e: Float) -> Pose {
        let i = Int(b.rounded(.down)), u = frac(b), poses = voguePoses
        // Arrive just after the beat, then keep growing into the pose instead of freezing.
        var p = poses[(i + poses.count - 1) % poses.count].mixed(poses[i % poses.count], smooth(u / 0.62))
        p.hipsPosition.y -= 0.022 * hit(b) * e
        return p
    }
}
