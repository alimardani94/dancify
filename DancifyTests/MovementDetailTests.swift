import SceneKit
import Testing
import simd
@testable import Dancify

@MainActor
@Suite struct MovementDetailTests {
    @Test func fistsReleaseForTheFallAndHandsOpenOnTheFloor() throws {
        let rig = try ModelRig(scene: MixamoFixture.scene())
        let knuckle = try #require(rig.root.childNode(withName: "mixamorig_LeftHandIndex1", recursively: true))
        let tip = try #require(rig.root.childNode(withName: "mixamorig_LeftHandIndex3", recursively: true))
        let fight = Pastime.fight(side: 0, wins: true)
        func apply(_ p: Pose) -> Quat {
            rig.apply(p, expression: .neutral, squash: 0, dt: 1 / 60)
            return knuckle.simdOrientation
        }
        let open = apply(.standing), closed = apply(fight.frame(1.2).pose)
        #expect((open.inverse * closed).angle > 0.85)
        #expect(abs(dot(open.vector, apply(fight.frame(6.7).pose).vector)) > 0.999)
        let pose = Move.handFreeze.pose(beat: 4, energy: 1)
        _ = apply(pose)
        let first = rig.root.simdConvertPosition(.zero, from: knuckle)
        let last = rig.root.simdConvertPosition(.zero, from: tip)
        #expect(abs(first.y - last.y) < 0.005)
        #expect(abs(dot(closed.vector, apply(fight.frame(1.2).pose).vector)) > 0.999)
        let mix = Pose.standing.mixed(fight.frame(1.2).pose, 0.5)
        #expect(abs(mix.armL.fist - 0.5) < 0.001)
    }

    @Test func airborneFeetDoNotPullTheDancerOffTheirHands() {
        var motion = NaturalMotion(seed: 5)
        for move in [Move.handFreeze, .poleTricks, .poleDance] {
            for beat in [3.5, 12, 18.4, 22.6] {
                let p = move.pose(beat: beat, energy: 1)
                let moved = motion.apply(p, feel: MusicFeel(kick: 1, hat: 1), isSnappy: false, 1 / 60)
                #expect(distance(p.hipsPosition, moved.hipsPosition) < 0.0001)
                if p.palms > 0.99 { #expect(distance(p.armL.hand, moved.armL.hand) < 0.0001) }
            }
        }
    }

    @Test func characterCreatorSkeleton() throws {
        let scene = MixamoFixture.scene(prefix: "")
        let cc = ["Hips": "Hip", "Neck": "NeckTwist01", "LeftArm": "L_Upperarm", "LeftForeArm": "L_Forearm",
                  "LeftHand": "L_Hand", "LeftUpLeg": "L_Thigh", "LeftLeg": "L_Calf", "LeftFoot": "L_Foot"]
        scene.rootNode.enumerateChildNodes { node, _ in
            guard let name = node.name else { return }
            let key = name.replacingOccurrences(of: "Right", with: "Left")
            if let alias = cc[key] { node.name = "CC_Base_" + (name.hasPrefix("Right") ? alias.replacingOccurrences(of: "L_", with: "R_") : alias) }
        }
        let rig = try ModelRig(scene: scene)
        #expect(try ModelRig.bones(in: rig.root).count == Joint.allCases.count)
    }

    @Test(arguments: [30, 60, 120])
    func hemFollowsAndSettles(fps: Int) {
        let body = Skeleton(p: Proportions())
        var ring = HemRing(drop: 0.29), peak: Float = 0
        let dt = 1 / Float(fps)
        func rim(_ s: SolvedPose) -> [V3] {
            (0..<HemRing.count).map { i in
                let a = Float(i) * 2 * .pi / Float(HemRing.count)
                return s[.hips] + s.rotation[Joint.hips.rawValue].act(V3(0.22 * sin(a), -0.29, 0.22 * cos(a)))
            }
        }
        func apply(_ p: Pose) -> Float {
            let solved = body.solve(p)
            let offsets = ring.step(solved, travel: .zero, dt: dt, samples: rim(solved))
            return offsets.map { length($0) }.max()!
        }
        for i in 0..<(2 * fps) {
            var p = Pose.standing
            p.spin = Float(i) * 250 * dt
            peak = max(peak, apply(p))
        }
        #expect(peak > 0.012 && peak < 0.06)
        for _ in 0..<(2 * fps) { _ = apply(.standing) }
        #expect(apply(.standing) < 0.001)
        let inverted = body.solve(Move.poleTricks.pose(beat: 18.4, energy: 1))
        let reset = ring.step(inverted, travel: .zero, dt: 0, samples: rim(inverted))
        #expect(reset.allSatisfy { length($0) > 0.003 && length($0) < 0.06 })
        let rest = body.solve(.standing)
        #expect(ring.step(rest, travel: V3(1, 0, 0), dt: dt, samples: rim(rest)).allSatisfy { $0 == .zero })
    }

    @Test(arguments: [30, 60, 120])
    func turningClothTrailsThenSettles(fps: Int) {
        let down = V3(0, -1, 0), out = V3(0, 0, 1)
        var spin = ClothGravity.Spin()
        let dt = 1 / Float(fps)
        for sign: Float in [-1, 1] {
            for i in 0...fps {
                let yaw = remainder(360 * sign * Float(i) * dt, 360)
                spin.step(.turn(yaw: yaw), dt: dt)
            }
            let sweep = spin.sweep(down: down, outward: out)
            #expect(sweep.x * sign < -0.1 && sweep.z > 0.1)
            for _ in 0..<fps { spin.step(.identity, dt: dt) }
            #expect(abs(spin.speed) < 0.001)
        }
        spin.step(.turn(yaw: 180), dt: 0)
        #expect(spin.speed == 0)
    }

    @Test func skirtClearsTheKneeThenHangsVertically() throws {
        var pose = Pose.standing
        pose.hipsPosition.y -= 0.13
        pose.hipsPosition.z -= 0.055
        let solved = Skeleton(p: Proportions()).solve(pose)
        let down = V3(0, -1, 0)
        for side: Float in [-1, 1] {
            let out = V3(0, 0, side)
            let seam = solved[.hips] + down * 0.05 + out * 0.11
            let support = ClothGravity.Support(seam: seam, down: down, outward: out, pose: solved)
            let rows = ClothGravity.drape(from: seam, down: down, outward: out, release: 0,
                                          length: 0.05, count: 12, support: support)
            if side < 0 {
                #expect(abs(rows[6].position.z - seam.z) < 0.001)
            } else {
                #expect(rows[9].position.z > solved[.shinL].z)
            }
            #expect(rows[10].turn.act(down).y < -0.99)
        }
    }

    @Test func openSkirtPanelsClearTheFloor() throws {
        let down = V3(1, 0, 0), lower = V3(0, -1, 0)
        let amount = ClothGravity.release(down, outward: lower)
        #expect(amount > 0.4)
        #expect(ClothGravity.release(down, outward: -lower) == 0)
        let start = V3(0, 0.43, 0)
        let rows = ClothGravity.drape(from: start, down: down, outward: lower, release: amount, length: 0.07, count: 12)
        var point = start
        for row in rows {
            #expect(distance(point, row.position) < 0.0001)
            point += row.turn.act(down) * 0.07
            #expect(point.y >= 0.031)
        }
        #expect(point.y < 0.04 && point.x > 0.35)
    }

    @Test(arguments: [30, 60, 120])
    func skirtFoldsAndReturnsAfterInversion(fps: Int) {
        var hinge = ClothGravity.Fold()
        let up = V3(0, 1, 0), out = V3(0, 0, 1)
        func step(_ axis: V3, dt: Float) -> Float {
            hinge.step(down: axis, outward: out, travel: .zero, dt: dt)
        }
        #expect(step(-up, dt: 0) == 0)
        let first = step(up, dt: 1 / Float(fps))
        #expect(first > 0 && first < 0.2)
        for _ in 0..<fps { _ = step(up, dt: 1 / Float(fps)) }
        let folded = step(up, dt: 1 / Float(fps))
        #expect(ClothGravity.bend(folded, down: up, outward: out, clearance: 0.3).act(up).y < -0.9)
        for _ in 0..<fps { _ = step(-up, dt: 1 / Float(fps)) }
        #expect(step(-up, dt: 1 / Float(fps)) < 0.001)
        #expect(step(up, dt: 0) == 1)
    }

    @Test func shortArmsCanSupportAFreeze() {
        for arm in [Float(0.8), 1, 1.1] {
            let body = Skeleton(p: Proportions(leg: 1.1, arm: arm))
            let height = 0.045 * body.hipHeight / Skeleton.referenceHipHeight
            for i in 0..<160 {
                let s = body.solve(Move.handFreeze.pose(beat: Double(i) / 20, energy: 1))
                for (shoulder, elbow, wrist) in [(Joint.armL, Joint.foreL, Joint.handL), (.armR, .foreR, .handR)] {
                    #expect(abs(s[wrist].y - height) < 0.001)
                    #expect(abs(distance(s[shoulder], s[elbow]) - body.upperArm) < 0.001)
                    #expect(abs(distance(s[elbow], s[wrist]) - body.foreArm) < 0.001)
                }
            }
        }
    }

    @Test func allRoutinesAndBothFightRolesStayStable() async throws {
        guard case let .model(model)? = CharacterSpec.realistic.first(where: { $0.id == "cast-elara" })?.look else {
            Issue.record("Missing red dress fixture")
            return
        }
        let rig = try ModelRig(scene: try await ModelLibrary.scene(model.url))
        let panels = rig.root.childNodes { n, _ in n.name?.hasPrefix("hem-") == true }
        let joints = try ModelRig.bones(in: rig.root)
        func check(_ p: Pose, start: Bool) -> Bool {
            rig.apply(p, expression: .neutral, squash: 0, dt: start ? 0 : 1 / 30)
            for j in [Joint.head, .handL, .handR, .footL, .footR] {
                guard distance(rig.root.simdConvertPosition(.zero, from: joints[j]!), rig.solved[j]) < 0.055 else { return false }
            }
            return panels.allSatisfy { panel in
                // A rotating panel translates about its waist pivot. Only the
                // residual flutter has the nine-centimetre limit.
                let shift = length(rig.root.simdConvertVector(panel.simdPosition, from: panel.parent))
                let angle = panel.simdOrientation.angle
                return angle.isFinite && shift < (angle < 0.001 ? 0.09 : 1.8)
            }
        }
        for move in Move.allCases {
            for i in 0..<Int(max(8, move.routine) * 15) {
                let beat = Double(i) / 15
                guard check(move.pose(beat: beat, energy: 1), start: i == 0) else {
                    Issue.record("Unstable body or dress during \(move) at beat \(beat)")
                    break
                }
            }
        }
        for part in [Pastime.fight(side: 0, wins: true), .fight(side: 1, wins: false), .pushUps] {
            for i in 0..<Int(part.length * 30) {
                guard check(part.frame(Float(i) / 30).pose, start: i == 0) else {
                    Issue.record("Unstable body or dress during \(part) at frame \(i)")
                    break
                }
            }
        }
    }

    @Test func dressMovesSeparatelyFromTheLegs() async throws {
        guard case let .model(model)? = CharacterSpec.realistic.first(where: { $0.id == "cast-elara" })?.look else {
            Issue.record("Missing red dress fixture")
            return
        }
        let rig = try ModelRig(scene: try await ModelLibrary.scene(model.url))
        let panels = rig.root.childNodes { n, _ in n.name?.hasPrefix("hem-") == true }
        #expect(!panels.isEmpty)
        var peak: Float = 0
        for i in 0..<120 {
            rig.apply(Move.salsaTurn.pose(beat: Double(i) / 15, energy: 1), expression: .happy, squash: 0, dt: 1 / 30)
            for n in panels { peak = max(peak, length(rig.root.simdConvertVector(n.simdPosition, from: n.parent))) }
        }
        #expect(peak > 0.003 && peak < 0.09)
        let plain = try ModelRig(scene: MixamoFixture.scene())
        let unskirted = plain.root.childNodes { n, _ in n.name?.hasPrefix("hem-") == true }
        #expect(unskirted.isEmpty)
    }

    @Test func hemContactDampsTheNormalAndPreservesSliding() {
        let s = Skeleton(p: Proportions()).solve(.standing)
        let axis = normalize(s[.shinL] - s[.legL])
        let out = normalize(cross(axis, V3(1, 0, 0)))
        let middle = (s[.legL] + s[.shinL]) * 0.5
        var speed = axis - out
        let clear = HemRing.contact(middle + out * 0.03, velocity: &speed, pose: s, radius: 0.09)
        #expect(distance(clear, middle) > 0.07)
        #expect(distance(speed, axis) < 0.001)
        speed = V3(0, -1, 0)
        let floor = HemRing.contact(V3(0.6, -0.04, 0), velocity: &speed, pose: s, radius: 0.09)
        #expect(floor.y >= 0.008 && speed.y == 0)
    }

    @Test func simpleHandsCurlAndTheShadowFollowsSupport() async throws {
        guard case let .model(model)? = CharacterSpec.realistic.first(where: { $0.id == "cast-elara" })?.look else {
            Issue.record("Missing red dress fixture")
            return
        }
        let rig = try ModelRig(scene: try await ModelLibrary.scene(model.url))
        let added = rig.root.childNodes { n, _ in n.name?.hasPrefix("grip-") == true }
        #expect(added.count == 6)
        let stage = StageScene(rig: rig)
        let foot = try #require(stage.scene.rootNode.childNode(withName: "contact-footL", recursively: true))
        let palm = try #require(stage.scene.rootNode.childNode(withName: "contact-handL", recursively: true))
        func show(_ p: Pose) {
            stage.update(p, expression: .neutral, squash: 0, height: 0, dt: 1/60)
        }
        show(.standing)
        #expect(!foot.isHidden && palm.isHidden)
        #expect(added.allSatisfy { $0.simdOrientation.angle < 0.001 })
        show(Pastime.fight(side: 0, wins: true).frame(1.2).pose)
        #expect(added.allSatisfy { $0.simdOrientation.angle > 0.75 })
        show(Move.handFreeze.pose(beat: 4, energy: 1))
        #expect(foot.isHidden && !palm.isHidden)
        #expect(distance(rig.solved[.handL], palm.simdPosition) < 0.12)
        #expect(added.allSatisfy { $0.simdOrientation.angle < 0.001 })
        stage.hidesFloor = true
        #expect(palm.parent?.isHidden == true)
        let full = try ModelRig(scene: MixamoFixture.scene())
        let extras = full.root.childNodes { n, _ in n.name?.hasPrefix("grip-") == true }
        #expect(extras.isEmpty)
    }

    @Test func chestFollowsATurnWithoutSnappingAt360() {
        var motion = NaturalMotion(seed: 10), control = NaturalMotion(seed: 10)
        var peak: Float = 0
        for i in 0..<180 {
            var p = Pose.standing
            p.spin = (Float(min(90, i)) * 3 + 270).truncatingRemainder(dividingBy: 360)
            let actual = motion.apply(p, feel: MusicFeel(), isSnappy: false, 1/60)
            let still = control.apply(.standing, feel: MusicFeel(), isSnappy: false, 1/60)
            let difference = (still.spine.inverse * actual.spine).angle
            #expect(difference < 0.05)
            if i > 130 { #expect(difference < 0.001) }
            peak = max(peak, difference)
        }
        #expect(peak > 0.01)
        motion.reset()
        let still = motion.apply(.standing, feel: MusicFeel(), isSnappy: false, 1/60)
        #expect(still.spine.angle < 0.001)
    }
}
