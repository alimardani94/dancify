import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Where the frames of a clip go, one after the other.
@MainActor
protocol FrameSink {
    /// `draw` paints one frame, with the origin at the bottom left.
    func add(_ draw: (CGContext) -> Void) async throws
    func finish() async throws
}

enum ClipFailure: LocalizedError {
    case unwritable
    var errorDescription: String? { "The clip couldn’t be written. Check that there is enough space on your Mac." }
}

/// MP4 for sharing, or a QuickTime film with a see-through background for editing.
@MainActor
final class MovieSink: FrameSink {
    private let writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let size: CGSize, rate: Int32
    private var frame: Int64 = 0

    init(_ file: URL, size: CGSize, rate: Int, isClear: Bool) throws {
        self.size = size
        self.rate = Int32(rate)
        writer = try AVAssetWriter(outputURL: file, fileType: isClear ? .mov : .mp4)
        var settings: [String: Any] = [AVVideoCodecKey: isClear ? AVVideoCodecType.hevcWithAlpha : .h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)]
        if !isClear {
            settings[AVVideoCompressionPropertiesKey] = [AVVideoAverageBitRateKey: Int(size.width * size.height) * 6, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        }
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ClipFailure.unwritable }
        writer.startSession(atSourceTime: .zero)
    }

    func add(_ draw: (CGContext) -> Void) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? ClipFailure.unwritable }
            try await Task.sleep(for: .milliseconds(4))
        }
        var made: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let buffer = made else { throw ClipFailure.unwritable }
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        // Buffers are used again, and still hold an earlier frame.
        context?.clear(CGRect(origin: .zero, size: size))
        if let context { draw(context) }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard context != nil, adaptor.append(buffer, withPresentationTime: CMTime(value: frame, timescale: rate)) else { throw writer.error ?? ClipFailure.unwritable }
        frame += 1
    }

    func finish() async throws {
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: frame, timescale: rate))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ClipFailure.unwritable }
    }
}

/// A GIF that plays over and over, or a single PNG.
@MainActor
final class PictureSink: FrameSink {
    private let destination: CGImageDestination, context: CGContext, size: CGSize, properties: CFDictionary?

    /// `rate` is nil for a still picture.
    init(_ file: URL, size: CGSize, frames: Int, rate: Int?) throws {
        guard let to = CGImageDestinationCreateWithURL(file as CFURL, (rate == nil ? UTType.png : .gif).identifier as CFString, frames, nil),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ClipFailure.unwritable }
        destination = to
        self.context = context
        self.size = size
        if let rate {
            CGImageDestinationSetProperties(to, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            properties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / Double(rate), kCGImagePropertyGIFUnclampedDelayTime: 1 / Double(rate)]] as CFDictionary
        } else { properties = nil }
    }

    func add(_ draw: (CGContext) -> Void) async throws {
        context.clear(CGRect(origin: .zero, size: size))
        draw(context)
        guard let image = context.makeImage() else { throw ClipFailure.unwritable }
        CGImageDestinationAddImage(destination, image, properties)
    }

    func finish() async throws { guard CGImageDestinationFinalize(destination) else { throw ClipFailure.unwritable } }
}
