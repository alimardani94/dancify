import AppKit
import Metal
import QuartzCore
import SceneKit

/// Draws all the dancers of a frame in one go. An `SCNView` each would mean a timer and several threads for every one of them,
/// which cost far more than the drawing itself.
@MainActor
final class Painter {
    static let shared = Painter()

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private var frame: (any MTLCommandBuffer)?
    /// What is only needed while drawing, shared by dancers of the same size.
    private var canvases: [Int: (colour: any MTLTexture, depth: any MTLTexture, usedAt: Double)] = [:]
    static let format = MTLPixelFormat.bgra8Unorm_srgb

    private init() {
        device = MTLCreateSystemDefaultDevice()!
        queue = device.makeCommandQueue()!
    }

    /// Adds a picture to the frame.
    func draw(_ renderer: SCNRenderer, on layer: CAMetalLayer) {
        guard let buffer = frame ?? queue.makeCommandBuffer() else { return }
        frame = buffer
        guard let drawable = layer.nextDrawable() else { return }
        encode(renderer, into: drawable.texture, buffer)
        buffer.present(drawable)
    }

    /// Sends the frame off. Call once everybody has been drawn.
    func finish() {
        frame?.commit()
        frame = nil
        let now = CACurrentMediaTime()
        if canvases.count > 1 { canvases = canvases.filter { now - $0.value.usedAt < 3 } }
    }

    private func encode(_ renderer: SCNRenderer, into texture: any MTLTexture, _ buffer: any MTLCommandBuffer) {
        guard let (colour, depth) = canvas(texture.width) else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = colour
        pass.colorAttachments[0].resolveTexture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        renderer.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: texture.width, height: texture.height), commandBuffer: buffer, passDescriptor: pass)
    }

    private func canvas(_ side: Int) -> (any MTLTexture, any MTLTexture)? {
        let now = CACurrentMediaTime()
        if let c = canvases[side] { canvases[side]!.usedAt = now; return (c.colour, c.depth) }
        func make(_ format: MTLPixelFormat) -> (any MTLTexture)? {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DMultisample
            d.pixelFormat = format
            d.width = side
            d.height = side
            d.sampleCount = 4
            d.usage = .renderTarget
            // Apple's own chips never need to write these to memory.
            d.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
            return device.makeTexture(descriptor: d)
        }
        guard let colour = make(Self.format), let depth = make(.depth32Float) else { return nil }
        canvases[side] = (colour, depth, now)
        return (colour, depth)
    }

    #if DEBUG
    /// What ends up on the screen, for trial runs.
    func picture(_ renderer: SCNRenderer, side: Int) -> NSImage? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: side, height: side, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: d), let buffer = queue.makeCommandBuffer() else { return nil }
        encode(renderer, into: texture, buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        texture.getBytes(&bytes, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                  provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: side, height: side))
    }
    #endif
}

/// Shows one scene, whenever it is told to.
class StageCanvas: NSView {
    let renderer = SCNRenderer(device: Painter.shared.device, options: nil)
    private let metal = CAMetalLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        metal.device = Painter.shared.device
        metal.pixelFormat = Painter.format
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = false
        metal.framebufferOnly = true
        metal.maximumDrawableCount = 2
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }
    required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer { metal }

    func show(_ stage: StageScene?) {
        renderer.scene = stage?.scene
        renderer.pointOfView = stage?.cameraNode
    }

    func draw() {
        let scale = window?.backingScaleFactor ?? 2, side = (bounds.width * scale).rounded(), size = CGSize(width: side, height: side)
        guard side >= 1, renderer.scene != nil else { return }
        if metal.drawableSize != size { metal.drawableSize = size; metal.contentsScale = scale }
        Painter.shared.draw(renderer, on: metal)
    }

    #if DEBUG
    var picture: NSImage { Painter.shared.picture(renderer, side: Int(bounds.width * 2)) ?? NSImage() }
    #endif
}
