import AppKit
import Observation
import SceneKit
import UniformTypeIdentifiers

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
    /// The people from GitHub who are on this Mac, and how much of the others has arrived, from 0 to 1.
    private(set) var downloaded = CastFile.here
    private(set) var downloads: [String: Double] = [:]
    @ObservationIgnored private var fetching: [String: Task<Void, Never>] = [:]
    var showsGuide = false
    /// Set by the menu bar icon as soon as it is there.
    @ObservationIgnored var openGallery: (() -> Void)?
    /// Somebody asked for the gallery before that.
    @ObservationIgnored var wantsGallery = false
    /// Recordings of real dancers the user added.
    private(set) var dances: [RecordedDance] = ModelLibrary.loadDances()
    var importError: String?
    /// Makes dancers out of photos.
    let studio = PhotoStudio()
    /// Makes new outfits for the dancers the user added.
    let tailor = Tailor()
    /// Whose wardrobe is open, and who is being filmed.
    var editing: String?
    var filming: String?
    var cast: [CharacterSpec] { imported.map(\.spec) + people + CharacterSpec.roster }
    var people: [CharacterSpec] { CharacterSpec.realistic + (showsHidden ? CharacterSpec.hidden : []) }
    /// Whether the secret word was said.
    private(set) var showsHidden: Bool { didSet { save("showsHidden", showsHidden) } }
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
    /// Without music they call each other to dance now and then.
    var dancesInSilence: Bool { didSet { save("dancesInSilence", dancesInSilence); if !dancesInSilence { impromptu.stop() } } }
    var inSync: Bool { didSet { save("inSync", inSync) } }
    var gravity: Bool { didSet { save("gravity", gravity) } }
    /// Dance at 60 frames a second instead of 30, at about twice the processor use.
    var extraSmooth: Bool { didSet { save("extraSmooth", extraSmooth) } }
    /// Coloured lights on the beat, and confetti on a drop.
    var partyLights: Bool { didSet { save("partyLights", partyLights) } }
    var onTop: Bool { didSet { save("onTop", onTop); dancers.values.forEach { $0.setOnTop(onTop) }; lookAround() } }

    /// Which way each dancer was last turned, in degrees.
    @ObservationIgnored private var facings: [String: Float]
    @ObservationIgnored private(set) var dancers: [String: DesktopDancer] = [:]
    /// News from Claude Code and other apps, for a dancer to pass on.
    let news = NewsDesk()
    let focus = FocusTimer()
    let meetings = Meetings()
    let updates = UpdateCheck()
    /// Sleepy at night, happy about the charger, and in a hat on special days.
    var noticesDay: Bool { didSet { save("noticesDay", noticesDay); lookAround() } }
    @ObservationIgnored private var hat: Hat? { didSet { if hat != oldValue { dancers.values.forEach { $0.hat = hat } } } }
    @ObservationIgnored private var isLate = false
    @ObservationIgnored private var wasPluggedIn: Bool?
    @ObservationIgnored private(set) lazy var bubble = SpeechBubble(news)
    @ObservationIgnored private var meshes: [String: CharacterMesh] = [:]
    @ObservationIgnored private var ticker: DisplayTicker?
    @ObservationIgnored private var shortcut: HideShortcut?
    @ObservationIgnored private var nextLook = 0.0
    @ObservationIgnored private var director = IdleDirector(seed: .random(in: 1...UInt64.max))
    @ObservationIgnored private var bumps = Bumps()
    @ObservationIgnored private var impromptu = Impromptu()
    /// Everybody is dancing without music right now.
    private(set) var isImpromptu = false
    @ObservationIgnored private(set) lazy var shout = ShoutBubble()

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: ["size": 200.0, "danceMode": DanceMode.withMusic.rawValue, "gravity": true, "onTop": true, "inSync": false, "dancesInSilence": true, "extraSmooth": false, "pausesItself": true, "makesRoom": false, "noticesDay": true])
        size = d.double(forKey: "size")
        danceMode = DanceMode(rawValue: d.string(forKey: "danceMode") ?? "") ?? .withMusic
        inSync = d.bool(forKey: "inSync")
        dancesInSilence = d.bool(forKey: "dancesInSilence")
        extraSmooth = d.bool(forKey: "extraSmooth")
        gravity = d.bool(forKey: "gravity")
        onTop = d.bool(forKey: "onTop")
        pausesItself = d.bool(forKey: "pausesItself")
        hidesInFullScreen = d.bool(forKey: "hidesInFullScreen")
        makesRoom = d.bool(forKey: "makesRoom")
        climbsIcons = d.bool(forKey: "climbsIcons")
        partyLights = d.bool(forKey: "partyLights")
        noticesDay = d.bool(forKey: "noticesDay")
        showsHidden = d.bool(forKey: "showsHidden")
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
        news.onChange = { [weak self] in self?.pass(on: $0) }
        news.onBackToWork = { [weak self] in self?.focus.start() }
        focus.onChange = { [weak self] in self?.changeFocus($0) }
        news.onJoin = { [weak self] in self?.meetings.join($0) }
        meetings.onDue = { [weak self] m, call in
            self?.news.say(Notice(id: m.id, reason: .meeting(m.start, call), name: m.title, app: "com.apple.iCal", link: m.link))
        }
        meetings.onBlocked = { [weak self] in
            self?.news.say(Notice(id: "calendar", reason: .calendarBlocked, name: "Calendar", link: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")))
        }
        updates.onNews = { [weak self] new in self?.news.say(Notice(id: "update", reason: .update, name: "Dancify \(new.version)", link: new.page)) }
        #if DEBUG
        if !RenderSheet.isCapturing { news.start(); meetings.start(); updates.start() }
        #else
        news.start()
        meetings.start()
        updates.start()
        #endif
        if showsGuideNow { showsGuide = true; save("hasSeenGuide", true) }
        ticker = DisplayTicker { [weak self] dt in self?.tick(dt) }
        let returning = UserDefaults.standard.stringArray(forKey: "onStage") ?? ["nova"]
        Task {
            // The ones who were on stage last time come back first.
            for id in returning { await add(id); try? await Task.sleep(for: .milliseconds(250)) }
            for spec in cast where thumbnails[spec.id] == nil { await prepareThumbnail(spec.id); meshes[spec.id] = nil }
        }
    }

    // MARK: News

    /// Has somebody who can be seen say what is going on.
    private func pass(on new: [Notice]) {
        // In full screen it waits, like everything else.
        guard !news.notices.isEmpty, pause != .fullScreen else { return bubble.hide() }
        let speaker = bubble.speaker.flatMap { canSpeak($0) ? $0 : nil } ?? onStage.first { canSpeak($0) && dancers[$0]!.canAnnounce } ?? onStage.first(where: canSpeak)
        bubble.show(from: speaker)
        guard let speaker, let dancer = dancers[speaker] else { return }
        if let first = new.first { dancer.announce(first) }
        dancer.carry(bubble)
    }

    /// Work begins or ends: messages wait until the break.
    private func changeFocus(_ ended: FocusClock.Phase?) {
        let reason: Notice.Reason? = switch ended {
        case .focus: .focusOver(worked: focus.length, rest: focus.rest)
        case .rest: .breakOver(next: focus.length)
        case nil: nil
        }
        news.focus(focus.phase == .focus, saying: reason.map { Notice(id: "focus", reason: $0, name: "Focus") })
    }

    private func canSpeak(_ id: String) -> Bool { !isOutOfSight && dancers[id]?.isSeen == true }

    func isOnStage(_ id: String) -> Bool { onStage.contains(id) }

    func toggle(_ id: String) {
        if isOnStage(id) { remove(id) } else if needsDownload(id) { fetching[id] == nil ? download(id) : stopDownload(id) } else { Task { await add(id) } }
    }

    /// Brings in the hidden dancers, or sends them away. What was downloaded stays for the next time.
    func saySecretWord() {
        if showsHidden {
            for spec in CharacterSpec.hidden {
                stopDownload(spec.id)
                remove(spec.id)
                if filming == spec.id { filming = nil }
            }
        }
        showsHidden.toggle()
        if showsHidden { Task { for spec in CharacterSpec.hidden { await prepareThumbnail(spec.id) } } }
    }

    // MARK: People from GitHub

    func needsDownload(_ id: String) -> Bool { CastFile.of(id) != nil && !downloaded.contains(id) }

    /// Gets somebody from GitHub and sends them on stage.
    func download(_ id: String) {
        guard fetching[id] == nil, needsDownload(id), let file = CastFile.of(id), let name = cast.first(where: { $0.id == id })?.name else { return }
        downloads[id] = 0
        fetching[id] = Task {
            do {
                try await file.fetch { part in Task { @MainActor in if self.downloads[id] != nil { self.downloads[id] = part } } }
                downloaded.insert(id)
            } catch {
                if !Task.isCancelled { importError = "\(name) couldn’t be downloaded. \(error.localizedDescription)" }
            }
            downloads[id] = nil
            fetching[id] = nil
            await add(id)
        }
    }

    func stopDownload(_ id: String) { fetching[id]?.cancel() }

    /// Frees the space again. The card stays, for another time.
    func removeDownload(_ id: String) {
        guard downloaded.contains(id), let file = CastFile.of(id) else { return }
        remove(id)
        if filming == id { filming = nil }
        do { try FileManager.default.trashItem(at: file.url, resultingItemURL: nil) } catch { importError = error.localizedDescription }
        downloaded = CastFile.here
    }

    func add(_ id: String) async {
        guard !onStage.contains(id), !needsDownload(id), let spec = cast.first(where: { $0.id == id }) else { return }
        onStage.append(id)
        save("onStage", onStage)
        arriving.insert(id)
        defer { arriving.remove(id); meshes[id] = nil }   // the shape is on stage by now
        await prepareThumbnail(id)
        let stage: StageScene
        do { stage = try await self.stage(for: spec) } catch {
            remove(id)
            downloaded = CastFile.here      // the file may be gone
            importError = "\(spec.name) couldn’t be loaded. \(error.localizedDescription)"
            return
        }
        guard onStage.contains(id), dancers[id] == nil else { return }   // removed while loading
        let dancer = DesktopDancer(spec, stage: stage, size: size, onTop: onTop, facing: facings[id] ?? 0, model: self)
        dancer.hat = hat
        dancers[id] = dancer
        dancer.enter(avoiding: dancers.values.filter { $0 !== dancer }.map(\.homeX))
        dancer.setHidden(isOutOfSight)
        arrange()
    }

    func remove(_ id: String) {
        onStage.removeAll { $0 == id }
        save("onStage", onStage)
        dancers.removeValue(forKey: id)?.close()
        if bubble.speaker == id { pass(on: []) }
        if shout.speaker == id { shout.hide() }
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
            model.save(studio.sketcher.references, of: nil)
            try ModelLibrary.save(imported + [model])
        } catch {
            try? FileManager.default.removeItem(at: model.folder)
            throw error
        }
        imported.append(model)
        await add(model.id)
    }

    // MARK: Changing dancers

    func model(_ id: String?) -> ImportedModel? { imported.first { $0.id == id } }

    private func update(_ id: String, _ change: (inout ImportedModel) -> Void) throws {
        guard let i = imported.firstIndex(where: { $0.id == id }) else { return }
        var all = imported
        change(&all[i])
        guard all != imported else { return }
        try ModelLibrary.save(all)
        imported = all
    }

    func rename(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            try update(id) { $0.name = String(name.prefix(28)) }
            if let spec = model(id)?.spec { dancers[id]?.become(spec) }
        } catch { importError = error.localizedDescription }
    }

    func setFavourite(_ id: String, _ move: Move) {
        do {
            try update(id) { $0.favourite = move.rawValue }
            guard let spec = model(id)?.spec else { return }
            dancers[id]?.become(spec)
            dancers[id]?.show(move)
        } catch { importError = error.localizedDescription }
    }

    /// Puts on another outfit, or the original with nil. Whoever is on the desktop changes on the spot.
    func wear(_ outfit: ImportedModel.Outfit.ID?, _ id: String) async {
        guard var dressed = model(id), dressed.wearing != outfit, !arriving.contains(id) else { return }
        arriving.insert(id)
        defer { arriving.remove(id) }
        dressed.wearing = outfit
        do {
            // Loaded before anything is saved, so a damaged file changes nothing.
            let stage = try await stage(for: dressed.spec)
            try update(id) { $0.wearing = outfit }
            guard let model = model(id) else { return }
            if let picture = NSImage(contentsOf: model.thumbnail) { thumbnails[id] = picture } else { try takePortrait(stage, of: model) }
            dancers[id]?.change(into: model.spec, stage: stage)
        } catch { importError = "\(dressed.name) couldn’t change clothes. \(error.localizedDescription)" }
    }

    /// Has OpenAI make what the user wished for in the tailor.
    func makeOutfit() {
        guard let id = tailor.client?.id, let model = model(id) else { return }
        guard let painter = studio.readyPainter() else { tailor.sketcher.problem = PhotoStudio.lostKey; return }
        tailor.start(with: painter) {
            try await ModelLibrary.checkHead(of: model)
            let kept = DancerPrompt.View.allCases.reduce(into: [DancerPrompt.View: Data]()) { $0[$1] = try? Data(contentsOf: model.drawing($1, of: model.wearing)) }
            if kept.count == DancerPrompt.View.allCases.count { return kept }
            return ReferenceShots.take(try ModelRig(scene: try await ModelLibrary.scene(model)))
        } deliver: { [self] file, drawings, name in
            try await addOutfit(file, drawings: drawings, name: name, over: model.wearing, to: id)
        }
    }

    /// Hangs a finished figure in a dancer's wardrobe and puts it on them. `from` is what they had on in the pictures it was made from.
    func addOutfit(_ file: URL, drawings: [DancerPrompt.View: Data], name: String, over from: ImportedModel.Outfit.ID?, to id: String) async throws {
        guard var dressed = model(id) else { throw CancellationError() }      // deleted meanwhile
        let outfit = ImportedModel.Outfit(name: name, from: from)
        dressed.outfits = (dressed.outfits ?? []) + [outfit]
        dressed.wearing = outfit.id
        try FileManager.default.copyItem(at: file, to: dressed.url)
        do {
            let scene = try await ModelLibrary.scene(dressed.url, headFrom: dressed.looks(before: outfit.id), mustFit: true)
            try savePortrait(StageScene(rig: try ModelRig(scene: scene)), of: dressed)
            dressed.save(drawings, of: outfit.id)
            guard model(id) != nil else { throw CancellationError() }
            try update(id) { $0.outfits = ($0.outfits ?? []) + [outfit] }
        } catch {
            files(of: outfit.id, dressed).forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
        await wear(outfit.id, id)
    }

    /// Outfits cost money to make, so they go to the Trash rather than away for good.
    func deleteOutfit(_ outfit: ImportedModel.Outfit.ID, of id: String) async {
        if model(id)?.wearing == outfit { await wear(nil, id) }
        guard let model = model(id), model.wearing != outfit else { return }
        do {
            try update(id) { $0.outfits?.removeAll { $0.id == outfit } }
            for file in files(of: outfit, model) { try FileManager.default.trashItem(at: file, resultingItemURL: nil) }
        } catch { importError = error.localizedDescription }
    }

    private func files(of outfit: ImportedModel.Outfit.ID, _ model: ImportedModel) -> [URL] {
        ([model.model(of: outfit), model.picture(of: outfit)] + DancerPrompt.View.allCases.map { model.drawing($0, of: outfit) }).filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: Sharing

    /// Asks where to, and saves the dancer with their wardrobe.
    func export(_ id: String) {
        guard let model = model(id) else { return }
        save(as: "\(model.fileName).\(DancerFile.ending)", .dancer, title: "Export \(model.name)") { file in
            Task.detached { try DancerFile(model).write(to: file) }
        }
    }

    /// Only the 3D figure in the clothes they have on, for other programs.
    func exportFigure(_ id: String) {
        guard let model = model(id), model.isSingleFile else { return }
        let source = model.url
        save(as: "\(model.fileName).\(source.pathExtension)", UTType(filenameExtension: source.pathExtension) ?? .data, title: "Export 3D Model") { file in
            Task.detached { try Data(contentsOf: source).write(to: file, options: .atomic) }
        }
    }

    func save(as name: String, _ type: UTType, title: String, _ write: @escaping (URL) -> Task<Void, any Error>) {
        let panel = NSSavePanel()
        panel.title = title
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        NSApp.activate()
        panel.begin { [self] answer in
            guard answer == .OK, let file = panel.url else { return }
            Task {
                do { try await write(file).value; NSWorkspace.shared.activateFileViewerSelecting([file]) } catch { importError = error.localizedDescription }
            }
        }
    }

    /// Opens the gallery on somebody's wardrobe, or on the clip maker.
    func openWardrobe(_ id: String) { openGallery?(); filming = nil; editing = id }
    func openClipMaker(_ id: String) { openGallery?(); editing = nil; filming = id }

    /// Moves Dancify's copy to the Trash; the original download is untouched.
    func deleteModel(_ id: String) {
        guard let model = imported.first(where: { $0.id == id }) else { return }
        remove(id)
        if editing == id { editing = nil }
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
        thumbnails[model.id] = try savePortrait(stage, of: model)
    }

    /// In the clothes they have on.
    @discardableResult private func savePortrait(_ stage: StageScene, of model: ImportedModel) throws -> NSImage {
        stage.update(model.spec.signature.pose(beat: 2.25, energy: 0.7), expression: .happy, squash: 0, height: 0, dt: 0)
        let image = Snapshot.render(stage, side: 512)
        let png = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
        try png?.write(to: model.thumbnail)
        return image
    }

    func stage(for spec: CharacterSpec) async throws -> StageScene {
        if case let .model(model) = spec.look {
            return StageScene(rig: try ModelRig(scene: try await ModelLibrary.scene(model)))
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
        if !music.isProblem, let message = focus.message { return message }
        return switch music.status {
        case .starting: "Getting ready to listen…"
        case .silent: danceMode == .always || isImpromptu ? "Dancing without music." : "Play some music and they’ll dance."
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

    private func showOrHide() {
        if isOutOfSight { impromptu.stop(); shout.hide() }
        dancers.values.forEach { $0.setHidden(isOutOfSight) }
        if !isOutOfSight { restack() }
        pass(on: [])
    }

    /// Somebody came down on somebody else.
    func land(_ dancer: DesktopDancer, on id: String, force: Float) {
        guard let below = dancers[id] else { return }
        below.carry(force)
        dancer.stack(on: below)
    }
    /// Puts the windows of those on top of each other back in order.
    func restack() { for d in fromTheBottom { if let below = d.rides.flatMap({ dancers[$0] }) { d.stack(on: below) } } }

    /// How many are below this one.
    private func storey(_ dancer: DesktopDancer) -> Int {
        var n = 0, next = dancer.rides
        while let id = next, n < dancers.count { n += 1; next = dancers[id]?.rides }
        return n
    }
    /// Whoever carries somebody comes before the one on top.
    private var fromTheBottom: [DesktopDancer] {
        dancers.values.contains { $0.rides != nil } ? dancers.values.map { ($0, storey($0)) }.sorted { $0.1 < $1.1 }.map(\.0) : Array(dancers.values)
    }
    /// Those who can be landed on: nobody who already carries another, or is above this one.
    private func mounts(for id: String, _ dancer: DesktopDancer) -> [Mount] {
        guard dancer.needsMounts, dancers.count > 1 else { return [] }
        return dancers.compactMap { other, d in
            guard other != id, !dancers.contains(where: { $0.key != id && $0.value.rides == other }) else { return nil }
            var next = d.rides, n = 0
            while let below = next, n < dancers.count { if below == id { return nil }; n += 1; next = dancers[below]?.rides }
            return d.mount
        }
    }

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
    // MARK: Dancing without music

    /// Nothing plays, and nobody is asked to be quiet.
    private var isSilent: Bool { !music.isPlaying && danceMode != .always && focus.phase == nil && !isMakingRoom }
    var canStartDancing: Bool { isSilent && impromptu.phase == .none && !director.hasRequest }
    @discardableResult func startDancing(_ id: String) -> Bool {
        guard canStartDancing, let dancer = dancers[id], dancer.canInvite else { return false }
        impromptu.call(id)
        // Whatever else was arranged is off.
        director.reset()
        dancer.invite()
        return true
    }

    /// Somebody to call the others, if this is a good moment.
    private var caller: String? {
        #if DEBUG
        if RenderSheet.isCapturing { return nil }       // trial runs ask for it
        #endif
        guard dancesInSilence, isSilent, !isLate, director.isFree, !bubble.isShown else { return nil }
        return onStage.filter { dancers[$0]?.feelsLikeDancing == true }.randomElement()
    }

    private func dancePerhaps(_ dt: Double) {
        if !isSilent { if music.isPlaying { impromptu.rest() } else if impromptu.phase != .none { impromptu.stop() } }
        if let id = impromptu.update(dt, caller: caller) { director.reset(); dancers[id]?.invite() }
        // Picked up or knocked over in the middle of the call: some other time.
        if case let .calling(id) = impromptu.phase, dancers[id]?.isInviting != true { impromptu.rest() }
        if isImpromptu != impromptu.isDancing { isImpromptu = impromptu.isDancing }
        music.imagined = impromptu.isDancing ? impromptu.energy : nil
        if let line = impromptu.line {
            if case let .calling(id) = impromptu.phase { shout.say(line, from: id) }
        } else if shout.speaker != nil { shout.hide() }
    }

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
        noticeDay()
        findPerches()
    }

    private func noticeDay() {
        let now = Date.now, isPluggedIn = PauseReason.isPluggedIn
        defer { wasPluggedIn = isPluggedIn }
        isLate = noticesDay && Day.isLate(now)
        hat = noticesDay ? Day.hat(now) : nil
        #if DEBUG
        if RenderSheet.isCapturing { isLate = false; hat = RenderSheet.hat }
        #endif
        if noticesDay, wasPluggedIn == false, isPluggedIn, focus.phase != .focus, !isOutOfSight { dancers.values.forEach { $0.cheer() } }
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
        // Dancing reads well at 30. Falls and drags are fast, and need to keep up with the mouse. Standing about needs less, and behind other windows only the time matters.
        let isSaving = ProcessInfo.processInfo.isLowPowerModeEnabled, isFast = dancers.values.contains(where: \.isMovingFast)
        let rate = !dancers.values.contains(where: \.isSeen) ? 15 : dancers.values.allSatisfy(\.isCalm) ? DesktopDancer.calmRate
            : isSaving ? (isFast ? 30 : 20) : extraSmooth || isFast ? 60 : 30
        ticker?.rate = rate
        let always = danceMode == .always
        dancePerhaps(dt)
        // Nobody dances in front of somebody who has work to do. The break is for that.
        let isDancing = focus.phase != .focus && (always || music.isPlaying || focus.phase == .rest || impromptu.isDancing)
        director.temper = focus.phase == .focus ? .quiet : isLate ? .sleepy : .usual
        if isDancing { director.reset() }
        if isMakingRoom { director.reset() } else if !isDancing || director.hasRequest {
            for (id, order) in director.update(dt, everybody, isIdle: !isDancing) { dancers[id]?.follow(order, asked: director.hasRequest) }
        }
        mindEachOther(dt)
        // One change to all the scenes, and then one picture of all of them.
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        let carriers = Set(dancers.values.compactMap(\.rides))
        for dancer in fromTheBottom {
            dancer.tick(
                dt, music: music, dances: dances, isDancing: isDancing, inSync: inSync, gravity: gravity, hasLights: partyLights,
                mounts: mounts(for: dancer.id, dancer), isCarrying: carriers.contains(dancer.id))
        }
        SCNTransaction.commit()
        dancers.values.forEach { $0.paint() }
        if let speaker = bubble.speaker {
            // Whoever is left takes over.
            if let dancer = dancers[speaker] { dancer.carry(bubble) } else { pass(on: []) }
        }
        if let speaker = shout.speaker { if let dancer = dancers[speaker] { dancer.carry(shout) } else { shout.hide() } }
        Painter.shared.finish()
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

    /// Has to be called when done, since the display holds on to it.
    func stop() {
        link?.invalidate()
        link = nil
        isStopped = true
        NotificationCenter.default.removeObserver(self)
    }
    private var isStopped = false

    @objc private func attach() {
        #if DEBUG
        // `--timer` keeps trial runs going while the display is asleep.
        if CommandLine.arguments.contains("--timer") {
            if last == nil { last = 0; Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated {
                    guard let self, !self.isStopped else { return }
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
