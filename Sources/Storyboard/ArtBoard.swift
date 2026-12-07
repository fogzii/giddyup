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
        /// Groups of mutually exclusive parts. One column is drawn per entry of the first group.
        let alternates: [String]
        let zoom: CGFloat
    }

    static let specs = [
        Spec(sheet: "clawd", alternates: ["eyesOpen", "eyesBlink", "eyesHurt", "eyesWide"], zoom: 24),
        Spec(sheet: "cowboy", alternates: ["faceNeutral", "faceYell", "faceDizzy"], zoom: 3),
    ]

    static func render(to directory: URL) throws {
        for spec in specs {
            let sheet = try ArtSheet.load(named: spec.sheet, pixelsPerUnit: spec.zoom)
            let cellWidth = Int(sheet.viewBox.width * spec.zoom)
            let cellHeight = Int(sheet.viewBox.height * spec.zoom)
            let columns = spec.alternates.count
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
                for (column, shown) in spec.alternates.enumerated() {
                    let hidden = Set(spec.alternates).subtracting([shown])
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
                        shown, at: CGPoint(x: cellOrigin.x + 8, y: cellOrigin.y + 6),
                        color: row == 0 ? .black : .white, in: context
                    )
                }
            }

            let url = directory.appendingPathComponent("art-\(spec.sheet).png")
            try Canvas.writePNG(context.makeImage()!, to: url)
            print("wrote \(url.path)")
        }
    }
}
