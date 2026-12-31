#if DEBUG
import AVFoundation
import AppKit
import SceneKit

/// Developer tool: `Dancify --render-sheet <folder>` draws contact sheets of every character,
/// move and fall, so poses can be reviewed without watching the desktop.
@MainActor
enum RenderSheet {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--hear"), i + 1 < args.count {
            hear(URL(fileURLWithPath: args[i + 1]))
            NSApp.terminate(nil)
            return true
        }
        if let i = args.firstIndex(of: "--portraits"), i + 1 < args.count {
            Task { await portraits(to: URL(fileURLWithPath: args[i + 1])); NSApp.terminate(nil) }
            return true
        }
        if let i = args.firstIndex(of: "--render-model"), i + 2 < args.count {
            Task { await renderModel(URL(fileURLWithPath: args[i + 1]), to: URL(fileURLWithPath: args[i + 2])); NSApp.terminate(nil) }
            return true
        }
        // `--build-person front.png back.png side.png person.glb` is the last step of making a dancer from photos.
        if let i = args.firstIndex(of: "--build-person"), i + 4 < args.count {
            do {
                let started = Date()
                let views = try args[(i + 1)...(i + 3)].map { path -> CGImage in
                    guard let image = Picture.image(try Data(contentsOf: URL(fileURLWithPath: path))) else { throw OpenAIImages.Failure.noPicture }
                    return image
                }
                let body = try PhotoBody(front: views[0], back: views[1], side: views[2])
                try body.glb().write(to: URL(fileURLWithPath: args[i + 4]))
                for b in body.bones { print(b.name, b.at) }
                print("\(body.mesh.indices.count / 3) triangles, \(body.texture.width)×\(body.texture.height) texture, \(Date().timeIntervalSince(started)) s")
            } catch { print("failed:", error.localizedDescription) }
            NSApp.terminate(nil)
            return true
        }
        // `--pile <folder>` drops dancers onto each other.
        if let i = args.firstIndex(of: "--pile"), i + 1 < args.count {
            let folder = URL(fileURLWithPath: args[i + 1])
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Task {
                var stages = [0, 9].map { StageScene(CharacterSculptor.build(CharacterSpec.roster[$0])) }
                for spec in CharacterSpec.realistic {
                    if case let .model(model) = spec.look, let scene = try? await ModelLibrary.scene(model.url), let rig = try? ModelRig(scene: scene) { stages.append(StageScene(rig: rig)) }
                }
                pile(stages, to: folder)
                NSApp.terminate(nil)
            }
            return true
        }
        // `--contact <folder>` draws only what dancers do to each other, and what a hard throw does to them.
        if let i = args.firstIndex(of: "--contact"), i + 1 < args.count {
            let folder = URL(fileURLWithPath: args[i + 1])
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Task {
                var stages = (CommandLine.arguments.contains("--all") ? Array(CharacterSpec.roster.indices) : [0, 9, 15, 4]).map { StageScene(CharacterSculptor.build(CharacterSpec.roster[$0])) }
                for spec in CharacterSpec.realistic {
                    if case let .model(model) = spec.look, let scene = try? await ModelLibrary.scene(model.url), let rig = try? ModelRig(scene: scene) { stages.append(StageScene(rig: rig)) }
                }
                contact(stages, to: folder)
                NSApp.terminate(nil)
            }
            return true
        }
        // `--hats <folder>` tries every hat on everybody.
        if let i = args.firstIndex(of: "--hats"), i + 1 < args.count {
            let folder = URL(fileURLWithPath: args[i + 1])
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Task {
                var stages = CharacterSpec.roster.map { StageScene(CharacterSculptor.build($0)) }
                for spec in CharacterSpec.realistic { if let stage = try? await AppModel.shared.stage(for: spec) { stages.append(stage) } }
                for hat in Hat.allCases {
                    save(stages.map { $0.hat = hat; return image($0, Move.handsUp.pose(beat: 2.2, energy: 0.8)) }, columns: 7, side: 300, to: folder.appending(path: "\(hat).png"), zoom: 1.25)
                }
                NSApp.terminate(nil)
            }
            return true
        }
        // `--moves <folder> splits poleDance` draws only those moves, each from beginning to end and by several bodies.
        if let i = args.firstIndex(of: "--moves"), i + 2 < args.count {
            let folder = URL(fileURLWithPath: args[i + 1])
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Task {
                var stages = [0, 1, 9, 15].map { StageScene(CharacterSculptor.build(CharacterSpec.roster[$0])) }
                for spec in CharacterSpec.realistic { if let stage = try? await AppModel.shared.stage(for: spec) { stages.append(stage) } }
                for move in args[(i + 2)...].compactMap(Move.init) {
                    save(stages.flatMap { stage in (0..<32).map { image(stage, move.pose(beat: Double($0) * max(16, move.routine) / 32, energy: 0.8)) } }, columns: 16, side: 200, to: folder.appending(path: "\(move).png"))
                }
                NSApp.terminate(nil)
            }
            return true
        }
        // `--holds <folder>` pulls somebody by each limb: left alone at first, out to the side, up into the air, and let go. One row each.
        if let i = args.firstIndex(of: "--holds"), i + 1 < args.count {
            let folder = URL(fileURLWithPath: args[i + 1]), file = args.firstIndex(of: "--model").flatMap { $0 + 1 < args.count ? URL(fileURLWithPath: args[$0 + 1]) : nil }
            Task {
                var person: StageScene?
                if let file, let scene = try? await ModelLibrary.scene(file), let rig = try? ModelRig(scene: scene) { person = StageScene(rig: rig) }
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var pictures: [NSImage] = []
                for (who, joint, facing) in [(0, Joint.footL, Float(0)), (1, .footR, 0), (0, .shinL, 0), (9, .footL, 70), (0, .handL, 0), (1, .handR, 0)] {
                    let stage = person ?? StageScene(CharacterSculptor.build(CharacterSpec.roster[who])), skeleton = stage.rig.skeleton
                    var sim = BodySim(skeleton: skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3, facing: facing)
                    let world = BodySim.Surroundings()
                    for _ in 0..<30 { sim.step(1 / 60, world) }
                    var at = sim.screenPoint(skeleton.solve(sim.pose)[joint])
                    sim.grab(joint, at: at)
                    let out: Double = [.footR, .shinR, .handR].contains(joint) ? -1 : 1
                    for f in 0..<336 {
                        if f >= 24, f < 84 { at.x += 1.5 * out } else if f >= 84, f < 160 { at.y += 4.2 } else if f >= 200, f < 236 { at.x += 7 * sin(Double(f - 200) / 9) }
                        if f < 240 { sim.drag(to: at) } else if f == 240 { sim.release(world) }
                        sim.step(1 / 60, world)
                        stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60, facing: sim.facing)
                        if f % 21 == 20 { pictures.append(Snapshot.render(stage, side: 340)) }
                    }
                }
                save(pictures, columns: 16, side: 190, to: folder.appending(path: "\(file?.deletingPathExtension().lastPathComponent ?? "holds").png"))
                NSApp.terminate(nil)
            }
            return true
        }
        // `--touches <folder>` clicks somebody on every part of the body, one row each; `--model person.glb` picks who.
        if let i = args.firstIndex(of: "--touches"), i + 1 < args.count {
            let file = args.firstIndex(of: "--model").flatMap { $0 + 1 < args.count ? URL(fileURLWithPath: args[$0 + 1]) : nil }
            Task {
                do { try await touches(of: file, to: URL(fileURLWithPath: args[i + 1])) } catch { print(error) }
                NSApp.terminate(nil)
            }
            return true
        }
        guard let i = args.firstIndex(of: "--render-sheet"), i + 1 < args.count else { return false }
        let folder = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let started = Date()
        let meshes = CharacterSpec.roster.map(CharacterSculptor.build)
        print("sculpted \(meshes.count) characters in \(Date().timeIntervalSince(started))s,",
              "\(meshes.map { $0.meshes.map(\.mesh.positions.count).reduce(0, +) }) vertices")
        let stages = meshes.map(StageScene.init)

        save(stages.enumerated().map { i, s in
            image(s, CharacterSpec.roster[i].signature.pose(beat: 2.25, energy: 0.7))
        }, columns: 6, side: 420, to: folder.appending(path: "characters.png"))
        save(stages.map { image($0, .standing) }, columns: 6, side: 420, to: folder.appending(path: "standing.png"))

        save([0, 1, 4, 5, 7, 9].map { i in image(stages[i], .standing, side: 900) }, columns: 3, side: 800, to: folder.appending(path: "closeup.png"), zoom: 1.5)

        for (n, from) in stride(from: 0, to: Move.allCases.count, by: 6).enumerated() {
            let moves = Move.allCases[from..<min(from + 6, Move.allCases.count)]
            let frames = moves.enumerated().flatMap { i, move in
                (0..<16).map { image(stages[(i * 2 + n) % stages.count], move.pose(beat: Double($0) * 0.5, energy: 0.8)) }
            }
            save(frames, columns: 16, side: 170, to: folder.appending(path: "moves\(n + 1).png"), zoom: 1.25)
        }

        save([2, 4, 6].flatMap { hairStrip(stages[$0]) }, columns: 12, side: 230, to: folder.appending(path: "hair.png"), zoom: 1.35)

        // Pastimes, and a fight with both people in the same picture.
        func strip(_ pastime: Pastime, _ stage: StageScene, _ count: Int) -> [NSImage] {
            (0..<count).map { i in
                let f = pastime.frame(pastime.length * (Float(i) + 0.5) / Float(count))
                stage.update(f.pose, expression: f.expression, squash: 0, height: 0, dt: 0, chair: f.chair)
                return Snapshot.render(stage, side: 340)
            }
        }
        let walk = (0..<16).map { i -> NSImage in
            var p = Pastime.walking(Float(i) / 12, amount: 1)
            p.spin = 90
            return image(stages[4], p)
        }
        save(strip(.sit, stages[0], 32) + strip(.yawn, stages[6], 16) + strip(.stretch, stages[1], 16) + walk,
             columns: 16, side: 170, to: folder.appending(path: "pastimes.png"), zoom: 1.25)
        // The rest of what they do alone, one row each, seen the way they turn.
        func scene(_ pastime: Pastime, _ stage: StageScene, _ t: Float) -> NSImage {
            var f = pastime.frame(t)
            let facing = pastime.facing(t) ?? 0
            f.pose.spin += facing
            stage.update(f.pose, expression: f.expression, squash: 0, height: 0, dt: 0, chair: f.chair, prop: f.prop, facing: facing)
            return Snapshot.render(stage, side: 340)
        }
        let more: [Pastime] = [.invite, .coffee, .juggle, .pushUps, .starJumps, .nap, .meditate, .knock, .dangle]
        for (name, people) in [("alone", [0, 4, 7, 1, 9, 6, 13, 5, 2])] {
            save(zip(more, people).flatMap { p, who in (0..<14).map { scene(p, stages[who % stages.count], p.length * (Float($0) + 0.5) / 14) } }, columns: 14, side: 190, to: folder.appending(path: "\(name).png"), zoom: 1.2)
        }
        // Two people in one picture, as far apart as they really are.
        var together: [NSImage] = []
        for (kind, times) in [(Pastime.Meeting.chat, [1, 2.5, 4.5, 6, 7.6, 8.6, 8.98, 9.4]), (.scare, [0.6, 1.6, 2.6, 3.2, 3.4, 4.6, 5.4, 7]), (.kiss, [0.8, 1.6, 2.1, 2.6, 3.4, 5.1, 5.8, 6.8])] as [(Pastime.Meeting, [Float])] {
            let parts = kind.parts(leftLeads: true)
            for t in times {
                let pictures = [scene(parts.0, stages[0], t), scene(parts.1, stages[1], t)]
                together.append(NSImage(size: NSSize(width: 420, height: 420), flipped: false) { _ in
                    let side: CGFloat = 336, metre = side / 2.6
                    let far = [parts.0, parts.1].map { (CGFloat(kind.gap) - CGFloat($0.approach(t))) * metre }
                    pictures[0].draw(in: NSRect(x: 42 - far[0], y: 0, width: side, height: side))
                    pictures[1].draw(in: NSRect(x: 42 + far[1], y: 0, width: side, height: side))
                    return true
                })
            }
        }
        save(together, columns: 8, side: 300, to: folder.appending(path: "together.png"), zoom: 1.1)
        contact(stages, to: folder)
        // Up a column of icons, a rest on the edge, and down again.
        do {
            let stage = stages[0]
            var sim = BodySim(skeleton: meshes[0].skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(300, 0), seed: 3)
            var world = BodySim.Surroundings()
            let icons = [150.0, 256, 362].map { CGRect(x: 268, y: $0, width: 64, height: 64) }
            world.perches = Perch.all(icons: icons, screens: [(CGRect(x: 0, y: 0, width: 1400, height: 900), CGRect(x: 0, y: 0, width: 1400, height: 870))], windows: [], metre: sim.camera.pointsPerMetre)
            var shots: [NSImage] = []
            sim.step(1 / 60, world)
            sim.begin(.climb(world.perches.max { $0.y < $1.y }!))
            for f in 0..<(60 * 27) {
                sim.step(1 / 60, world)
                if sim.isPerched, sim.errand == nil, f < 600 { sim.begin(.pastime(.dangle)) }
                if f == 60 * 24 { sim.hopDown() }
                guard f < 360 ? f % 18 == 8 : f > 60 * 24 ? f % 14 == 3 : f % 240 == 120 else { continue }
                stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60, prop: sim.prop, facing: sim.facing)
                let person = Snapshot.render(stage, side: 420), origin = sim.position - sim.camera.floorPoint
                shots.append(NSImage(size: NSSize(width: 420, height: 840), flipped: false) { _ in
                    NSColor.systemBlue.setFill()
                    for i in icons { NSBezierPath(roundedRect: i.offsetBy(dx: -90, dy: 20), xRadius: 8, yRadius: 8).fill() }
                    person.draw(in: NSRect(x: origin.x - 90, y: origin.y + 20, width: 420, height: 420))
                    return true
                })
            }
            save(shots.map { tall in NSImage(size: NSSize(width: 840, height: 840), flipped: false) { _ in tall.draw(in: NSRect(x: 210, y: 0, width: 420, height: 840)); return true } }, columns: 14, side: 180, to: folder.appending(path: "climb.png"))
        }

        // Every blow just before and just after it lands, then the falls and the end.
        let times: [Float] = Pastime.blows.flatMap { [$0.at - 0.16, $0.at, $0.at + 0.14] } + [6.0, 6.3, 7.4, 8.1, 8.6, 10.45, 10.75, 11.6, 13.0, 14.0, 14.7, 15.4]
        let fight = times.map { t -> NSImage in
            let pictures = [0, 1].map { side -> NSImage in
                var f = Pastime.fight(side: side, wins: side == 0).frame(t)
                f.pose.spin = side == 0 ? Pastime.squareUp : -Pastime.squareUp
                stages[side].update(f.pose, expression: f.expression, squash: 0, height: 0, dt: 0)
                return Snapshot.render(stages[side], side: 420)
            }
            return NSImage(size: NSSize(width: 420, height: 420), flipped: false) { _ in
                let metre = 420 / 2.6 * 0.8, far = [true, false].map { (CGFloat(Pastime.Meeting.fight.gap) + CGFloat(Pastime.thrown(t, wins: $0))) * metre }
                pictures[0].draw(in: NSRect(x: 42 - far[0], y: 0, width: 336, height: 336))
                pictures[1].draw(in: NSRect(x: 42 + far[1], y: 0, width: 336, height: 336))
                return true
            }
        }
        save(fight, columns: 8, side: 300, to: folder.appending(path: "fight.png"), zoom: 1.25)

        // Poked on the head, a hand, the middle and a foot, then swung about by the chest.
        var touches: [NSImage] = []
        for (joint, index) in [(Joint.head, 2), (.handL, 4), (.chest, 6), (.footR, 1)] {
            let stage = stages[index]
            var sim = BodySim(skeleton: meshes[index].skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3)
            let world = BodySim.Surroundings()
            for f in 0..<100 {
                if f == 10 { sim.poke(joint, at: sim.screenPoint(stage.rig.solved[joint])) }
                sim.step(1 / 60, world)
                stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60)
                if f % 10 == 5 { touches.append(Snapshot.render(stage, side: 300)) }
            }
        }
        for index in [4, 6] {
            let stage = stages[index]
            var sim = BodySim(skeleton: meshes[index].skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3)
            let world = BodySim.Surroundings()
            sim.step(1 / 60, world)
            stage.update(sim.pose, expression: sim.expression, squash: 0, height: 0, dt: 0)
            var at = sim.screenPoint(stage.rig.solved[.chest])
            sim.grab(.chest, at: at)
            for f in 0..<120 {
                at += SIMD2(f < 30 ? 0 : 16 * sin(Double(f - 30) / 9), f < 30 ? 6 : 0)
                let from = sim.position
                sim.drag(to: at)
                sim.step(1 / 60, world)
                let moved = (sim.position - from) / sim.camera.pointsPerMetre
                stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60, travel: V3(Float(moved.x), Float(moved.y), 0))
                if f % 12 == 11 { touches.append(Snapshot.render(stage, side: 300)) }
            }
        }
        save(touches, columns: 10, side: 240, to: folder.appending(path: "touch.png"), zoom: 1.25)

        for (name, index, joint) in [("fall-human", 0, Joint.chest), ("fall-foot", 9, .footL)] {
            let stage = stages[index]
            var sim = BodySim(skeleton: meshes[index].skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3)
            var world = BodySim.Surroundings()
            world.isDancing = true
            var frames: [NSImage] = []
            func run(_ seconds: Double, every: Int) {
                for f in 0..<Int(seconds * 60) {
                    world.beat += 2.0 / 60
                    sim.step(1 / 60, world)
                    stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60)
                    if f % every == 0 { frames.append(Snapshot.render(stage, side: 260)) }
                }
            }
            run(0.3, every: 9)
            sim.grab(joint, at: sim.screenPoint(stage.rig.solved[joint]))
            for step in 1...30 { sim.drag(to: SIMD2(600 + Double(step) * 6, 200 + Double(step) * 22)); run(1.0 / 60, every: step % 10 == 0 ? 1 : 1000); if step % 10 != 0 { frames.removeLast() } }
            sim.release(world)
            run(0.8, every: 6)
            run(4.4, every: 10)
            save(frames, columns: 8, side: 260, to: folder.appending(path: "\(name).png"))
        }
        NSApp.terminate(nil)
        return true
    }

    /// One row for each: onto push-ups, a nap, somebody standing and somebody dancing, by two kinds of bodies.
    private static func pile(_ stages: [StageScene], to folder: URL) {
        var shots: [NSImage] = []
        for (under, over) in [(0, 1), (2, 3), (3, 0)] where max(under, over) < stages.count {
            for (pastime, wait, times) in [(Pastime.pushUps, 2.0, [0.15, 0.3, 0.45, 0.6, 0.9, 1.3, 1.6, 2.0, 5, 12]), (.nap, 4.0, [0.15, 0.3, 0.45, 0.6, 0.9, 1.3, 1.6, 2.0, 5, 12]), (nil, 1.0, [0.15, 0.3, 0.45, 0.6, 0.9, 1.3, 1.6, 2.0, 5, 6]), (nil, 1.0, [2, 2.3, 2.6, 3, 3.3, 3.6, 4, 4.3, 5, 6])] as [(Pastime?, Double, [Double])] {
                let isDance = times[0] == 2
                var below = BodySim(skeleton: stages[under].rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(700, 0), seed: 3)
                var above = BodySim(skeleton: stages[over].rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(660, 0), seed: 5)
                var world = BodySim.Surroundings(), time = 0.0
                func step() {
                    time += 1 / 60
                    world.isDancing = isDance
                    world.beat += 2.0 / 60
                    below.isCarrying = above.ride != nil
                    world.mounts = []
                    below.step(1 / 60, world)
                    world.mounts = below.mount("a").map { [$0] } ?? []
                    above.step(1 / 60, world)
                    if let landed = above.landedOn { below.carry(landed.force) }
                }
                if let pastime { below.begin(.pastime(pastime), asked: true) }
                while time < wait { step() }
                above.grab(.chest, at: above.screenPoint(stages[over].rig.skeleton.solve(above.pose)[.chest]))
                let up = SIMD2(690, pastime == nil ? 440.0 : 260)
                for _ in 0..<40 { above.drag(to: up); step() }
                above.release(world)
                time = 0
                for shot in times {
                    while time < shot { step() }
                    let pictures = [(below, under), (above, over)].map { sim, i in
                        stages[i].hidesFloor = sim.ride != nil
                        stages[i].update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60)
                        return (Snapshot.render(stages[i], side: 420), sim.position - sim.camera.floorPoint)
                    }
                    let order = above.ride?.mount.kind == .shoulders ? [1, 0] : [0, 1]
                    shots.append(NSImage(size: NSSize(width: 560, height: 560), flipped: false) { _ in
                        for i in order { pictures[i].0.draw(in: NSRect(x: pictures[i].1.x - 420, y: pictures[i].1.y + 20, width: 420, height: 420)) }
                        return true
                    })
                }
            }
        }
        save(shots, columns: 10, side: 230, to: folder.appending(path: "pile.png"))
    }

    /// Spinning around together, putting hands up, and each kind of injury standing and walking.
    private static func contact(_ stages: [StageScene], to folder: URL) {
        func side(_ stage: StageScene, _ pose: Pose, _ expression: Expression, _ injury: Injury? = nil) -> NSImage {
            stage.update(pose, expression: expression, squash: 0, height: 0, dt: 0, injury: injury)
            return Snapshot.render(stage, side: 420)
        }
        func both(_ left: NSImage, _ right: NSImage, gap: CGFloat, leftInFront: Bool = false) -> NSImage {
            NSImage(size: NSSize(width: 420, height: 420), flipped: false) { _ in
                let far = gap * 336 / 2.6, parts = [(left, 42 - far), (right, 42 + far)]
                for (image, x) in leftInFront ? parts.reversed() : parts { image.draw(in: NSRect(x: x, y: 0, width: 336, height: 336)) }
                return true
            }
        }
        var round: [NSImage] = []
        for pair in [(0, 3), (1, 2)] {
            for t in [0.3, 0.9, 1.9, 2.4, 2.8, 3.1, 3.4, 3.7, 4.0, 4.3, 4.6, 5.0, 6.0, 7.2, 8.0, 9.4] as [Float] {
                var sims = [pair.0, pair.1].map { BodySim(skeleton: stages[$0].rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3) }
                for i in 0...1 {
                    sims[i].begin(.pastime(.whirl(side: i)))
                    for _ in 0..<Int(t * 60) { sims[i].step(1 / 60, .init()) }
                }
                round.append(both(side(stages[pair.0], sims[0].pose, sims[0].expression), side(stages[pair.1], sims[1].pose, sims[1].expression), gap: CGFloat(Pastime.whirlRadius), leftInFront: sims[0].isInFront == true))
            }
        }
        save(round, columns: 8, side: 300, to: folder.appending(path: "whirl.png"), zoom: 1.1)

        var guards: [NSImage] = []
        for isDancing in [false, true] {
            var sims = [0, 3].map { BodySim(skeleton: stages[$0].rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3) }
            var world = BodySim.Surroundings()
            world.isDancing = isDancing
            for f in 0..<180 {
                if f == 30 { sims[0].bump(from: 1, shove: 30); sims[1].bump(from: -1, shove: 30) }
                world.beat += 2.0 / 60
                for i in 0...1 { sims[i].step(1 / 60, world) }
                guard f >= 30, (f - 30) % 18 == 4 else { continue }
                let metre = sims[0].camera.pointsPerMetre
                guards.append(both(side(stages[0], sims[0].pose, sims[0].expression), side(stages[3], sims[1].pose, sims[1].expression), gap: 0.2 + (sims[1].position.x - sims[0].position.x) / 2 / metre))
            }
        }
        save(guards, columns: 9, side: 300, to: folder.appending(path: "guard.png"), zoom: 1.1)

        // One row for each body: head, arm and leg, standing and then walking.
        var hurt: [NSImage] = []
        for stage in stages {
            for part in Injury.Part.allCases {
                let injury = Injury(part: part, side: part == .arm ? -1 : 1, severity: 0.6)
                for (life, stride) in [(Float(0.6), Float?.none), (0.6, 0.12), (0.6, 0.62)] {
                    var pose = stride.map { Pastime.walking($0, amount: 0.7) } ?? Pastime.standing(1)
                    injury.apply(to: &pose, share: 1, life: life, stride: stride, nod: 0, headSize: stage.rig.skeleton.headSize)
                    if stride != nil { pose.spin = 60 }
                    hurt.append(side(stage, pose, .neutral, injury))
                }
            }
            stage.update(.standing, expression: .neutral, squash: 0, height: 0, dt: 0)
        }
        save(hurt, columns: 9, side: 260, to: folder.appending(path: "injuries.png"), zoom: 1.25)

        // Flung sideways, upwards, and by a foot.
        var throwing: [NSImage] = []
        for (joint, push) in [(Joint.chest, SIMD2(30.0, 3.0)), (.chest, SIMD2(-8, 36)), (.footL, SIMD2(30, 14))] {
            let stage = stages[0]
            var sim = BodySim(skeleton: stage.rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3)
            var world = BodySim.Surroundings()
            world.maxX = 4000
            sim.step(1 / 60, world)
            var at = sim.screenPoint(stage.rig.skeleton.solve(sim.pose)[joint])
            sim.grab(joint, at: at)
            for f in 0..<700 {
                if f < 60 { at.y += 3 } else if f >= 90, f < 102 { at += push }
                if f < 102 { sim.drag(to: at) } else if f == 102 { sim.release(world) }
                sim.step(1 / 60, world)
                stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60, injury: sim.injury)
                if f >= 96, (f - 96) % 43 == 12 { throwing.append(Snapshot.render(stage, side: 340)) }
            }
            print("\(joint) thrown: \(sim.injury.map { "\($0)" } ?? "unhurt")")
        }
        save(throwing, columns: throwing.count / 3, side: 220, to: folder.appending(path: "throws.png"))
    }

    /// `Dancify --hear <folder of audio>`: what the analysis makes of each file, and the moves it leads to.
    private static func hear(_ folder: URL) {
        for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.sorted(by: { $0.path < $1.path }) ?? [] {
            guard let file = try? AVAudioFile(forReading: url),
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buffer)) != nil, let data = buffer.floatChannelData else { continue }
            let rate = file.processingFormat.sampleRate, channels = Int(file.processingFormat.channelCount), n = Int(buffer.frameLength)
            let mono = (0..<n).map { i in (0..<channels).reduce(Float(0)) { $0 + data[$1][i] } / Float(channels) }
            var tracker = BeatTracker(sampleRate: rate), clock = PhraseClock(), beat = 0.0, dancer = Choreographer(signature: .groove, seed: 7)
            var line = "", kicks = 0, up = false, heard = -1
            let step = Int(rate / 60)
            for (f, start) in stride(from: 0, to: n - step, by: step).enumerated() {
                tracker.process(Array(mono[start..<start + step]))
                let bpm = tracker.beat?.bpm ?? 116, feel = tracker.feel
                beat += bpm / 60 / 60
                clock.advance(beat: beat, bpm: bpm, feel: feel)
                _ = dancer.pose(beat: beat, cue: clock.cue, feel: feel, inSync: false)
                if feel.kick > 0.6, !up { kicks += 1 }
                up = feel.kick > 0.35
                if f % 120 == 0 { line += String(format: " %.1f/%.1f", feel.intensity, feel.punch) }
                if clock.cue.index != heard { heard = clock.cue.index; line += " [\(clock.cue.isDrop ? "DROP " : "")\(dancer.move)]" }
            }
            print(String(format: "%@: %.0fs %.0f bpm (conf %.2f) %d kicks, %d changes\n   ", url.lastPathComponent, Double(n) / rate,
                         tracker.beat?.bpm ?? 0, tracker.beat?.confidence ?? 0, kicks, tracker.feel.sections), line)
        }
    }

    /// A turn, a head-bang, then being whisked to the side and stopped, with hair moving throughout.
    private static func hairStrip(_ stage: StageScene) -> [NSImage] {
        stage.update(.standing, expression: .happy, squash: 0, height: 0, dt: 0)
        var out: [NSImage] = []
        for f in 0..<180 {
            let t = Float(f) / 60
            var pose = t < 1 ? Pose.standing : Move.airGuitar.pose(beat: Double(t) * 2, energy: 1), carried = V3.zero
            if t < 1 { pose.spin = 360 * smooth(t) } else if t > 2 {
                pose = .standing
                if t < 2.5 { carried.x = 3.2 / 60 * sin((t - 2) * 2 * .pi) }
            }
            stage.update(pose, expression: .happy, squash: 0, height: 0, dt: 1 / 60, travel: carried)
            if f % 15 == 10 { out.append(Snapshot.render(stage, side: 460)) }
        }
        return out
    }

    /// `Dancify --portraits <folder>`: gallery pictures for the people from GitHub. Like the other drawing tools, it finds them with `--everybody`.
    private static func portraits(to folder: URL) async {
        for spec in CharacterSpec.realistic + CharacterSpec.hidden {
            guard case let .model(model) = spec.look else { continue }
            do {
                let stage = StageScene(rig: try ModelRig(scene: try await ModelLibrary.scene(model.url)))
                let png = image(stage, spec.signature.pose(beat: 2.25, energy: 0.7), side: 512).tiffRepresentation
                    .flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
                try png?.write(to: folder.appending(path: "\(spec.id).png"))
                print("wrote \(spec.id)")
            } catch { print("\(spec.id): \(error.localizedDescription)") }
        }
    }

    /// `Dancify --render-model <file> <png>`: a model standing, dancing, falling and getting up.
    private static func touches(of file: URL?, to folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var person: StageScene?
        if let file { person = StageScene(rig: try ModelRig(scene: try await ModelLibrary.scene(file))) }
        let name = file?.deletingPathExtension().lastPathComponent ?? "touches"
        for (sheet, spots) in [Array(Spot.allCases.prefix(7)), Array(Spot.allCases.dropFirst(7))].enumerated() {
            var pictures: [NSImage] = []
            for (n, spot) in spots.enumerated() {
                let stage = person ?? StageScene(CharacterSculptor.build(CharacterSpec.roster[[0, 1, 4, 9][n % 4]])), skeleton = stage.rig.skeleton
                var sim = BodySim(skeleton: skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3, facing: spot == .back ? 180 : 0)
                for f in 0..<96 {
                    if f == 8 {
                        let place = spot.example(on: skeleton.solve(sim.pose), headSize: skeleton.headSize), at = sim.screenPoint(place.at), found = sim.spot(place.joint, at: at)
                        if found.spot != spot { print(name, spot, "was taken for", found.spot) }
                        sim.poke(place.joint, at: at)
                    }
                    sim.step(1 / 60, .init())
                    stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60, facing: sim.facing)
                    if f % 12 == 11 { pictures.append(Snapshot.render(stage, side: 440)) }
                }
            }
            save(pictures, columns: 8, side: 300, to: folder.appending(path: "\(name)\(sheet + 1).png"), zoom: 1.2)
        }
    }

    private static func renderModel(_ file: URL, to png: URL) async {
        do {
            let scene = try await ModelLibrary.scene(file)
            // `--head original.glb` is what the wardrobe does with an outfit.
            if let i = CommandLine.arguments.firstIndex(of: "--head"), i + 1 < CommandLine.arguments.count {
                let started = Date(), done = KeptHead.put(from: try await ModelLibrary.scene(URL(fileURLWithPath: CommandLine.arguments[i + 1])), on: scene)
                print(done ? "own head" : "no head", Date().timeIntervalSince(started))
            }
            let rig = try ModelRig(scene: scene)
            let stage = StageScene(rig: rig)
            save(hairStrip(stage), columns: 6, side: 420, to: png.deletingPathExtension().appendingPathExtension("hair.png"), zoom: 1.35)
            // A closer look, all the way round and in poses that stretch the most.
            var close: [NSImage] = []
            for turn in [Float(0), 60, 120, 180, 270] {
                var pose = Pose.standing
                pose.spin = turn
                stage.update(pose, expression: .neutral, squash: 0, height: 0, dt: 0)
                close.append(Snapshot.render(stage, side: 1000))
            }
            for move in [Move.handsUp, .airGuitar, .vogue] {
                stage.update(move.pose(beat: 1.25, energy: 1), expression: .neutral, squash: 0, height: 0, dt: 0)
                close.append(Snapshot.render(stage, side: 1000))
            }
            save(close, columns: 4, side: 640, to: png.deletingPathExtension().appendingPathExtension("close.png"), zoom: 1.35)
            // The face and hair from close by, then the neck while the head goes down and up.
            func closeUp(_ pose: Pose, _ part: NSRect) -> NSImage {
                stage.update(pose, expression: .neutral, squash: 0, height: 0, dt: 0)
                let whole = Snapshot.render(stage, side: 4000)
                return NSImage(size: part.size, flipped: false) { whole.draw(in: $0, from: part.applying(CGAffineTransform(scaleX: whole.size.width / 4000, y: whole.size.height / 4000)), operation: .copy, fraction: 1); return true }
            }
            let faces = [Float(0), 40, 90, 180].map { turn -> NSImage in
                var pose = Pose.standing
                pose.spin = turn
                return closeUp(pose, NSRect(x: 1650, y: 2300, width: 700, height: 700))
            }
            save(faces, columns: 4, side: 700, to: png.deletingPathExtension().appendingPathExtension("face.png"))
            var necks: [NSImage] = []
            for down in [Float(-15), 0, 20, 35] {
                for turn in [Float(0), 40, 90, 180, 300] {
                    var pose = Pose.standing
                    pose.spin = turn
                    pose.neck = .turn(pitch: down * 0.4)
                    pose.head = .turn(pitch: down * 0.6)
                    necks.append(closeUp(pose, NSRect(x: 1750, y: 2250, width: 500, height: 500)))
                }
            }
            save(necks, columns: 5, side: 500, to: png.deletingPathExtension().appendingPathExtension("neck.png"))
            // Clicked on the head, a hand, the middle and a foot; then carried about by the chest.
            var touches: [NSImage] = []
            for joint in [Joint.head, .handL, .chest, .footR] {
                var sim = BodySim(skeleton: rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3)
                for f in 0..<80 {
                    if f == 5 { sim.poke(joint, at: sim.screenPoint(stage.rig.solved[joint])) }
                    sim.step(1 / 60, .init())
                    stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60)
                    if f % 10 == 4 { touches.append(Snapshot.render(stage, side: 420)) }
                }
            }
            var carried = BodySim(skeleton: rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3)
            carried.step(1 / 60, .init())
            stage.update(carried.pose, expression: carried.expression, squash: 0, height: 0, dt: 0)
            var at = carried.screenPoint(stage.rig.solved[.chest])
            carried.grab(.chest, at: at)
            for f in 0..<96 {
                at += SIMD2(f < 30 ? 0 : 16 * sin(Double(f - 30) / 9), f < 30 ? 6 : 0)
                carried.drag(to: at)
                carried.step(1 / 60, .init())
                stage.update(carried.pose, expression: carried.expression, squash: carried.squash, height: carried.height, dt: 1 / 60)
                if f % 12 == 11 { touches.append(Snapshot.render(stage, side: 420)) }
            }
            save(touches, columns: 8, side: 300, to: png.deletingPathExtension().appendingPathExtension("touch.png"), zoom: 1.25)
            // Held by a foot: pulled out to the side, lifted, swung.
            var upside = BodySim(skeleton: rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 0), seed: 3), hanging: [NSImage] = []
            stage.update(.standing, expression: .neutral, squash: 0, height: 0, dt: 0)
            upside.step(1 / 60, .init())
            var hand = upside.screenPoint(stage.rig.solved[.footL])
            upside.grab(.footL, at: hand)
            for f in 0..<240 {
                hand += SIMD2(f > 120 && f < 190 ? 9 * sin(Double(f - 120) / 8) : 0, f < 50 ? 8 : 0)
                let from = upside.position
                upside.drag(to: hand)
                upside.step(1 / 60, .init())
                let moved = (upside.position - from) / upside.camera.pointsPerMetre
                stage.update(upside.pose, expression: upside.expression, squash: 0, height: upside.height, dt: 1 / 60, travel: V3(Float(moved.x), Float(moved.y), 0))
                if f % 20 == 19 { hanging.append(Snapshot.render(stage, side: 700)) }
            }
            save(hanging, columns: 6, side: 420, to: png.deletingPathExtension().appendingPathExtension("upside.png"))
            var frames = [image(stage, .standing)]
            for move in Move.allCases { frames += [0.0, 1.25].map { image(stage, move.pose(beat: $0, energy: 0.8)) } }
            var sim = BodySim(skeleton: rig.skeleton, signature: .groove, camera: StageCamera(side: 420), position: SIMD2(600, 900), seed: 3)
            var world = BodySim.Surroundings()
            world.isDancing = true
            for f in 0..<330 {
                world.beat += 2.0 / 60
                sim.step(1 / 60, world)
                guard f % 30 == 20 else { continue }
                stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: 1 / 60)
                frames.append(Snapshot.render(stage, side: 420))
            }
            save(frames, columns: 8, side: 260, to: png)
        } catch { print("failed: \(error.localizedDescription)") }
    }

    /// `Dancify --capture <folder>`: runs normally, then saves what each of its windows shows.
    static func captureIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--capture"), i + 1 < args.count else { return false }
        let folder = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // `--import <file>` also adds a model, the way the gallery's + button does.
        // With `--library <folder>` it goes there instead of among the user's own.
        let files = args.indices.filter { args[$0] == "--import" && $0 + 1 < args.count }.map { URL(fileURLWithPath: args[$0 + 1]) }
        if !files.isEmpty { Task { try? await Task.sleep(for: .seconds(3)); AppModel.shared.importModels(files) } }
        // `--photo me.jpg` opens the photo sheet with that picture. `--drawings <folder>` also makes the dancer,
        // from front.png, back.png and side.png in there instead of from OpenAI.
        if let i = args.firstIndex(of: "--photo"), i + 1 < args.count {
            let studio = AppModel.shared.studio
            studio.add([URL(fileURLWithPath: args[i + 1])])
            Task {
                try? await Task.sleep(for: .seconds(2))
                studio.showsSheet = true
                guard let i = args.firstIndex(of: "--drawings"), i + 1 < args.count else { return }
                for view in DancerPrompt.View.allCases {
                    let data = try? Data(contentsOf: URL(fileURLWithPath: args[i + 1]).appending(path: "\(view.rawValue).png"))
                    PretendOpenAI.script.withLock { $0.drawings[view] = data; $0.delay = 3 }
                }
                studio.pretend()
                studio.name = "Trial"
                studio.start(AppModel.shared.addFromPhoto)
            }
        }
        // `--wardrobe 6` opens the wardrobe of the first dancer in the library after so many seconds. With `--tailor` it also makes
        // them an outfit, from pictures of themselves in place of OpenAI's drawings. `--clip 6` opens the clip maker, and `--film <folder>` also films.
        func seconds(_ name: String) -> Double? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } }
        if let wait = seconds("--wardrobe") { Task {
            let app = AppModel.shared
            try? await Task.sleep(for: .seconds(wait))
            guard let mine = app.imported.first else { return }
            app.openWardrobe(mine.id)
            guard args.contains("--tailor"), let rig = try? ModelRig(scene: await ModelLibrary.scene(mine.url)) else { return }
            let drawings = ReferenceShots.take(rig)
            PretendOpenAI.script.withLock { $0.drawings = drawings; $0.delay = 2 }
            app.studio.pretend()
            try? await Task.sleep(for: .seconds(1))
            app.tailor.wish = Tailor.ideas[0].wish
            app.makeOutfit()
        } }
        // `--get 4` clicks on everybody who has to be downloaded after so many seconds. `--dancers <folder>` has them come from there.
        if let wait = seconds("--get") { Task {
            try? await Task.sleep(for: .seconds(wait))
            for spec in AppModel.shared.people { AppModel.shared.download(spec.id) }
        } }
        // `--secret 3,20` types the secret word in the gallery at those seconds.
        if let i = args.firstIndex(of: "--secret"), i + 1 < args.count {
            for at in args[i + 1].split(separator: ",").compactMap({ Double($0) }) { Task {
                try? await Task.sleep(for: .seconds(at))
                guard let window = NSApp.windows.first(where: { $0.title == "Dancify" }) else { return }
                for letter in SecretWord.word {
                    guard let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                     characters: String(letter), charactersIgnoringModifiers: String(letter), isARepeat: false, keyCode: 0) else { continue }
                    NSApp.postEvent(key, atStart: false)
                }
            } }
        }
        if let wait = seconds("--clip") { Task {
            try? await Task.sleep(for: .seconds(wait))
            AppModel.shared.openClipMaker(CharacterSpec.roster[0].id)
        } }
        // `--film <folder>` films a short clip of every kind, with every background.
        if let i = args.firstIndex(of: "--film"), i + 1 < args.count { Task {
            let folder = URL(fileURLWithPath: args[i + 1])
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (n, backdrop) in Backdrop.allCases.enumerated() {
                let maker = ClipMaker(CharacterSpec.roster[n], bpm: 120), started = Date()
                guard let stage = try? await AppModel.shared.stage(for: maker.spec) else { continue }
                maker.open(stage)
                maker.backdrop = backdrop; maker.seconds = 8
                maker.kind = n == 1 ? .gif : .video; maker.shape = n == 1 ? .square : .tall
                do {
                    let file = try await maker.film(), to = folder.appending(path: "\(backdrop.rawValue).\(file.pathExtension)")
                    try? FileManager.default.removeItem(at: to)
                    try FileManager.default.moveItem(at: file, to: to)
                    print("filmed \(to.lastPathComponent), \(maker.frames) frames in \(Date().timeIntervalSince(started)) s")
                } catch { print("failed:", error.localizedDescription) }
                maker.close()
            }
        } }
        if args.contains("--party") { AppModel.shared.partyLights = true; AppModel.shared.danceMode = .always }
        // `--line-up 8` presses that button after so many seconds.
        if let i = args.firstIndex(of: "--line-up"), i + 1 < args.count, let wait = Double(args[i + 1]) { Task { try? await Task.sleep(for: .seconds(wait)); AppModel.shared.lineUp() } }
        // `--lets-dance 6` has somebody call the others after so many seconds, as soon as they can.
        if let wait = seconds("--lets-dance") { Task {
            try? await Task.sleep(for: .seconds(wait))
            // Right after dropping in they may be busy with each other.
            while !AppModel.shared.onStage.contains(where: AppModel.shared.startDancing) { try? await Task.sleep(for: .seconds(0.25)) }
            print("called at \(Date().timeIntervalSince(started)) s")
        } }
        // `--spin 6` has two of them spin around together after so many seconds.
        if let i = args.firstIndex(of: "--spin"), i + 1 < args.count, let wait = Double(args[i + 1]) { Task {
            for id in CharacterSpec.roster.prefix(2).map(\.id) { await AppModel.shared.add(id) }
            try? await Task.sleep(for: .seconds(wait))
            AppModel.shared.meet(CharacterSpec.roster[0].id, .whirl)
        } }
        // `--bump 6` has one dancer walk through another after so many seconds, and back again ten seconds later: hands up first, then a spin.
        if let i = args.firstIndex(of: "--bump"), i + 1 < args.count, let wait = Double(args[i + 1]) { Task {
            let app = AppModel.shared
            for id in CharacterSpec.roster.prefix(2).map(\.id) { await app.add(id) }
            try? await Task.sleep(for: .seconds(wait))
            let pair = CharacterSpec.roster.prefix(2).compactMap { app.dancers[$0.id] }
            guard pair.count == 2 else { return }
            let from = pair[0].centreX
            pair[0].move(to: pair[1].centreX + (pair[1].centreX > from ? 200 : -200))
            try? await Task.sleep(for: .seconds(10))
            pair[0].move(to: from)
        } }
        // `--pile-up 6` has one do push-ups after so many seconds, and drops a second on them and a third on that one's shoulders.
        if let wait = seconds("--pile-up") { Task {
            let app = AppModel.shared, ids = CharacterSpec.roster.prefix(3).map(\.id)
            for id in ids { await app.add(id) }
            try? await Task.sleep(for: .seconds(wait))
            app.dancers[ids[0]]?.follow(.start(.pushUps), asked: true)
            for (id, high) in [(ids[1], 1.6), (ids[2], 3.0)] {
                try? await Task.sleep(for: .seconds(2.5))
                if let below = app.dancers[ids[0]] { app.dancers[id]?.dangle(x: below.centreX + 20, high: high) }
            }
        } }
        // `--troupe 3` has that many on the desktop.
        if let i = args.firstIndex(of: "--watch"), i + 1 < args.count { AppModel.shared.news.add(app: args[i + 1]) }
        if let down = seconds("--scroll") { Task {
            try? await Task.sleep(for: .seconds(6))
            func scroll(_ v: NSView) { if let s = v as? NSScrollView { s.contentView.scroll(to: NSPoint(x: 0, y: down)); s.reflectScrolledClipView(s.contentView) } else { v.subviews.forEach(scroll) } }
            NSApp.windows.filter { $0.title.contains("Settings") }.compactMap(\.contentView).forEach(scroll)
        } }
        if let wait = seconds("--claude") { Task {
            try? await Task.sleep(for: .seconds(wait))
            AppModel.shared.news.pretend([
                SessionEvent("PermissionRequest", session: "a", folder: "/Projects/Dancify", tool: "Bash", from: .codex),
                SessionEvent("Stop", session: "b", folder: "/Projects/Website", lastMessage: "**All 114 tests pass.** The new checkout page is ready for you to try on the test server, with the wording you asked for."),
            ])
        } }
        // `--focus 4` starts the timer after so many seconds, with a second for every minute: 15 of work, and then 10 of break.
        if let wait = seconds("--focus") { Task {
            let focus = AppModel.shared.focus
            focus.minute = 1; focus.length = 15; focus.rest = 10
            try? await Task.sleep(for: .seconds(wait))
            focus.start()
        } }
        // `--remind 4` has a meeting coming up and a new version out.
        if let wait = seconds("--remind") { Task {
            try? await Task.sleep(for: .seconds(wait))
            let app = AppModel.shared, review = Meeting(id: "m", title: "Design review", start: .now + 290, link: URL(string: "https://meet.google.com/abc-defg-hij"))
            app.updates.hear(UpdateCheck.Release(tag: "v99.0", page: URL(string: "https://github.com/alimardani94/dancify/releases/tag/v99.0")!))
            app.meetings.onDue(review, .soon)
            try? await Task.sleep(for: .seconds(10))
            app.meetings.onDue(review, .now)
        } }
        if let count = seconds("--troupe") { Task { for spec in CharacterSpec.roster.prefix(Int(count)) { await AppModel.shared.add(spec.id) } } }
        if args.contains("--closed") { Task { try? await Task.sleep(for: .seconds(2)); NSApp.windows.filter { $0.title == "Dancify" }.forEach { $0.close() } } }
        if args.contains("--always") { AppModel.shared.danceMode = .always }
        // `--reopen 5` closes the gallery after so many seconds, and opens the app again two seconds later.
        if let i = args.firstIndex(of: "--reopen"), i + 1 < args.count, let wait = Double(args[i + 1]) { Task {
            try? await Task.sleep(for: .seconds(wait))
            NSApp.windows.filter { $0.title == "Dancify" }.forEach { $0.close() }
            try? await Task.sleep(for: .seconds(2))
            _ = NSApp.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: true)
        } }
        // `--times 6,12` takes the pictures at those seconds instead of once.
        let times = args.firstIndex(of: "--times").flatMap { $0 + 1 < args.count ? args[$0 + 1].split(separator: ",").compactMap { Double($0) } : nil } ?? [9]
        Task {
          var now = 0.0
          for time in times {
            try? await Task.sleep(for: .seconds(time - now))
            now = time
            let mark = times.count > 1 ? "t\(Int(time))-" : ""
            for (n, window) in NSApp.windows.enumerated() where window.isVisible {
                guard let view = window.contentView, view.bounds.width > 100 || window.className.contains("StatusBar") else { continue }
                let rep: NSBitmapImageRep?
                if let stage = view as? StageCanvas {
                    rep = stage.picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
                } else if let scene = view as? SCNView {
                    rep = scene.snapshot().tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
                } else {
                    let frame = view.superview ?? view
                    rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)
                    if let rep {
                        frame.cacheDisplay(in: frame.bounds, to: rep)
                        // Metal draws past that.
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                        for scene in stages(in: frame) { scene.snapshot().draw(in: scene.convert(scene.bounds, to: nil)) }
                        NSGraphicsContext.restoreGraphicsState()
                    }
                }
                try? rep?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(mark)window\(n).png"))
            }
            // All of them the way they stand on the desktop.
            let cast = AppModel.shared.dancers.values.map(\.picture).sorted { $0.order > $1.order }
            if let all = cast.map(\.frame).reduce(nil, { a, b in a.map { $0.union(b) } ?? b }) {
                let picture = NSImage(size: all.size, flipped: false) { rect in
                    NSColor(white: 0.8, alpha: 1).setFill(); rect.fill()
                    for c in cast { c.image.draw(in: c.frame.offsetBy(dx: -all.minX, dy: -all.minY)) }
                    return true
                }
                try? picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(mark)desktop.png"))
            }
            try? "music: \(AppModel.shared.music.status)\nstage: \(AppModel.shared.onStage)\ndances: \(AppModel.shared.dances.map(\.name))\nplaces: \(AppModel.shared.places)\nicons: \(AppModel.shared.icons.status) \(AppModel.shared.icons.icons)\ndoing: \(AppModel.shared.dancers.map { "\($0.key): \($0.value.doing)" })\nbubble: \(AppModel.shared.bubble.status)\nshout: \(AppModel.shared.shout.status)\npause: \(AppModel.shared.pause.map { "\($0)" } ?? "none")\nerror: \(AppModel.shared.importError ?? "none")".write(to: folder.appending(path: "\(mark)status.txt"), atomically: true, encoding: .utf8)
          }
        }
        return true
    }

    private static func stages(in view: NSView) -> [SCNView] { view.subviews.flatMap { ($0 as? SCNView).map { [$0] } ?? stages(in: $0) } }

    /// Trial runs don't depend on what is in front. `--away 5,12` works in another app between those seconds; `--away real` looks at the real one.
    private static let started = Date()
    static var pretendsToWork: Bool? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--away"), i + 1 < args.count else { return isCapturing ? false : nil }
        let times = args[i + 1].split(separator: ",").compactMap { Double($0) }, now = Date().timeIntervalSince(started)
        return times.count == 2 ? now >= times[0] && now < times[1] : nil
    }

    static var isCapturing: Bool { CommandLine.arguments.contains("--capture") }
    /// `--hat party` puts one on for a trial run, whatever the date.
    static var hat: Hat? { CommandLine.arguments.contains("--hat") ? Hat.allCases.first { CommandLine.arguments.contains("\($0)") } : nil }
    /// `--deaf` leaves the sound alone, so a copy that is new to macOS doesn't stop to ask for it.
    static var isDeaf: Bool { CommandLine.arguments.contains("--deaf") }
    /// `--no-windows` climbs icons even when something covers them.
    static var ignoresWindows: Bool { CommandLine.arguments.contains("--no-windows") }

    private static func image(_ stage: StageScene, _ pose: Pose, side: CGFloat = 420) -> NSImage {
        stage.update(pose, expression: .happy, squash: 0, height: 0, dt: 0)
        return Snapshot.render(stage, side: side)
    }

    private static func save(_ images: [NSImage], columns: Int, side: CGFloat, to url: URL, zoom: CGFloat = 1) {
        let rows = (images.count + columns - 1) / columns
        let w = Int(side) * columns, h = Int(side) * rows
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(white: 0.80, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        for (i, image) in images.enumerated() {
            image.draw(in: NSRect(x: CGFloat(i % columns) * side, y: CGFloat(rows - 1 - i / columns) * side, width: side, height: side),
                       from: NSRect(x: image.size.width * (1 - 1 / zoom) / 2, y: image.size.height * (1 - 1 / zoom) * 0.35,
                                    width: image.size.width / zoom, height: image.size.height / zoom),
                       operation: .sourceOver, fraction: 1)
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote \(url.path)")
    }
}

extension Spot {
    /// A place that belongs to it, on the dancer's own left, and the part of the body it is on.
    func example(on body: SolvedPose, headSize: Float) -> (joint: Joint, at: V3) {
        func head(_ up: Float) -> V3 { body[.head] + body.rotation[Joint.head.rawValue].act(V3(0.02, up * headSize, 0)) }
        func torso(_ up: Float, _ out: Float) -> V3 { mix(body[.hips], body[.neck], t: up) + (body[.armL] - body[.armR]) * out }
        return switch self {
        case .crown: (.head, head(0.27))
        case .face: (.head, head(0.10))
        case .shoulder: (.armL, body[.armL])
        case .arm: (.armL, mix(body[.armL], body[.foreL], t: 0.7))
        case .hand: (.handL, body[.handL])
        case .chest: (.chest, torso(0.75, 0.1))
        case .belly: (.chest, torso(0.38, 0.05))
        case .waist: (.chest, torso(0.38, 0.38))
        case .back: (.chest, torso(0.6, 0.1))
        case .hips: (.chest, torso(0, 0.2))
        case .thigh: (.shinL, mix(body[.legL], body[.shinL], t: 0.45))
        case .knee: (.shinL, body[.shinL])
        case .foot: (.footL, body[.footL])
        }
    }
}
#endif
