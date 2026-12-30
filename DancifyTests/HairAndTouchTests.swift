import Foundation
import SceneKit
import Testing
import simd
@testable import Dancify

@MainActor
@Suite struct HairAndTouchTests {
    private static let spine = [V3(0, 0.9, 0), V3(0, 1.05, 0), V3(0, 1.25, 0), V3(0, 1.45, 0)]
    private func strands(length: Float = 0.7) -> HairStrands {
        // A sheet of hair down the back, shaped like a half pipe.
        let points = (0..<4000).map { i -> V3 in
            let a = (Float(i % 80) / 79 - 0.5) * 3, y = 1.75 - length * Float(i / 80) / 49
            return V3(sin(a) * 0.12, y, -cos(a) * 0.12)
        }
        return HairStrands(around: V3(0, 1.55, 0), top: 1.6, points: points)!
    }

    @Test func weightsAddUpAndBlendSmoothly() {
        let s = strands()
        var last: [Float]?
        for i in 0...400 {
            let p = V3(0.05, 1.75 - 0.7 * Float(i) / 400, -0.11)
            var w = [Float](repeating: 0, count: s.boneCount)
            for (b, v) in s.influences(at: p) { w[b] += v }
            #expect(w.reduce(0, +) < 1.001 && s.influences(at: p).count <= 4)
            if p.y > 1.6 { #expect(w.allSatisfy { $0 == 0 }) }
            if p.y < 1.45 { #expect(w.reduce(0, +) > 0.99) }
            if let last { #expect(zip(w, last).allSatisfy { abs($0 - $1) < 0.05 }) }
            last = w
        }
    }

    /// Whatever the head does, hair keeps its length, stays out of the body and comes to rest.
    @Test(arguments: [30.0, 60.0])
    func hairBehaves(fps: Double) {
        let s = strands()
        var hair = HairMotion(rest: s.chains, spine: Self.spine, skull: V3(0, 1.67, 0), together: s.chains.count)
        let still = [simd_float4x4](repeating: matrix_identity_float4x4, count: s.chains.count), dt = Float(1 / fps)
        var random = SystemRandomNumberGenerator(), swung: Float = 0
        func check(_ placed: [[HairMotion.Placement]]) {
            for (c, chain) in placed.enumerated() {
                for i in 1..<chain.count {
                    let gap = distance(chain[i].position, chain[i - 1].position), want = distance(s.chains[c][i], s.chains[c][i - 1])
                    #expect(gap.isFinite && abs(gap - want) < want * 0.25)
                    swung = max(swung, distance(chain[i].position, s.chains[c][i]))
                }
            }
        }
        for f in 0..<Int(6 * fps) {
            let t = Float(f) * dt
            // Nods, shakes, and is carried about violently.
            let turn = Quat.turn(pitch: 50 * sin(t * 9), yaw: 70 * sin(t * 6)), neck = V3(0, 1.5, 0)
            var m = simd_float4x4(turn)
            m.columns.3 = SIMD4(neck - turn.act(neck), 1)
            check(hair.update(anchors: still.map { _ in m }, spine: Self.spine, skull: neck + turn.act(V3(0, 0.17, 0)),
                              travel: f % 40 < 6 ? V3(.random(in: -0.2...0.2, using: &random), .random(in: -0.2...0.2, using: &random), 0) : .zero, dt: dt))
        }
        #expect(swung > 0.05)
        var placed: [[HairMotion.Placement]] = []
        for _ in 0..<Int(3 * fps) { placed = hair.update(anchors: still, spine: Self.spine, skull: V3(0, 1.67, 0), travel: .zero, dt: dt) }
        for (c, chain) in placed.enumerated() { for (i, p) in chain.enumerated() { #expect(distance(p.position, s.chains[c][i]) < 0.01, "didn't settle") } }
    }

    @Test func spinningHairLagsAndRecoversAcrossFrameRates() throws {
        let s = strands(length: 0.46), skull = V3(0, 1.67, 0)
        var hair = HairMotion(rest: s.chains, spine: Self.spine, skull: skull, together: s.chains.count)
        var peak: Float = 0, last: Float = 0
        var yaw: Float = 0
        for frame in 0..<300 {
            let dt: Float = frame.isMultiple(of: 2) ? 1 / 30 : 1 / 120
            if frame < 120 { yaw += dt * 360 }
            let q = Quat.turn(yaw: yaw)
            let placed = hair.update(anchors: s.chains.map { _ in simd_float4x4(q) },
                                     spine: Self.spine, skull: skull, chest: q, travel: .zero, dt: dt)
            last = 0
            for (path, chain) in zip(placed, s.chains) {
                let tip = try #require(path.last)
                let error = distance(tip.position, q.act(chain[path.count - 1]))
                #expect(error.isFinite && error < 0.65)
                last = max(last, error)
            }
            peak = max(peak, last)
        }
        #expect(peak > 0.025)
        #expect(last < 0.01)
    }

    /// Held by the feet, long hair hangs towards the floor, past the crown and never through the skull.
    @Test(arguments: [180.0, -180, 150], [Float(0.7), 0.29])
    func hairHangsDownWhenUpsideDown(degrees: Double, length: Float) {
        let s = strands(length: length), dt: Float = 1 / 60, neck = V3(0, 1.5, 0), rest = V3(0, 1.67, 0)
        var hair = HairMotion(rest: s.chains, spine: Self.spine, skull: rest, together: s.chains.count), placed: [[HairMotion.Placement]] = []
        for f in 0..<300 {
            let turn = Quat.turn(pitch: Float(degrees) * min(1, Float(f) / 60))
            var m = simd_float4x4(turn)
            m.columns.3 = SIMD4(neck - turn.act(neck), 1)
            let skull = neck + turn.act(rest - neck)
            placed = hair.update(anchors: s.chains.map { _ in m }, spine: Self.spine.map { neck + turn.act($0 - neck) }, skull: skull, travel: .zero, dt: dt)
            for chain in placed { for p in chain.dropFirst() { #expect(distance(p.position, skull) > 0.085, "in the skull at frame \(f)") } }
        }
        for (chain, points) in zip(placed, s.chains) {
            let whole = zip(points, points.dropFirst()).map { distance($0, $1) }.reduce(0, +)
            #expect(chain.last!.position.y < chain.first!.position.y - 0.3 * whole, "\(chain.first!.position.y) to \(chain.last!.position.y)")
        }
    }

    @Test(arguments: [30, 60, 120])
    func trainHangsFromTheWaistAndSettles(fps: Int) {
        let waist = Self.spine[0], head = V3(0, 1.66, 0)
        let seam = waist + V3(0, 0, -0.16)
        let chain = (0...5).map { seam - V3(0, Float($0) * 0.11, 0) }
        var cloth = HairMotion(rest: [chain], spine: Self.spine, skull: head, together: 0, isHair: [false])
        func step(_ degrees: Float, dt: Float) -> V3 {
            let turn = Quat.turn(roll: degrees)
            func at(_ p: V3) -> V3 { waist + turn.act(p - waist) }
            var anchor = simd_float4x4(turn)
            anchor.columns.3 = SIMD4(at(.zero), 1)
            let links = cloth.update(anchors: [anchor], spine: Self.spine.map(at), skull: at(head),
                                     chest: turn, travel: .zero, dt: dt)[0]
            #expect(distance(links[0].position, at(seam)) < 0.001)
            let tip = links.last!
            return tip.position + tip.turn.act(V3(0, -0.11, 0))
        }
        #expect(step(180, dt: 0).y < waist.y - 0.40)
        for direction in [Float(1), -1] {
            _ = step(0, dt: 0)
            var tip = V3.zero
            for i in 0..<(fps * 2) {
                tip = step(direction * min(180, Float(i) * 180 / Float(fps)), dt: 1 / Float(fps))
                #expect(tip.y.isFinite && distance(tip, seam) < 0.56)
            }
            #expect(tip.y < waist.y - 0.4 && tip.z < seam.z)
            for _ in 0..<(2 * fps) { tip = step(0, dt: 1 / Float(fps)) }
            #expect(distance(tip, chain.last!) < 0.01)
        }
    }

    @Test func hairOfItsOwnShapeIsFoundOnImportedPeople() async throws {
        // The stand-in is bald, so nothing should be detached and the skin must stay as it was.
        let rig = try ModelRig(scene: MixamoFixture.scene())
        #expect(rig.root.childNodes { n, _ in n.name == "strand" }.isEmpty)

        // With long hair glued to the back, the way automatic rigging leaves it.
        let scene = MixamoFixture.scene(), body = scene.rootNode.childNode(withName: "Body", recursively: true)!
        let bones = body.skinner!.bones, inverse = body.skinner!.boneInverseBindTransforms!
        let names = bones.map { ModelRig.plainName($0.name ?? "") }, chest = UInt16(names.firstIndex(of: "spine2")!)
        var p: [SIMD3<Float>] = [], index: [UInt32] = []
        for row in 0..<30 { for k in 0..<20 {
            let a = (Float(k) / 19 - 0.5) * 2.6
            p.append(V3(sin(a) * 12, 176 - 60 * Float(row) / 29, 1 - cos(a) * 14))
            if row < 29, k < 19 { let i = UInt32(row * 20 + k); index += [i, i + 1, i + 20, i + 1, i + 21, i + 20] }
        } }
        func source<T>(_ v: [T], _ s: SCNGeometrySource.Semantic, _ float: Bool, _ n: Int, _ bytes: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: v.withUnsafeBytes { Data($0) }, semantic: s, vectorCount: v.count, usesFloatComponents: float, componentsPerVector: n, bytesPerComponent: bytes, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let shape = SCNGeometry(sources: [source(p, .vertex, true, 3, 4)], elements: [SCNGeometryElement(indices: index, primitiveType: .triangles)])
        let hair = SCNNode(geometry: shape)
        hair.skinner = SCNSkinner(baseGeometry: shape, bones: bones, boneInverseBindTransforms: inverse,
                                  boneWeights: source([SIMD4<Float>](repeating: SIMD4(1, 0, 0, 0), count: p.count), .boneWeights, true, 4, 4),
                                  boneIndices: source([SIMD4<UInt16>](repeating: SIMD4(chest, 0, 0, 0), count: p.count), .boneIndices, false, 4, 2))
        scene.rootNode.addChildNode(hair)
        let long = try ModelRig(scene: scene)
        let strands = long.root.childNodes { n, _ in n.name == "strand" }
        #expect(strands.count >= 12)
        long.apply(.standing, expression: .neutral, squash: 0, dt: 0)
        let before = strands.map(\.simdPosition)
        for i in 1...8 { var pose = Pose.standing; pose.spin = Float(i) * 20; long.apply(pose, expression: .neutral, squash: 0, dt: 1 / 60) }
        #expect(zip(strands, before).contains { distance($0.simdPosition, $1) > 0.03 })
    }

    private func dancer() -> BodySim {
        BodySim(skeleton: Skeleton(p: Proportions()), signature: .groove, camera: StageCamera(side: 420), position: SIMD2(700, 0), seed: 2)
    }

    @Test(arguments: [Joint.head, .chest, .handL, .handR, .footL, .footR])
    func pokesAreAnsweredSmoothly(joint: Joint) {
        for isDancing in [false, true] {
            let skeleton = Skeleton(p: Proportions())
            var sim = dancer(), calm = sim, world = BodySim.Surroundings(), last: SolvedPose?, fastest: Float = 0, moved: Float = 0
            world.isDancing = isDancing
            for f in 0..<150 {
                world.beat += 2.0 / 60
                if f == 40 { sim.poke(joint, at: sim.screenPoint(skeleton.solve(sim.pose)[joint])) }
                sim.step(1 / 60, world); calm.step(1 / 60, world)
                let s = skeleton.solve(sim.pose), c = skeleton.solve(calm.pose)
                for j in Joint.allCases {
                    if let last, f > 10 { fastest = max(fastest, distance(s[j], last[j]) * 60) }
                    moved = max(moved, distance(s[j], c[j]))
                    if f > 130 { #expect(distance(s[j], c[j]) < 0.01) }     // back to what they were doing
                }
                last = s
            }
            #expect(moved > 0.05 && fastest < 9, "moved \(moved) at up to \(fastest) m/s")
            #expect(sim.state == .grounded)
        }
    }

    @Test func limbsTrailWhileCarriedAndTheGrabbedPartStaysInTheHand() {
        let skeleton = Skeleton(p: Proportions())
        for joint in [Joint.chest, .handL, .footR] {
            var sim = dancer(), world = BodySim.Surroundings()
            world.maxX = 4000
            sim.step(1 / 60, world)
            var at = sim.screenPoint(skeleton.solve(sim.pose)[joint])
            sim.grab(joint, at: at)
            for f in 0..<240 {
                at += SIMD2(f < 60 ? 0 : 14 * sin(Double(f) / 9), f < 40 ? 6 : 0)
                sim.drag(to: at)
                sim.step(1 / 60, world)
                let s = skeleton.solve(sim.pose)
                #expect(s.position.allSatisfy { $0.x.isFinite && simd_length($0) < 4 })
                if f > 60 { #expect(distance(sim.screenPoint(s[joint]), at) < 12, "\(joint) slipped") }
            }
        }
    }

    @Test func glancesAtAPointerNearby() {
        var sim = dancer()
        let world = BodySim.Surroundings()
        func look(_ dx: Double) -> Float {
            sim.pointer = SIMD2(700 + dx, 230)
            for _ in 0..<90 { sim.step(1 / 60, world) }
            return sim.pose.head.act(V3(0, 0, 1)).x
        }
        #expect(look(110) > 0.25)
        #expect(look(-110) < -0.25)
    }
}
