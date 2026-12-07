import CoreGraphics
import GiddyupKit
import Metal
import SpriteKit

/// Runs a `StageScene` without a window: time is stepped by hand at a fixed rate and
/// frames are read back from a Metal texture, so every run produces the same pictures.
@MainActor
final class OffscreenStage {
    let scene: StageScene
    let size: CGSize
    let scale: CGFloat
    /// Seconds since the stage was created.
    private(set) var time: Double = 0

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let renderer: SKRenderer
    private let target: MTLTexture
    // SKRenderer ignores updates whose timestamps are close to zero.
    private let epoch: Double = 100

    static let frameRate: Double = 60

    init(size: CGSize, floorY: CGFloat, scale: CGFloat, seed: UInt64, agents: [AgentKind] = [.claude]) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw StoryboardError.noMetalDevice
        }
        self.device = device
        self.queue = queue
        self.size = size
        self.scale = scale
        scene = try StageScene(size: size, floorY: floorY, pixelsPerPoint: scale, seed: seed, agents: agents)
        renderer = SKRenderer(device: device)
        renderer.scene = scene

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: Int(size.width * scale), height: Int(size.height * scale), mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        guard let target = device.makeTexture(descriptor: descriptor) else {
            throw StoryboardError.noMetalDevice
        }
        self.target = target
        renderer.update(atTime: epoch)
        // The first render after setup comes back empty while textures upload, so spend it here.
        _ = snapshot(backdrop: CGColor(gray: 0, alpha: 1), floorY: floorY)
    }

    /// Advances the stage by one frame.
    func step() {
        time += 1 / Self.frameRate
        renderer.update(atTime: epoch + time)
    }

    /// Renders the current frame over `backdrop`, with a line marking the floor.
    func snapshot(backdrop: CGColor, floorY: CGFloat) -> CGImage {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store

        let commands = queue.makeCommandBuffer()!
        renderer.render(
            withViewport: CGRect(x: 0, y: 0, width: target.width, height: target.height),
            commandBuffer: commands, renderPassDescriptor: pass
        )
        commands.commit()
        commands.waitUntilCompleted()

        let width = target.width
        let height = target.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let frame = pixels.withUnsafeMutableBytes { buffer -> CGImage in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )!
            return context.makeImage()!
        }

        let composite = Canvas.context(width: width, height: height)
        composite.setFillColor(backdrop)
        composite.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Everything below the floor is "the Dock".
        composite.setFillColor(CGColor(gray: 0, alpha: 0.22))
        composite.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: floorY * scale))
        composite.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
        return composite.makeImage()!
    }
}

enum StoryboardError: Error {
    case noMetalDevice
}
