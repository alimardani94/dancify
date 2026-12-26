import AppKit
import Observation
import SceneKit
import UniformTypeIdentifiers

/// A dancer performing to an imaginary beat, the same way every time.
struct Performer {
    private(set) var sim: BodySim
    private(set) var party = PartyBeat(beat: 0, kick: 0)
    /// Confetti goes up on this very step.
    private(set) var isDrop = false
    private var world = BodySim.Surroundings()
    private var phrases = PhraseClock()
    private let move: Move?
    /// They are already in full swing when the clip begins.
    static let leadIn = 4.0
    private static let drop = leadIn + 8

    init(skeleton: Skeleton, signature: Move, move: Move?, bpm: Double) {
        self.move = move
        sim = BodySim(skeleton: skeleton, signature: move ?? signature, camera: StageCamera(side: 700), position: SIMD2(720, 0), seed: 11)
        world.isDancing = true
        world.bpm = bpm
        world.feel.intensity = 0.86
        world.feel.punch = 0.7
        if let move { sim.ask(.perform(move), isDancing: true) }
        while world.beat < Self.leadIn { step(1 / 60) }
    }

    mutating func step(_ dt: Double) {
        let before = world.beat
        world.beat += dt * world.bpm / 60
        let since = world.beat - world.beat.rounded(.down)
        world.feel.kick = Float(exp(-since * 60 / world.bpm / 0.13))
        world.feel.hat = Float(exp(-abs(since - 0.5) * 60 / world.bpm / 0.08))
        isDrop = before < Self.drop && world.beat >= Self.drop
        if isDrop { world.feel.sections += 1; world.feel.isRising = true }
        // One move means never moving on to the next cue.
        if move == nil { phrases.advance(beat: world.beat, bpm: world.bpm, feel: world.feel); world.cue = phrases.cue }
        sim.step(Float(dt), world)
        party = PartyBeat(beat: world.beat, kick: world.feel.kick)
    }
}

/// Films a dancer: a video for a story, a GIF for a chat, or a picture.
@MainActor @Observable
final class ClipMaker {
    enum Kind: String, CaseIterable, Identifiable {
        case video, gif, picture
        var id: Self { self }
        var title: String { switch self { case .video: "Video"; case .gif: "GIF"; case .picture: "Picture" } }
        var rate: Int { self == .gif ? 20 : 30 }
    }
    enum Shape: String, CaseIterable, Identifiable {
        case tall, square
        var id: Self { self }
        var title: String { self == .tall ? "Tall" : "Square" }
    }

    let spec: CharacterSpec
    var kind = Kind.video { didSet { if kind != oldValue { made = nil } } }
    var shape = Shape.tall { didSet { if shape != oldValue { made = nil } } }
    var backdrop = Backdrop.synthwave { didSet { if backdrop != oldValue { made = nil } } }
    var hasLights = true { didSet { if hasLights != oldValue { made = nil } } }
    var seconds = 8 { didSet { if seconds != oldValue { made = nil } } }
    /// nil is a bit of everything.
    var move: Move? { didSet { if move != oldValue { made = nil; restart() } } }
    /// Whatever is playing, so the clip fits the song when that is put under it.
    let bpm: Double

    private(set) var stage: StageScene?
    /// Follows the preview.
    private(set) var party = PartyBeat(beat: 0, kick: 0)
    /// 0…1 while a clip is being made.
    private(set) var progress: Double?
    /// The frame that was drawn last, to look at meanwhile.
    private(set) var latest: CGImage?
    /// The finished file, until something is changed.
    private(set) var made: URL?
    var problem: String?

    @ObservationIgnored private var performer: Performer?
    @ObservationIgnored private var ticker: DisplayTicker?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(_ spec: CharacterSpec, bpm: Double?) {
        self.spec = spec
        self.bpm = bpm.map { min(max($0, 60), 180) } ?? 120
    }

    func open(_ stage: StageScene) {
        self.stage = stage
        restart()
        ticker = DisplayTicker { [weak self] dt in self?.preview(dt) }
        ticker?.rate = 30
    }

    func close() {
        work?.cancel()
        ticker?.stop()
        ticker = nil
    }

    private func restart() {
        guard let stage else { return }
        performer = Performer(skeleton: stage.rig.skeleton, signature: spec.signature, move: move, bpm: bpm)
    }

    private func preview(_ dt: Double) {
        guard progress == nil, performer != nil else { return }
        step(dt)
        party = performer!.party
    }

    private func step(_ dt: Double) {
        guard let stage else { return }
        performer!.step(dt)
        let sim = performer!.sim
        if performer!.isDrop, hasLights { stage.celebrate() }
        stage.party = hasLights ? performer!.party : nil
        stage.hidesFloor = kind == .gif && backdrop == .clear
        stage.update(sim.pose, expression: sim.expression, squash: sim.squash, height: sim.height, dt: Float(dt), chair: sim.chair, prop: sim.prop, facing: sim.facing)
    }

    // MARK: Framing

    /// Pixels of the finished file. Both sides are even, as video needs.
    var size: CGSize {
        let width: CGFloat = kind == .gif ? 420 : 1080
        return CGSize(width: width, height: shape == .square ? width : (width * 16 / 9 / 2).rounded() * 2)
    }

    /// The square the dancer is filmed in, from the bottom left, and how high their feet are.
    static func frame(_ shape: Shape, in size: CGSize) -> (dancer: CGRect, floor: CGFloat) {
        let side = size.width * (shape == .square ? 1.06 : 1.36), floor = size.height * (shape == .square ? 0.085 : 0.20)
        let feet = CGFloat(StageCamera(side: Double(side)).floorPoint.y)
        return (CGRect(x: (size.width - side) / 2, y: floor - feet, width: side, height: side), floor)
    }

    private func draw(_ dancer: CGImage?, in c: CGContext) {
        let (rect, floor) = Self.frame(shape, in: size)
        backdrop.draw(in: c, size: size, floor: floor, party: performer?.party ?? party)
        c.interpolationQuality = .high
        if let dancer { c.draw(dancer, in: rect) }
    }

    // MARK: Making it

    func start() {
        guard progress == nil, stage != nil else { return }
        progress = 0
        problem = nil
        work = Task {
            do { made = try await film() } catch { if !(error is CancellationError) { problem = error.localizedDescription } }
            progress = nil
            latest = nil
            work = nil
            if kind != .picture { restart() }
        }
    }
    func cancel() { work?.cancel() }

    var type: UTType { switch kind { case .video: backdrop == .clear ? .quickTimeMovie : .mpeg4Movie; case .gif: .gif; case .picture: .png } }
    var fileName: String { "\(spec.name.replacing("/", with: "-").replacing(":", with: "-")) Dancing.\(type.preferredFilenameExtension ?? "mp4")" }

    func film() async throws -> URL {
        guard let stage else { throw ClipFailure.unwritable }
        let folder = FileManager.default.temporaryDirectory.appending(path: "Dancify-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: fileName)
        do {
            let side = Self.frame(shape, in: size).dancer.width, renderer = SCNRenderer(device: nil, options: nil)
            renderer.scene = stage.scene
            renderer.pointOfView = stage.cameraNode
            func shoot() -> CGImage? {
                renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .multisampling4X).cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            if kind == .picture {
                // Just what the preview shows.
                let sink = try PictureSink(file, size: size, frames: 1, rate: nil), dancer = shoot()
                try await sink.add { draw(dancer, in: $0) }
                try await sink.finish()
                return file
            }
            restart()
            stage.calm()
            let count = frames, rate = kind.rate, steps = 60 / rate
            let sink: any FrameSink = kind == .gif ? try PictureSink(file, size: size, frames: count, rate: rate) : try MovieSink(file, size: size, rate: rate, isClear: backdrop == .clear)
            for i in 0..<count {
                try Task.checkCancellation()
                for _ in 0..<steps { step(1 / 60) }
                let dancer = autoreleasepool { shoot() }
                try await sink.add { draw(dancer, in: $0) }
                if i % 3 == 0 { latest = dancer; party = performer!.party }
                progress = Double(i + 1) / Double(count)
                // The dancers on the desktop, and the Stop button, get their turn.
                try await Task.sleep(for: .milliseconds(1))
            }
            try await sink.finish()
            return file
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// Whole bars, so that a GIF comes round on the beat.
    var frames: Int {
        let bars = max(1, (Double(seconds) * bpm / 240).rounded())
        return Int((bars * 240 / bpm * Double(kind.rate)).rounded())
    }
}
