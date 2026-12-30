import SceneKit
import simd

/// Hair and loose clothing on an imported model.
///
/// Some models bring bones for them, which only need swinging. Most don't: automatic rigging glues
/// long hair to the back and neck. That hair is found by its shape and moved onto strands of its own.
@MainActor
struct LooseParts {
    /// A model's own bones for something that dangles.
    private struct Chain {
        var nodes: [SCNNode], rest: [Quat], anchor: Int
        var hair: Bool, skirt: Bool
    }

    private var root: SCNNode?
    /// Body parts things hang from, with the inverse of where each was at rest.
    private var anchors: [(node: SCNNode, undo: simd_float4x4)] = []
    private var chains: [Chain] = []
    private var strands: [[SCNNode]] = []
    private var motion: HairMotion?
    private var hems: [HemMotion] = []

    init() {}

    init(content: SCNNode, joints: [Joint: SCNNode], rest: [Joint: V3], headSize: Float, skinned: [SCNNode], root: SCNNode) {
        self.root = root
        let head = joints[.head]!
        func place(_ n: SCNNode) -> simd_float4x4 { root.simdConvertTransform(matrix_identity_float4x4, from: n) }
        func point(_ n: SCNNode) -> V3 { let c = place(n).columns.3; return V3(c.x, c.y, c.z) }
        anchors = [(head, place(head).inverse)]
        var lines: [[V3]] = []

        let body = Set(joints.values.map(ObjectIdentifier.init))
        func dangles(_ n: SCNNode) -> Bool {
            guard n.geometry == nil, !body.contains(ObjectIdentifier(n)) else { return false }
            let name = ModelRig.plainName(n.name ?? "")
            return Self.isSkirt(n) || ["hair", "ponytail", "pigtail", "braid", "cape", "cloak", "scarf", "ribbon", "tassel", "coattail", "earring"].contains(where: name.contains)
        }
        // A common waistband can have several children. Leave the shared fork fixed
        // and drive each path below it once. A mesh holder alone isn't a bone.
        let used = Set(skinned.flatMap { $0.skinner?.bones ?? [] }.map(ObjectIdentifier.init))
        var paths: [([SCNNode], Bool, Bool)] = []
        func gather(_ start: SCNNode, hair: Bool, skirt: Bool) {
            var nodes = [start]
            while paths.count < 48 {
                let children = nodes.last!.childNodes.filter { $0.geometry == nil && !body.contains(ObjectIdentifier($0)) }
                if children.count > 1 {
                    for child in children { gather(child, hair: hair, skirt: skirt) }
                    return
                }
                guard let child = children.first else { break }
                nodes.append(child)
            }
            if nodes.contains(where: { used.contains(ObjectIdentifier($0)) }) { paths.append((nodes, hair, skirt)) }
        }
        for node in content.childNodes(passingTest: { n, _ in dangles(n) }) {
            let ancestors = sequence(first: node, next: \.parent).dropFirst()
            guard !ancestors.contains(where: dangles), paths.count < 48 else { continue }
            gather(node, hair: ancestors.contains(head) && !Self.isSkirt(node), skirt: Self.isSkirt(node))
        }
        for (nodes, hair, skirt) in paths {
            let node = nodes[0]
            var line = nodes.map { point($0) }
            // The last bone has nothing to point at, so it carries on in the same direction.
            let end = nodes.count > 1 ? line[line.count - 1] - line[line.count - 2] : V3(0, -0.08, 0)
            line.append(line.last! + end)
            guard let parent = node.parent, zip(line, line.dropFirst()).allSatisfy({ distance($0, $1) > 0.004 }) else { continue }
            var anchor = anchors.firstIndex { $0.node === parent }
            if anchor == nil { anchor = anchors.count; anchors.append((parent, place(parent).inverse)) }
            chains.append(Chain(nodes: nodes, rest: nodes.map { Self.turn(place($0)) }, anchor: anchor!, hair: hair, skirt: skirt))
            lines.append(line)
        }

        // Only look for glued-down hair when the model has no hair bones of its own.
        let hasHairBones = chains.contains { $0.hair }
        if !hasHairBones, let found = Self.detachHair(skinned, head: head, headAt: rest[.head]!, size: headSize, root: root) {
            strands = found.bones
            lines += found.strands.chains
        }
        // Never put a second rig over an authored skirt.
        if !chains.contains(where: { $0.skirt }) {
            let centre = (rest[.legL]! + rest[.legR]!) * 0.5
            hems = skinned.compactMap { HemMotion(node: $0, centre: centre, hips: rest[.hips]!, root: root) }
        }
        guard !lines.isEmpty else { return }
        motion = HairMotion(rest: lines, spine: [rest[.hips]!, rest[.spine]!, rest[.chest]!, rest[.neck]!], skull: rest[.head]! + V3(0, 0.12 * headSize, 0), together: strands.count,
                            isHair: chains.map { $0.hair } + strands.map { _ in true })
    }

    private static func isSkirt(_ node: SCNNode) -> Bool {
        let name = ModelRig.plainName(node.name ?? "")
        return ["skirt", "dress", "gown"].contains(where: name.contains)
    }

    mutating func update(_ solved: SolvedPose, _ skeleton: Skeleton, travel: V3, dt: Float) {
        guard let root else { return }
        for i in hems.indices { hems[i].update(solved, root: root, travel: travel, dt: dt) }
        guard motion != nil else { return }
        let moved = anchors.map { root.simdConvertTransform(matrix_identity_float4x4, from: $0.node) * $0.undo }
        let placed = motion!.update(anchors: chains.map { moved[$0.anchor] } + strands.map { _ in moved[0] }, spine: HairMotion.spine(solved),
                                    skull: HairMotion.skull(solved, skeleton), chest: solved.rotation[Joint.chest.rawValue], travel: travel, dt: dt)
        for (chain, places) in zip(chains, placed) {
            var parent = Self.turn(root.simdConvertTransform(matrix_identity_float4x4, from: chain.nodes[0].parent!))
            for (i, node) in chain.nodes.enumerated() {
                let world = (places[i].turn * chain.rest[i]).normalized
                node.simdOrientation = (parent.inverse * world).normalized
                parent = world
            }
        }
        for (nodes, places) in zip(strands, placed.dropFirst(chains.count)) {
            for (node, place) in zip(nodes, places) { node.simdPosition = place.position; node.simdOrientation = place.turn }
        }
    }

    private static func turn(_ m: simd_float4x4) -> Quat {
        func axis(_ c: SIMD4<Float>) -> V3 { simd_normalize(V3(c.x, c.y, c.z)) }
        return Quat(simd_float3x3(axis(m.columns.0), axis(m.columns.1), axis(m.columns.2))).normalized
    }

    // MARK: Finding hair

    /// One skinned mesh, with its points where they are at rest.
    private struct Skin {
        var node: SCNNode, skinner: SCNSkinner, geometry: SCNGeometry
        var toRoot: simd_float4x4
        var points: [V3]
        var isHair: [Bool]
    }

    private static func detachHair(_ nodes: [SCNNode], head: SCNNode, headAt: V3, size: Float, root: SCNNode) -> (strands: HairStrands, bones: [[SCNNode]])? {
        var skins = nodes.compactMap { read($0, root: root) }
        findHair(&skins, headAt: headAt, size: size)
        let hair = skins.flatMap { s in zip(s.points, s.isHair).filter(\.1).map(\.0) }
        guard hair.count > 60, let strands = HairStrands(around: headAt, top: headAt.y + 0.05 * size, points: hair) else { return nil }
        let bones = HairMotion.bones(for: strands, in: root), inverse = HairMotion.inverseBind(strands)
        for skin in skins where skin.isHair.contains(true) { rebind(skin, strands, bones.flatMap { $0 }, inverse, head: head, root: root) }
        return (strands, bones)
    }

    /// Which points of these meshes are hair, for meshes that have it apart from the rest of the head.
    nonisolated static func hair(on nodes: [SCNNode], headAt: V3, size: Float, root: SCNNode) -> [ObjectIdentifier: [Bool]] {
        var skins = nodes.compactMap { read($0, root: root) }
        findHair(&skins, headAt: headAt, size: size)
        return Dictionary(skins.map { (ObjectIdentifier($0.node), $0.isHair) }) { a, _ in a }
    }

    private nonisolated static func read(_ node: SCNNode, root: SCNNode) -> Skin? {
        guard let skinner = node.skinner, let geometry = node.geometry ?? skinner.baseGeometry, let bone = skinner.bones.first,
              let inverse = skinner.boneInverseBindTransforms?.first, let source = geometry.sources(for: .vertex).first,
              source.usesFloatComponents, source.bytesPerComponent == 4, source.componentsPerVector >= 3,
              source.vectorCount == skinner.boneWeights.vectorCount, source.vectorCount == skinner.boneIndices.vectorCount, source.vectorCount < 1_000_000
        else { return nil }
        let toRoot = root.simdConvertTransform(matrix_identity_float4x4, from: bone) * simd_float4x4(inverse.scnMatrix4Value)
        let m = toRoot * simd_float4x4(skinner.baseGeometryBindTransform)
        let points = source.data.withUnsafeBytes { raw in
            (0..<source.vectorCount).map { i -> V3 in
                let at = source.dataOffset + i * source.dataStride
                func f(_ c: Int) -> Float { raw.loadUnaligned(fromByteOffset: at + c * 4, as: Float.self) }
                let p = m * SIMD4(f(0), f(1), f(2), 1)
                return V3(p.x, p.y, p.z)
            }
        }
        return Skin(node: node, skinner: skinner, geometry: geometry, toRoot: toRoot, points: points, isHair: [Bool](repeating: false, count: points.count))
    }

    /// Hair is a separate piece that starts near the crown, ends below the jaw and leaves the face free.
    private nonisolated static func findHair(_ skins: inout [Skin], headAt: V3, size: Float) {
        for i in skins.indices {
            let s = skins[i], names = [s.node.name, s.node.parent?.name, s.geometry.name] + s.geometry.materials.map(\.name)
            if s.geometry.materials.count == 1, names.contains(where: { $0?.lowercased().contains("hair") == true }) { skins[i].isHair = s.isHair.map { _ in true } }
        }
        guard !skins.contains(where: { $0.isHair.contains(true) }) else { return }
        let shapes = skins.compactMap { MeshShape($0.geometry, place: $0.toRoot * simd_float4x4($0.skinner.baseGeometryBindTransform)) }
        guard shapes.count == skins.count else { return }
        let pieces = MeshShape.pieces(shapes), points = skins.flatMap(\.points)
        struct Extent { var low = Float.infinity, high = -Float.infinity, wide: Float = 0, face = 0, count = 0 }
        var extents: [Int32: Extent] = [:]
        for (p, piece) in zip(points, pieces) {
            let q = p - headAt
            var e = extents[piece] ?? Extent()
            e.low = min(e.low, q.y); e.high = max(e.high, q.y); e.wide = max(e.wide, abs(q.x)); e.count += 1
            if abs(q.x) < 0.02 * size, q.y > 0.03 * size, q.y < 0.12 * size, q.z > 0.05 * size { e.face += 1 }
            extents[piece] = e
        }
        var hair = Set(extents.filter { $0.value.high > 0.14 * size && $0.value.low < -0.04 * size && $0.value.wide < 0.4 && $0.value.face == 0 }.keys)
        guard !hair.isEmpty else { return }

        // Loose locks laid over the main hair start lower down; take those lying on it in the same colour.
        let paints = skins.compactMap(colours)
        if paints.count == skins.count {
            let colours = paints.flatMap { $0 }
            func cell(_ p: V3) -> SIMD3<Int32> { SIMD3<Int32>((p / 0.02).rounded(.down)) }
            var near = Set<SIMD3<Int32>>(), average = V3.zero, count: Float = 0
            for (i, piece) in pieces.enumerated() where hair.contains(piece) {
                average += colours[i]; count += 1
                let c = cell(points[i])
                for x: Int32 in -1...1 { for y: Int32 in -1...1 { for z: Int32 in -1...1 { near.insert(c &+ SIMD3(x, y, z)) } } }
            }
            average /= count
            var close: [Int32: Int] = [:]
            for (i, piece) in pieces.enumerated() where !hair.contains(piece) && distance(colours[i], average) < 0.12 && near.contains(cell(points[i])) { close[piece, default: 0] += 1 }
            for (piece, n) in close where Float(n) > 0.9 * Float(extents[piece]!.count) && extents[piece]!.face == 0 { hair.insert(piece) }
        }
        var at = 0
        for i in skins.indices { for k in skins[i].points.indices { skins[i].isHair[k] = hair.contains(pieces[at]); at += 1 } }
    }

    private nonisolated static func colours(_ s: Skin) -> [V3]? {
        guard let c = s.geometry.sources(for: .color).first, c.usesFloatComponents, c.bytesPerComponent == 4, c.componentsPerVector >= 3, c.vectorCount == s.points.count else { return nil }
        return c.data.withUnsafeBytes { raw in
            (0..<c.vectorCount).map { i in
                func f(_ k: Int) -> Float { raw.loadUnaligned(fromByteOffset: c.dataOffset + i * c.dataStride + k * 4, as: Float.self) }
                return V3(f(0), f(1), f(2))
            }
        }
    }

    /// Hands the hair in a mesh over from the body's bones to the strands.
    private static func rebind(_ s: Skin, _ strands: HairStrands, _ bones: [SCNNode], _ inverse: [simd_float4x4], head: SCNNode, root: SCNNode) {
        let old = s.skinner, ws = old.boneWeights, js = old.boneIndices, width = min(ws.componentsPerVector, js.componentsPerVector)
        guard ws.usesFloatComponents, ws.bytesPerComponent == 4, [1, 2].contains(js.bytesPerComponent), let oldInverse = old.boneInverseBindTransforms else { return }
        var all = old.bones, binds = oldInverse.map { simd_float4x4($0.scnMatrix4Value) }
        if !all.contains(where: { $0 === head }) {
            all.append(head)
            binds.append(root.simdConvertTransform(matrix_identity_float4x4, from: head).inverse * s.toRoot)
        }
        let headIndex = UInt16(all.firstIndex { $0 === head }!), firstStrand = UInt16(all.count)
        all += bones
        binds += inverse.map { $0 * s.toRoot }

        var indices: [SIMD4<UInt16>] = [], weights: [SIMD4<Float>] = []
        indices.reserveCapacity(s.points.count); weights.reserveCapacity(s.points.count)
        ws.data.withUnsafeBytes { w in js.data.withUnsafeBytes { j in
            for i in s.points.indices {
                if s.isHair[i] {
                    let (b, v) = MergedMesh.blend(strands.influences(at: s.points[i]), head: headIndex, first: firstStrand)
                    indices.append(b); weights.append(v)
                    continue
                }
                var pairs = (0..<width).map { k -> (UInt16, Float) in
                    let at = js.dataOffset + i * js.dataStride + k * js.bytesPerComponent
                    return (js.bytesPerComponent == 1 ? UInt16(j[at]) : j.loadUnaligned(fromByteOffset: at, as: UInt16.self),
                            w.loadUnaligned(fromByteOffset: ws.dataOffset + i * ws.dataStride + k * 4, as: Float.self))
                }
                if width > 4 { pairs.sort { $0.1 > $1.1 } }
                var b = SIMD4<UInt16>.zero, v = SIMD4<Float>.zero
                for (k, e) in pairs.prefix(4).enumerated() { b[k] = e.0; v[k] = e.1 }
                indices.append(b); weights.append(v.sum() > 0 ? v / v.sum() : SIMD4(1, 0, 0, 0))
            }
        } }
        replaceSkin(s.node, s.geometry, old, all, binds.map { NSValue(scnMatrix4: SCNMatrix4($0)) }, weights, indices)
    }

    static func replaceSkin(_ node: SCNNode, _ geometry: SCNGeometry, _ old: SCNSkinner,
                            _ bones: [SCNNode], _ binds: [NSValue], _ weights: [SIMD4<Float>], _ indices: [SIMD4<UInt16>]) {
        let new = SCNSkinner(
            baseGeometry: geometry, bones: bones, boneInverseBindTransforms: binds,
            boneWeights: SCNGeometrySource(data: weights.withUnsafeBytes { Data($0) }, semantic: .boneWeights, vectorCount: weights.count, usesFloatComponents: true,
                                           componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16),
            boneIndices: SCNGeometrySource(data: indices.withUnsafeBytes { Data($0) }, semantic: .boneIndices, vectorCount: indices.count, usesFloatComponents: false,
                                           componentsPerVector: 4, bytesPerComponent: 2, dataOffset: 0, dataStride: 8))
        new.baseGeometryBindTransform = old.baseGeometryBindTransform
        new.skeleton = old.skeleton
        // Swapped directly, SceneKit now and then goes on using what it kept of the old skin, and draws nothing.
        node.skinner = nil
        SCNTransaction.flush()
        node.skinner = new
    }
}
