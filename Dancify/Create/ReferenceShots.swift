import AppKit
import SceneKit

/// Pictures of a dancer from three sides in a T-pose, the way OpenAI draws them. They stand in for the
/// drawings of dancers who have none: those from 3D files, and those made before Dancify kept them.
@MainActor
enum ReferenceShots {
    /// Straight limbs, arms level with the shoulders.
    static let pose: Pose = {
        var p = Pose.bind
        p.armL = ArmTarget(1, 0, 0, elbow: V3(0, 0, -1))
        p.armR = p.armL
        p.footL.position.x = 0.12
        p.footR.position.x = -0.12
        return p
    }()

    /// Degrees to turn. The profile faces the right of the picture.
    private static let turns: [DancerPrompt.View: Float] = [.front: 0, .back: 180, .side: 90]

    /// Uses up the rig, which gets a scene without lights: what is wanted are its colours, not the shadows of this stage.
    static func take(_ rig: any Rig, side: CGFloat = 1600) -> [DancerPrompt.View: Data] {
        let scene = SCNScene(), lens = SCNCamera(), camera = SCNNode(), renderer = SCNRenderer(device: nil, options: nil)
        scene.background.contents = NSColor.clear
        scene.rootNode.addChildNode(rig.root)
        rig.root.enumerateHierarchy { node, _ in node.geometry?.materials.forEach { $0.lightingModel = .constant } }
        lens.usesOrthographicProjection = true
        lens.orthographicScale = 1.0
        lens.zNear = 0.1; lens.zFar = 20
        camera.camera = lens
        camera.simdPosition = V3(0, 0.9, 5)
        scene.rootNode.addChildNode(camera)
        renderer.scene = scene
        renderer.pointOfView = camera
        return turns.compactMapValues { turn in
            var pose = pose
            pose.spin = turn
            rig.apply(pose, expression: .neutral, squash: 0, dt: 0)
            return renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .multisampling4X)
                .cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap { Picture.jpeg($0, quality: 0.92) }
        }
    }
}
