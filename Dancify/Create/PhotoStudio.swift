import AppKit
import Observation
import UniformTypeIdentifiers

/// Makes a dancer from photos: OpenAI draws the person from three sides, then Dancify builds the 3D figure on this Mac.
@MainActor @Observable
final class PhotoStudio {
    enum Step: Int, CaseIterable, Comparable {
        case front, around, body
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
        var label: String {
            switch self {
            case .front: "Drawing the front"
            case .around: "Drawing the back and side"
            case .body: "Building the 3D dancer"
            }
        }
    }

    struct Photo: Identifiable {
        let id = UUID()
        let data: Data, image: NSImage
    }

    static let mostPhotos = 4
    nonisolated static func isPhoto(_ file: URL) -> Bool { UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true }

    private(set) var photos: [Photo] = [] { didSet { drawings = [:] } }
    var name = ""
    var notes = "" { didSet { if notes != oldValue { drawings = [:] } } }
    var quality = OpenAIImages.Quality.best { didSet { if quality != oldValue { drawings = [:] } } }
    private(set) var hasKey: Bool
    /// What is being done right now, or nil.
    private(set) var step: Step?
    var problem: String?
    /// Kept until something changes, so trying again never pays for the same drawing twice.
    private(set) var drawings: [DancerPrompt.View: Data] = [:]
    var showsSheet = false

    var canStart: Bool { hasKey && !photos.isEmpty && step == nil }

    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let keys: OpenAIKey
    @ObservationIgnored private var painter: (String) -> OpenAIImages = { OpenAIImages(key: $0) }

    #if DEBUG
    /// Works with a stand-in for OpenAI from now on, and with a made-up key.
    func pretend() { painter = PretendOpenAI.images; pretendKey = "sk-pretend-0123456789abcdef"; hasKey = true }
    @ObservationIgnored private var pretendKey: String?
    private var key: String? { pretendKey ?? keys.load() }
    #else
    private var key: String? { keys.load() }
    #endif

    init(keys: OpenAIKey = .shared) {
        self.keys = keys
        hasKey = keys.isSaved
    }

    /// Returns whether the text could be a key.
    @discardableResult func saveKey(_ text: String) -> Bool {
        guard let key = OpenAIKey.tidy(text) else { problem = "That doesn’t look like an OpenAI API key. Keys start with “sk-”."; return false }
        do { try keys.save(key); hasKey = true; problem = nil; return true } catch { problem = error.localizedDescription; return false }
    }

    func deleteKey() {
        do { try keys.delete(); hasKey = false } catch { problem = error.localizedDescription }
    }

    func add(_ files: [URL]) {
        problem = nil
        for file in files {
            guard photos.count < Self.mostPhotos else { problem = "Up to \(Self.mostPhotos) photos can be used."; return }
            let isOpen = file.startAccessingSecurityScopedResource()
            defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
            guard let raw = try? Data(contentsOf: file), let data = Picture.prepared(raw), let image = NSImage(data: data) else {
                problem = "“\(file.lastPathComponent)” isn’t a photo Dancify can open."
                continue
            }
            photos.append(Photo(data: data, image: image))
        }
    }

    func remove(_ photo: Photo) { photos.removeAll { $0.id == photo.id } }

    /// Makes the dancer and hands the finished file to `deliver`.
    func start(_ deliver: @escaping (_ file: URL, _ name: String) async throws -> Void) {
        guard canStart else { return }
        guard let key else { problem = "Your OpenAI key couldn’t be read from the Keychain. Enter it again."; hasKey = false; return }
        problem = nil
        step = .front
        work = Task {
            do {
                let file = try await make(key)
                defer { try? FileManager.default.removeItem(at: file) }
                try Task.checkCancellation()
                try await deliver(file, ModelLibrary.displayName(name.trimmingCharacters(in: .whitespacesAndNewlines)))
                photos = []; name = ""; notes = ""
                showsSheet = false
            } catch {
                // Stopping is not a problem worth telling about.
                if !(error is CancellationError), !Task.isCancelled { problem = error.localizedDescription }
            }
            step = nil
            work = nil
        }
    }

    func cancel() { work?.cancel() }

    private func make(_ key: String) async throws -> URL {
        let painter = painter(key), shots = photos.map(\.data), notes = notes, quality = quality
        func prompt(_ view: DancerPrompt.View) -> String { DancerPrompt.text(view, photos: shots.count, notes: notes) }

        let front: Data
        if let kept = drawings[.front] { front = kept } else {
            front = try await painter.draw(prompt(.front), from: shots, quality: quality)
            try await Task.detached(priority: .userInitiated) {
                guard let image = Picture.image(front) else { throw OpenAIImages.Failure.noPicture }
                try PhotoBody.check(front: image)
            }.value
            drawings[.front] = front
        }

        step = .around
        guard let reference = Picture.image(front).flatMap({ Picture.jpeg($0, quality: 0.92) }) else { throw OpenAIImages.Failure.noPicture }
        let missing = [DancerPrompt.View.back, .side].filter { drawings[$0] == nil }
        // When one fails the other is still paid for, so it is waited for and kept.
        var failure: (any Error)?
        await withTaskGroup(of: (DancerPrompt.View, Result<Data, any Error>).self) { group in
            for view in missing {
                let prompt = prompt(view)
                group.addTask {
                    do { return (view, .success(try await painter.draw(prompt, from: [reference] + shots, quality: quality))) } catch { return (view, .failure(error)) }
                }
            }
            for await (view, result) in group {
                switch result {
                case let .success(data): drawings[view] = data
                case let .failure(error): failure = failure ?? error
                }
            }
        }
        if let failure { throw failure }

        step = .body
        guard let back = drawings[.back], let side = drawings[.side] else { throw OpenAIImages.Failure.noPicture }
        do {
            return try await Task.detached(priority: .userInitiated) {
                guard let f = Picture.image(front), let b = Picture.image(back), let s = Picture.image(side) else { throw OpenAIImages.Failure.noPicture }
                let file = FileManager.default.temporaryDirectory.appending(path: "Dancify-\(UUID().uuidString).glb")
                try PhotoBody(front: f, back: b, side: s).glb().write(to: file)
                return file
            }.value
        } catch {
            // The same drawings would only fail again.
            switch error as? PhotoBody.Failure {
            case .badSide, .noFigure(.side): drawings[.side] = nil
            case .noFigure(.back): drawings[.back] = nil
            default: drawings = [:]
            }
            throw error
        }
    }
}
