import CoreGraphics
import SpriteKit

/// Small procedural textures and helpers for turning art into sprites.
@MainActor
enum Textures {
    /// Draws into a fresh bitmap of `size` points at `pixelsPerPoint`, y pointing up.
    static func draw(size: CGSize, pixelsPerPoint: CGFloat, _ body: (CGContext) -> Void) -> CGImage {
        let width = max(1, Int((size.width * pixelsPerPoint).rounded(.up)))
        let height = max(1, Int((size.height * pixelsPerPoint).rounded(.up)))
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.scaleBy(x: pixelsPerPoint, y: pixelsPerPoint)
        body(context)
        return context.makeImage()!
    }

    /// A white disc with an antialiased edge and a transparent margin. `inset` is the
    /// fraction of the texture's half-size taken by that margin, so sprites can size
    /// themselves to make the visible disc exactly as large as they need.
    static let disc: SKTexture = {
        let image = draw(size: CGSize(width: 64, height: 64), pixelsPerPoint: 1) { context in
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fillEllipse(in: CGRect(x: 2, y: 2, width: 60, height: 60))
        }
        let texture = SKTexture(cgImage: image)
        texture.usesMipmaps = true
        return texture
    }()

    /// A white horizontal bar with antialiased long edges and the same margin as `disc`.
    static let bar: SKTexture = {
        let image = draw(size: CGSize(width: 8, height: 64), pixelsPerPoint: 1) { context in
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 2, width: 8, height: 60))
        }
        let texture = SKTexture(cgImage: image)
        texture.usesMipmaps = true
        return texture
    }()

    /// Texture size divided by visible size for `disc` and `bar` (64 over 60).
    static let marginScale: CGFloat = 64.0 / 60.0

    /// A soft-edged ellipse for contact shadows on the floor.
    static let shadow: SKTexture = {
        let size = CGSize(width: 128, height: 32)
        let image = draw(size: size, pixelsPerPoint: 1) { context in
            let colors = [CGColor(gray: 0, alpha: 0.42), CGColor(gray: 0, alpha: 0)] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!
            // Draw a circular gradient through a transform that squashes it into an ellipse.
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: 1, y: size.height / size.width)
            context.drawRadialGradient(
                gradient, startCenter: .zero, startRadius: 0, endCenter: .zero,
                endRadius: size.width / 2, options: []
            )
        }
        return SKTexture(cgImage: image)
    }()

    /// A sprite for an art part, positioned so that `pivot` (a point on the sheet) sits
    /// at the parent's origin. `unit` is points per sheet unit.
    static func sprite(for part: ArtPart, pivot: CGPoint, unit: CGFloat) -> SKSpriteNode {
        let sprite = SKSpriteNode(texture: SKTexture(cgImage: part.image))
        sprite.size = CGSize(width: part.frame.width * unit, height: part.frame.height * unit)
        sprite.position = CGPoint(
            x: (part.frame.midX - pivot.x) * unit,
            y: (pivot.y - part.frame.midY) * unit
        )
        sprite.name = part.name
        return sprite
    }
}

extension SKColor {
    /// Colour from a 0xRRGGBB literal.
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

extension CGColor {
    static func hex(_ value: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }
}
