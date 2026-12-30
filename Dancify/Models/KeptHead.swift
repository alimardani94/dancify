import AppKit
import SceneKit
import simd

/// Gives a dancer their own head back after a change of clothes.
///
/// An outfit is a new body made from three drawings. That does for clothes, but not for a face: it comes out as an
/// oval with a picture on it. So the head, hair and neck of the dancer as they were are put on the new body,
/// and only what is below the neck is new, together with anything the drawings put on their head.
enum KeptHead {
    enum Failure: LocalizedError, Equatable {
        case noHead, noFit

        var errorDescription: String? {
            switch self {
            case .noHead: "Dancify can’t tell the head from the rest of this 3D model, so new clothes would change the face. Nothing was sent to OpenAI."
            case .noFit: "OpenAI’s drawings don’t fit this dancer’s head. The outfit wasn’t added, because it would have changed the face. Try again."
            }
        }
    }

    /// Whether this model has a head that can be moved to another body. Uses up the scene.
    static func isFound(in scene: SCNScene) -> Bool { Head(scene) != nil }

    /// Puts the head of `original` on `body`, which was made from drawings. Does nothing when they don't fit together.
    @discardableResult
    static func put(from original: SCNScene, on body: SCNScene) -> Bool {
        guard let head = Head(original), var hull = Hull(body), let fit = Fit(head, hull) else { return false }
        var own = head.moved(by: fit)
        hull.makeRoom(for: &own)
        hull.place(own)
        return true
    }

    /// Where the old head goes on the new body.
    struct Fit {
        var scale: Float = 1, shift = V3.zero
        func callAsFunction(_ p: V3) -> V3 { p * scale + shift }

        /// Matches the outlines from the front, then the depth of the face. A hat or thick soles make the person in the
        /// drawing a little smaller than they were, and outlines that differ, such as a collar, only count so much.
        fileprivate init?(_ head: Head, _ hull: Hull) {
            let mine = Outline(head.points, head.triangles, axis: 0), theirs = Outline(hull.points.map { abs($0.x) < 0.17 ? $0 : V3($0.x > 0 ? 0.17 : -0.17, $0.y, $0.z) }, hull.triangles, axis: 0)
            let rows = stride(from: hull.neck.y + 0.03, to: 1.80, by: 0.005).map { $0 }
            guard let top = mine.top, let end = theirs.top else { return nil }
            var best = Float.infinity
            for s in stride(from: Float(0.84), through: 1.12, by: 0.01) {
                for d in stride(from: Float(-0.16), through: 0.05, by: 0.005) {
                    let up = end - top * s + d
                    var cost = abs(s - 1) * 0.15 + abs(d) * 0.05
                    for y in rows {
                        switch (mine[(y - up) / s], theirs[y]) {
                        case let (a?, b?): cost += min(abs(a.lowerBound * s - b.lowerBound) + abs(a.upperBound * s - b.upperBound), 0.04)
                        case (nil, nil): break
                        default: cost += 0.04
                        }
                    }
                    if cost < best { best = cost; scale = s; shift.y = up }
                }
            }
            func median(_ v: [Float]) -> Float? { v.isEmpty ? nil : v.sorted()[v.count / 2] }
            let face = stride(from: head.chin + 0.01, to: head.chin + 0.75 * (head.crown - head.chin), by: 0.005)
            shift.x = median(face.compactMap { y in
                guard let a = mine[y], let b = theirs[y * scale + shift.y] else { return nil }
                return (b.lowerBound + b.upperBound - (a.lowerBound + a.upperBound) * scale) / 2
            }) ?? 0
            let deep = Outline(head.points, head.triangles, axis: 2), drawn = Outline(hull.points, hull.triangles, axis: 2)
            guard let forward = median(face.compactMap { y in deep[y].flatMap { a in drawn[y * scale + shift.y].map { $0.upperBound - a.upperBound * scale } } }) else { return nil }
            shift.z = forward
        }
    }
}

// MARK: - The head as it was

/// One mesh of the old head, laid out in metres, standing up and facing the viewer.
private struct HeadPart {
    var points: [V3], normals: [V3], tangents: [SIMD4<Float>]
    /// Texture coordinates and colours, which stay as they are.
    var others: [SCNGeometrySource]
    var pieces: [(material: SCNMaterial, triangles: [SIMD3<Int32>])]
    var bones: [SIMD4<UInt16>], weights: [SIMD4<Float>]
    var isHair: [Bool]
    var colours: [V3]?
}

private struct Head {
    var parts: [HeadPart] = []
    /// Neck and head.
    var joints: [Joint: V3] = [:]
    var chin: Float = 0, crown: Float = 0
    /// The bones the parts follow. The first two are the new body's chest and neck, the third is its head.
    var bones: [(name: String?, parent: Int, at: simd_float4x4)] = []
    var points: [V3] { parts.flatMap(\.points) }
    var triangles: [SIMD3<Int32>] { stacked { _ in true } }
    var skinTriangles: [SIMD3<Int32>] { stacked { !$0 } }
    var hairColour: V3?, skinColour: V3?
    /// How far back the body went, without its hair.
    private var spine = Outline([], [], axis: 2), fit: KeptHead.Fit?
    func back(_ y: Float) -> Float? { fit.flatMap { f in spine[(y - f.shift.y) / f.scale].map { $0.lowerBound * f.scale + f.shift.z } } }
    /// Just above the eyebrows.
    var brow: Float { chin + 0.62 * (crown - chin) }
    /// Where the forehead ends, seen from the front, or nil when that can't be told or hair hangs over it.
    var hairline: Float? {
        guard let skinColour else { return nil }
        var rows: [Int: (z: Float, colour: V3)] = [:]
        for p in parts { for (i, q) in p.points.enumerated() where abs(q.x) < 0.025 && q.y > brow && q.y < crown {
            guard let c = p.colours?[i] else { return nil }
            let k = Int(q.y / 0.006)
            if q.z > rows[k]?.z ?? 0 { rows[k] = (q.z, c) }
        } }
        var k = Int(brow / 0.006) + 1, end: Int?
        while Float(k) * 0.006 < crown { if let r = rows[k] { guard Colour.apart(r.colour, skinColour) < 40 else { break }; end = k }; k += 1 }
        return end.map { Float($0) * 0.006 }
    }
    /// Hair hanging down behind the neck.
    var hairBehind: [V3] { parts.flatMap { p in p.points.indices.filter { p.isHair[$0] && p.points[$0].z < joints[.neck]!.z && p.points[$0].y < chin }.map { p.points[$0] } } }

    private func stacked(_ wanted: (Bool) -> Bool) -> [SIMD3<Int32>] {
        var out: [SIMD3<Int32>] = [], start: Int32 = 0
        for p in parts {
            for t in p.pieces.flatMap(\.triangles) where wanted(p.isHair[Int(t.x)]) { out.append(t &+ start) }
            start += Int32(p.points.count)
        }
        return out
    }

    func moved(by fit: KeptHead.Fit) -> Head {
        var out = self
        for i in parts.indices { out.parts[i].points = parts[i].points.map(fit.callAsFunction) }
        for i in bones.indices { let c = bones[i].at.columns.3; out.bones[i].at.columns.3 = SIMD4(fit(V3(c.x, c.y, c.z)), 1) }
        out.joints = joints.mapValues(fit.callAsFunction)
        out.fit = fit
        out.chin = fit(V3(0, chin, 0)).y; out.crown = fit(V3(0, crown, 0)).y
        return out
    }

    init?(_ scene: SCNScene) {
        let root = SCNNode(), content = SCNNode()
        for child in scene.rootNode.childNodes { content.addChildNode(child) }
        root.addChildNode(content)
        var skinned: [SCNNode] = []
        content.enumerateHierarchy { node, _ in node.removeAllAnimations(); if node.skinner != nil { skinned.append(node) } }
        ModelRig.restoreBindPose(skinned.compactMap(\.skinner))
        guard !skinned.isEmpty, let found = try? ModelRig.findBones(in: content, skinned: skinned) else { return nil }
        ModelRig.standUp(content, found, root: root)
        guard (try? ModelRig.scaleToHeight(content, found, skinned: skinned, root: root)) != nil else { return nil }
        let rest = found.joints.mapValues { ModelRig.position($0, in: root) }, head = found.joints[.head]!, neck = found.joints[.neck]!, at = rest[.head]!
        joints = [.neck: rest[.neck]!, .head: at]

        // Whatever hangs from the head keeps its bones: eyes, a jaw, a ponytail.
        var number: [ObjectIdentifier: Int] = [:]
        bones = [(nil, 0, matrix_identity_float4x4), (nil, 0, matrix_identity_float4x4), (nil, 1, matrix_identity_float4x4)]
        func visit(_ node: SCNNode, _ parent: Int) {
            for child in node.childNodes where child.geometry == nil && child.skinner == nil {
                var m = root.simdConvertTransform(matrix_identity_float4x4, from: child)
                for k in 0..<3 { m[k] = normalize(m[k]) }
                bones.append((child.name, parent, m))
                number[ObjectIdentifier(child)] = bones.count - 1
                visit(child, bones.count - 1)
            }
        }
        number[ObjectIdentifier(head)] = 2
        visit(head, 2)
        func place(_ bone: SCNNode) -> Int {
            if let n = number[ObjectIdentifier(bone)] { return n }
            return neck !== head && sequence(first: bone, next: \.parent).contains { $0 === neck } ? 1 : 0
        }

        let hair = LooseParts.hair(on: skinned, headAt: at, size: Skeleton(measuring: rest, collars: [:]).headSize, root: root)
        var all: [(part: HeadPart, share: [SIMD2<Float>])] = []
        for node in skinned {
            guard let skinner = node.skinner, let part = HeadPart(node, skinner, hair[ObjectIdentifier(node)], skinner.bones.map { UInt16(place($0)) }, root: root) else { continue }
            // How much of every point belongs to the head, and how much to the neck.
            all.append((part, zip(part.bones, part.weights).map { b, w in (0..<4).reduce(.zero) { $0 + SIMD2(b[$1] >= 2 ? w[$1] : 0, b[$1] == 1 ? w[$1] : 0) } }))
        }

        let solid = all.flatMap { a in a.part.points.indices.filter { a.share[$0].x > 0.6 && !a.part.isHair[$0] }.map { a.part.points[$0] } }
        guard solid.count > 50, let crown = solid.map(\.y).max(), let nose = solid.map(\.z).max(), let chin = solid.filter({ $0.z > nose - 0.06 }).map(\.y).min(), crown - chin > 0.1 else { return nil }
        self.crown = crown; self.chin = chin
        let cheeks = (chin + 0.25 * (crown - chin))...(chin + 0.45 * (crown - chin))
        let skin = Colour.middle(all.flatMap { a in a.part.colours.map { c in a.part.points.indices.filter { i in let p = a.part.points[i]; return cheeks.contains(p.y) && abs(p.x) < 0.06 && p.z > nose - 0.05 }.map { c[$0] } } ?? [] })
        skinColour = skin
        hairColour = Colour.middle(all.flatMap { a in a.part.colours.map { c in a.part.points.indices.filter { a.part.isHair[$0] || a.part.points[$0].y > crown - 0.02 }.map { c[$0] } } ?? [] })

        let body = all.map { a in (a.part.points.map { abs($0.x) < 0.10 ? $0 : V3(0, $0.y, at.z) }, a.part.pieces.flatMap(\.triangles).filter { !a.part.isHair[Int($0.x)] }) }
        spine = Outline(body.flatMap(\.0), body.reduce(into: (list: [SIMD3<Int32>](), start: Int32(0))) { sum, b in sum.list += b.1.map { $0 &+ sum.start }; sum.start += Int32(b.0.count) }.list, axis: 2)

        for (part, share) in all {
            var part = part
            // Down the neck only skin comes along. An old collar stays behind with the rest of the clothes.
            let stays = part.points.indices.map { i -> Bool in
                if part.isHair[i] || share[i].x > 0.6 { return true }
                guard share[i].sum() > 0.35 else { return false }
                guard let skin, let c = part.colours?[i] else { return true }
                return Colour.apart(c, skin) < 40
            }
            part.pieces = part.pieces.map { ($0.material, $0.triangles.filter { t in stays[Int(t.x)] && stays[Int(t.y)] && stays[Int(t.z)] }) }.filter { !$0.1.isEmpty }
            if !part.pieces.isEmpty { parts.append(part.withoutSpares()) }
        }
        guard !parts.isEmpty else { return nil }
    }
}

private extension HeadPart {
    init?(_ node: SCNNode, _ skinner: SCNSkinner, _ hair: [Bool]?, _ places: [UInt16], root: SCNNode) {
        guard let geometry = node.geometry ?? skinner.baseGeometry, let bone = skinner.bones.first, let inverse = skinner.boneInverseBindTransforms?.first,
              let spots = Self.vectors(geometry.sources(for: .vertex).first), !spots.isEmpty, geometry.elements.count == max(geometry.materials.count, 1) || geometry.materials.count == 1 else { return nil }
        let place = root.simdConvertTransform(matrix_identity_float4x4, from: bone) * simd_float4x4(inverse.scnMatrix4Value) * simd_float4x4(skinner.baseGeometryBindTransform)
        let count = spots.count, turn = simd_float3x3(V3(place[0].x, place[0].y, place[0].z), V3(place[1].x, place[1].y, place[1].z), V3(place[2].x, place[2].y, place[2].z)), upright = turn.inverse.transpose
        func unit(_ v: V3) -> V3 { length_squared(v) > 1e-20 ? normalize(v) : V3(0, 1, 0) }
        points = spots.map { let p = place * SIMD4($0.x, $0.y, $0.z, 1); return V3(p.x, p.y, p.z) }
        normals = (Self.vectors(geometry.sources(for: .normal).first) ?? []).map { unit(upright * V3($0.x, $0.y, $0.z)) }
        tangents = (Self.vectors(geometry.sources(for: .tangent).first) ?? []).map { SIMD4(unit(turn * V3($0.x, $0.y, $0.z)), $0.w) }
        others = (geometry.sources(for: .texcoord) + geometry.sources(for: .color)).filter { $0.vectorCount == count }
        guard normals.isEmpty || normals.count == count, tangents.isEmpty || tangents.count == count else { return nil }
        isHair = hair?.count == count ? hair! : [Bool](repeating: false, count: count)

        pieces = []
        for (i, element) in geometry.elements.enumerated() {
            guard let list = MeshShape.triangles(element, count: count) else { return nil }
            pieces.append((geometry.materials.isEmpty ? SCNMaterial() : geometry.materials[i % geometry.materials.count], list))
        }

        let ws = skinner.boneWeights, js = skinner.boneIndices, width = min(ws.componentsPerVector, js.componentsPerVector)
        guard ws.usesFloatComponents, ws.bytesPerComponent == 4, [1, 2].contains(js.bytesPerComponent), ws.vectorCount == count, js.vectorCount == count else { return nil }
        bones = []; weights = []
        ws.data.withUnsafeBytes { w in js.data.withUnsafeBytes { j in
            for i in 0..<count {
                var pairs = (0..<width).map { k -> (UInt16, Float) in
                    let at = js.dataOffset + i * js.dataStride + k * js.bytesPerComponent, b = js.bytesPerComponent == 1 ? Int(j[at]) : Int(j.loadUnaligned(fromByteOffset: at, as: UInt16.self))
                    return (places.indices.contains(b) ? places[b] : 0, w.loadUnaligned(fromByteOffset: ws.dataOffset + i * ws.dataStride + k * 4, as: Float.self))
                }
                if width > 4 { pairs.sort { $0.1 > $1.1 } }
                var b = SIMD4<UInt16>.zero, v = SIMD4<Float>.zero
                for (k, e) in pairs.prefix(4).enumerated() { b[k] = e.0; v[k] = e.1 }
                bones.append(b); weights.append(v.sum() > 0 ? v / v.sum() : SIMD4(1, 0, 0, 0))
            }
        } }

        // One colour per point is enough to tell skin from cloth.
        if let uv = Self.vectors(geometry.sources(for: .texcoord).first), uv.count == count {
            var seen = [V3](repeating: V3(repeating: -1), count: count), isKnown = true
            for piece in pieces {
                guard let paint = Colour.Picture(piece.material.diffuse.contents) else { isKnown = false; break }
                for t in piece.triangles { for i in [t.x, t.y, t.z] where seen[Int(i)].x < 0 { seen[Int(i)] = paint[uv[Int(i)].x, uv[Int(i)].y] } }
            }
            if isKnown { colours = seen }
        }
    }

    static func vectors(_ source: SCNGeometrySource?) -> [SIMD4<Float>]? {
        guard let s = source, s.usesFloatComponents, s.bytesPerComponent == 4, s.vectorCount < 1_000_000 else { return nil }
        let width = min(s.componentsPerVector, 4)
        return s.data.withUnsafeBytes { raw in (0..<s.vectorCount).map { i in
            var v = SIMD4<Float>(0, 0, 0, 1)
            for k in 0..<width { v[k] = raw.loadUnaligned(fromByteOffset: s.dataOffset + i * s.dataStride + k * 4, as: Float.self) }
            return v
        } }
    }

    /// Leaves out the points no triangle uses any more.
    func withoutSpares() -> HeadPart {
        var new = [Int32](repeating: -1, count: points.count), old: [Int] = [], out = self
        func number(_ i: Int32) -> Int32 { if new[Int(i)] < 0 { new[Int(i)] = Int32(old.count); old.append(Int(i)) }; return new[Int(i)] }
        out.pieces = pieces.map { ($0.material, $0.triangles.map { SIMD3(number($0.x), number($0.y), number($0.z)) }) }
        out.points = old.map { points[$0] }; out.normals = normals.isEmpty ? [] : old.map { normals[$0] }; out.tangents = tangents.isEmpty ? [] : old.map { tangents[$0] }
        out.bones = old.map { bones[$0] }; out.weights = old.map { weights[$0] }; out.isHair = old.map { isHair[$0] }; out.colours = colours.map { c in old.map { c[$0] } }
        out.others = others.map { s in
            let size = s.bytesPerComponent * s.componentsPerVector
            var data = Data(capacity: old.count * size)
            s.data.withUnsafeBytes { raw in for i in old { data.append(contentsOf: raw[(s.dataOffset + i * s.dataStride)..<(s.dataOffset + i * s.dataStride + size)]) } }
            return SCNGeometrySource(data: data, semantic: s.semantic, vectorCount: old.count, usesFloatComponents: s.usesFloatComponents, componentsPerVector: s.componentsPerVector,
                                     bytesPerComponent: s.bytesPerComponent, dataOffset: 0, dataStride: size)
        }
        return out
    }

    func node(_ all: [SCNNode], _ inverse: [NSValue]) -> SCNNode {
        var sources = [source(points, .vertex, 3)]
        if !normals.isEmpty { sources.append(source(normals, .normal, 3)) }
        if !tangents.isEmpty { sources.append(source(tangents, .tangent, 4)) }
        let shape = SCNGeometry(sources: sources + others, elements: pieces.map { p in
            let flat = p.triangles.flatMap { [UInt32($0.x), UInt32($0.y), UInt32($0.z)] }
            return SCNGeometryElement(data: flat.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: p.triangles.count, bytesPerIndex: 4)
        })
        shape.materials = pieces.map(\.material)
        let node = SCNNode(geometry: shape)
        node.name = "shape"
        node.skinner = SCNSkinner(baseGeometry: shape, bones: all, boneInverseBindTransforms: inverse, boneWeights: source(weights, .boneWeights, 4),
                                  boneIndices: SCNGeometrySource(data: bones.withUnsafeBytes { Data($0) }, semantic: .boneIndices, vectorCount: bones.count, usesFloatComponents: false,
                                                                 componentsPerVector: 4, bytesPerComponent: 2, dataOffset: 0, dataStride: 8))
        return node
    }
}

private func source<T>(_ v: [T], _ meaning: SCNGeometrySource.Semantic, _ width: Int) -> SCNGeometrySource {
    SCNGeometrySource(data: v.withUnsafeBytes { Data($0) }, semantic: meaning, vectorCount: v.count, usesFloatComponents: true, componentsPerVector: width, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
}

// MARK: - The body it goes on

private struct Hull {
    private let node: SCNNode, skinner: SCNSkinner, geometry: SCNGeometry, joints: [Joint: SCNNode], uv: [SIMD4<Float>]
    private var material: SCNMaterial
    var points: [V3], triangles: [SIMD3<Int32>], colours: [V3]
    let neck: V3

    init?(_ scene: SCNScene) {
        let skinned = scene.rootNode.childNodes { n, _ in n.skinner != nil }
        guard skinned.count == 1, let skinner = skinned[0].skinner, let geometry = skinned[0].geometry, let found = try? ModelRig.findBones(in: scene.rootNode, skinned: skinned),
              let shape = MeshShape(geometry, place: matrix_identity_float4x4), let uv = HeadPart.vectors(geometry.sources(for: .texcoord).first), uv.count == shape.points.count,
              let material = geometry.firstMaterial, let paint = Colour.Picture(material.diffuse.contents) else { return nil }
        self.uv = uv; self.material = material
        node = skinned[0]; self.skinner = skinner; self.geometry = geometry; joints = found.joints
        points = shape.points; triangles = shape.triangles; colours = uv.map { paint[$0.x, $0.y] }
        neck = found.joints[.neck]!.simdWorldPosition
    }

    /// Takes away the drawn head, and draws the bare part of the neck in until it is inside the real one. Collars and hats stay.
    mutating func makeRoom(for head: inout Head) {
        flattenBack(under: head)
        let axis = Axis(head), brow = head.brow, isCovered = coversForehead(head), bare = bareness(head, isCovered ? brow : .infinity), real = Around(head.points, head.skinTriangles, axis), whole = Around(head.points, head.triangles, axis)
        let hat = Headwear(self, bare, axis, above: brow)
        let ends = head.chin + 0.03
        var isGone = [Bool](repeating: false, count: points.count)
        for (i, p) in points.enumerated() where abs(p.x) < 0.17 && p.y > axis.low.y - 0.12 {
            if p.y > ends, hat == nil || p.y < brow - 0.04 { isGone[i] = true; continue }
            let flat = axis.flat(p), far = max(length(flat), 1e-4), isJaw = p.y > head.chin - 0.02 && p.y <= ends
            // Around the bones of the skull hair counts, further down it hangs free.
            guard let r = p.y > ends ? whole.inside(p) : real.inside(p), isJaw || far > 0.8 * r else { continue }
            // At the bottom of the real neck the skin of the two bodies runs into each other.
            let low = real.bottom(p), start = low.map { smooth((p.y - $0) / 0.03) } ?? 1
            // Close by everything bare goes in; a shoulder or chest further out stays. Under the chin the drawn jaw bulges further.
            let reach = 0.02 + 0.07 * smooth((p.y - head.chin + 0.06) / 0.035), near = isJaw ? 1 : 1 - smooth((far - r - reach) / 0.025)
            var t = bare[i] * start * near
            // The mouth isn't the colour of skin, but whatever is this close to the real chin was drawn as part of the face.
            if isJaw { t = max(t, 1 - smooth((far - (real[p] ?? r) - 0.012) / 0.012)) }
            // What is left of the drawn jaw folds away into the neck, or it would show when the head goes up.
            let y = isJaw ? p.y + (head.chin - 0.02 - p.y) * t : p.y
            points[i] = axis.at(y) + V3(flat.x, 0, flat.y) * (1 + (min((isJaw ? 0.5 : 0.8) * r / far, 1) - 1) * t)
        }
        triangles.removeAll { isGone[Int($0.x)] || isGone[Int($0.y)] || isGone[Int($0.z)] }
        // They would still count as part of the figure when it is measured.
        for i in points.indices where isGone[i] { points[i] = axis.low }
        hat?.goOn(&head, axis)
    }

    /// What bare skin looks like in the drawings, whose light is never quite that of the original.
    private func skin(_ head: Head) -> V3? {
        let nose = points.filter { $0.y > head.chin && abs($0.x) < 0.04 }.map(\.z).max() ?? 0
        let cheeks = (head.chin + 0.25 * (head.crown - head.chin))...(head.chin + 0.45 * (head.crown - head.chin))
        return Colour.middle(points.indices.filter { cheeks.contains(points[$0].y) && abs(points[$0].x) < 0.05 && points[$0].z > nose - 0.05 }.map { colours[$0] })
    }

    /// A black hat on black hair only shows where there used to be forehead.
    private func coversForehead(_ head: Head) -> Bool {
        guard let line = head.hairline, line - head.brow > 0.02, let skin = skin(head) else { return false }
        let there = points.indices.filter { points[$0].y > head.brow + 0.005 && points[$0].y < line - 0.008 && abs(points[$0].x) < 0.03 && points[$0].z > head.joints[.head]!.z }
        return !there.isEmpty && there.filter { Colour.apart(colours[$0], skin) > 40 }.count * 10 > there.count * 7
    }

    /// How much every point looks like skin or hair rather than cloth, 0 to 1, without the specks a drawing has.
    /// Above `hatted` nothing counts as hair.
    private func bareness(_ head: Head, _ hatted: Float) -> [Float] {
        let skin = skin(head), back = head.joints[.head]!.z
        // The pieces of the surface have points of their own along their edges, and those must stay together.
        let same = MeshShape.welded([MeshShape(geometry, place: matrix_identity_float4x4)!]).map(Int.init)
        var out = points.indices.map { i -> Float in
            func like(_ c: V3?) -> Float { c.map { 1 - smooth((Colour.apart(colours[i], $0) - 28) / 16) } ?? 0 }
            return max(like(skin), points[i].y < hatted && (points[i].z < back || points[i].y > head.chin) ? like(head.hairColour) : 0)
        }
        for _ in 0..<4 {
            var sum = [Float](repeating: 0, count: out.count), count = sum
            for t in triangles where points[Int(t.x)].y > head.joints[.neck]!.y - 0.15 {
                let v = [Int(t.x), Int(t.y), Int(t.z)], mean = (out[v[0]] + out[v[1]] + out[v[2]]) / 3
                for i in v { sum[same[i]] += mean; count[same[i]] += 1 }
            }
            for i in out.indices where count[same[i]] > 0 { out[i] = sum[same[i]] / count[same[i]] }
        }
        return out.map { smooth(($0 - 0.3) / 0.4) }
    }

    /// Hair down the back was drawn as part of the body: as a hump, and as paint on the clothes. Now that it hangs there by itself, both go.
    private mutating func flattenBack(under head: Head) {
        let hair = head.hairBehind, chest = head.joints[.neck]!
        guard let ends = hair.map(\.y).min(), ends < chest.y - 0.02 else { return }
        repaintBack(under: hair, colour: head.hairColour)
        let drawn = Outline(points.map { abs($0.x) < 0.10 ? $0 : V3(0, $0.y, chest.z) }, triangles, axis: 2)
        var slim: [Int: Float] = [:]
        func ratio(_ y: Float) -> Float {
            let k = Int((y / 0.005).rounded())
            if let r = slim[k] { return r }
            let rows = stride(from: y - 0.03, through: y + 0.031, by: 0.01).map { y -> Float in
                guard y > ends - 0.02, let a = drawn[y], let b = head.back(y), a.lowerBound < chest.z - 0.02 else { return 1 }
                return min(1, max(chest.z - b + 0.015, 0.05) / (chest.z - a.lowerBound))
            }
            slim[k] = rows.reduce(0, +) / Float(rows.count)
            return slim[k]!
        }
        for (i, p) in points.enumerated() where p.z < chest.z && p.y > ends - 0.05 && p.y < head.chin && abs(p.x) < 0.2 {
            points[i].z = chest.z + (p.z - chest.z) * (1 + (ratio(p.y) - 1) * (1 - smooth((abs(p.x) - 0.12) / 0.08)))
        }
    }

    /// Fills the painted hair with the cloth on either side of it. On the back of the body, a row of the picture is a row of the person.
    private mutating func repaintBack(under hair: [V3], colour: V3?) {
        guard let colour, let normals = HeadPart.vectors(geometry.sources(for: .normal).first), normals.count == points.count, let contents = material.diffuse.contents,
              CFGetTypeID(contents as CFTypeRef) == CGImage.typeID, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        let image = contents as! CGImage, w = image.width, h = image.height
        func cell(_ p: V3) -> SIMD2<Int32> { [Int32((p.x / 0.015).rounded()), Int32((p.y / 0.015).rounded())] }
        // Drawn hair may be a little longer than the real one.
        var behind = Set<SIMD2<Int32>>()
        for c in Set(hair.map(cell)) { for x: Int32 in -2...2 { for y: Int32 in -6...2 { behind.insert(c &+ [x, y]) } } }
        let painted = triangles.filter { t in [t.x, t.y, t.z].allSatisfy { i in let i = Int(i); return normals[i].z < -0.5 && behind.contains(cell(points[i])) } && [t.x, t.y, t.z].contains { Colour.apart(colours[Int($0)], colour) < 45 } }
        guard !painted.isEmpty, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return }

        // From the first to the last painted pixel of every row, and a little further, where the two colours mix.
        var rows: [Int: ClosedRange<Int>] = [:]
        for t in painted {
            let at = [t.x, t.y, t.z].map { SIMD2(uv[Int($0)].x * Float(w), uv[Int($0)].y * Float(h)) }, x = at.map(\.x), y = at.map(\.y)
            guard x.max()! - x.min()! < 0.05 * Float(w), y.max()! - y.min()! < 0.05 * Float(h) else { continue }
            for r in max(Int(y.min()!), 0)...max(min(Int(y.max()!), h - 1), 0) { rows[r] = min(rows[r]?.lowerBound ?? w, Int(x.min()!))...max(rows[r]?.upperBound ?? 0, Int(x.max()!)) }
        }
        let more = max(w / 170, 2)
        // The tip is thinner than the triangles, so it is followed pixel by pixel.
        if var y = rows.keys.max(), var last = rows[y] {
            for _ in 0..<(h / 50) where y + 1 < h {
                y += 1
                let dark = (max(last.lowerBound - more, 0)...min(last.upperBound + more, w - 1)).filter { x in
                    let i = (y * w + x) * 4
                    return Colour.apart(V3(Float(pixels[i]), Float(pixels[i + 1]), Float(pixels[i + 2])), colour) < 55
                }
                guard let a = dark.first, let b = dark.last else { break }
                last = a...b; rows[y] = last
            }
        }
        for (y, row) in rows {
            let a = row.lowerBound - more, b = row.upperBound + more, wide = b - a
            // Each side is mirrored into the middle, so sequins stay sequins and folds run on.
            guard a - wide > 0, b + wide < w, wide > 0 else { continue }
            let old = (0..<w).map { x in V3(Float(pixels[(y * w + x) * 4]), Float(pixels[(y * w + x) * 4 + 1]), Float(pixels[(y * w + x) * 4 + 2])) }
            for x in a...b {
                let t = smooth((Float(x - a) / Float(wide) - 0.35) / 0.3), c = old[a - (x - a)] * (1 - t) + old[b + (b - x)] * t
                for k in 0..<3 { pixels[(y * w + x) * 4 + k] = UInt8(min(max(c[k], 0), 255)) }
            }
        }
        guard let clean = context.makeImage(), let copy = material.copy() as? SCNMaterial else { return }
        copy.diffuse.contents = clean
        material = copy
    }

    /// Hangs the head on the skeleton, whose neck moves to where the real one is.
    func place(_ head: Head) {
        let chest = joints[.chest]!, neck = joints[.neck]!, top = joints[.head]!
        for (joint, node) in [(head.joints[.neck]!, neck), (head.joints[.head]!, top)] { node.simdWorldPosition = joint }

        let shape = SCNGeometry(sources: [source(points, .vertex, 3)] + geometry.sources.filter { $0.semantic != .vertex }, elements: [
            SCNGeometryElement(data: triangles.flatMap { [UInt32($0.x), UInt32($0.y), UInt32($0.z)] }.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: triangles.count, bytesPerIndex: 4),
        ])
        shape.materials = [material]
        func undo(_ n: SCNNode) -> NSValue { NSValue(scnMatrix4: SCNMatrix4(n.simdWorldTransform.inverse)) }
        node.skinner = nil
        node.geometry = shape
        node.skinner = SCNSkinner(baseGeometry: shape, bones: skinner.bones, boneInverseBindTransforms: skinner.bones.map(undo), boneWeights: skinner.boneWeights, boneIndices: skinner.boneIndices)

        var bones = [chest, neck, top]
        for bone in head.bones.dropFirst(3) {
            let node = SCNNode()
            node.name = bone.name
            bones[bone.parent].addChildNode(node)
            node.simdWorldTransform = bone.at
            bones.append(node)
        }
        for part in head.parts { node.parent?.addChildNode(part.node(bones, bones.map(undo))) }
    }
}

// MARK: - Measuring

/// How far a figure reaches to both sides, at every height.
private struct Outline {
    private static let step: Float = 0.0025
    private var rows: [Int: ClosedRange<Float>] = [:]
    var top: Float? { rows.keys.max().map { Float($0) * Self.step } }

    init(_ points: [V3], _ triangles: [SIMD3<Int32>], axis: Int) {
        for t in triangles { for (i, j) in [(t.x, t.y), (t.y, t.z), (t.z, t.x)] {
            var a = points[Int(i)], b = points[Int(j)]
            if a.y > b.y { swap(&a, &b) }
            guard b.y > 1.1 else { continue }
            let first = Int((a.y / Self.step).rounded()), last = Int((b.y / Self.step).rounded())
            for k in first...last {
                let u = last > first ? Float(k - first) / Float(last - first) : 0, v = a[axis] + (b[axis] - a[axis]) * u
                rows[k] = rows[k].map { min($0.lowerBound, v)...max($0.upperBound, v) } ?? v...v
            }
        } }
    }
    subscript(_ y: Float) -> ClosedRange<Float>? { rows[Int((y / Self.step).rounded())] }
}

/// The line up the middle of the neck and head.
private struct Axis {
    var low: V3, high: V3
    init(_ head: Head) { low = head.joints[.neck]!; high = head.joints[.head]! }
    func at(_ y: Float) -> V3 {
        let t = min(max((y - low.y) / max(high.y - low.y, 0.01), 0), 1), p = low + (high - low) * t
        return V3(p.x, y, p.z)
    }
    func flat(_ p: V3) -> SIMD2<Float> { let c = at(p.y); return [p.x - c.x, p.z - c.z] }
}

/// How far a surface is from the middle, at every height and in every direction.
private struct Around {
    private static let step: Float = 0.008, turns = 24
    private var reach: [SIMD2<Int32>: Float] = [:]
    private let axis: Axis

    init(_ points: [V3], _ triangles: [SIMD3<Int32>], _ axis: Axis) {
        self.axis = axis
        for t in triangles {
            let a = points[Int(t.x)], u = points[Int(t.y)] - a, v = points[Int(t.z)] - a, n = max(1, Int(max(length(u), length(v), length(u - v)) / 0.006))
            for i in 0...n { for j in 0...(n - i) {
                let p = a + u * (Float(i) / Float(n)) + v * (Float(j) / Float(n)), key = key(p)
                reach[key] = max(reach[key] ?? 0, length(axis.flat(p)))
            } }
        }
    }
    private func key(_ p: V3) -> SIMD2<Int32> {
        let d = axis.flat(p)
        return [Int32((p.y / Self.step).rounded()), Int32(((atan2(d.y, d.x) / (2 * .pi) + 1) * Float(Self.turns)).rounded()) % Int32(Self.turns)]
    }
    subscript(_ p: V3) -> Float? { reach[key(p)] }
    /// The same, but surely under the surface where that turns sharply, as below the chin.
    func inside(_ p: V3) -> Float? {
        let k = key(p)
        return [-1, 0, 1].compactMap { reach[k &+ SIMD2(Int32($0), 0)] }.min()
    }
    /// The lowest place there is any surface in this direction.
    func bottom(_ p: V3) -> Float? {
        var k = key(p)
        guard reach[k] != nil else { return nil }
        while reach[k &- SIMD2(1, 0)] != nil { k.x -= 1 }
        return Float(k.x) * Self.step
    }
}

/// Something the drawings put on the head: a beanie, a headband, a helmet.
private struct Headwear {
    private let cloth: Around, top: Float

    /// nil when there is only hair up there. A hat goes most of the way round.
    init?(_ hull: Hull, _ bare: [Float], _ axis: Axis, above brow: Float) {
        var round = Set<Int32>(), all = Set<Int32>()
        for (i, p) in hull.points.enumerated() where p.y > brow && p.y < brow + 0.05 && abs(p.x) < 0.2 {
            let flat = axis.flat(p), k = Int32(((atan2(flat.y, flat.x) / (2 * .pi) + 1) * 24).rounded()) % 24
            all.insert(k)
            if bare[i] < 0.5 { round.insert(k) }
        }
        guard !all.isEmpty, round.count * 3 >= all.count * 2 else { return nil }
        let own = hull.triangles.filter { bare[Int($0.x)] < 0.5 && hull.points[Int($0.x)].y > brow - 0.04 && abs(hull.points[Int($0.x)].x) < 0.2 }
        cloth = Around(hull.points, own, axis)
        guard let top = own.map({ hull.points[Int($0.x)].y }).max() else { return nil }
        self.top = top
    }

    /// Presses the hair under it.
    func goOn(_ head: inout Head, _ axis: Axis) {
        for i in head.parts.indices { for (k, p) in head.parts[i].points.enumerated() {
            var q = p
            q.y = min(q.y, top - 0.012)
            let flat = axis.flat(q), far = length(flat)
            if let r = cloth.inside(q), far > r - 0.006 { q = axis.at(q.y) + V3(flat.x, 0, flat.y) * (max(r - 0.006, 0) / far) } else if q.y == p.y { continue }
            head.parts[i].points[k] = q
        } }
    }
}

private enum Colour {
    /// How different two colours are, 0 to about 400. Light and shadow count for less than the colour itself.
    static func apart(_ a: V3, _ b: V3) -> Float {
        let d = a - b, light = d.sum() / 3
        return (length_squared(d - light) + 0.2 * light * light).squareRoot()
    }
    static func middle(_ c: [V3]) -> V3? {
        c.isEmpty ? nil : V3(c.map(\.x).sorted()[c.count / 2], c.map(\.y).sorted()[c.count / 2], c.map(\.z).sorted()[c.count / 2])
    }

    /// What a material is painted with, small, for looking up single spots.
    struct Picture {
        private let side = 512
        private var pixels: [UInt8]

        init?(_ contents: Any?) {
            pixels = [UInt8](repeating: 0, count: side * side * 4)
            guard let contents, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            let all = CGRect(x: 0, y: 0, width: side, height: side), side = side
            let done = pixels.withUnsafeMutableBytes { raw -> Bool in
                guard let c = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
                if let colour = contents as? NSColor { c.setFillColor(colour.cgColor); c.fill(all); return true }
                var image: CGImage?
                if CFGetTypeID(contents as CFTypeRef) == CGImage.typeID { image = (contents as! CGImage) } else if let file = contents as? URL ?? (contents as? String).map({ URL(fileURLWithPath: $0) }) {
                    image = (try? Data(contentsOf: file)).flatMap(Dancify.Picture.image)
                } else { image = (contents as? NSImage)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
                guard let image else { return false }
                c.draw(image, in: all)
                return true
            }
            guard done else { return nil }
        }
        subscript(_ u: Float, _ v: Float) -> V3 {
            guard u.isFinite, v.isFinite else { return .zero }
            let x = min(Int((u - u.rounded(.down)) * Float(side)), side - 1), y = min(Int((v - v.rounded(.down)) * Float(side)), side - 1), i = (y * side + x) * 4
            return V3(Float(pixels[i]), Float(pixels[i + 1]), Float(pixels[i + 2]))
        }
    }
}
