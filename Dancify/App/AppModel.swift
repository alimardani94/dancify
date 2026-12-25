import AppKit
import Observation
import SceneKit

@MainActor @Observable
final class AppModel {
    enum DanceMode: String, CaseIterable, Identifiable {
        case withMusic, always
        var id: Self { self }
        var label: String { self == .withMusic ? "When music plays" : "All the time" }
    }

    static let shared: AppModel = {
        PreviousName.moveInIfNeeded()       // before anything is read
        return AppModel()
    }()

    let music = MusicListener()
    private(set) var thumbnails: [String: NSImage] = [:]
    /// Dancers on the desktop, in the order they arrived.
    private(set) var onStage: [String] = []
    /// Models the user added.
    private(set) var imported: [ImportedModel] = ModelLibrary.load()
    private(set) var isImporting = false
    /// On their way to the desktop, but still being loaded.
    private(set) var arriving: Set<String> = []
    var showsGuide = false
    /// Set by the gallery the first time it opens.
    @ObservationIgnored var openGallery: (() -> Void)?
    /// Recordings of real dancers the user added.
    private(set) var dances: [RecordedDance] = ModelLibrary.loadDances()
    var importError: String?
    /// Makes dancers out of photos.
    let studio = PhotoStudio()
    var cast: [CharacterSpec] { imported.map(\.spec) + CharacterSpec.realistic + CharacterSpec.roster }
    var isHidden = false { didSet { showOrHide() } }
    /// Set while the dancers keep out of the way by themselves.
    private(set) var pause: PauseReason? { didSet { if pause != oldValue { showOrHide() } } }
    var isOutOfSight: Bool { isHidden || pause != nil }
    var pausesItself: Bool { didSet { save("pausesItself", pausesItself); lookAround() } }
    var hidesInFullScreen: Bool { didSet { save("hidesInFullScreen", hidesInFullScreen); lookAround() } }
    /// Off to the corners while the user works in another app.
    var makesRoom: Bool { didSet { save("makesRoom", makesRoom); lookAround() } }
    /// Climbs onto files and folders on the desktop. Off at first, since the Finder has to be asked where they are.
    var climbsIcons: Bool { didSet { save("climbsIcons", climbsIcons); if !climbsIcons { icons.stop() }; lookAround() } }
    let icons = DesktopIcons()
    private(set) var isMakingRoom = false { didSet { if isMakingRoom != oldValue { arrange() } } }
    /// nil follows the music.
    var style: MusicStyle? { didSet { save("style", style?.rawValue ?? ""); music.chosenStyle = style } }
    var opensAtLogin: Bool {
        get { access(keyPath: \.opensAtLogin); return OpenAtLogin.isOn || OpenAtLogin.needsApproval }
        set {
            withMutation(keyPath: \.opensAtLogin) {
                do { try OpenAtLogin.set(newValue) } catch { loginProblem = error.localizedDescription }
            }
        }
    }
    var loginProblem: String?

    /// Height of an average dancer, in points.
    var size: Double { didSet { save("size", size); dancers.values.forEach { $0.resize(size) }; arrange() } }
    var danceMode: DanceMode { didSet { save("danceMode", danceMode.rawValue) } }
    var inSync: Bool { didSet { save("inSync", inSync) } }
    var gravity: Bool { didSet { save("gravity", gravity) } }
    /// Dance at 60 frames a second instead of 30, at about twice the processor use.
    var extraSmooth: Bool { didSet { save("extraSmooth", extraSmooth) } }
    var onTop: Bool { didSet { save("onTop", onTop); dancers.values.forEach { $0.setOnTop(onTop) }; lookAround() } }

    /// Which way each dancer was last turned, in degrees.
    @ObservationIgnored private var facings: [String: Float]
    @ObservationIgnored private(set) var dancers: [String: DesktopDancer] = [:]
    @ObservationIgnored private var meshes: [String: CharacterMesh] = [:]
    @ObservationIgnored private var ticker: DisplayTicker?
    @ObservationIgnored private var shortcut: HideShortcut?
    @ObservationIgnored private var nextLook = 0.0
    @ObservationIgnored private var director = IdleDirector(seed: .random(in: 1...UInt64.max))
    @ObservationIgnored private var bumps = Bumps()

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: ["size": 280.0, "danceMode": DanceMode.withMusic.rawValue, "gravity": true, "onTop": true, "inSync": false, "extraSmooth": false, "pausesItself": true, "makesRoom": false])
        size = d.double(forKey: "size")
        danceMode = DanceMode(rawValue: d.string(forKey: "danceMode") ?? "") ?? .withMusic
        inSync = d.bool(forKey: "inSync")
        extraSmooth = d.bool(forKey: "extraSmooth")
        gravity = d.bool(forKey: "gravity")
        onTop = d.bool(forKey: "onTop")
        pausesItself = d.bool(forKey: "pausesItself")
        hidesInFullScreen = d.bool(forKey: "hidesInFullScreen")
        makesRoom = d.bool(forKey: "makesRoom")
        climbsIcons = d.bool(forKey: "climbsIcons")
        style = MusicStyle(rawValue: d.string(forKey: "style") ?? "")
        facings = (d.dictionary(forKey: "facings") as? [String: Double])?.mapValues(Float.init) ?? [:]
    }

    private func save(_ key: String, _ value: Any) {
        #if DEBUG
        if RenderSheet.isCapturing || AppDelegate.isTesting { return }   // test runs leave the real settings alone
        #endif
        UserDefaults.standard.set(value, forKey: key)
    }

    func remember(facing: Float, for id: String) {
        facings[id] = facing
        save("facings", facings.mapValues(Double.init))
    }

    func launch() {
        #if DEBUG
        if !RenderSheet.isDeaf { music.start() }
        #else
        music.start()
        #endif
        music.chosenStyle = style
        shortcut = HideShortcut()
        for change in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: change, object: nil, queue: .main) { [weak self] _ in
                // Let a swipe finish, and don't react to somebody only passing through.
                MainActor.assumeIsolated { self?.nextLook = 0.7 }
            }
        }
        #if DEBUG
        let showsGuideNow = RenderSheet.isCapturing ? CommandLine.arguments.contains("--guide") : !UserDefaults.standard.bool(forKey: "hasSeenGuide")
        #else
        let showsGuideNow = !UserDefaults.standard.bool(forKey: "hasSeenGuide")
        #endif
        if showsGuideNow { showsGuide = true; save("hasSeenGuide", true) }
        ticker = DisplayTicker { [weak self] dt in self?.tick(dt) }
        let returning = UserDefaults.standard.stringArray(forKey: "onStage") ?? ["nova"]
        Task {
            // The ones who were on stage last time come back first.
            for id in returning { await add(id); try? await Task.sleep(for: .milliseconds(250)) }
            for spec in cast where thumbnails[spec.id] == nil { await prepareThumbnail(spec.id) }
        }
    }

    func isOnStage(_ id: String) -> Bool { onStage.contains(id) }

    func toggle(_ id: String) {
        if isOnStage(id) { remove(id) } else { Task { await add(id) } }
    }

    func add(_ id: String) async {
        guard !onStage.contains(id), let spec = cast.first(where: { $0.id == id }) else { return }
        onStage.append(id)
        save("onStage", onStage)
        arriving.insert(id)
        defer { arriving.remove(id) }
        await prepareThumbnail(id)
        let stage: StageScene
        do { stage = try await self.stage(for: spec) } catch {
            remove(id)
            importError = "\(spec.name) couldn’t be loaded. \(error.localizedDescription)"
            return
        }
        guard onStage.contains(id), dancers[id] == nil else { return }   // removed while loading
        let dancer = DesktopDancer(spec, stage: stage, size: size, onTop: onTop, facing: facings[id] ?? 0, model: self)
        dancers[id] = dancer
        dancer.enter(avoiding: dancers.values.filter { $0 !== dancer }.map(\.homeX))
        dancer.setHidden(isOutOfSight)
        arrange()
    }

    func remove(_ id: String) {
        onStage.removeAll { $0 == id }
        save("onStage", onStage)
        dancers.removeValue(forKey: id)?.close()
        arrange()
    }

    func addEveryone() {
        Task { for spec in cast where !isOnStage(spec.id) { await add(spec.id) } }
    }

    func removeEveryone() { onStage.forEach(remove) }

    func drop(_ id: String) { dancers[id]?.dropFromTop() }

    /// Lifts everybody to the top of the screen and lets go.
    func dropEveryone() { dancers.values.forEach { $0.dropFromTop() } }

    // MARK: Imported models

    /// Adds models from files, folders or Mixamo .zip downloads and sends them on stage.
    func importModels(_ urls: [URL]) {
        Task {
            isImporting = true
            var problems: [String] = []
            for url in urls {
                do {
                    let model = try await Task.detached { try ModelLibrary.copyIn(url) }.value
                    do {
                        // A file can hold a person, a dance, or both.
                        let scene = try await ModelLibrary.scene(model.url)
                        if RecordedDance.hasMotion(scene) {
                            let dance = try RecordedDance(scene: scene, name: model.name)
                            try ModelLibrary.save(dances + [dance])
                            dances.append(dance)
                            if scene.rootNode.childNodes(passingTest: { n, _ in n.skinner != nil }).isEmpty {
                                try? FileManager.default.removeItem(at: model.folder)
                                continue
                            }
                        }
                        // Loading it once proves it can dance before it joins the gallery.
                        let stage = StageScene(rig: try ModelRig(scene: scene))
                        try takePortrait(stage, of: model)
                        try ModelLibrary.save(imported + [model])
                    } catch {
                        try? FileManager.default.removeItem(at: model.folder)
                        throw error
                    }
                    imported.append(model)
                    await add(model.id)
                } catch {
                    problems.append("“\(url.lastPathComponent)” wasn’t added. \(error.localizedDescription)")
                }
            }
            isImporting = false
            guard !problems.isEmpty else { return }
            importError = problems.joined(separator: "\n\n")
        }
    }

    /// Adds the person the studio made, and sends them on stage.
    func addFromPhoto(_ file: URL, name: String) async throws {
        var model = try await Task.detached { try ModelLibrary.copyIn(file) }.value
        model.name = name
        model.isFromPhoto = true
        do {
            let stage = StageScene(rig: try ModelRig(scene: try await ModelLibrary.scene(model.url)))
            try takePortrait(stage, of: model)
            try ModelLibrary.save(imported + [model])
        } catch {
            try? FileManager.default.removeItem(at: model.folder)
            throw error
        }
        imported.append(model)
        await add(model.id)
    }

    /// Moves Dancify's copy to the Trash; the original download is untouched.
    func deleteModel(_ id: String) {
        guard let model = imported.first(where: { $0.id == id }) else { return }
        remove(id)
        do {
            try ModelLibrary.save(imported.filter { $0.id != id })
            try FileManager.default.trashItem(at: model.folder, resultingItemURL: nil)
        } catch { importError = error.localizedDescription }
        imported.removeAll { $0.id == id }
        thumbnails[id] = nil
    }

    func deleteDance(_ id: String) {
        let left = dances.filter { $0.id != id }
        do { try ModelLibrary.save(left); dances = left } catch { importError = error.localizedDescription }
    }

    private func takePortrait(_ stage: StageScene, of model: ImportedModel) throws {
        stage.update(model.spec.signature.pose(beat: 2.25, energy: 0.7), expression: .happy, squash: 0, height: 0, dt: 0)
        let image = Snapshot.render(stage, side: 512)
        thumbnails[model.id] = image
        let png = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
        try png?.write(to: model.thumbnail)
    }

    private func stage(for spec: CharacterSpec) async throws -> StageScene {
        if case let .model(model) = spec.look {
            return StageScene(rig: try ModelRig(scene: try await ModelLibrary.scene(model.url)))
        }
        return StageScene(await mesh(spec))
    }

    private func mesh(_ spec: CharacterSpec) async -> CharacterMesh {
        if let m = meshes[spec.id] { return m }
        let m = await Task.detached(priority: .userInitiated) { CharacterSculptor.build(spec) }.value
        meshes[spec.id] = m
        return m
    }

    private func prepareThumbnail(_ id: String) async {
        guard thumbnails[id] == nil, let spec = cast.first(where: { $0.id == id }) else { return }
        if case let .model(model) = spec.look, let saved = NSImage(contentsOf: model.thumbnail) {
            thumbnails[id] = saved
            return
        }
        guard let stage = try? await stage(for: spec) else { return }
        stage.update(spec.signature.pose(beat: 2.25, energy: 0.7), expression: .happy, squash: 0, height: 0, dt: 0)
        thumbnails[id] = Snapshot.render(stage, side: 512)
    }

    /// What the music listener is up to, in words.
    var musicMessage: String {
        switch music.status {
        case .starting: "Getting ready to listen…"
        case .silent: danceMode == .always ? "Dancing without music." : "Play some music and they’ll dance."
        case .listening(bpm: 0): "Finding the beat…"
        case let .listening(bpm):
            switch style ?? music.heardStyle {
            case .general: "Dancing at \(bpm) BPM"
            case let style: "Dancing \(style.title) style at \(bpm) BPM"
            }
        case .needsPermission: "Can’t hear your music. Allow Dancify under System Audio Recording."
        case .failed: "Couldn’t listen to your Mac’s sound."
        }
    }

    private func showOrHide() { dancers.values.forEach { $0.setHidden(isOutOfSight) } }

    #if DEBUG
    var places: [String: Int] { dancers.mapValues { Int($0.centreX) } }
    #endif
    var canLineUp: Bool { dancers.count > 1 && !isMakingRoom }
    /// Everybody walks into a row, evenly spaced, and dances the same routine from there on.
    func lineUp() {
        inSync = true
        let row = dancers.values.filter(\.isStanding).sorted { $0.centreX < $1.centreX }
        for group in Dictionary(grouping: row, by: { Int(($0.floor / 40).rounded()) }).values where group.count > 1 {
            let metre = group.map(\.metre).max()!, middle = group.map(\.centreX).reduce(0, +) / Double(group.count)
            let screen = (NSScreen.screens.first { $0.frame.minX <= middle && middle < $0.frame.maxX } ?? NSScreen.main)?.visibleFrame ?? .zero
            for (dancer, x) in zip(group, Self.row(group.count, around: middle, from: screen.minX + 0.5 * metre, to: screen.maxX - 0.5 * metre, metre: metre)) { dancer.move(to: x) }
        }
    }
    /// Places an arm's length apart, closer if the screen is too narrow.
    nonisolated static func row(_ count: Int, around middle: Double, from low: Double, to high: Double, metre: Double) -> [Double] {
        let gap = min(1.05 * metre, max(0, high - low) / Double(max(1, count - 1))), half = gap * Double(count - 1) / 2
        let centre = min(max(middle, low + half), max(low + half, high - half))
        return (0..<count).map { centre - half + gap * Double($0) }
    }

    private var everybody: [IdleDirector.Dancer] { dancers.values.map(\.idle).sorted { $0.id < $1.id } }

    /// Whether there is somebody to fight with.
    var canMeet: Bool { dancers.count > 1 && !director.hasRequest && !isMakingRoom }
    func meet(_ id: String, _ kind: Pastime.Meeting) {
        for (id, order) in director.bring(id, kind, everybody) { dancers[id]?.follow(order, asked: true) }
    }

    /// Dancers who ran into each other put their hands up, or go for a spin together.
    private func mindEachOther(_ dt: Double) {
        guard dancers.count > 1 else { return }
        for outcome in bumps.update(dt, dancers.values.map(\.body), canSpin: director.isFree && !isMakingRoom) {
            switch outcome {
            case let .defend(id, side, shove, returns): dancers[id]?.bump(from: side, shove: shove, returns: returns)
            case let .rebound(id, side): dancers[id]?.rebound(from: side)
            case let .spin(a, b): for (id, order) in director.bring(a, .whirl, everybody, with: b) { dancers[id]?.follow(order, asked: true) }
            }
        }
    }

    /// Checks whether the dancers should step aside.
    private func lookAround() {
        nextLook = 2
        pause = pausesItself || hidesInFullScreen ? PauseReason.current(onLowBattery: pausesItself, inFullScreen: hidesInFullScreen) : nil
        // Behind the windows they aren't in anybody's way.
        isMakingRoom = makesRoom && onTop && isUserElsewhere
        findPerches()
    }

    /// Works out which icons can be climbed right now.
    private func findPerches() {
        guard climbsIcons, gravity, !isMakingRoom, !isOutOfSight, !dancers.isEmpty else {
            for d in dancers.values where !d.perches.isEmpty { d.perches = [] }
            return
        }
        icons.refreshIfDue()
        let screens = NSScreen.screens.map { (frame: $0.frame, visible: $0.visibleFrame) }
        var windows = icons.icons.isEmpty ? [] : PauseReason.windowsInTheWay
        #if DEBUG
        if RenderSheet.ignoresWindows { windows = [] }
        #endif
        for dancer in dancers.values {
            let here = screens.first { $0.frame.minX <= dancer.centreX && dancer.centreX < $0.frame.maxX }
            dancer.perches = Perch.all(icons: icons.icons, screens: here.map { [$0] } ?? [], windows: windows, metre: dancer.metre)
        }
    }

    private var isUserElsewhere: Bool {
        #if DEBUG
        if let away = RenderSheet.pretendsToWork { return away }
        #endif
        return PauseReason.isElsewhere
    }

    /// Sends everybody to the corners, half to each side, or back again.
    private func arrange() {
        guard isMakingRoom else { return dancers.values.forEach { $0.comeBack() } }
        let height = max(90, size * 0.36), metre = height / 1.63
        for (screen, group) in Dictionary(grouping: dancers.values, by: { d in NSScreen.screens.first { $0.frame.minX <= d.homeX && d.homeX < $0.frame.maxX } ?? NSScreen.main }) {
            guard let area = screen?.visibleFrame else { continue }
            for (dancer, x) in zip(group.sorted { $0.homeX < $1.homeX }, Self.corners(group.count, from: area.minX, to: area.maxX, metre: metre)) {
                dancer.makeRoom(at: x, scale: min(1, height / size))
            }
        }
    }

    /// Places in the two bottom corners, from left to right.
    nonisolated static func corners(_ count: Int, from low: Double, to high: Double, metre: Double) -> [Double] {
        let left = count / 2, right = count - left, edge = 0.5 * metre
        let gap = min(0.8 * metre, 0.25 * (high - low) / Double(max(1, right)))
        return (0..<left).map { low + edge + gap * Double($0) } + (0..<right).map { high - edge - gap * Double(right - 1 - $0) }
    }

    private func tick(_ dt: Double) {
        music.tick(dt)
        nextLook -= dt
        if nextLook < 0 { lookAround() }
        guard !isOutOfSight, !dancers.isEmpty else {
            ticker?.rate = 15   // just enough to keep following the music
            return
        }
        // Dancing reads well at 30. Falls and drags are fast, and need to keep up with the mouse.
        let rate = extraSmooth || dancers.values.contains(where: \.isMovingFast) ? 60 : 30
        ticker?.rate = rate
        let always = danceMode == .always
        let isDancing = always || music.isPlaying
        if isDancing { director.reset() }
        if isMakingRoom { director.reset() } else if !isDancing || director.hasRequest {
            for (id, order) in director.update(dt, everybody, isIdle: !isDancing) { dancers[id]?.follow(order, asked: director.hasRequest) }
        }
        mindEachOther(dt)
        for dancer in dancers.values {
            dancer.tick(
                dt, music: music, dances: dances, isDancing: isDancing, inSync: inSync, gravity: gravity, rate: rate)
        }
    }
}

@MainActor
enum Snapshot {
    static func render(_ stage: StageScene, side: CGFloat) -> NSImage {
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = stage.scene
        renderer.pointOfView = stage.cameraNode
        return renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .multisampling4X)
    }
}

/// One display link driving every dancer, so they all move on the same frame.
@MainActor
final class DisplayTicker: NSObject {
    private let action: (Double) -> Void
    private var link: CADisplayLink?
    private var last: Double?

    /// Frames per second.
    var rate = 60 { didSet { if rate != oldValue { applyRate() } } }

    init(_ action: @escaping (Double) -> Void) {
        self.action = action
        super.init()
        attach()
        NotificationCenter.default.addObserver(
            self, selector: #selector(attach), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func attach() {
        #if DEBUG
        // `--timer` keeps trial runs going while the display is asleep.
        if CommandLine.arguments.contains("--timer") {
            if last == nil { last = 0; Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated {
                    guard let self else { return }
                    self.last! += 1 / 60
                    if self.last! >= 0.999 / Double(self.rate) { self.action(self.last!); self.last = 0 }
                } } }
            return
        }
        #endif
        link?.invalidate()
        link = NSScreen.main?.displayLink(target: self, selector: #selector(fire))
        applyRate()
        link?.add(to: .main, forMode: .common)
    }

    private func applyRate() {
        let r = Float(rate)
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: r, maximum: r, preferred: r)
    }

    @objc private func fire(_ link: CADisplayLink) {
        let now = link.timestamp
        if let last, now > last { action(min(now - last, 0.1)) }
        last = now
    }
}
