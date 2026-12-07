import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Bitmap helpers for the storyboard tool. Coordinates are top-left based here,
/// because contact sheets are laid out like pages, not like scenes.
enum Canvas {
    static func context(width: Int, height: Int) -> CGContext {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
    }

    /// Draws `image` with its top-left corner at `origin` (top-left based), scaled to `size`.
    static func draw(_ image: CGImage, in context: CGContext, origin: CGPoint, size: CGSize) {
        let y = CGFloat(context.height) - origin.y - size.height
        context.draw(image, in: CGRect(x: origin.x, y: y, width: size.width, height: size.height))
    }

    static func fill(_ rect: CGRect, color: CGColor, in context: CGContext) {
        let y = CGFloat(context.height) - rect.minY - rect.height
        context.setFillColor(color)
        context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: rect.height))
    }

    static func label(_ text: String, at origin: CGPoint, size: CGFloat = 13, color: NSColor = .white, in context: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        context.textPosition = CGPoint(x: origin.x, y: CGFloat(context.height) - origin.y - size)
        CTLineDraw(line, context)
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Writes an endlessly looping GIF.
    static func writeGIF(_ frames: [CGImage], frameDuration: Double, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let fileProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
        CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)
        let frameProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: frameDuration]]
        for frame in frames {
            CGImageDestinationAddImage(destination, frame, frameProperties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Scales an image by `factor` with high-quality resampling.
    static func scaled(_ image: CGImage, by factor: CGFloat) -> CGImage {
        let width = max(1, Int(CGFloat(image.width) * factor))
        let height = max(1, Int(CGFloat(image.height) * factor))
        let context = Canvas.context(width: width, height: height)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }
}
