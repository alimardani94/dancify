import AppKit
import CoreTransferable
import UniformTypeIdentifiers

extension UTType {
    /// Declared in Info.plist.
    static let dancer = UTType(exportedAs: "com.example.dancify.dancer", conformingTo: .data)
}

/// A dancer with their whole wardrobe in one file, for a friend or another Mac.
///
/// A property list rather than an archive: these come from other people, and this way nothing in
/// one can end up anywhere but in the dancer's own folder.
struct DancerFile: Codable, Sendable {
    enum Failure: LocalizedError, Equatable {
        case damaged, tooNew, tooBig, builtIn

        var errorDescription: String? {
            switch self {
            case .damaged: "The file is damaged, or isn’t a Dancify dancer."
            case .tooNew: "It was made by a newer version of Dancify. Update the app to add it."
            case .tooBig: "The file is too big to be a Dancify dancer."
            case .builtIn: "The dancers who come with Dancify can’t be shared as a file. Your friends get them with the app."
            }
        }
    }

    static let ending = "dancer"
    private static let newest = 1, mostBytes = 600_000_000

    var format = newest
    var dancer: ImportedModel
    /// Everything in the dancer's folder that they need, by its path in there.
    var files: [String: Data]

    // MARK: Writing

    /// The drawings OpenAI made stay behind. They are only needed for new outfits, and show the person more clearly than the dancer does.
    init(_ model: ImportedModel, in home: URL? = nil) throws {
        guard !model.isBuiltIn else { throw Failure.builtIn }
        dancer = model
        files = [:]
        let folder = (home ?? model.folder).resolvingSymlinksInPath(), looks = [nil] + (model.outfits ?? []).map { Optional($0.id) }
        let drawings = Set(looks.flatMap { look in DancerPrompt.View.allCases.map { model.drawing($0, of: look).lastPathComponent } })
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)?.compactMap { $0 as? URL } ?? []
        for file in all where (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            let path = file.resolvingSymlinksInPath().path
            guard path.hasPrefix(folder.path + "/"), !drawings.contains(file.lastPathComponent) else { continue }
            files[String(path.dropFirst(folder.path.count + 1))] = try Data(contentsOf: file)
        }
        guard files[model.file] != nil else { throw ModelLibrary.Failure.unreadable }
    }

    func write(to file: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(self).write(to: file, options: .atomic)
    }

    // MARK: Reading

    init(contentsOf file: URL) throws {
        guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) < Self.mostBytes else { throw Failure.tooBig }
        try self.init(data: try Data(contentsOf: file))
    }

    init(data: Data) throws {
        struct Head: Decodable { var format: Int }
        guard let head = try? PropertyListDecoder().decode(Head.self, from: data) else { throw Failure.damaged }
        guard head.format <= Self.newest else { throw Failure.tooNew }
        guard let read = try? PropertyListDecoder().decode(Self.self, from: data) else { throw Failure.damaged }
        self = read
    }

    /// Puts the dancer in a folder of their own, under a new id.
    func unpack(to parent: URL) throws -> ImportedModel {
        guard files[dancer.file] != nil, ModelLibrary.readable.contains((dancer.file as NSString).pathExtension.lowercased()), files.keys.allSatisfy(Self.isInside) else { throw Failure.damaged }
        // Only what is understood is taken over.
        var model = ImportedModel(id: "model-\(UUID().uuidString)", name: ModelLibrary.displayName(dancer.name), file: dancer.file)
        model.isFromPhoto = dancer.isFromPhoto
        model.favourite = dancer.favourite.flatMap(Move.init)?.rawValue
        let outfits = (dancer.outfits ?? []).filter { files["\($0.id).glb"] != nil && $0.id.hasPrefix("outfit-") }.map { ImportedModel.Outfit(id: $0.id, name: ModelLibrary.displayName($0.name), from: $0.from) }
        if !outfits.isEmpty { model.outfits = outfits }
        if outfits.contains(where: { $0.id == dancer.wearing }) { model.wearing = dancer.wearing }

        let fm = FileManager.default, home = parent.appending(path: model.id, directoryHint: .isDirectory)
        do {
            for (path, data) in files {
                let file = home.appending(path: path)
                try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file)
            }
        } catch {
            try? fm.removeItem(at: home)
            throw error
        }
        return model
    }

    /// Whether a path stays in the folder it is put in.
    static func isInside(_ path: String) -> Bool {
        !path.isEmpty && !path.contains("\0") && path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") }
    }
}

/// Hands a dancer to AirDrop, Messages, Mail and the like. The file is only written once somebody wants it.
struct SharedDancer: Transferable {
    let model: ImportedModel

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .dancer) { SentTransferredFile(try $0.file()) }
            .suggestedFileName { "\($0.model.fileName).\(DancerFile.ending)" }
    }

    /// In a folder of its own, so that it can carry the dancer's name.
    func file() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Dancify-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "\(model.fileName).\(DancerFile.ending)")
        try DancerFile(model).write(to: file)
        return file
    }
}

extension ImportedModel {
    var fileName: String { name.replacing("/", with: "-").replacing(":", with: "-") }
    /// A Collada file is no use without the pictures beside it.
    var isSingleFile: Bool { ["glb", "usdz"].contains(url.pathExtension.lowercased()) }
}
