import AppKit
import SceneKit

/// The fixed camera every dancer is filmed with. Also maps model space to view points,
/// which is what lets physics on the desktop line up with what is drawn.
struct StageCamera: Sendable {
    /// Metres of height visible around the dancer.
    static let span: Float = 2.6
    static let fov: Float = 22
    static let tilt: Float = 8
    static let focus = V3(0, 1.05, 0)
    static var distance: Float { span / 2 / tan(fov / 2 * .pi / 180) }
    static var orientation: Quat { .turn(pitch: -tilt) }
    static var eye: V3 { focus + orientation.act(V3(0, 0, distance)) }

    /// Side of the square view, in points.
    let side: Double
    var pointsPerMetre: Double { side / Double(Self.span) }

    /// Position in the view, origin bottom-left.
    func project(_ p: V3) -> SIMD2<Double> {
        let q = Self.orientation.inverse.act(p - Self.eye)
        let k = Self.distance / -q.z
        return SIMD2(Double(q.x * k), Double(q.y * k)) * pointsPerMetre + SIMD2(side / 2, side / 2)
    }

    /// The spot `depth` in front of the dancer that appears this far from the floor point; the inverse of `project`.
    func unproject(_ offset: SIMD2<Double>, depth: Float) -> SIMD2<Float> {
        var p = V3(0, 0, depth)
        for _ in 0..<5 {
            let miss = (offset - (project(p) - floorPoint)) / pointsPerMetre
            p += V3(Float(miss.x), Float(miss.y), 0)
        }
        return SIMD2(p.x, p.y)
    }

    /// Where the floor under the dancer appears in the view.
    var floorPoint: SIMD2<Double> { project(.zero) }
}

@MainActor
final class StageScene {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    let rig: any Rig
    private let shadow = SCNNode()
    private let floorShadows = SCNNode()
    private let contacts: [Joint: SCNNode] = [.footL: SCNNode(), .footR: SCNNode(), .handL: SCNNode(), .handR: SCNNode()]
    private lazy var chair = makeChair()
    private lazy var props = PropBox(in: scene.rootNode)
    private lazy var pole = makePole()
    private var poleIsOut = false
    private lazy var bandage = Bandage(in: scene.rootNode)
    private var isBandaged = false
    private lazy var hats = HatBox(in: scene.rootNode)
    private var wearsHat = false
    var hat: Hat?
    private let key: SCNLight
    private lazy var lights = PartyLights(in: scene.rootNode)
    private lazy var confetti = Confetti(in: scene.rootNode)
    private var isLit = false
    /// Confetti is in the air.
    private(set) var isRaining = false
    /// Set while there is a party, and kept up with the music.
    var party: PartyBeat?
    /// Neither shadow nor glow, for a GIF without a background: it can't hold anything half see-through.
    var hidesFloor = false { didSet { if hidesFloor != oldValue { floorShadows.isHidden = hidesFloor; lights.hidesPool = hidesFloor } } }

    convenience init(_ character: CharacterMesh) { self.init(rig: CharacterRig(character)) }

    init(rig: any Rig) {
        self.rig = rig
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = Self.environment
        scene.lightingEnvironment.intensity = 1.0
        scene.rootNode.addChildNode(rig.root)

        let camera = SCNCamera()
        camera.fieldOfView = CGFloat(StageCamera.fov)
        camera.zNear = 1
        camera.zFar = 20
        cameraNode.camera = camera
        cameraNode.simdPosition = StageCamera.eye
        cameraNode.simdOrientation = StageCamera.orientation
        scene.rootNode.addChildNode(cameraNode)

        let scene = scene
        func light(_ intensity: CGFloat, _ color: NSColor, from: V3) -> SCNLight {
            let l = SCNLight()
            l.type = .directional
            l.intensity = intensity
            l.color = color
            let n = SCNNode()
            n.light = l
            n.simdPosition = from
            n.simdLook(at: V3(0, 0.9, 0))
            scene.rootNode.addChildNode(n)
            return l
        }
        key = light(820, NSColor(srgbRed: 1, green: 0.96, blue: 0.90, alpha: 1), from: V3(-2.2, 4.2, 3.6))
        key.castsShadow = true
        key.shadowMapSize = CGSize(width: 1024, height: 1024)
        key.shadowSampleCount = 8
        key.shadowRadius = 5
        key.shadowColor = NSColor(white: 0, alpha: 0.38)
        key.orthographicScale = 1.7
        key.zNear = 1
        key.zFar = 12
        key.automaticallyAdjustsShadowProjection = false
        _ = light(520, NSColor(srgbRed: 0.72, green: 0.80, blue: 1, alpha: 1), from: V3(3, 2.6, -3))

        let plane = SCNPlane(width: 1, height: 1)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = Self.blob
        m.writesToDepthBuffer = false
        plane.materials = [m]
        for n in [shadow] + Array(contacts.values) {
            n.geometry = plane
            n.simdOrientation = .turn(pitch: -90)
            n.castsShadow = false
            n.renderingOrder = -1
            n.isHidden = n !== shadow
            floorShadows.addChildNode(n)
        }
        for (joint, n) in contacts { n.name = "contact-\(joint)" }
        scene.rootNode.addChildNode(floorShadows)
    }

    /// `height` is how far above the floor the dancer's feet are, in metres.
    func update(_ pose: Pose, expression: Expression, squash: Float, height: Float, dt: Float, chair amount: Float = 0, prop: Prop? = nil, facing: Float = 0, travel: V3 = .zero, injury: Injury? = nil) {
        rig.travel = travel
        place(chair: amount, facing: facing)
        rig.apply(pose, expression: expression, squash: squash, dt: dt)
        let s = rig.solved
        place(pose.pole)
        props.place(prop, solved: s, size: rig.skeleton.hipHeight / Skeleton.referenceHipHeight, facing: facing)
        if injury != nil || isBandaged { bandage.place(injury, on: rig.skeleton, brow: rig.brow, solved: s); isBandaged = injury != nil }
        // A bandaged head has no room for one.
        let hat = injury?.part == .head ? nil : hat
        if hat != nil || wearsHat { hats.place(hat, on: rig.skeleton, brow: rig.brow, solved: s); wearsHat = hat != nil }
        let support = placeShadows(s, pose, height: height)
        if party != nil || isLit {
            // The white light steps back, or it would wash the colours out.
            key.intensity = party == nil ? 820 : 520
            lights.update(party, at: V3(shadow.simdPosition.x, 0, shadow.simdPosition.z), share: support)
            isLit = party != nil
        }
        if isRaining { isRaining = confetti.update(dt) }
    }

    /// A broad penumbra under the body and tighter contact at each palm or shoe.
    /// Height fades each limb independently, so a kick leaves the standing foot grounded.
    private func placeShadows(_ s: SolvedPose, _ pose: Pose, height: Float) -> Float {
        floorShadows.simdPosition = rig.root.simdPosition * V3(1, 0, 1)
        let scale = rig.skeleton.hipHeight / Skeleton.referenceHipHeight
        let lift = max(0, height)
        var pressure: Float = 0, sum: Float = 0.05
        var centre = s[.hips] * sum
        for (joint, n) in contacts {
            let foot = joint == .footL || joint == .footR
            let facing = foot ? s.rotation[joint.rawValue] : Quat.turn(yaw: pose.spin + (joint == .handL ? 10 : -10))
            let forward = facing.act(V3(0, 0, 1))
            let gap = max(0, s[joint].y - (foot ? rig.skeleton.ankle : rig.skeleton.palmHeight * scale)) + lift
            let load = (foot ? 1 : pose.palms) * (1 - smooth(gap / (0.19 * scale)))
            n.isHidden = load <= 0.001
            guard !n.isHidden else { continue }
            let spread = min(0.15, gap)
            let at = s[joint] + forward * ((foot ? 0.052 : 0.065) * scale)
            n.simdPosition = V3(at.x, 0.002, at.z)
            n.simdOrientation = Quat(angle: atan2(forward.x, forward.z), axis: V3(0, 1, 0)) * .turn(pitch: -90)
            n.simdScale = V3((foot ? 0.19 : 0.15) * scale + spread,
                             (foot ? 0.39 : 0.26) * scale + spread, 1)
            n.opacity = CGFloat(load * 0.88)
            centre += at * load
            sum += load
            pressure = max(pressure, load)
        }
        // Smoothly pass support to the back and pelvis during spins and falls.
        for j in [Joint.hips, .chest, .head] {
            let load = 1 - smooth((s[j].y + lift - 0.13 * scale) / (0.39 * scale))
            centre += s[j] * load
            sum += load
            pressure = max(pressure, load)
        }
        centre /= sum
        let width = min(1.3, max(0.62, 0.45 + abs(s[.footL].x - s[.footR].x)))
        let heightAboveFloor = max(0, min(s[.footL].y, s[.footR].y) - rig.skeleton.ankle) + lift
        let shade = max(pressure, 1 - smooth(heightAboveFloor / 0.52))
        shadow.simdPosition = V3(centre.x, 0.001, centre.z)
        shadow.simdScale = V3(width, 0.52, 1)
        shadow.opacity = CGFloat(0.62 * shade)
        return shade
    }

    /// Confetti all over.
    func celebrate() { confetti.launch(); isRaining = true }
    /// Clears away what is left of it.
    func calm() { if isRaining { isRaining = confetti.update(Confetti.length) } }

    // MARK: Pole

    /// Grows out of the floor. As high for a small dancer as for a tall one, and never out of the picture.
    private static let poleHeight: Float = 2.2

    private func place(_ wanted: Pole) {
        let amount = smooth(wanted.amount)
        guard amount > 0.02 else {
            if poleIsOut { pole.isHidden = true; poleIsOut = false }
            return
        }
        poleIsOut = true
        pole.isHidden = false
        pole.simdPosition = wanted.spot * (rig.skeleton.hipHeight / Skeleton.referenceHipHeight)
        let wide = smooth(amount * 3)
        pole.simdScale = V3(wide, amount, wide)
    }

    private func makePole() -> SCNNode {
        let node = SCNNode(), steel = CharacterRig.material(Finish(0xD8DCE4, roughness: 0.22, metalness: 0.9)), base = CharacterRig.material(Finish(0x3A3D46, roughness: 0.5))
        func add(_ shape: SCNGeometry, _ material: SCNMaterial, y: Float) {
            shape.materials = [material]
            let n = SCNNode(geometry: shape)
            n.simdPosition = V3(0, y, 0)
            node.addChildNode(n)
        }
        add(SCNCylinder(radius: 0.020, height: CGFloat(Self.poleHeight)), steel, y: Self.poleHeight / 2)
        add(SCNSphere(radius: 0.034), steel, y: Self.poleHeight)
        add(SCNCylinder(radius: 0.15, height: 0.018), base, y: 0.009)
        scene.rootNode.addChildNode(node)
        return node
    }

    // MARK: Chair

    /// Slides in from beside the dancer as `amount` goes from 0 to 1.
    private func place(chair amount: Float, facing: Float) {
        guard amount > 0.02 else {
            if chairIsOut { chair.isHidden = true; chairIsOut = false }
            return
        }
        chairIsOut = true
        chair.isHidden = false
        let size = rig.skeleton.hipHeight / Skeleton.referenceHipHeight, turn = Quat.turn(yaw: facing)
        chair.simdPosition = turn.act(V3(-0.42 * (1 - amount), 0, Pastime.seat.z - 0.10 * (1 - amount)) * size)
        chair.simdOrientation = turn
        chair.simdScale = V3(repeating: size * smooth(amount * 1.6))
    }

    private var chairIsOut = false

    private func makeChair() -> SCNNode {
        let node = SCNNode()
        let wood = CharacterRig.material(Finish(0xC98B52, roughness: 0.6)), cushion = CharacterRig.material(Finish(0x3E7C8C, roughness: 0.9))
        func box(_ size: V3, _ at: V3, _ material: SCNMaterial, round: CGFloat = 0.008, tilt: Float = 0) {
            let shape = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z), chamferRadius: round)
            shape.materials = [material]
            let n = SCNNode(geometry: shape)
            n.simdPosition = at
            n.simdOrientation = .turn(pitch: tilt)
            node.addChildNode(n)
        }
        let top = Pastime.seat.y - 0.098
        box(V3(0.40, 0.035, 0.38), V3(0, top - 0.045, 0), wood)
        box(V3(0.37, 0.035, 0.35), V3(0, top - 0.014, 0), cushion, round: 0.017)
        for x in [Float(-0.175), 0.175] {
            box(V3(0.036, top - 0.05, 0.036), V3(x, (top - 0.05) / 2, 0.165), wood)
            box(V3(0.036, top + 0.40, 0.036), V3(x, (top + 0.40) / 2, -0.185), wood, tilt: -3)
        }
        for y in [Float(0.14), 0.25, 0.36] { box(V3(0.34, 0.055, 0.020), V3(0, top + y, -0.19 - 0.05 * y), wood) }
        // A single mesh draws far faster than nine.
        let flat = node.flattenedClone()
        scene.rootNode.addChildNode(flat)
        return flat
    }

    private static let blob: NSImage = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
        NSGradient(colorsAndLocations:
            (NSColor(white: 0, alpha: 0.42), 0), (NSColor(white: 0, alpha: 0.24), 0.45), (NSColor(white: 0, alpha: 0), 1))?
            .draw(in: NSBezierPath(ovalIn: rect), relativeCenterPosition: .zero)
        return true
    }

    /// A soft studio sky: bright above, dim warm floor bounce below.
    private static let environment: NSImage = NSImage(size: NSSize(width: 256, height: 128), flipped: false) { rect in
        NSGradient(colorsAndLocations:
            (NSColor(srgbRed: 0.42, green: 0.38, blue: 0.40, alpha: 1), 0),
            (NSColor(srgbRed: 0.62, green: 0.62, blue: 0.68, alpha: 1), 0.45),
            (NSColor(srgbRed: 0.86, green: 0.90, blue: 1.00, alpha: 1), 0.75),
            (NSColor.white, 1))?.draw(in: rect, angle: 90)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: 40, y: 78, width: 46, height: 30), xRadius: 8, yRadius: 8).fill()
        return true
    }
}
