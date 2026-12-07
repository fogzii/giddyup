import AppKit

/// The menu bar glyph: a cowboy hat, drawn as a template image so macOS tints it to
/// match the menu bar in light mode, dark mode and when highlighted.
public enum MenuBarIcon {
    public static let size = CGSize(width: 18, height: 18)

    /// The hat's outline in an 18x18 box, y pointing up.
    public static func path() -> CGPath {
        let path = CGMutablePath()

        // Crown, with a pinch in the top.
        path.move(to: CGPoint(x: 4.9, y: 7.1))
        path.addCurve(to: CGPoint(x: 6.9, y: 14.2), control1: CGPoint(x: 4.6, y: 10.6), control2: CGPoint(x: 5.1, y: 14.0))
        path.addCurve(to: CGPoint(x: 9.0, y: 13.1), control1: CGPoint(x: 7.9, y: 14.3), control2: CGPoint(x: 8.4, y: 13.6))
        path.addCurve(to: CGPoint(x: 11.1, y: 14.2), control1: CGPoint(x: 9.6, y: 13.6), control2: CGPoint(x: 10.1, y: 14.3))
        path.addCurve(to: CGPoint(x: 13.1, y: 7.1), control1: CGPoint(x: 12.9, y: 14.0), control2: CGPoint(x: 13.4, y: 10.6))
        path.addCurve(to: CGPoint(x: 4.9, y: 7.1), control1: CGPoint(x: 10.6, y: 6.3), control2: CGPoint(x: 7.4, y: 6.3))
        path.closeSubpath()

        // Brim: a shallow dish, curling up at both ends.
        path.move(to: CGPoint(x: 0.7, y: 8.3))
        path.addCurve(to: CGPoint(x: 9.0, y: 3.6), control1: CGPoint(x: 0.4, y: 5.4), control2: CGPoint(x: 4.6, y: 3.6))
        path.addCurve(to: CGPoint(x: 17.3, y: 8.3), control1: CGPoint(x: 13.4, y: 3.6), control2: CGPoint(x: 17.6, y: 5.4))
        path.addCurve(to: CGPoint(x: 9.0, y: 5.6), control1: CGPoint(x: 15.6, y: 6.5), control2: CGPoint(x: 12.4, y: 5.6))
        path.addCurve(to: CGPoint(x: 0.7, y: 8.3), control1: CGPoint(x: 5.6, y: 5.6), control2: CGPoint(x: 2.4, y: 6.5))
        path.closeSubpath()
        return path
    }

    public static func image() -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(path())
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }
}
