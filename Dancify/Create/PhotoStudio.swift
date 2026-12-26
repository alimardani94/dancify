import AppKit
import Observation
import UniformTypeIdentifiers

/// Makes a dancer from photos: OpenAI draws the person from three sides, then Dancify builds the 3D figure on this Mac.
@MainActor @Observable
final class PhotoStudio {
    struct Photo: Identifiable {
        let id = UUID()
        let data: Data, image: NSImage
    }

    static let mostPhotos = 4
    nonisolated static func isPhoto(_ file: URL) -> Bool { UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true }

    let sketcher = Sketcher()
    private(set) var photos: [Photo] = [] { didSet { sketcher.forget() } }
    var name = ""
    var notes = "" { didSet { if notes != oldValue { sketcher.forget() } } }
    var quality = OpenAIImages.Quality.best { didSet { if quality != oldValue { sketcher.forget() } } }
    private(set) var hasKey: Bool
    var step: Sketcher.Step? { sketcher.step }
    var drawings: [DancerPrompt.View: Data] { sketcher.drawings }
    var problem: String? {
        get { sketcher.problem }
        set { sketcher.problem = newValue }
    }
    var showsSheet = false

    var canStart: Bool { hasKey && !photos.isEmpty && step == nil }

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

    /// Something to draw with, or nil when the user's key can't be read.
    func readyPainter() -> OpenAIImages? {
        guard let key else { hasKey = false; return nil }
        return painter(key)
    }
    static let lostKey = "Your OpenAI key couldn’t be read from the Keychain. Enter it again."

    /// Makes the dancer and hands the finished file to `deliver`.
    func start(_ deliver: @escaping (_ file: URL, _ name: String) async throws -> Void) {
        guard canStart else { return }
        guard let painter = readyPainter() else { problem = Self.lostKey; return }
        let shots = photos.map(\.data), notes = notes
        sketcher.start(with: painter, quality: quality) { view in
            Sketcher.Request(prompt: DancerPrompt.text(view, photos: shots.count, notes: notes), pictures: shots)
        } deliver: { [self] file in
            try await deliver(file, ModelLibrary.displayName(name.trimmingCharacters(in: .whitespacesAndNewlines)))
            photos = []; name = ""; self.notes = ""
            showsSheet = false
        }
    }

    func cancel() { sketcher.cancel() }
}
