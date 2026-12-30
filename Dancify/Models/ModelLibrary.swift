import AppKit
import SceneKit
import UniformTypeIdentifiers

/// A dancer the user brought along. Files live in Application Support, so the original
/// download can be moved or deleted.
struct ImportedModel: Codable, Identifiable, Sendable, Equatable {
    var id: String
    var name: String
    /// Model file, relative to this dancer's folder.
    var file: String
    /// Made by Dancify from the user's photos.
    var isFromPhoto: Bool?
    /// Chosen by the user; otherwise everybody gets one of their own.
    var favourite: String?
    /// Other clothes, each a 3D file of its own next to the original.
    var outfits: [Outfit]?
    /// The outfit they have on, or nil for the original.
    var wearing: String?

    struct Outfit: Codable, Identifiable, Sendable, Equatable {
        /// Also what its files are called.
        var id = "outfit-\(UUID().uuidString)"
        var name: String
        /// What they had on when it was made, which is where their head comes from. Nil is the original.
        var from: String?
    }

    /// Comes with Dancify, rather than from the user.
    var isBuiltIn: Bool { id.hasPrefix("cast-") }

    var folder: URL { ModelLibrary.folder.appending(path: id, directoryHint: .isDirectory) }
    var url: URL { isBuiltIn ? Bundle.main.url(forResource: id, withExtension: "glb") ?? folder : model(of: wearing) }
    var thumbnail: URL { isBuiltIn ? Bundle.main.url(forResource: id, withExtension: "png") ?? folder : picture(of: wearing) }

    /// The files of an outfit, or of the original.
    func model(of outfit: Outfit.ID?) -> URL { folder.appending(path: outfit.map { "\($0).glb" } ?? file) }
    func picture(of outfit: Outfit.ID?) -> URL { folder.appending(path: "\(outfit ?? "thumbnail").png") }
    /// The looks an outfit goes back to, the nearest first and the original last.
    func looks(before outfit: Outfit.ID) -> [URL] {
        var out: [URL] = [], seen: Set = [outfit], next = outfits?.first { $0.id == outfit }?.from
        while let id = next, seen.insert(id).inserted, let look = outfits?.first(where: { $0.id == id }) { out.append(model(of: id)); next = look.from }
        return out + [model(of: nil)]
    }
    /// What OpenAI drew this look from, for the next change of clothes. Dancers from before 1.4 and from 3D files have none.
    func drawing(_ view: DancerPrompt.View, of outfit: Outfit.ID?) -> URL { folder.appending(path: "\(outfit ?? "original")-\(view.rawValue).jpg") }

    func save(_ drawings: [DancerPrompt.View: Data], of outfit: Outfit.ID?) {
        // Only a shortcut for later, so doing without is fine.
        for (view, data) in drawings { try? data.write(to: drawing(view, of: outfit)) }
    }

    var spec: CharacterSpec {
        // A stable favourite move, so each model has some character of its own.
        // Later additions are left out, or everybody's favourite would change with each one.
        let moves = Move.allCases.prefix { $0 != .bachata }.filter { $0 != .robot }
        let pick = id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % moves.count
        return CharacterSpec(id: id, name: name, tagline: isFromPhoto == true ? "From your photo" : "Your model", look: .model(self), signature: favourite.flatMap(Move.init) ?? moves[pick])
    }
}

enum ModelLibrary {
    enum Failure: LocalizedError, Equatable {
        case fbx, unsupported(String), nothingInside, badArchive, unreadable

        var errorDescription: String? {
            switch self {
            case .fbx: "macOS can’t read FBX files. On Mixamo choose “Collada (.dae)” as the format, or open the FBX in Blender and export it as .glb."
            case let .unsupported(ext): "Dancify can’t read “.\(ext)” files. Use a Dancify dancer, .glb, Collada (.dae), USDZ, or a .zip or .rar with one of those inside."
            case .nothingInside: "There’s no .glb, Collada (.dae) or USDZ model in there."
            case .badArchive: "That archive couldn’t be opened. If it has a password, unpack it first and choose the .glb inside."
            case .unreadable: "That model file couldn’t be read."
            }
        }
    }

    static let folder: URL = {
        #if DEBUG
        // Trial runs keep their models away from the real ones.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--library"), i + 1 < args.count { return URL(fileURLWithPath: args[i + 1]).appending(path: "Models", directoryHint: .isDirectory) }
        #endif
        return URL.applicationSupportDirectory.appending(path: "Dancify/Models", directoryHint: .isDirectory)
    }()
    static let readable = ["dae", "glb", "usdz", "usdc", "usda", "usd", "scn"]

    /// Includes FBX so that picking one explains what to do instead of being greyed out.
    static let pickable: [UTType] = [.zip, .folder, .usdz, .sceneKitScene]
        + [DancerFile.ending, "rar", "glb", "dae", "usdc", "usda", "usd", "fbx"].compactMap { UTType(filenameExtension: $0) }

    private static var index: URL { folder.appending(path: "models.json") }

    static func load() -> [ImportedModel] {
        guard let data = try? Data(contentsOf: index) else { return [] }
        let all = (try? JSONDecoder().decode([ImportedModel].self, from: data)) ?? [], fm = FileManager.default
        return all.compactMap { model in
            var model = model
            model.outfits = model.outfits?.filter { [model] in fm.fileExists(atPath: model.model(of: $0.id).path) }
            if model.outfits?.contains(where: { $0.id == model.wearing }) != true { model.wearing = nil }
            return fm.fileExists(atPath: model.url.path) ? model : nil
        }
    }

    static func save(_ models: [ImportedModel]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(models).write(to: index, options: .atomic)
    }

    /// Copies a model and the textures it uses into `destination`.
    static func copyIn(_ source: URL, to parent: URL = folder) throws -> ImportedModel {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isFolder) else { throw Failure.unreadable }

        if source.pathExtension.lowercased() == DancerFile.ending { return try DancerFile(contentsOf: source).unpack(to: parent) }

        var model = source
        var unpacked: URL?
        defer { if let unpacked { try? fm.removeItem(at: unpacked) } }
        if isArchive(source) {
            let temp = fm.temporaryDirectory.appending(path: "Dancify-\(UUID().uuidString)", directoryHint: .isDirectory)
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            unpacked = temp
            try unpack(source, to: temp)
            model = try findModel(in: temp)
        } else if isFolder.boolValue {
            model = try findModel(in: source)
        }

        let ext = model.pathExtension.lowercased()
        if ext == "fbx" { throw Failure.fbx }
        guard readable.contains(ext) else { throw Failure.unsupported(ext) }

        let id = "model-\(UUID().uuidString)"
        let home = parent.appending(path: id, directoryHint: .isDirectory)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        do {
            let file = "model.\(ext)"
            try fm.copyItem(at: model, to: home.appending(path: file))
            if ext == "dae" { try copyTextures(of: model, to: home) }
            let title = title(source, model)
            return ImportedModel(id: id, name: displayName(title), file: file)
        } catch {
            try? fm.removeItem(at: home)
            throw error
        }
    }

    /// A dancer in what they are wearing. Outfits made from drawings get the dancer's own head, which no drawing can replace.
    static func scene(_ model: ImportedModel) async throws -> SCNScene {
        guard !model.isBuiltIn, let outfit = model.wearing else { return try await scene(model.url) }
        return try await scene(model.url, headFrom: model.looks(before: outfit))
    }

    /// With `mustFit` it fails rather than show somebody with the face of a drawing.
    static func scene(_ body: URL, headFrom looks: [URL], mustFit: Bool = false) async throws -> SCNScene {
        let scene = try await scene(body)
        guard isDrawn(scene) else { return scene }
        let head: SCNScene
        do { head = try await ownHead(in: looks) } catch { if mustFit { throw error }; return scene }
        struct Pair: @unchecked Sendable { let body: SCNScene, head: SCNScene, fits: Bool }
        let pair = Pair(body: scene, head: head, fits: false)
        let done = await Task.detached(priority: .userInitiated) { Pair(body: pair.body, head: pair.head, fits: KeptHead.put(from: pair.head, on: pair.body)) }.value
        if mustFit, !done.fits { throw KeptHead.Failure.noFit }
        return done.body
    }

    /// Checked before anything is drawn or paid for: a dancer whose head can't be told apart would come back with another face.
    static func checkHead(of model: ImportedModel) async throws {
        struct Box: @unchecked Sendable { let scene: SCNScene }
        let box = Box(scene: try await ownHead(in: [model.url] + (model.wearing.map(model.looks) ?? [])))
        guard await Task.detached(priority: .userInitiated, operation: { KeptHead.isFound(in: box.scene) }).value else { throw KeptHead.Failure.noHead }
    }

    /// The first look with a head of its own. An outfit made from drawings only has a borrowed one, and then it's the original's.
    private static func ownHead(in looks: [URL]) async throws -> SCNScene {
        for look in looks.dropLast() { if let scene = try? await scene(look), !isDrawn(scene) { return scene } }
        guard let original = looks.last else { throw Failure.unreadable }
        return try await scene(original)
    }

    /// Whether Dancify made this body itself.
    private static func isDrawn(_ scene: SCNScene) -> Bool { scene.rootNode.name == GLBReader.ours }

    // SceneKit serialises its file readers internally and waits for an external
    // process for COLLADA. Don't tie up every Swift worker waiting for that lock
    // when opening a group of dancers. GLB has its own reader and stays parallel.
    private static let sceneFiles = DispatchQueue(label: "Dancify.SceneFiles", qos: .userInitiated)

    static func scene(_ url: URL) async throws -> SCNScene {
        struct Box: @unchecked Sendable { let scene: SCNScene }
        if url.pathExtension.lowercased() == "glb" {
            return try await Task.detached(priority: .userInitiated) {
                let scene = try GLBReader.scene(url)
                SkinBuilder.attach(scene)
                return Box(scene: scene)
            }.value.scene
        }
        let box: Box = try await withCheckedThrowingContinuation { continuation in
            sceneFiles.async {
                // Passing asset folders here makes macOS refuse every Collada file, so
                // copyIn makes sure textures sit exactly where the model says they are.
                guard let scene = try? SCNScene(url: url, options: [
                    .convertToYUp: true, .animationImportPolicy: SCNSceneSource.AnimationImportPolicy.playUsingSceneTimeBase,
                ]) else {
                    continuation.resume(throwing: Failure.unreadable)
                    return
                }
                SkinBuilder.attach(scene)
                continuation.resume(returning: Box(scene: scene))
            }
        }
        return box.scene
    }

    static func displayName(_ file: String) -> String {
        let words = file.replacing("_", with: " ").replacing("-", with: " ").replacing("+", with: " ").split(separator: " ")
        let name = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return name.isEmpty ? "Dancer" : String(name.prefix(28))
    }

    private static func findModel(in folder: URL) throws -> URL {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])?
            .compactMap { $0 as? URL } ?? []
        for ext in readable { if let hit = files.first(where: { $0.pathExtension.lowercased() == ext }) { return hit } }
        if files.contains(where: { $0.pathExtension.lowercased() == "fbx" }) { throw Failure.fbx }
        throw Failure.nothingInside
    }

    private static func isArchive(_ file: URL) -> Bool { ["zip", "rar"].contains(file.pathExtension.lowercased()) }

    /// Downloads often call the file itself "GLB" or "model"; then what it came in has the better name.
    private static func title(_ source: URL, _ model: URL) -> String {
        if isArchive(source) { return source.deletingPathExtension().lastPathComponent }
        let dull: Set = ["glb", "gltf", "dae", "usdz", "fbx", "obj", "model", "models", "scene", "source", "mesh", "untitled", "3d", "3d file", "3d files", "3d model", "files", "file"]
        var place = model.deletingPathExtension()
        for _ in 0..<4 where dull.contains(place.lastPathComponent.lowercased()) { place.deleteLastPathComponent() }
        let name = place.lastPathComponent
        return name == "/" || ["downloads", "desktop", "documents"].contains(name.lowercased()) ? model.deletingPathExtension().lastPathComponent : name
    }

    private static func unpack(_ archive: URL, to folder: URL) throws {
        if archive.pathExtension.lowercased() == "zip" {
            _ = try run("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path])
            return
        }
        // These downloads can hold gigabytes for other programs, so only take what is of use here.
        let inside = Set(try run("/usr/bin/bsdtar", ["-tf", archive.path]).split(separator: "\n").map { ($0 as NSString).pathExtension })
        let models = inside.filter { readable.contains($0.lowercased()) }
        guard let best = readable.first(where: { ext in models.contains { $0.lowercased() == ext } }) else {
            throw inside.contains { $0.lowercased() == "fbx" } ? Failure.fbx : Failure.nothingInside
        }
        let wanted = inside.filter { $0.lowercased() == best || (best != "glb" && ["png", "jpg", "jpeg", "tga", "tif", "tiff", "bmp"].contains($0.lowercased())) }
        _ = try run("/usr/bin/bsdtar", ["-xf", archive.path, "-C", folder.path] + wanted.flatMap { ["--include", "*.\($0)"] })
    }

    private static func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.badArchive }
        return String(decoding: data, as: UTF8.self)
    }

    /// Copies only the images the Collada file names, and only from beside it, so choosing a
    /// model in Downloads never drags the rest of the folder along. References that point
    /// elsewhere (often a path on the author's computer) are rewritten to the copy.
    private static func copyTextures(of model: URL, to home: URL) throws {
        let fm = FileManager.default
        let original = String(decoding: try Data(contentsOf: model), as: UTF8.self)
        var text = original
        let source = model.deletingLastPathComponent()
        for match in original.matches(of: /<(?:init_from|ref)[^>]*>\s*([^<]+?)\s*<\//) {
            let written = String(match.1)
            let raw = written.removingPercentEncoding ?? written
            let parts = raw.split(whereSeparator: { $0 == "/" || $0 == "\\" }).map(String.init).filter { $0 != "." }
            guard let name = parts.last, name.contains("."), !name.hasPrefix(".") else { continue }
            let isLocal = !raw.hasPrefix("/") && !raw.contains(":") && !parts.contains("..")
            let asWritten = parts.joined(separator: "/")
            let places = (isLocal ? [asWritten] : []) + ["textures/\(name)", name, "images/\(name)"]
            guard let place = places.first(where: { fm.fileExists(atPath: source.appending(path: $0).path) }) else { continue }
            let target = home.appending(path: place)
            if !fm.fileExists(atPath: target.path) {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: source.appending(path: place), to: target)
            }
            if place != asWritten || !isLocal {
                let link = place.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? place
                text = text.replacing(">\(written)<", with: ">\(link)<")
            }
        }
        if text != original { try Data(text.utf8).write(to: home.appending(path: "model.dae")) }
    }
}
