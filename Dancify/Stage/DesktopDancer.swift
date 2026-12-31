import AppKit
import SceneKit
import simd

/// A dancer in their own transparent window. Only the body catches clicks; everything
/// around it passes straight through to whatever is underneath.
@MainActor
final class DesktopDancer: NSObject {
    private var spec: CharacterSpec
    private var stage: StageScene
    private let panel: DancerPanel
    private let view: DancerView
    private unowned let model: AppModel
    private var sim: BodySim
    private var isHeld = false
    /// Where the dancer was when last drawn, so hair can trail behind when they are carried.
    private var drawnAt: SIMD2<Double>?
    private var wasInFront = false
    /// Pressed, but not yet clearly a drag: a quick click is only a poke.
    private var gestures = PointerGestures()
    private var clickedAt = -1.0
    private var isDancing = false
    private var cue = 0
    private var pressed: (joint: Joint, at: SIMD2<Double>, since: Double)?
    /// Cursor position while turning with Option-drag.
    private var turningFrom: Double?
    private var turnedAt = 0.0

    /// Chosen by the user. What is on screen can be smaller, while the dancer is out of the way.
    private var fullSize: Double
    private var scale = 1.0
    private var outing: Outing?

    /// A walk to a corner of the screen, getting smaller on the way, and back again.
    private struct Outing {
        let home: SIMD2<Double>
        var corner: Double, small: Double, isReturning = false
    }

    var id: String { spec.id }
    /// How many pictures a second are enough.
    static let calmRate = 20
    var isCalm: Bool { sim.isCalm && !isHeld && pressed == nil && turningFrom == nil && outing == nil && !stage.isRaining }
    var isSeen: Bool { panel.occlusionState.contains(.visible) || Self.drawsUnseen }
    /// Seconds since the last picture, and whether there is a new one to draw.
    private var undrawn = 0.0
    private var isDue = false
    var centreX: Double { sim.position.x }
    /// Where the dancer belongs, even when out of the way for now.
    var homeX: Double { outing?.home.x ?? sim.position.x }
    /// Held, falling or getting up, rather than dancing on the spot.
    var isMovingFast: Bool { sim.state != .grounded || sim.isTurning || sim.isWithPartner || sim.isClimbing || sim.isGuarding || pressed != nil }

    init(_ spec: CharacterSpec, stage: StageScene, size: Double, onTop: Bool, facing: Float, model: AppModel) {
        self.spec = spec
        self.stage = stage
        self.model = model
        fullSize = size
        let camera = StageCamera(side: Self.side(size))
        sim = BodySim(
            skeleton: stage.rig.skeleton, signature: spec.signature, camera: camera, position: .zero,
            seed: UInt64.random(in: 1...10_000), facing: facing)
        let rect = NSRect(x: 0, y: 0, width: camera.side, height: camera.side)
        panel = DancerPanel(rect)
        view = DancerView(frame: rect)
        super.init()

        view.show(stage)
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityLabel("\(spec.name), dancing")
        view.dancer = self
        panel.contentView = view
        setOnTop(onTop)
    }

    /// Window side for a dancer of the given height (an average body is 1.63 m tall).
    private static func side(_ size: Double) -> Double { (size / 1.63 * Double(StageCamera.span)).rounded() }

    // MARK: Changing

    /// A new name or favourite move.
    func become(_ spec: CharacterSpec) {
        self.spec = spec
        sim.become(stage.rig.skeleton, signature: spec.signature)
        view.setAccessibilityLabel("\(spec.name), dancing")
    }

    /// Other clothes, shown off right away.
    func change(into spec: CharacterSpec, stage: StageScene) {
        self.stage = stage
        stage.hat = hat
        view.show(stage)
        become(spec)
        stage.celebrate()
        if sim.isFree { show(.vogue) }
    }

    /// Can drop what they are doing, rather than leave a partner standing.
    var canAnnounce: Bool { !isHeld && sim.isGrounded && !sim.isWithPartner && !sim.isGuarding && sim.injury == nil && sim.ride == nil }

    /// Draws attention to what they have to say.
    func announce(_ notice: Notice) {
        switch notice.reason { case .finished, .focusOver: stage.celebrate(); default: break }
        guard canAnnounce else { return }
        sim.ask(notice.isUrgent ? .knock : .wave, isDancing: false)
    }

    /// Hands up, for good news.
    func cheer() { if sim.isFree { sim.ask(.perform(.handsUp), isDancing: false) } }

    /// For a special day.
    var hat: Hat? { didSet { stage.hat = hat } }

    /// Takes a speech bubble along, just over the head.
    func carry(_ bubble: SpeechBubble) {
        bubble.follow(overhead, on: screen(under: sim.position).visibleFrame)
    }
    func carry(_ bubble: ShoutBubble) { bubble.follow(overhead, on: screen(under: sim.position).visibleFrame) }
    private var overhead: SIMD2<Double> { sim.screenPoint(stage.rig.solved[.head]) + SIMD2(0, 0.47 * sim.camera.pointsPerMetre) }

    /// Can get the others to dance, and drop what they are doing for it.
    var canInvite: Bool { canAnnounce && !sim.isCarrying && !sim.isPerched && !sim.isClimbing && outing == nil }
    /// On their feet and in view, so that it looks like their own idea.
    var feelsLikeDancing: Bool { canInvite && !sim.isAsked && !sim.isLying && sim.chair < 0.02 && sim.walkingTo == nil && pressed == nil && isSeen }
    var isInviting: Bool { sim.errand == .pastime(.invite) }
    func invite() { sim.ask(.invite, isDancing: false) }

    func show(_ move: Move) { sim.ask(.perform(move), isDancing: isDancing) }

    // MARK: Lifecycle

    /// Drops in from the top of the screen at the emptiest spot.
    func enter(avoiding others: [Double]) {
        let screen = Self.screenUnderMouse().visibleFrame
        let margin = 0.45 * sim.camera.pointsPerMetre
        let slots = stride(from: screen.minX + margin, through: max(screen.minX + margin, screen.maxX - margin), by: 24)
        let centre = screen.midX
        let best = slots.max { a, b in room(a, others, centre) < room(b, others, centre) } ?? centre
        sim.position = SIMD2(best, screen.maxY - 0.6 * sim.camera.pointsPerMetre)
        sim.makeEntrance()
        place()
        panel.orderFrontRegardless()
    }

    private func room(_ x: Double, _ others: [Double], _ centre: Double) -> Double {
        // Far from everyone else first, then close to the middle.
        min(others.map { abs($0 - x) }.min() ?? 1e6, 2.2 * sim.camera.pointsPerMetre) - abs(x - centre) * 0.08
    }

    func close() {
        if isHeld { NSCursor.pop() }
        view.show(nil)
        panel.orderOut(nil)
        panel.close()
    }

    func setHidden(_ hidden: Bool) {
        if hidden { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    func setOnTop(_ onTop: Bool) {
        panel.level = onTop ? .statusBar : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    func resize(_ size: Double) {
        fullSize = size
        applySize()
    }

    private func applySize() {
        sim.camera = StageCamera(side: Self.side(fullSize * scale))
        place()
    }

    /// Off to a corner, out of the way.
    func makeRoom(at x: Double, scale small: Double) {
        outing = Outing(home: outing?.home ?? sim.position, corner: x, small: small)
    }

    /// Back to where they were, at full size.
    func comeBack() { outing?.isReturning = true }

    /// Keeps at it, so somebody who is being carried or getting up sets off as soon as they can.
    private func carryOn(_ dt: Double, floor: Double) {
        guard let trip = outing, sim.isGrounded, !isHeld, pressed == nil else { return }
        let goal = trip.isReturning ? trip.home.x : trip.corner, left = abs(goal - sim.position.x)
        if left > 2, sim.walkingTo != goal { sim.move(to: goal) }
        // Smaller the nearer to the corner, but never in a jump.
        let far = max(40, abs(trip.home.x - trip.corner)), away = min(1, abs(sim.position.x - trip.home.x) / far)
        let share = left <= 2 ? (trip.isReturning ? 0 : 1) : away, wanted = 1 - (1 - trip.small) * share
        let step = min(max(wanted - scale, -dt * 0.9), dt * 0.9)
        if abs(step) > 1e-4 { scale += step; applySize() }
        if sim.isHeldUp { sim.rest(at: trip.home.y + (floor - trip.home.y) * share) }
        if trip.isReturning, left <= 2, abs(scale - 1) < 1e-3 {
            scale = 1
            applySize()
            outing = nil
        }
    }

    #if DEBUG
    private static let drawsUnseen = CommandLine.arguments.contains("--timer")
    #else
    private static let drawsUnseen = false
    #endif

    func move(to x: Double) { sim.move(to: x) }
    var isStanding: Bool { sim.isStanding }
    var floor: Double { sim.position.y }
    var metre: Double { sim.camera.pointsPerMetre }

    // MARK: Without music

    #if DEBUG
    /// For trial runs: lets go of them somewhere in the air.
    func dangle(x: Double, high: Double) { sim.position = SIMD2(x, floor + high * metre) }
    var picture: (image: NSImage, frame: NSRect, order: Int) { (view.picture, panel.frame, depth) }
    /// How many windows are in front of this one.
    private var depth: Int {
        let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return all.firstIndex { $0[kCGWindowNumber as String] as? Int == panel.windowNumber } ?? -1
    }
    /// For trial runs.
    var doing: String { "\(sim.position) \(sim.errand.map { "\($0)" } ?? "nothing"), guarding: \(sim.isGuarding), injury: \(sim.injury.map { "\($0)" } ?? "none"), in front: \(sim.isInFront.map { "\($0)" } ?? "-"), window: \(depth), perched: \(sim.isPerched), \(perches.count) perches" }
    #endif

    /// Files and folders within reach, on the screen this one is on.
    var perches: [Perch] = []

    var idle: IdleDirector.Dancer {
        IdleDirector.Dancer(id: spec.id, position: sim.position, pointsPerMetre: sim.camera.pointsPerMetre,
                            isFree: sim.isFree && !sim.isCarrying && turningFrom == nil, isStanding: sim.isStanding && !sim.isCarrying, isWithPartner: sim.isWithPartner, isBusy: sim.errand != nil && !sim.isCarrying && sim.ride == nil,
                            isPerched: sim.isPerched, isCramped: sim.perch?.canStand == false, perches: perches)
    }

    /// For noticing when dancers run into each other.
    var body: Bumps.Body {
        let footing: Bumps.Footing = switch sim.state {
        case .grounded: sim.isLying ? .floor : .feet
        case .held: .held
        case .falling, .landing: .air
        case .crashed, .gettingUp: .floor
        }
        return Bumps.Body(id: spec.id, position: sim.position, metre: metre, footing: footing, isWalking: sim.walkingTo != nil, isGuarding: sim.isGuarding, isWithPartner: sim.isWithPartner,
                          isHurt: sim.injury != nil, isOutOfReach: outing != nil || sim.isPerched || sim.isClimbing || sim.ride != nil || sim.isAiming || sim.isCarrying)
    }

    // MARK: On top of each other

    /// Where another dancer can land on this one.
    var mount: Mount? { sim.mount(spec.id) }
    /// Whom they are on.
    var rides: String? { sim.ride?.mount.id }
    /// Has to know what is below.
    var needsMounts: Bool { sim.ride != nil || !sim.isGrounded }
    func carry(_ force: Float) { sim.carry(force) }
    /// Sitting on somebody they are in front, and on the shoulders behind the head.
    func stack(on other: DesktopDancer) {
        guard let kind = sim.ride?.mount.kind, panel.isVisible, other.panel.isVisible else { return }
        panel.order(kind == .back ? .above : .below, relativeTo: other.panel.windowNumber)
    }
    func bump(from side: Float, shove: Double, returns: Bool) { sim.bump(from: side, shove: shove, returns: returns) }
    func rebound(from side: Float) { sim.rebound(from: side) }

    func follow(_ order: IdleDirector.Order, asked: Bool = false) {
        switch order {
        case let .walk(to): sim.begin(.walk(to: to), asked: asked)
        case let .start(pastime): sim.begin(.pastime(pastime), asked: asked)
        case let .climb(perch): sim.begin(.climb(perch), asked: asked)
        case .hopDown: sim.hopDown()
        case .goHome: sim.goHome()
        case .stop: sim.stopErrand()
        }
    }

    // MARK: Per frame

    func tick(_ dt: Double, music: MusicListener, dances: [RecordedDance], isDancing: Bool, inSync: Bool, gravity: Bool, hasLights: Bool, mounts: [Mount], isCarrying: Bool) {
        self.isDancing = isDancing
        sim.isCarrying = isCarrying
        let screens = NSScreen.screens
        let here = screen(under: sim.position)
        let world = BodySim.Surroundings(
            beat: music.beat, isDancing: isDancing, feel: music.feel, cue: music.cue, bpm: music.bpm, inSync: inSync, dances: dances,
            floorY: here.visibleFrame.minY,
            minX: Double(screens.map(\.frame.minX).min() ?? here.frame.minX),
            maxX: Double(screens.map(\.frame.maxX).max() ?? here.frame.maxX),
            gravity: gravity, perches: perches, mounts: mounts)
        if let p = pressed {
            if NSEvent.pressedMouseButtons & 1 == 0 {
                pressed = nil
                let now = CACurrentMediaTime()
                if now - clickedAt < 0.4 { sim.ask(.highFive, isDancing: isDancing); clickedAt = -1 } else { sim.poke(p.joint, at: p.at); clickedAt = now }
            } else if simd_distance(p.at, Self.mouse) > 4 || CACurrentMediaTime() - p.since > 0.22 {
                pressed = nil
                isHeld = true
                sim.grab(p.joint, at: p.at)
                NSCursor.closedHand.push()
            }
        }
        let reach = 1.6 * sim.camera.pointsPerMetre, head = sim.position + SIMD2(0, 1.4 * sim.camera.pointsPerMetre)
        sim.pointer = simd_distance(Self.mouse, head) < reach ? Self.mouse : nil
        let isIdleHand = !isHeld && pressed == nil && turningFrom == nil && NSEvent.pressedMouseButtons == 0
        let waved = gestures.update(Self.mouse, metre: sim.camera.pointsPerMetre, isOnHead: isIdleHand && sim.pointer != nil && joint(at: Self.mouse) == .head,
                                    isNear: isIdleHand && sim.pointer != nil, dt)
        sim.isStroked = gestures.isStroking
        if waved, sim.errand == nil { sim.ask(.wave, isDancing: isDancing) }
        if isHeld {
            sim.drag(to: Self.mouse)
            // The button can come up without us hearing about it (Mission Control, for one).
            if NSEvent.pressedMouseButtons & 1 == 0 {
                isHeld = false
                NSCursor.pop()
                sim.release(world)
            }
        }
        if let from = turningFrom {
            sim.turn(by: Float(Self.mouse.x - from) * 0.7)
            turningFrom = NSEvent.pressedMouseButtons & 1 == 0 ? nil : Self.mouse.x
            turnedAt = CACurrentMediaTime()
            if turningFrom == nil { model.remember(facing: sim.restingFacing, for: spec.id) }
        }
        carryOn(dt, floor: world.floorY)
        sim.step(Float(dt), world)
        if let landed = sim.landedOn { model.land(self, on: landed.id, force: landed.force) }

        // Nobody sees a dancer who is completely behind other windows, so don't draw them.
        undrawn += dt
        if isSeen || drawnAt == nil, !isCalm || drawnAt == nil || undrawn > 0.99 / Double(Self.calmRate) {
            isDue = true
            let moved = (sim.position - (drawnAt ?? sim.position)) / sim.camera.pointsPerMetre
            drawnAt = sim.position
            // Their shadow would hang in the air.
            stage.hidesFloor = sim.ride != nil
            stage.party = hasLights && isDancing ? PartyBeat(beat: music.beat, kick: music.feel.kick) : nil
            if music.cue.index != cue {
                cue = music.cue.index
                if hasLights, isDancing, music.cue.isDrop { stage.celebrate() }
            }
            stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: Float(min(undrawn, 0.1)),
                         chair: sim.chair, prop: sim.prop, facing: sim.facing, travel: V3(Float(moved.x), Float(moved.y), 0), injury: sim.injury)
            undrawn = 0
        }
        // Spinning around together, each passes in front of the other in turn.
        if sim.isInFront == true, !wasInFront { panel.orderFrontRegardless() }
        wasInFront = sim.isInFront ?? wasInFront && sim.isWithPartner
        place()

        // Keep hold for a moment after turning: the body may have swung out from under the cursor.
        if !isHeld, pressed == nil { panel.ignoresMouseEvents = joint(at: Self.mouse) == nil && CACurrentMediaTime() - turnedAt > 0.5 }
    }

    /// Draws what `tick` has prepared.
    func paint() { if isDue { isDue = false; view.draw() } }

    private func place() {
        let origin = sim.position - sim.camera.floorPoint
        let rect = NSRect(x: origin.x.rounded(), y: origin.y.rounded(), width: sim.camera.side, height: sim.camera.side)
        if rect.size != panel.frame.size { panel.setFrame(rect, display: true) } else if rect.origin != panel.frame.origin { panel.setFrameOrigin(rect.origin) }
    }

    private func screen(under p: SIMD2<Double>) -> NSScreen {
        let screens = NSScreen.screens
        let y = p.y + 0.8 * sim.camera.pointsPerMetre
        return screens.first { $0.frame.contains(NSPoint(x: p.x, y: y)) }
            ?? screens.min { distance($0, p) < distance($1, p) } ?? NSScreen.main ?? NSScreen()
    }

    private func distance(_ s: NSScreen, _ p: SIMD2<Double>) -> Double {
        let f = s.frame
        return hypot(max(f.minX - p.x, 0, p.x - f.maxX), max(f.minY - p.y, 0, p.y - f.maxY))
    }

    private static var mouse: SIMD2<Double> { SIMD2(NSEvent.mouseLocation.x, NSEvent.mouseLocation.y) }
    private static func screenUnderMouse() -> NSScreen {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen()
    }

    // MARK: Mouse

    /// The body part under a screen point, if any.
    private func joint(at point: SIMD2<Double>) -> Joint? {
        guard panel.frame.contains(NSPoint(x: point.x, y: point.y)) else { return nil }
        let s = stage.rig.solved
        let body = stage.rig.skeleton
        let k = body.limbSize
        let headTop = s[.head] + s.rotation[Joint.head.rawValue].act(V3(0, 0.30 * body.headSize, 0))
        let bones: [(Joint, V3, V3, Float)] = [
            (.head, s[.head], headTop, 0.17 * body.headSize),
            (.chest, s[.hips], s[.neck], 0.15 * body.bellySize),
            (.armL, s[.armL], s[.foreL], 0.07 * k), (.handL, s[.foreL], s[.handL], 0.08),
            (.armR, s[.armR], s[.foreR], 0.07 * k), (.handR, s[.foreR], s[.handR], 0.08),
            (.shinL, s[.legL], s[.shinL], 0.09 * k), (.footL, s[.shinL], s[.footL], 0.10),
            (.shinR, s[.legR], s[.shinR], 0.09 * k), (.footR, s[.shinR], s[.footR], 0.10),
        ]
        var best: (Joint, Double)?
        for (joint, a, b, radius) in bones {
            let p = sim.screenPoint(a), q = sim.screenPoint(b)
            let d = q - p
            let t = min(max(dot(point - p, d) / max(length_squared(d), 1e-6), 0), 1)
            let depth = length(point - p - d * t) / (Double(radius) * sim.camera.pointsPerMetre)
            if depth < 1, depth < best?.1 ?? 1 { best = (joint, depth) }
        }
        return best?.0
    }

    fileprivate func turn(by degrees: Double) {
        sim.turn(by: Float(degrees))
        turnedAt = CACurrentMediaTime()
        model.remember(facing: sim.restingFacing, for: spec.id)
    }

    fileprivate func beginTurning() { if !isHeld { turningFrom = Self.mouse.x } }

    fileprivate func mouseDown() {
        guard !isHeld, pressed == nil, turningFrom == nil, let joint = joint(at: Self.mouse) else { return }
        panel.orderFrontRegardless()
        model.restack()
        pressed = (joint, Self.mouse, CACurrentMediaTime())
    }

    func dropFromTop() {
        guard !isHeld else { return }
        let top = screen(under: sim.position).visibleFrame.maxY
        sim.position.y = top - 1.2 * sim.camera.pointsPerMetre
        place()
        // Being off the floor is all it takes; the simulation notices and lets them fall.
    }

    fileprivate func menu() -> NSMenu {
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self
            menu.addItem(i)
        }
        menu.addItem(.sectionHeader(title: spec.name))
        item("Change Move", #selector(changeMove))
        item("Drop from Top", #selector(dropAction))
        menu.addItem(.separator())
        func ask(_ title: String, _ pastime: Pastime, in menu: NSMenu) {
            let i = NSMenuItem(title: title, action: #selector(askAction), keyEquivalent: "")
            i.target = self
            i.representedObject = pastime
            menu.addItem(i)
        }
        item("Let’s Dance", #selector(letsDanceAction))
        menu.items.last?.isEnabled = model.canStartDancing && canInvite
        for pastime in [Pastime.highFive, .wave, .bow] { ask(pastime.title, pastime, in: menu) }
        let alone = NSMenu(), passing = NSMenuItem(title: "Pass the Time", action: nil, keyEquivalent: "")
        for pastime in Pastime.alone { ask(pastime.title, pastime, in: alone) }
        passing.submenu = alone
        menu.addItem(passing)
        let moves = NSMenu()
        // One submenu for each style; a move that suits several is in all of them.
        for style in MusicStyle.allCases {
            let own = NSMenu(), i = NSMenuItem(title: style.title, action: nil, keyEquivalent: "")
            let named = Set(MusicStyle.allCases.filter { $0 != .general }.flatMap(\.moves))
            for move in style.moves where style != .general || !named.contains(move) { ask(move.title, .perform(move), in: own) }
            i.submenu = own
            moves.addItem(i)
        }
        let show = NSMenuItem(title: "Show Me", action: nil, keyEquivalent: "")
        show.submenu = moves
        menu.addItem(show)
        menu.autoenablesItems = false
        for (title, kind) in [("Pick a Fight", Pastime.Meeting.fight), ("Scare Someone", .scare), ("Blow a Kiss", .kiss), ("Have a Chat", .chat), ("Spin Around Together", .whirl)] {
            item(title, #selector(meetAction))
            menu.items.last?.representedObject = kind
            menu.items.last?.isEnabled = model.canMeet
        }
        if sim.isPerched || sim.ride != nil { item("Hop Down", #selector(hopDownAction)) } else if model.climbsIcons {
            item("Climb Onto a File", #selector(climbAction))
            menu.items.last?.isEnabled = !perches.isEmpty && sim.isStanding
        }
        menu.addItem(.separator())
        let directions = NSMenu()
        for (title, angle) in [("Front", 0), ("Left", -90), ("Right", 90), ("Away", 180)] {
            let i = NSMenuItem(title: title, action: #selector(faceAction), keyEquivalent: "")
            i.target = self
            i.tag = angle
            i.state = abs(remainder(sim.restingFacing - Float(angle), 360)) < 20 ? .on : .off
            directions.addItem(i)
        }
        directions.addItem(.separator())
        directions.addItem(NSMenuItem(title: "Or scroll, or Option-drag, on the dancer", action: nil, keyEquivalent: ""))
        let turn = NSMenuItem(title: "Face", action: nil, keyEquivalent: "")
        turn.submenu = directions
        menu.addItem(turn)
        menu.addItem(.separator())
        if let mine = model.model(spec.id) {
            let clothes = NSMenu(), wardrobe = NSMenuItem(title: "Outfit", action: nil, keyEquivalent: "")
            for (name, id) in [("Original", String?.none)] + (mine.outfits ?? []).map({ ($0.name, $0.id) }) {
                let i = NSMenuItem(title: name, action: #selector(wearAction), keyEquivalent: "")
                i.target = self
                i.representedObject = id
                i.state = mine.wearing == id ? .on : .off
                clothes.addItem(i)
            }
            clothes.addItem(.separator())
            let new = NSMenuItem(title: "Wardrobe…", action: #selector(wardrobeAction), keyEquivalent: "")
            new.target = self
            clothes.addItem(new)
            wardrobe.submenu = clothes
            menu.addItem(wardrobe)
        }
        item("Make a Clip…", #selector(clipAction))
        menu.addItem(.separator())
        item("Send Home", #selector(sendHome))
        return menu
    }

    @objc private func wearAction(_ item: NSMenuItem) {
        let id = spec.id, outfit = item.representedObject as? String
        Task { await model.wear(outfit, id) }
    }
    @objc private func wardrobeAction() { model.openWardrobe(spec.id) }
    @objc private func clipAction() { model.openClipMaker(spec.id) }
    @objc private func changeMove() { sim.nextMove() }
    @objc private func faceAction(_ item: NSMenuItem) {
        sim.face(Float(item.tag))
        model.remember(facing: sim.restingFacing, for: spec.id)
    }
    @objc private func askAction(_ item: NSMenuItem) {
        if let pastime = item.representedObject as? Pastime { sim.ask(pastime, isDancing: isDancing) }
    }
    @objc private func meetAction(_ item: NSMenuItem) {
        if let kind = item.representedObject as? Pastime.Meeting { model.meet(spec.id, kind) }
    }
    @objc private func letsDanceAction() { model.startDancing(spec.id) }
    @objc private func hopDownAction() { sim.hopDown() }
    @objc private func climbAction() {
        if let nearest = perches.min(by: { abs($0.x - sim.position.x) < abs($1.x - sim.position.x) }) { sim.begin(.climb(nearest), asked: true) }
    }
    @objc private func dropAction() { dropFromTop() }
    @objc private func sendHome() { model.remove(spec.id) }
}

private final class DancerPanel: NSPanel {
    init(_ rect: NSRect) {
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// AppKit would otherwise keep the window below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class DancerView: StageCanvas {
    weak var dancer: DesktopDancer?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
        } else if event.modifierFlags.contains(.option) {
            dancer?.beginTurning()
        } else {
            dancer?.mouseDown()
        }
    }
    // Dragging and letting go are followed in `tick`; without these the events would go on to whatever is behind.
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {
        let x = event.scrollingDeltaX, y = event.scrollingDeltaY
        let moved = abs(x) >= abs(y) ? x : y
        dancer?.turn(by: event.hasPreciseScrollingDeltas ? moved * 0.7 : moved * 9)
    }
    override func rotate(with event: NSEvent) { dancer?.turn(by: Double(event.rotation) * 1.5) }
    override func rightMouseDown(with event: NSEvent) {
        guard let menu = dancer?.menu() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}
