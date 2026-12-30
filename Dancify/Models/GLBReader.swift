import AppKit
import SceneKit
import simd

/// Reads binary glTF (.glb), which macOS can't open by itself: meshes, skins, materials,
/// textures and one animation, as an ordinary SceneKit scene.
///
/// Face shapes (morph targets), cameras and lights are left out; a dancer has no use for them.
struct GLBReader {
    enum Failure: LocalizedError, Equatable {
        case damaged, oldVersion, compressed, separateFiles

        var errorDescription: String? {
            switch self {
            case .damaged: "This .glb file is damaged or incomplete."
            case .oldVersion: "This .glb uses an old version of the format. Export it again as glTF 2.0."
            case .compressed: "This .glb is compressed in a way Dancify can’t read. Export it again with Draco or Meshopt compression turned off."
            case .separateFiles: "This .glb keeps its shape in a separate file. Export it again as a single .glb."
            }
        }
    }

    static func scene(_ url: URL) throws -> SCNScene {
        var reader = try GLBReader(Data(contentsOf: url, options: .mappedIfSafe))
        return try reader.build()
    }

    // MARK: The parts of the format that matter here

    private struct File: Decodable {
        struct Asset: Decodable { var generator: String? }
        struct Scene: Decodable { var nodes: [Int]? }
        struct Node: Decodable {
            var name: String?, children: [Int]?, mesh: Int?, skin: Int?
            var matrix: [Float]?, translation: [Float]?, rotation: [Float]?, scale: [Float]?
        }
        struct Primitive: Decodable { var attributes: [String: Int], indices: Int?, material: Int?, mode: Int? }
        struct Mesh: Decodable { var primitives: [Primitive] }
        struct Skin: Decodable { var joints: [Int], inverseBindMatrices: Int? }
        struct Accessor: Decodable {
            struct Sparse: Decodable {
                struct Part: Decodable { var bufferView: Int, byteOffset: Int?, componentType: Int? }
                var count: Int, indices: Part, values: Part
            }
            var bufferView: Int?, byteOffset: Int?, componentType: Int, normalized: Bool?, count: Int, type: String, sparse: Sparse?
        }
        struct View: Decodable { var buffer: Int, byteOffset: Int?, byteLength: Int, byteStride: Int? }
        struct Buffer: Decodable { var uri: String? }
        struct Image: Decodable { var uri: String?, bufferView: Int? }
        struct Texture: Decodable {
            struct Extensions: Decodable {
                struct Source: Decodable { var source: Int? }
                var EXT_texture_webp: Source?
            }
            var source: Int?, sampler: Int?, extensions: Extensions?
        }
        struct Sampler: Decodable { var wrapS: Int?, wrapT: Int? }
        struct TextureInfo: Decodable {
            struct Extensions: Decodable {
                struct Transform: Decodable { var offset: [Float]?, scale: [Float]?, rotation: Float?, texCoord: Int? }
                var KHR_texture_transform: Transform?
            }
            var index: Int, texCoord: Int?, scale: Double?, strength: Double?, extensions: Extensions?
        }
        struct Material: Decodable {
            struct Metallic: Decodable {
                var baseColorFactor: [Double]?, baseColorTexture: TextureInfo?
                var metallicFactor: Double?, roughnessFactor: Double?, metallicRoughnessTexture: TextureInfo?
            }
            struct Extensions: Decodable {
                struct Glossiness: Decodable { var diffuseFactor: [Double]?, diffuseTexture: TextureInfo?, glossinessFactor: Double? }
                var KHR_materials_pbrSpecularGlossiness: Glossiness?
            }
            var name: String?, pbrMetallicRoughness: Metallic?, extensions: Extensions?
            var normalTexture: TextureInfo?, occlusionTexture: TextureInfo?, emissiveTexture: TextureInfo?
            var emissiveFactor: [Double]?, alphaMode: String?, alphaCutoff: Double?
        }
        struct Animation: Decodable {
            struct Channel: Decodable {
                struct Target: Decodable { var node: Int?, path: String }
                var sampler: Int, target: Target
            }
            struct Sampler: Decodable { var input: Int, output: Int, interpolation: String? }
            var name: String?, channels: [Channel], samplers: [Sampler]
        }
        var asset: Asset?, scene: Int?, scenes: [Scene]?, nodes: [Node]?, meshes: [Mesh]?, skins: [Skin]?, accessors: [Accessor]?, bufferViews: [View]?
        var buffers: [Buffer]?, images: [Image]?, textures: [Texture]?, samplers: [Sampler]?, materials: [Material]?, animations: [Animation]?
        var extensionsRequired: [String]?
    }

    private let file: File
    private let buffers: [Data]
    private var images: [String: CGImage] = [:]
    private var materials: [Int: SCNMaterial] = [:]
    /// Dancers made from photos are painted right up to the edges, and their pieces only match with those.
    private var isOurs: Bool { file.asset?.generator == Self.ours }
    /// Also the name of the root of their scene.
    static let ours = "Dancify"

    init(_ data: Data) throws {
        func word(_ at: Int) throws -> Int {
            guard at >= 0, at + 4 <= data.count else { throw Failure.damaged }
            return (0..<4).reduce(0) { $0 | Int(data[data.startIndex + at + $1]) << (8 * $1) }
        }
        guard try word(0) == 0x4654_6C67 else { throw Failure.damaged }
        guard try word(4) == 2 else { throw Failure.oldVersion }
        var json: Data?, binary: Data?, at = 12
        while at + 8 <= data.count {
            let length = try word(at), kind = try word(at + 4)
            guard at + 8 + length <= data.count else { throw Failure.damaged }
            // A slice, not a copy: these files can be hundreds of megabytes.
            let chunk = data[(data.startIndex + at + 8)..<(data.startIndex + at + 8 + length)]
            if kind == 0x4E4F_534A, json == nil { json = chunk } else if kind == 0x004E_4942, binary == nil { binary = chunk }
            at += 8 + length
        }
        guard let json, let file = try? JSONDecoder().decode(File.self, from: json) else { throw Failure.damaged }
        if (file.extensionsRequired ?? []).contains(where: { $0.contains("draco") || $0.contains("meshopt") }) { throw Failure.compressed }
        self.file = file
        buffers = try (file.buffers ?? []).enumerated().map { i, buffer in
            if let uri = buffer.uri {
                guard let inline = Self.inline(uri) else { throw Failure.separateFiles }
                return inline
            }
            guard i == 0, let binary else { throw Failure.damaged }
            return binary
        }
    }

    private static func inline(_ uri: String) -> Data? {
        guard uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(uri[uri.index(after: comma)...]))
    }

    private static func item<T>(_ list: [T]?, _ i: Int) throws -> T {
        guard let list, list.indices.contains(i) else { throw Failure.damaged }
        return list[i]
    }

    // MARK: Numbers

    private struct Column<T> { var values: [T], width: Int; var count: Int { values.count / max(width, 1) } }

    private static func size(_ componentType: Int) throws -> Int {
        switch componentType {
        case 5120, 5121: 1
        case 5122, 5123: 2
        case 5125, 5126: 4
        default: throw Failure.damaged
        }
    }

    /// Calls `each` with the position of every component, after checking it all lies inside the file.
    private func walk(view: Int, offset: Int, count: Int, width: Int, type: Int, _ each: (UnsafeRawBufferPointer, Int, Int) -> Void) throws {
        let v = try Self.item(file.bufferViews, view), data = try Self.item(buffers, v.buffer), size = try Self.size(type)
        let start = (v.byteOffset ?? 0) + offset, stride = v.byteStride.flatMap { $0 > 0 ? $0 : nil } ?? size * width
        guard count >= 0, count < 50_000_000, offset >= 0, start >= 0, stride >= size, v.byteLength >= 0 else { throw Failure.damaged }
        guard count > 0 else { return }
        let end = start + stride * (count - 1) + size * width
        guard end <= data.count, end <= (v.byteOffset ?? 0) + v.byteLength else { throw Failure.damaged }
        data.withUnsafeBytes { raw in
            for i in 0..<count { for c in 0..<width { each(raw, start + i * stride + c * size, i * width + c) } }
        }
    }

    private static func number(_ raw: UnsafeRawBufferPointer, _ at: Int, _ type: Int, _ normalized: Bool) -> Float {
        switch type {
        case 5120: let v = Float(raw.loadUnaligned(fromByteOffset: at, as: Int8.self)); return normalized ? max(v / 127, -1) : v
        case 5121: let v = Float(raw[at]); return normalized ? v / 255 : v
        case 5122: let v = Float(raw.loadUnaligned(fromByteOffset: at, as: Int16.self)); return normalized ? max(v / 32767, -1) : v
        case 5123: let v = Float(raw.loadUnaligned(fromByteOffset: at, as: UInt16.self)); return normalized ? v / 65535 : v
        case 5125: return Float(raw.loadUnaligned(fromByteOffset: at, as: UInt32.self))
        default: return raw.loadUnaligned(fromByteOffset: at, as: Float.self)
        }
    }

    private static func whole(_ raw: UnsafeRawBufferPointer, _ at: Int, _ type: Int) -> UInt32 {
        switch type {
        case 5120, 5121: UInt32(raw[at])
        case 5122, 5123: UInt32(raw.loadUnaligned(fromByteOffset: at, as: UInt16.self))
        default: raw.loadUnaligned(fromByteOffset: at, as: UInt32.self)
        }
    }

    private func column<T>(_ index: Int, zero: T, _ read: (UnsafeRawBufferPointer, Int, Int, Bool) -> T) throws -> Column<T> {
        let a = try Self.item(file.accessors, index), type = a.componentType, normalized = a.normalized ?? false
        guard let width = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16][a.type], a.count >= 0, a.count < 50_000_000 else { throw Failure.damaged }
        var out = [T](repeating: zero, count: a.count * width)
        if let view = a.bufferView {
            try walk(view: view, offset: a.byteOffset ?? 0, count: a.count, width: width, type: type) { raw, at, i in out[i] = read(raw, at, type, normalized) }
        }
        if let s = a.sparse {
            var places: [Int] = []
            let kind = s.indices.componentType ?? 5123
            try walk(view: s.indices.bufferView, offset: s.indices.byteOffset ?? 0, count: s.count, width: 1, type: kind) { raw, at, _ in places.append(Int(Self.whole(raw, at, kind))) }
            guard places.allSatisfy({ $0 < a.count }) else { throw Failure.damaged }
            try walk(view: s.values.bufferView, offset: s.values.byteOffset ?? 0, count: s.count, width: width, type: type) { raw, at, i in
                out[places[i / width] * width + i % width] = read(raw, at, type, normalized)
            }
        }
        return Column(values: out, width: width)
    }

    private func floats(_ i: Int) throws -> Column<Float> { try column(i, zero: 0, Self.number) }
    private func wholes(_ i: Int) throws -> Column<UInt32> { try column(i, zero: 0) { raw, at, type, _ in Self.whole(raw, at, type) } }

    // MARK: Building the scene

    private mutating func build() throws -> SCNScene {
        let scene = SCNScene(), list = file.nodes ?? []
        if isOurs { scene.rootNode.name = Self.ours }
        let nodes = list.map { n -> SCNNode in
            let node = SCNNode()
            node.name = n.name
            if let m = n.matrix, m.count == 16 {
                node.simdTransform = Self.matrix(m[...])
            } else {
                if let t = n.translation, t.count == 3 { node.simdPosition = V3(t[0], t[1], t[2]) }
                if let r = n.rotation, r.count == 4 { node.simdOrientation = Quat(ix: r[0], iy: r[1], iz: r[2], r: r[3]).normalized }
                if let s = n.scale, s.count == 3 { node.simdScale = V3(s[0], s[1], s[2]) }
            }
            return node
        }
        // Every node has one parent at most, and nobody is their own ancestor.
        var parents = [Int?](repeating: nil, count: list.count)
        for (i, n) in list.enumerated() {
            for child in n.children ?? [] {
                guard list.indices.contains(child), parents[child] == nil else { throw Failure.damaged }
                var up: Int? = i
                while let here = up { guard here != child else { throw Failure.damaged }; up = parents[here] }
                parents[child] = i
                nodes[i].addChildNode(nodes[child])
            }
        }
        let shown = file.scenes.flatMap { $0.indices.contains(file.scene ?? 0) ? $0[file.scene ?? 0].nodes : nil } ?? list.indices.filter { parents[$0] == nil }
        for i in shown where list.indices.contains(i) && parents[i] == nil { scene.rootNode.addChildNode(nodes[i]) }

        for (i, n) in list.enumerated() {
            guard let mesh = n.mesh else { continue }
            for primitive in try Self.item(file.meshes, mesh).primitives {
                guard let part = try geometry(primitive) else { continue }
                // Shapes get nodes of their own, so a bone is never mistaken for one.
                let holder = SCNNode(geometry: part.geometry)
                holder.name = "shape"
                nodes[i].addChildNode(holder)
                if let skin = n.skin { holder.skinner = try skinner(Self.item(file.skins, skin), part, nodes) }
            }
        }
        try animate(nodes)
        return scene
    }

    private static func matrix(_ m: ArraySlice<Float>) -> simd_float4x4 {
        let o = m.startIndex
        func c(_ i: Int) -> SIMD4<Float> { SIMD4(m[o + i], m[o + i + 1], m[o + i + 2], m[o + i + 3]) }
        return simd_float4x4(c(0), c(4), c(8), c(12))
    }

    private struct Part { var geometry: SCNGeometry, count: Int, joints: [UInt16], weights: [Float] }

    private static func source<T>(_ v: [T], _ meaning: SCNGeometrySource.Semantic, width: Int, float: Bool = true) -> SCNGeometrySource {
        let size = MemoryLayout<T>.size
        return SCNGeometrySource(data: v.withUnsafeBytes { Data($0) }, semantic: meaning, vectorCount: v.count / width, usesFloatComponents: float,
                                 componentsPerVector: width, bytesPerComponent: size, dataOffset: 0, dataStride: size * width)
    }

    private mutating func geometry(_ p: File.Primitive) throws -> Part? {
        let mode = p.mode ?? 4
        guard mode >= 4, mode <= 6, let where_ = p.attributes["POSITION"] else { return nil }   // points and lines
        let positions = try floats(where_), count = positions.count
        guard positions.width == 3, count > 0 else { throw Failure.damaged }

        var index = try p.indices.map { try wholes($0).values } ?? Array(0..<UInt32(count))
        guard index.allSatisfy({ $0 < count }) else { throw Failure.damaged }
        if mode != 4 {
            guard index.count >= 3 else { return nil }
            index = (0..<(index.count - 2)).flatMap { i in
                mode == 6 ? [index[0], index[i + 1], index[i + 2]] : i % 2 == 0 ? [index[i], index[i + 1], index[i + 2]] : [index[i + 1], index[i], index[i + 2]]
            }
        }
        index.removeLast(index.count % 3)

        func attribute(_ name: String, _ widths: ClosedRange<Int>) throws -> Column<Float>? {
            guard let i = p.attributes[name] else { return nil }
            let c = try floats(i)
            guard c.count == count, widths.contains(c.width) else { throw Failure.damaged }
            return c
        }
        let normals = try attribute("NORMAL", 3...3)?.values ?? Self.normals(positions.values, index)
        var sources = [Self.source(positions.values, .vertex, width: 3), Self.source(normals, .normal, width: 3)]
        if let t = try attribute("TANGENT", 4...4) { sources.append(Self.source(t.values, .tangent, width: 4)) }
        if let c = try attribute("COLOR_0", 3...4) { sources.append(Self.source(c.values, .color, width: c.width)) }
        if let first = try attribute("TEXCOORD_0", 2...2) {
            sources.append(Self.source(first.values, .texcoord, width: 2))
            if let second = try attribute("TEXCOORD_1", 2...2) { sources.append(Self.source(second.values, .texcoord, width: 2)) }
        }
        let shape = SCNGeometry(sources: sources, elements: [
            SCNGeometryElement(data: index.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: index.count / 3, bytesPerIndex: 4),
        ])
        shape.materials = [try material(p.material)]

        // SceneKit takes four bones per point; keep the strongest four of up to eight.
        var joints: [UInt16] = [], weights: [Float] = []
        if let j0 = p.attributes["JOINTS_0"], let w0 = p.attributes["WEIGHTS_0"] {
            var sets = [(try wholes(j0), try floats(w0))]
            if let j1 = p.attributes["JOINTS_1"], let w1 = p.attributes["WEIGHTS_1"] { sets.append((try wholes(j1), try floats(w1))) }
            guard sets.allSatisfy({ $0.0.width == 4 && $0.1.width == 4 && $0.0.count == count && $0.1.count == count }) else { throw Failure.damaged }
            joints.reserveCapacity(count * 4); weights.reserveCapacity(count * 4)
            for v in 0..<count {
                var pairs = sets.flatMap { s in (0..<4).map { (s.0.values[v * 4 + $0], s.1.values[v * 4 + $0]) } }
                if pairs.count > 4 { pairs = Array(pairs.sorted { $0.1 > $1.1 }.prefix(4)) }
                let sum = pairs.reduce(0) { $0 + $1.1 }
                for (joint, weight) in pairs {
                    joints.append(UInt16(truncatingIfNeeded: weight > 0 ? joint : 0))
                    weights.append(sum > 0 ? weight / sum : joints.count % 4 == 1 ? 1 : 0)
                }
            }
        }
        return Part(geometry: shape, count: count, joints: joints, weights: weights)
    }

    private static func normals(_ p: [Float], _ index: [UInt32]) -> [Float] {
        func at(_ i: UInt32) -> V3 { let k = Int(i) * 3; return V3(p[k], p[k + 1], p[k + 2]) }
        var sum = [V3](repeating: .zero, count: p.count / 3)
        for t in stride(from: 0, to: index.count, by: 3) {
            let (a, b, c) = (index[t], index[t + 1], index[t + 2]), n = cross(at(b) - at(a), at(c) - at(a))
            for i in [a, b, c] { sum[Int(i)] += n }
        }
        return sum.flatMap { n -> [Float] in let l = simd_length(n), u = l > 0 ? n / l : V3(0, 1, 0); return [u.x, u.y, u.z] }
    }

    private func skinner(_ skin: File.Skin, _ part: Part, _ nodes: [SCNNode]) throws -> SCNSkinner? {
        guard !part.joints.isEmpty else { return nil }
        let bones = try skin.joints.map { try Self.item(nodes, $0) }
        guard !bones.isEmpty, part.joints.allSatisfy({ $0 < bones.count }) else { throw Failure.damaged }
        var inverse = [simd_float4x4](repeating: matrix_identity_float4x4, count: bones.count)
        if let i = skin.inverseBindMatrices {
            let m = try floats(i)
            guard m.width == 16, m.count >= bones.count else { throw Failure.damaged }
            for b in bones.indices { inverse[b] = Self.matrix(m.values[(b * 16)..<(b * 16 + 16)]) }
        }
        return SCNSkinner(baseGeometry: part.geometry, bones: bones, boneInverseBindTransforms: inverse.map { NSValue(scnMatrix4: SCNMatrix4($0)) },
                          boneWeights: Self.source(part.weights, .boneWeights, width: 4),
                          boneIndices: Self.source(part.joints, .boneIndices, width: 4, float: false))
    }

    // MARK: Materials

    private mutating func material(_ index: Int?) throws -> SCNMaterial {
        if let index, let done = materials[index] { return done }
        let m = SCNMaterial(), from = try index.map { try Self.item(file.materials, $0) }
        m.lightingModel = .physicallyBased
        m.isDoubleSided = true
        m.name = from?.name
        let metal = from?.pbrMetallicRoughness, gloss = from?.extensions?.KHR_materials_pbrSpecularGlossiness
        let mode = from?.alphaMode ?? "OPAQUE"

        let factor = metal?.baseColorFactor ?? gloss?.diffuseFactor ?? [1, 1, 1, 1]
        let tint = Self.color(factor, alpha: mode == "OPAQUE" ? 1 : factor.count > 3 ? factor[3] : 1)
        if try paint(m.diffuse, metal?.baseColorTexture ?? gloss?.diffuseTexture, isOpaque: mode == "OPAQUE") {
            if factor.contains(where: { $0 != 1 }) { m.multiply.contents = tint }
        } else {
            m.diffuse.contents = tint
        }
        // Red, green and blue of one picture hold separate things.
        let metalness = metal?.metallicFactor ?? (gloss != nil || from == nil ? 0 : 1), roughness = metal?.roughnessFactor ?? gloss?.glossinessFactor.map { 1 - $0 } ?? (gloss != nil ? 0.7 : 1)
        if try paint(m.metalness, metal?.metallicRoughnessTexture) { m.metalness.textureComponents = .blue; m.metalness.intensity = metalness } else { m.metalness.contents = NSNumber(value: metalness) }
        if try paint(m.roughness, metal?.metallicRoughnessTexture) { m.roughness.textureComponents = .green; m.roughness.intensity = roughness } else { m.roughness.contents = NSNumber(value: roughness) }
        if try paint(m.normal, from?.normalTexture) { m.normal.intensity = from?.normalTexture?.scale ?? 1 }
        if try paint(m.ambientOcclusion, from?.occlusionTexture) { m.ambientOcclusion.textureComponents = .red; m.ambientOcclusion.intensity = from?.occlusionTexture?.strength ?? 1 }
        let glow = from?.emissiveFactor ?? [0, 0, 0]
        if glow.contains(where: { $0 > 0 }) {
            if try paint(m.emission, from?.emissiveTexture) { m.emission.intensity = min(1, glow.max() ?? 1) } else { m.emission.contents = Self.color(glow, alpha: 1) }
        }
        // Hair and lashes: drop what is see-through, so it doesn't hide what is behind it.
        if mode != "OPAQUE" {
            let cutoff = mode == "MASK" ? from?.alphaCutoff ?? 0.5 : 0.04
            m.shaderModifiers = [.surface: "if (_surface.diffuse.a < \(Float(cutoff))) { discard_fragment(); }" + (mode == "MASK" ? "\n_surface.diffuse.a = 1.0;" : "")]
            m.blendMode = mode == "MASK" ? .replace : .alpha
        }
        if let index { materials[index] = m }
        return m
    }

    private static func color(_ c: [Double], alpha: Double) -> NSColor {
        func s(_ i: Int) -> CGFloat {
            let v = c.indices.contains(i) ? min(max(c[i], 0), 1) : 1
            return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        return NSColor(srgbRed: s(0), green: s(1), blue: s(2), alpha: alpha)
    }

    /// Puts a texture on `property`. False when there is none, or it's in a format macOS can't show.
    private mutating func paint(_ property: SCNMaterialProperty, _ info: File.TextureInfo?, isOpaque: Bool = false) throws -> Bool {
        guard let info else { return false }
        let texture = try Self.item(file.textures, info.index)
        guard let source = texture.extensions?.EXT_texture_webp?.source ?? texture.source else { return false }
        let key = "\(source) \(isOpaque)"
        if images[key] == nil {
            guard let image = try picture(source) else { return false }
            let plain = isOpaque ? Self.withoutAlpha(image) : image
            images[key] = isOpaque ? corners(using: source).flatMap { TexturePadding.fill(plain, triangles: $0, cleanEdges: isOurs) } ?? plain : plain
        }
        property.contents = images[key]
        let sampler = try texture.sampler.map { try Self.item(file.samplers, $0) }
        func wrap(_ mode: Int?) -> SCNWrapMode { mode == 33071 ? .clamp : mode == 33648 ? .mirror : .repeat }
        property.wrapS = wrap(sampler?.wrapS)
        property.wrapT = wrap(sampler?.wrapT)
        property.minificationFilter = .linear
        property.magnificationFilter = .linear
        property.mipFilter = .linear
        property.mappingChannel = info.extensions?.KHR_texture_transform?.texCoord ?? info.texCoord ?? 0
        if let t = info.extensions?.KHR_texture_transform {
            let o = t.offset ?? [0, 0], s = t.scale ?? [1, 1], r = t.rotation ?? 0
            if o.count == 2, s.count == 2 {
                property.contentsTransform = SCNMatrix4(simd_float4x4(
                    SIMD4(cos(r) * s[0], -sin(r) * s[0], 0, 0), SIMD4(sin(r) * s[1], cos(r) * s[1], 0, 0), SIMD4(0, 0, 1, 0), SIMD4(o[0], o[1], 0, 1)))
            }
        }
        return true
    }

    /// Where on a picture everything that is coloured by it lies, or nil when that can't be told.
    private func corners(using picture: Int) -> [SIMD2<Float>]? {
        var out: [SIMD2<Float>] = []
        for p in (file.meshes ?? []).flatMap(\.primitives) {
            guard let m = p.material, let info = (try? Self.item(file.materials, m))?.pbrMetallicRoughness?.baseColorTexture,
                  let texture = try? Self.item(file.textures, info.index), (texture.extensions?.EXT_texture_webp?.source ?? texture.source) == picture else { continue }
            guard info.extensions?.KHR_texture_transform == nil, p.mode ?? 4 == 4, let at = p.attributes["TEXCOORD_\(info.texCoord ?? 0)"],
                  let uv = try? floats(at), uv.width == 2, let i = p.indices, let index = try? wholes(i).values, index.allSatisfy({ $0 < uv.count }) else { return nil }
            out.reserveCapacity(out.count + index.count)
            for i in index.prefix(index.count / 3 * 3) { out.append(SIMD2(uv.values[Int(i) * 2], uv.values[Int(i) * 2 + 1])) }
        }
        return out
    }

    private func picture(_ index: Int) throws -> CGImage? {
        let image = try Self.item(file.images, index)
        var data = image.uri.flatMap(Self.inline)
        if let view = image.bufferView {
            let v = try Self.item(file.bufferViews, view), buffer = try Self.item(buffers, v.buffer), start = v.byteOffset ?? 0
            guard start >= 0, v.byteLength >= 0, start + v.byteLength <= buffer.count else { throw Failure.damaged }
            data = buffer.subdata(in: (buffer.startIndex + start)..<(buffer.startIndex + start + v.byteLength))
        }
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let side = max(properties?[kCGImagePropertyPixelWidth] as? Int ?? 0, properties?[kCGImagePropertyPixelHeight] as? Int ?? 0)
        // A dancer is a few hundred points tall; bigger pictures only cost memory. With one for each part of the body, half the size will do.
        let most = (file.images?.count ?? 0) > 3 ? 1024 : 2048
        guard side > most else { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: most,
        ] as CFDictionary)
    }

    /// The same picture with its alpha ignored, which is what "opaque" asks for.
    private static func withoutAlpha(_ image: CGImage) -> CGImage {
        let plain: CGImageAlphaInfo
        switch image.alphaInfo {
        case .last, .premultipliedLast: plain = .noneSkipLast
        case .first, .premultipliedFirst: plain = .noneSkipFirst
        default: return image
        }
        guard let space = image.colorSpace, let provider = image.dataProvider else { return image }
        let info = CGBitmapInfo(rawValue: image.bitmapInfo.rawValue & ~CGBitmapInfo.alphaInfoMask.rawValue | plain.rawValue)
        return CGImage(width: image.width, height: image.height, bitsPerComponent: image.bitsPerComponent, bitsPerPixel: image.bitsPerPixel,
                       bytesPerRow: image.bytesPerRow, space: space, bitmapInfo: info, provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent) ?? image
    }

    // MARK: Animation

    private static let rate = 30.0

    /// Characters often come with walks and idles. Only something that could be a dance is kept.
    private func clip() -> File.Animation? {
        var clips = (file.animations ?? []).filter { !$0.channels.isEmpty }
        func says(_ a: File.Animation, _ words: [String]) -> Bool { words.contains { (a.name ?? "").lowercased().contains($0) } }
        if let dance = clips.first(where: { says($0, ["danc", "samba", "salsa", "hip hop", "hiphop", "twerk", "shuffle", "breakdance"]) }) { return dance }
        if !(file.skins ?? []).isEmpty {
            clips.removeAll { says($0, ["idle", "walk", "run", "pose", "stand", "sit", "jump", "attack", "death", "die", "punch", "kick", "fall", "swim", "climb", "bind"]) }
        }
        func length(_ a: File.Animation) -> Float { a.samplers.compactMap { try? floats($0.input).values.last }.max() ?? 0 }
        return clips.max { length($0) < length($1) }
    }

    /// Every track is read at 30 frames a second, whatever its own timing and interpolation.
    private func animate(_ nodes: [SCNNode]) throws {
        guard let clip = clip() else { return }
        var tracks: [(node: SCNNode, path: String, times: [Float], values: Column<Float>, how: String)] = []
        for channel in clip.channels {
            guard let target = channel.target.node, ["translation", "rotation", "scale"].contains(channel.target.path) else { continue }
            let sampler = try Self.item(clip.samplers, channel.sampler), times = try floats(sampler.input).values, values = try floats(sampler.output)
            let how = sampler.interpolation ?? "LINEAR", width = channel.target.path == "rotation" ? 4 : 3
            guard !times.isEmpty, values.width == width, values.count >= times.count * (how == "CUBICSPLINE" ? 3 : 1) else { throw Failure.damaged }
            tracks.append((try Self.item(nodes, target), channel.target.path, times, values, how))
        }
        // Clips cut from a longer recording don't have to start at zero.
        guard let start = tracks.compactMap(\.times.first).min(), let end = tracks.compactMap(\.times.last).max(), end - start > 0, end.isFinite, start.isFinite else { return }
        let duration = min(Double(end - start), 120), count = Int((duration * Self.rate).rounded(.up)) + 1

        for track in tracks {
            var out: [SIMD4<Float>] = [], k = 0
            let last = track.times.count - 1, isCubic = track.how == "CUBICSPLINE", isTurn = track.path == "rotation"
            func value(_ i: Int, _ part: Int = 1) -> SIMD4<Float> {
                let at = (isCubic ? i * 3 + part : i) * track.values.width, v = track.values.values
                return SIMD4(v[at], v[at + 1], v[at + 2], isTurn ? v[at + 3] : 0)
            }
            for f in 0..<count {
                let t = start + Float(duration * Double(f) / Double(count - 1))
                while k < last, track.times[k + 1] <= t { k += 1 }
                var v = value(k)
                if k < last, t > track.times[k], track.how != "STEP" {
                    let gap = track.times[k + 1] - track.times[k], u = (t - track.times[k]) / gap, next = value(k + 1)
                    if isCubic {
                        let u2 = u * u, u3 = u2 * u
                        v = (2 * u3 - 3 * u2 + 1) * v + (u3 - 2 * u2 + u) * gap * value(k, 2) + (3 * u2 - 2 * u3) * next + (u3 - u2) * gap * value(k + 1, 0)
                    } else if isTurn {
                        v = simd_slerp(Quat(vector: simd_normalize(v)), Quat(vector: simd_normalize(next)), u).vector
                    } else {
                        v += (next - v) * u
                    }
                }
                if isTurn {
                    v = simd_length(v) > 0 ? simd_normalize(v) : SIMD4(0, 0, 0, 1)
                    // The same turn can be written two ways; stay on one side so frames in between make sense.
                    if let before = out.last, dot(before, v) < 0 { v = -v }
                }
                out.append(v)
            }
            let animation = CAKeyframeAnimation(keyPath: ["translation": "position", "rotation": "orientation", "scale": "scale"][track.path]!)
            animation.values = out.map { isTurn ? NSValue(scnVector4: SCNVector4($0)) : NSValue(scnVector3: SCNVector3($0.x, $0.y, $0.z)) }
            animation.keyTimes = (0..<count).map { NSNumber(value: Double($0) / Double(count - 1)) }
            animation.duration = duration
            animation.usesSceneTimeBase = true
            animation.isRemovedOnCompletion = false
            animation.fillMode = .both
            track.node.addAnimation(animation, forKey: track.path)
        }
    }
}
