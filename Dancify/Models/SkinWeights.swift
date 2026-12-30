import SceneKit

/// Editable, four-influence copy of a SceneKit skin. Only used during rig preparation.
@MainActor
struct SkinWeights {
    var indices: [SIMD4<UInt16>]
    var weights: [SIMD4<Float>]

    init?(_ skin: SCNSkinner, count: Int) {
        let ws = skin.boneWeights, js = skin.boneIndices, width = ws.componentsPerVector
        func fits(_ source: SCNGeometrySource) -> Bool {
            let size = width * source.bytesPerComponent
            return source.vectorCount == count && source.dataOffset >= 0 && source.dataStride >= size
                && source.dataOffset + (count - 1) * source.dataStride + size <= source.data.count
        }
        guard count > 0, (1...4).contains(width), js.componentsPerVector == width,
              ws.usesFloatComponents, ws.bytesPerComponent == 4, [1, 2].contains(js.bytesPerComponent),
              fits(ws), fits(js) else { return nil }
        indices = Array(repeating: .zero, count: count)
        weights = Array(repeating: .zero, count: count)
        ws.data.withUnsafeBytes { w in js.data.withUnsafeBytes { j in
            for i in 0..<count {
                for k in 0..<width {
                    let a = js.dataOffset + i * js.dataStride + k * js.bytesPerComponent
                    indices[i][k] = js.bytesPerComponent == 1 ? UInt16(j[a]) : j.loadUnaligned(fromByteOffset: a, as: UInt16.self)
                    weights[i][k] = w.loadUnaligned(fromByteOffset: ws.dataOffset + i * ws.dataStride + k * 4, as: Float.self)
                }
            }
        } }
    }

    /// Move an influence onto two consecutive joints. Keep the original share and
    /// use the nearest joint if all four slots are already occupied.
    mutating func split(_ i: Int, slot: Int, from: UInt16, to: UInt16, amount: Float) {
        if amount <= 0 || amount >= 1 {
            indices[i][slot] = amount <= 0 ? from : to
        } else if let spare = (0..<4).first(where: { weights[i][$0] == 0 }) {
            indices[i][slot] = from
            indices[i][spare] = to
            weights[i][spare] = weights[i][slot] * amount
            weights[i][slot] -= weights[i][spare]
        } else {
            indices[i][slot] = amount < 0.5 ? from : to
        }
    }
}
