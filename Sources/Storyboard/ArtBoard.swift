import AppKit
import CoreGraphics
import Foundation
import GiddyupKit

/// Renders a character sheet reassembled from its extracted parts, once per alternate
/// part (face, eye shape), on a light and a dark backdrop. This is the quickest way to
/// review artwork: it exercises the same extraction the app uses.
enum ArtBoard {
    struct Spec {
        let sheet: String
        /// One column is drawn per entry: the alternate parts to show in it. Every part
        /// named in any column is an alternate, hidden wherever it is not listed.
        let columns: [[String]]
        let zoom: CGFloat

        var alternates: Set<String> { Set(columns.joined()) }
    }

    private static let eyeColumns = [["eyesOpen"], ["eyesBlink"], ["eyesHurt"], ["eyesWide"]]

    static let specs = [
        Spec(sheet: "clawd", columns: eyeColumns, zoom: 24),
        Spec(sheet: "grok", columns: eyeColumns, zoom: 5),
        Spec(sheet: "openai", columns: [
            ["blueEyesOpen", "greenEyesOpen", "yellowEyesOpen"],
            ["blueEyesBlink", "greenEyesBlink", "yellowEyesOpen"],
            ["blueEyesHurt", "greenEyesHurt", "yellowEyesHurt"],
            ["blueEyesWide", "greenEyesWide", "yellowEyesWide"],
        ], zoom: 3),
        Spec(sheet: "gemini", columns: eyeColumns, zoom: 4),
        Spec(sheet: "cowboy", columns: [["faceNeutral"], ["faceYell"], ["faceDizzy"]], zoom: 3),
    ]

    static func render(to directory: URL) throws {
        try renderMenuBarIcon(to: directory)
        for spec in specs {
            let sheet = try ArtSheet.load(named: spec.sheet, pixelsPerUnit: spec.zoom)
            let cellWidth = Int(sheet.viewBox.width * spec.zoom)
            let cellHeight = Int(sheet.viewBox.height * spec.zoom)
            let columns = spec.columns.count
            let context = Canvas.context(width: cellWidth * columns, height: cellHeight * 2)

            let backdrops = [
                CGColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1),
                CGColor(red: 0.13, green: 0.14, blue: 0.17, alpha: 1),
            ]
            for (row, backdrop) in backdrops.enumerated() {
                Canvas.fill(
                    CGRect(x: 0, y: row * cellHeight, width: cellWidth * columns, height: cellHeight),
                    color: backdrop, in: context
                )
                for (column, shown) in spec.columns.enumerated() {
                    let hidden = spec.alternates.subtracting(shown)
                    let cellOrigin = CGPoint(x: column * cellWidth, y: row * cellHeight)
                    for name in sheet.partOrder where !hidden.contains(name) {
                        let part = sheet.part(name)
                        let origin = CGPoint(
                            x: cellOrigin.x + (part.frame.minX - sheet.viewBox.minX) * spec.zoom,
                            y: cellOrigin.y + (part.frame.minY - sheet.viewBox.minY) * spec.zoom
                        )
                        let size = CGSize(width: part.frame.width * spec.zoom, height: part.frame.height * spec.zoom)
                        Canvas.draw(part.image, in: context, origin: origin, size: size)
                    }
                    Canvas.label(
                        shown[0], at: CGPoint(x: cellOrigin.x + 8, y: cellOrigin.y + 6),
                        color: row == 0 ? .black : .white, in: context
                    )
                }
            }

            let url = directory.appendingPathComponent("art-\(spec.sheet).png")
            try Canvas.writePNG(context.makeImage()!, to: url)
            print("wrote \(url.path)")
        }
    }

    /// The menu bar glyph, enlarged and at actual size, as it tints on light and dark bars.
    private static func renderMenuBarIcon(to directory: URL) throws {
        let zoom: CGFloat = 12
        let cell = Int(MenuBarIcon.size.width * zoom)
        let context = Canvas.context(width: cell * 2, height: cell)
        let schemes: [(bar: CGColor, glyph: CGColor)] = [
            (CGColor(gray: 0.92, alpha: 1), CGColor(gray: 0.1, alpha: 1)),
            (CGColor(gray: 0.14, alpha: 1), CGColor(gray: 0.96, alpha: 1)),
        ]
        for (index, scheme) in schemes.enumerated() {
            let originX = CGFloat(index * cell)
            context.setFillColor(scheme.bar)
            context.fill(CGRect(x: originX, y: 0, width: CGFloat(cell), height: CGFloat(cell)))
            context.setFillColor(scheme.glyph)

            // Enlarged.
            context.saveGState()
            context.translateBy(x: originX, y: 0)
            context.scaleBy(x: zoom, y: zoom)
            context.addPath(MenuBarIcon.path())
            context.fillPath()
            context.restoreGState()

            // Actual size at 2x, tucked in the corner.
            context.saveGState()
            context.translateBy(x: originX + 6, y: 6)
            context.scaleBy(x: 2, y: 2)
            context.addPath(MenuBarIcon.path())
            context.fillPath()
            context.restoreGState()
        }
        let url = directory.appendingPathComponent("art-menubar-icon.png")
        try Canvas.writePNG(context.makeImage()!, to: url)
        print("wrote \(url.path)")
    }
}
