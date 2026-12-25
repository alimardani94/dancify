import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import simd

/// A person cut out of a picture, with measurements in metres: the soles are at 0, the crown at `height`.
struct Cutout: Sendable {
    static let height: Float = 1.72

    let width: Int, rows: Int
    /// RGBA. Around the figure, the colours next to it carry on outwards, so reading just past the edge is safe.
    private(set) var pixels: [UInt8]
    private(set) var mask: [Bool]
    /// The figure's box in pixels, from the top left.
    let low: SIMD2<Int>, high: SIMD2<Int>
    let metresPerPixel: Float
    /// Pixel column that is x = 0.
    var centre: Float
    /// -1 when the picture runs the other way: a back view, or a profile facing left.
    var direction: Float = 1

    /// nil when there is no clear figure in the picture.
    init?(_ image: CGImage) {
        let w = image.width, h = image.height
        guard w >= 64, h >= 64, w * h <= 4096 * 4096, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = context.data else { return nil }
        var pixels = [UInt8](UnsafeRawBufferPointer(start: data, count: w * h * 4))
        var mask = [Bool](repeating: false, count: w * h), clear = 0
        for i in 0..<(w * h) {
            let a = Int(pixels[i * 4 + 3])
            if a < 16 { clear += 1 }
            guard a >= 140 else { continue }
            mask[i] = true
            if a < 255 { for k in 0..<3 { pixels[i * 4 + k] = UInt8(min(255, Int(pixels[i * 4 + k]) * 255 / a)) } }
        }
        // The background was painted in after all, so the figure has to be found.
        if clear < w * h / 10 {
            guard let found = Self.foreground(image) else { return nil }
            mask = found
        }

        Self.keepLargest(&mask, width: w)
        var low = SIMD2(w, h), high = SIMD2(-1, -1)
        for y in 0..<h { for x in 0..<w where mask[y * w + x] {
            low = SIMD2(min(low.x, x), min(low.y, y)); high = SIMD2(max(high.x, x), max(high.y, y))
        } }
        guard high.y - low.y > h / 3 else { return nil }
        Self.spread(&pixels, mask, width: w)

        self.width = w; self.rows = h; self.pixels = pixels; self.mask = mask; self.low = low; self.high = high
        metresPerPixel = Self.height / Float(high.y - low.y + 1)
        centre = Float(low.x + high.x + 1) / 2
    }

    // MARK: Measuring

    func pixelRow(_ y: Float) -> Int { min(max(Int(Float(high.y + 1) - y / metresPerPixel), 0), rows - 1) }
    func pixelColumn(_ x: Float) -> Int { min(max(Int(centre + direction * x / metresPerPixel), 0), width - 1) }
    /// A point given the way Vision does: 0 to 1 from the bottom left.
    func place(_ p: CGPoint) -> SIMD2<Float> {
        SIMD2((Float(p.x) * Float(width) - centre) * direction, Float(high.y + 1) - (1 - Float(p.y)) * Float(rows)) * metresPerPixel
    }

    /// Stretches of figure along one row, from low x to high x, in metres.
    func across(_ y: Float) -> [ClosedRange<Float>] {
        let row = pixelRow(y) * width
        let runs = Self.runs(width) { mask[row + $0] }.map { r -> ClosedRange<Float> in
            let a = (Float(r.lowerBound) - centre) * direction * metresPerPixel, b = (Float(r.upperBound) - centre) * direction * metresPerPixel
            return min(a, b)...max(a, b)
        }
        return direction < 0 ? runs.reversed() : runs
    }

    /// Stretches of figure along one column, from low to high, in metres.
    func upwards(_ x: Float) -> [ClosedRange<Float>] {
        let column = pixelColumn(x), bottom = Float(high.y + 1)
        return Self.runs(rows) { mask[$0 * width + column] }.reversed().map { r in
            (bottom - Float(r.upperBound)) * metresPerPixel...(bottom - Float(r.lowerBound)) * metresPerPixel
        }
    }

    private static func runs(_ count: Int, _ isIn: (Int) -> Bool) -> [Range<Int>] {
        var out: [Range<Int>] = [], start: Int?
        for i in 0...count {
            if i < count, isIn(i) { if start == nil { start = i } } else if let s = start { if i - s > 3 { out.append(s..<i) }; start = nil }
        }
        return out
    }

    /// Colour at a place on the figure, 0 to 255, smooth between pixels.
    func colour(_ x: Float, _ y: Float, _ bytes: UnsafeBufferPointer<UInt8>) -> V3 {
        let px = min(max(centre + direction * x / metresPerPixel - 0.5, 0), Float(width - 2)), py = min(max(Float(high.y + 1) - y / metresPerPixel - 0.5, 0), Float(rows - 2))
        let ix = Int(px), iy = Int(py), tx = px - Float(ix), ty = py - Float(iy), i = (iy * width + ix) * 4
        func at(_ i: Int) -> V3 { V3(Float(bytes[i]), Float(bytes[i + 1]), Float(bytes[i + 2])) }
        let top = at(i) * (1 - tx) + at(i + 4) * tx, bottom = at(i + width * 4) * (1 - tx) + at(i + width * 4 + 4) * tx
        return top * (1 - ty) + bottom * ty
    }
    func withPixels<T>(_ body: (UnsafeBufferPointer<UInt8>) throws -> T) rethrows -> T { try pixels.withUnsafeBufferPointer(body) }

    // MARK: Cleaning up

    private static func foreground(_ image: CGImage) -> [Bool]? {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first,
              let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler),
              CVPixelBufferGetWidth(buffer) == image.width, CVPixelBufferGetHeight(buffer) == image.height,
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        return (0..<image.height).flatMap { y in (0..<image.width).map { base.loadUnaligned(fromByteOffset: y * stride + $0 * 4, as: Float.self) > 0.5 } }
    }

    /// Specks and shadows beside the figure are dropped.
    private static func keepLargest(_ mask: inout [Bool], width w: Int) {
        var label = [Int32](repeating: 0, count: mask.count), stack: [Int] = [], best = (label: Int32(0), count: 0), next: Int32 = 0
        for start in mask.indices where mask[start] && label[start] == 0 {
            next += 1
            var count = 0
            label[start] = next
            stack.append(start)
            while let i = stack.popLast() {
                count += 1
                let x = i % w
                func visit(_ j: Int) { if mask[j], label[j] == 0 { label[j] = next; stack.append(j) } }
                if x > 0 { visit(i - 1) }
                if x < w - 1 { visit(i + 1) }
                if i >= w { visit(i - w) }
                if i + w < mask.count { visit(i + w) }
            }
            if count > best.count { best = (next, count) }
        }
        for i in mask.indices { mask[i] = mask[i] && label[i] == best.label }
    }

    /// Carries the colours just inside the edge outwards. The outermost pixels are mixed with the background, so they are replaced too.
    private static func spread(_ pixels: inout [UInt8], _ mask: [Bool], width w: Int) {
        let h = mask.count / w
        var known = mask
        for _ in 0..<2 {
            let before = known
            for y in 0..<h { for x in 0..<w where before[y * w + x] {
                let i = y * w + x
                if x == 0 || y == 0 || x == w - 1 || y == h - 1 || !before[i - 1] || !before[i + 1] || !before[i - w] || !before[i + w] { known[i] = false }
            } }
        }
        var edge = known.indices.filter { i in
            guard known[i] else { return false }
            let x = i % w, y = i / w
            return x > 0 && y > 0 && x < w - 1 && y < h - 1 && !(known[i - 1] && known[i + 1] && known[i - w] && known[i + w])
        }
        for _ in 0..<(w / 24) {
            var further: [Int] = []
            for i in edge {
                let x = i % w, y = i / w
                func reach(_ j: Int) {
                    guard !known[j] else { return }
                    known[j] = true
                    for k in 0..<3 { pixels[j * 4 + k] = pixels[i * 4 + k] }
                    further.append(j)
                }
                if x > 0 { reach(i - 1) }
                if x < w - 1 { reach(i + 1) }
                if y > 0 { reach(i - w) }
                if y < h - 1 { reach(i + w) }
            }
            edge = further
        }
    }
}

/// Reading and writing pictures.
enum Picture {
    /// A photo as OpenAI needs it: upright, not too big, and without the place and date it was taken.
    static func prepared(_ data: Data, side: Int = 1600) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary) else { return nil }
        return jpeg(image, quality: 0.92)
    }

    static func image(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    /// Drawn over light grey, since JPEG has no transparency.
    static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let w = image.width, h = image.height, out = NSMutableData()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 0.85, green: 0.85, blue: 0.85, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let flat = context.makeImage(), let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, flat, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }
}
