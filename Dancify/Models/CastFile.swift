import CryptoKit
import Foundation

/// The 3D file of one of the people in the gallery. Only their pictures come with the app; the files wait in the `Dancers` folder on GitHub until somebody clicks.
struct CastFile: Identifiable, Equatable, Sendable {
    enum Failure: LocalizedError, Equatable {
        case notThere, damaged

        var errorDescription: String? {
            switch self {
            case .notThere: "GitHub doesn’t have the file right now. Try again later, or look for a new version of Dancify."
            case .damaged: "What arrived isn’t the right file, so Dancify threw it away. Try again."
            }
        }
    }

    let id: String
    let bytes: Int64
    /// Nothing else is let in. A changed file needs a new name, or versions of Dancify that are already out there will refuse it.
    let sha256: String

    static let all = [
        CastFile(id: "cast-officer", bytes: 15_200_208, sha256: "eacfa0453b215f192a1fd0c83acfe7339dc089eaeeac2d26c59750257b7ef2e3"),
        CastFile(id: "cast-bride", bytes: 45_020_040, sha256: "b91f39daaeaf8ede2d6f831c0d63953dd1b2fbd49d4bac021989111b7a36ad90"),
        CastFile(id: "cast-rani", bytes: 58_517_624, sha256: "66eb60ae271a25cde65e536dcb666d6e0ae199651ee2f5028b0058cd56465879"),
        CastFile(id: "cast-anime", bytes: 8_072_292, sha256: "1f30c1dde5448d84307c3b3602a6dd529c9b98d034f3fbb31b46a8772bb1c55e"),
        CastFile(id: "cast-vera", bytes: 21_483_748, sha256: "9c49f71f29725bd4f8afd35a72e438dcee9bcdbb99a2455a8fc4493b75cf2c86"),
    ]
    static func of(_ id: String) -> CastFile? { all.first { $0.id == id } }

    private static var shelf: URL {
        #if DEBUG
        // `--dancers <folder or address>` stands in for GitHub in trial runs.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--dancers"), i + 1 < args.count {
            return args[i + 1].hasPrefix("https:") ? URL(string: args[i + 1])! : URL(fileURLWithPath: args[i + 1], isDirectory: true)
        }
        #endif
        return URL(string: "https://raw.githubusercontent.com/alimardani94/dancify/main/Dancers/")!
    }
    /// Where downloads are kept.
    static let folder: URL = {
        #if DEBUG
        // Tests, and drawing tools started with `--everybody`, use the files in the repository.
        if AppDelegate.isTesting || CommandLine.arguments.contains("--everybody") {
            return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Dancers", directoryHint: .isDirectory)
        }
        #endif
        return ModelLibrary.folder.deletingLastPathComponent().appending(path: "Cast", directoryHint: .isDirectory)
    }()

    var source: URL { Self.shelf.appending(path: "\(id).glb") }
    var url: URL { Self.folder.appending(path: "\(id).glb") }
    var size: String { bytes.formatted(.byteCount(style: .file)) }

    static var here: Set<String> { Set(all.filter { FileManager.default.fileExists(atPath: $0.url.path) }.map(\.id)) }

    /// Downloads the file, and only puts it in place once it is whole.
    func fetch(from source: URL? = nil, to target: URL? = nil, with session: URLSession = .shared, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        // Without this GitHub may send it packed, and then nobody knows how much is left.
        var request = URLRequest(url: source ?? self.source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (arrived, answer) = try await session.download(for: request, delegate: Watch(bytes, progress))
        let fm = FileManager.default
        defer { try? fm.removeItem(at: arrived) }
        if let status = (answer as? HTTPURLResponse)?.statusCode, status != 200 { throw Failure.notThere }
        let sum = try await Task.detached(priority: .userInitiated) {
            SHA256.hash(data: try Data(contentsOf: arrived, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        }.value
        guard sum == sha256 else { throw Failure.damaged }
        try Task.checkCancellation()
        let target = target ?? url
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.moveItem(at: arrived, to: target)
    }

    /// Passes on how much has arrived, in steps of a hundredth.
    private final class Watch: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let bytes: Int64, progress: @Sendable (Double) -> Void
        private var watching: NSKeyValueObservation?, last = 0
        init(_ bytes: Int64, _ progress: @escaping @Sendable (Double) -> Void) { self.bytes = bytes; self.progress = progress }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            watching = task.observe(\.countOfBytesReceived) { [weak self] task, _ in
                guard let self else { return }
                let part = Int(100 * min(1, Double(task.countOfBytesReceived) / Double(bytes)))
                guard part > last else { return }
                last = part
                progress(Double(part) / 100)
            }
        }
    }
}
