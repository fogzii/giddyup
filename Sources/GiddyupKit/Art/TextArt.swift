import CoreGraphics
import CoreText
import Foundation

/// Comic lettering drawn with Core Text: the "CRACK!" sign and speech bubbles.
///
/// Text is converted to outlines first, so it can be stroked, gradient-filled and
/// shadowed like any other shape.
@MainActor
enum TextArt {
    static let ink = CGColor.hex(0x2A1810)

    /// The bundled comic face (Bangers, SIL Open Font License), or Impact if it is missing.
    static func font(size: CGFloat) -> CTFont {
        if let graphicsFont = comicFace {
            return CTFontCreateWithGraphicsFont(graphicsFont, size, nil, nil)
        }
        return CTFontCreateWithName("Impact" as CFString, size, nil)
    }

    private static let comicFace: CGFont? = {
        guard let url = Resources.url("Fonts/Bangers-Regular.ttf"),
              let provider = CGDataProvider(url: url as CFURL)
        else { return nil }
        return CGFont(provider)
    }()

    // MARK: - Outlines

    private static func line(_ text: String, font: CTFont, tracking: CGFloat) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    static func width(of text: String, font: CTFont, tracking: CGFloat = 0) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line(text, font: font, tracking: tracking), nil, nil, nil))
    }

    /// The outline of a single line of text, with its baseline starting at the origin.
    static func outline(of text: String, font: CTFont, tracking: CGFloat = 0) -> CGPath {
        let path = CGMutablePath()
        let runs = CTLineGetGlyphRuns(line(text, font: font, tracking: tracking)) as? [CTRun] ?? []
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            // Core Text may substitute a fallback font for glyphs the comic face lacks.
            let runFont = (attributes[kCTFontAttributeName as String] as! CTFont?) ?? font
            for index in 0..<count {
                guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[index], nil) else { continue }
                path.addPath(glyph, transform: CGAffineTransform(translationX: positions[index].x, y: positions[index].y))
            }
        }
        return path
    }

    // MARK: - CRACK!

    struct Sign {
        let image: CGImage
        let size: CGSize
    }

    /// The comic-book "CRACK!" sign: red lettering on a jagged yellow burst.
    static func crackSign(pixelsPerPoint: CGFloat) -> Sign {
        let size = CGSize(width: 250, height: 150)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

        let image = Textures.draw(size: size, pixelsPerPoint: pixelsPerPoint) { context in
            context.setLineJoin(.round)

            // Burst: a spiky ellipse with uneven spikes, tilted a little.
            let burst = starburst(
                center: center, radiusX: 116, radiusY: 66, spikes: 15, depth: 0.7,
                jitter: [1, 0.86, 0.97, 0.82, 1, 0.9, 0.84, 1, 0.88, 0.95, 0.8, 1, 0.9, 0.85, 0.96]
            )
            context.saveGState()
            context.translateBy(x: 4, y: -5)
            context.addPath(burst)
            context.setFillColor(CGColor.hex(0x2A1810, alpha: 0.35))
            context.fillPath()
            context.restoreGState()

            context.addPath(burst)
            context.setStrokeColor(ink)
            context.setLineWidth(7)
            context.strokePath()

            context.saveGState()
            context.addPath(burst)
            context.clip()
            let glow = CGGradient(
                colorsSpace: colorSpace,
                colors: [CGColor.hex(0xFFF6B0), CGColor.hex(0xFFDD3C), CGColor.hex(0xFFAA1E)] as CFArray,
                locations: [0, 0.55, 1]
            )!
            context.translateBy(x: center.x, y: center.y)
            context.scaleBy(x: 1, y: 66.0 / 116.0)
            context.drawRadialGradient(glow, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 118, options: [.drawsAfterEndLocation])
            context.restoreGState()

            // Lettering, slanted uphill.
            let font = font(size: 62)
            let letters = outline(of: "CRACK!", font: font, tracking: 2)
            let box = letters.boundingBoxOfPath
            var placement = CGAffineTransform(translationX: center.x, y: center.y - 2)
                .rotated(by: degrees(7))
                .translatedBy(x: -box.midX, y: -box.midY)
            guard let placed = letters.copy(using: &placement) else { return }

            context.saveGState()
            context.translateBy(x: 3.5, y: -4)
            context.addPath(placed)
            context.setFillColor(ink)
            context.setStrokeColor(ink)
            context.setLineWidth(9)
            context.drawPath(using: .fillStroke)
            context.restoreGState()

            context.addPath(placed)
            context.setStrokeColor(ink)
            context.setLineWidth(9)
            context.strokePath()

            context.addPath(placed)
            context.setStrokeColor(CGColor.hex(0xFFF8E8))
            context.setLineWidth(3.2)
            context.strokePath()

            context.saveGState()
            context.addPath(placed)
            context.clip()
            let paint = CGGradient(
                colorsSpace: colorSpace,
                colors: [CGColor.hex(0xFF6A3D), CGColor.hex(0xE8261C), CGColor.hex(0xB5140F)] as CFArray,
                locations: [0, 0.55, 1]
            )!
            let placedBox = placed.boundingBoxOfPath
            context.drawLinearGradient(
                paint, start: CGPoint(x: 0, y: placedBox.maxY), end: CGPoint(x: 0, y: placedBox.minY), options: []
            )
            context.restoreGState()
        }
        return Sign(image: image, size: size)
    }

    /// A small white impact flash with long thin spikes.
    static func flash(pixelsPerPoint: CGFloat) -> Sign {
        let size = CGSize(width: 120, height: 120)
        let center = CGPoint(x: 60, y: 60)
        let image = Textures.draw(size: size, pixelsPerPoint: pixelsPerPoint) { context in
            let star = starburst(
                center: center, radiusX: 56, radiusY: 56, spikes: 10, depth: 0.3,
                jitter: [1, 0.62, 0.9, 0.55, 1, 0.7, 0.86, 0.58, 0.95, 0.66]
            )
            context.setLineJoin(.round)
            context.addPath(star)
            context.setStrokeColor(CGColor.hex(0xFFC83C))
            context.setLineWidth(5)
            context.strokePath()
            context.addPath(star)
            context.setFillColor(CGColor.hex(0xFFFDF0))
            context.fillPath()
        }
        return Sign(image: image, size: size)
    }

    /// A spiky star. `depth` is how far the valleys sit towards the centre (0 to 1);
    /// `jitter` scales each spike's length so the burst does not look machine-made.
    static func starburst(
        center: CGPoint, radiusX: CGFloat, radiusY: CGFloat, spikes: Int, depth: CGFloat, jitter: [CGFloat]
    ) -> CGPath {
        let path = CGMutablePath()
        for index in 0..<(spikes * 2) {
            let angle = CGFloat(index) / CGFloat(spikes * 2) * 2 * .pi + .pi / 2
            let isTip = index % 2 == 0
            let reach = isTip ? jitter[(index / 2) % jitter.count] : depth
            let point = CGPoint(x: center.x + cos(angle) * radiusX * reach, y: center.y + sin(angle) * radiusY * reach)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    // MARK: - Speech bubbles

    struct Bubble {
        let image: CGImage
        let size: CGSize
        /// Where the tip of the tail is, as a unit anchor point within the image.
        let tailAnchor: CGPoint
    }

    /// A speech bubble with its tail on the bottom edge.
    ///
    /// - Parameters:
    ///   - tailOffset: How far the tail's tip sits from the bubble's left edge.
    ///   - tailLean: Sideways distance from the tip to where the tail joins the bubble.
    ///     Positive leans the bubble to the right of the speaker.
    static func bubble(
        _ text: String, maxTextWidth: CGFloat, tailOffset: CGFloat, tailLean: CGFloat, pixelsPerPoint: CGFloat
    ) -> Bubble {
        let font = font(size: 23)
        let tracking: CGFloat = 0.8
        let lines = wrap(text, font: font, tracking: tracking, maxWidth: maxTextWidth)
        let lineHeight: CGFloat = 25
        let textWidth = lines.map { width(of: $0, font: font, tracking: tracking) }.max() ?? 0

        let padding = CGSize(width: 17, height: 12)
        let tailHeight: CGFloat = 20
        let margin: CGFloat = 5
        let bodySize = CGSize(
            width: max(textWidth + padding.width * 2, 76),
            height: CGFloat(lines.count) * lineHeight + padding.height * 2
        )
        let size = CGSize(width: bodySize.width + margin * 2, height: bodySize.height + tailHeight + margin * 2)
        let body = CGRect(x: margin, y: margin + tailHeight, width: bodySize.width, height: bodySize.height)
        let radius = min(18, bodySize.height / 2)

        // Keep the tail's root on the flat part of the bottom edge.
        let tip = CGPoint(x: margin + clamp(tailOffset, 6, bodySize.width - 6), y: margin)
        let rootCenter = clamp(tip.x + tailLean, body.minX + radius + 9, body.maxX - radius - 9)

        let image = Textures.draw(size: size, pixelsPerPoint: pixelsPerPoint) { context in
            let shape = CGMutablePath()
            shape.addRoundedRect(in: body, cornerWidth: radius, cornerHeight: radius)
            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: rootCenter - 8, y: body.minY + 2))
            tail.addLine(to: tip)
            tail.addLine(to: CGPoint(x: rootCenter + 8, y: body.minY + 2))
            tail.closeSubpath()

            context.setLineJoin(.round)
            // Hard drop shadow, then the outline of both shapes, then both fills on top,
            // so the tail merges into the bubble with no seam.
            for piece in [shape, tail] {
                context.saveGState()
                context.translateBy(x: 0, y: -3)
                context.addPath(piece)
                context.setFillColor(CGColor.hex(0x2A1810, alpha: 0.22))
                context.fillPath()
                context.restoreGState()
            }
            for piece in [shape, tail] {
                context.addPath(piece)
                context.setStrokeColor(ink)
                context.setLineWidth(5.5)
                context.strokePath()
            }
            for piece in [shape, tail] {
                context.addPath(piece)
                context.setFillColor(CGColor.hex(0xFFFDF6))
                context.fillPath()
            }

            context.setFillColor(ink)
            for (index, line) in lines.enumerated() {
                let lineWidth = width(of: line, font: font, tracking: tracking)
                let baseline = body.maxY - padding.height - CGFloat(index) * lineHeight - 20
                var shift = CGAffineTransform(translationX: body.midX - lineWidth / 2, y: baseline)
                if let letters = outline(of: line, font: font, tracking: tracking).copy(using: &shift) {
                    context.addPath(letters)
                    context.fillPath()
                }
            }
        }
        return Bubble(
            image: image, size: size,
            tailAnchor: CGPoint(x: tip.x / size.width, y: tip.y / size.height)
        )
    }

    /// Greedy word wrap.
    static func wrap(_ text: String, font: CTFont, tracking: CGFloat, maxWidth: CGFloat) -> [String] {
        var lines: [String] = []
        var current = ""
        for word in text.split(separator: " ") {
            let candidate = current.isEmpty ? String(word) : current + " " + word
            if current.isEmpty || width(of: candidate, font: font, tracking: tracking) <= maxWidth {
                current = candidate
            } else {
                lines.append(current)
                current = String(word)
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }
}
