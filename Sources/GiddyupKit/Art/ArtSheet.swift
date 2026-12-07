import AppKit
import CoreGraphics
import Foundation

/// One named piece of a character, cut out of its sheet and trimmed to its visible pixels.
public struct ArtPart {
    public let name: String
    public let image: CGImage
    /// Bounds of the trimmed image in sheet units (SVG space, y pointing down).
    public let frame: CGRect
}

public enum ArtError: Error, CustomStringConvertible {
    case missingResource(String)
    case malformed(sheet: String, reason: String)
    case emptyPart(sheet: String, part: String)

    public var description: String {
        switch self {
        case .missingResource(let name): "Art sheet '\(name)' is not in the resource bundle"
        case .malformed(let sheet, let reason): "Art sheet '\(sheet)' is malformed: \(reason)"
        case .emptyPart(let sheet, let part): "Part '\(part)' of sheet '\(sheet)' rendered no pixels"
        }
    }
}

/// A character sheet: one SVG that is both the artwork and the rig.
///
/// The SVG draws the whole character assembled in its rest pose. Every top-level
/// `<g id="...">` is a part (document order is the default layering), and the special
/// `<g id="rig">` holds `<circle id="...">` markers whose centres are the joints.
/// Opening the file in a browser or a vector editor therefore shows exactly the
/// character the app will rig, and moving a marker re-rigs it.
public struct ArtSheet {
    public let name: String
    public let viewBox: CGRect
    /// Raster resolution the parts were rendered at.
    public let pixelsPerUnit: CGFloat
    /// Part names in document order (back to front).
    public let partOrder: [String]
    public let parts: [String: ArtPart]
    /// Joint positions in sheet units (SVG space, y pointing down).
    public let joints: [String: CGPoint]

    public func part(_ name: String) -> ArtPart {
        guard let part = parts[name] else {
            preconditionFailure("Art sheet '\(self.name)' has no part '\(name)'")
        }
        return part
    }

    public func joint(_ name: String) -> CGPoint {
        guard let joint = joints[name] else {
            preconditionFailure("Art sheet '\(self.name)' has no joint '\(name)'")
        }
        return joint
    }

    /// Loads a bundled sheet (`Resources/Art/<name>.svg`).
    public static func load(named name: String, pixelsPerUnit: CGFloat) throws -> ArtSheet {
        guard let url = Resources.url("Art/\(name).svg") else {
            throw ArtError.missingResource(name)
        }
        return try load(svg: Data(contentsOf: url), name: name, pixelsPerUnit: pixelsPerUnit)
    }

    public static func load(svg: Data, name: String, pixelsPerUnit: CGFloat) throws -> ArtSheet {
        let document: XMLDocument
        do {
            document = try XMLDocument(data: svg)
        } catch {
            throw ArtError.malformed(sheet: name, reason: "not valid XML (\(error.localizedDescription))")
        }
        guard let root = document.rootElement(), root.name == "svg" else {
            throw ArtError.malformed(sheet: name, reason: "root element is not <svg>")
        }
        let viewBox = try parseViewBox(root, sheet: name)

        var defs = ""
        var joints: [String: CGPoint] = [:]
        var order: [String] = []
        var parts: [String: ArtPart] = [:]

        for case let element as XMLElement in root.children ?? [] {
            switch element.name {
            case "defs":
                defs += element.xmlString
            case "g":
                guard let id = element.attribute(forName: "id")?.stringValue else { continue }
                if id == "rig" {
                    joints = parseJoints(element)
                } else {
                    // Alternate parts (spare faces, eye shapes) are authored hidden so the raw
                    // SVG still reads as one character. Each is rendered on its own here.
                    element.removeAttribute(forName: "display")
                    parts[id] = try rasterize(
                        group: element.xmlString, defs: defs, viewBox: viewBox,
                        pixelsPerUnit: pixelsPerUnit, part: id, sheet: name
                    )
                    order.append(id)
                }
            default:
                continue
            }
        }

        return ArtSheet(
            name: name, viewBox: viewBox, pixelsPerUnit: pixelsPerUnit,
            partOrder: order, parts: parts, joints: joints
        )
    }

    // MARK: - Parsing

    private static func parseViewBox(_ root: XMLElement, sheet: String) throws -> CGRect {
        let numbers = (root.attribute(forName: "viewBox")?.stringValue ?? "")
            .split(whereSeparator: { $0 == " " || $0 == "," })
            .compactMap { Double($0) }
        guard numbers.count == 4, numbers[2] > 0, numbers[3] > 0 else {
            throw ArtError.malformed(sheet: sheet, reason: "missing or invalid viewBox")
        }
        return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    private static func parseJoints(_ rig: XMLElement) -> [String: CGPoint] {
        var joints: [String: CGPoint] = [:]
        for case let marker as XMLElement in rig.children ?? [] where marker.name == "circle" {
            guard let id = marker.attribute(forName: "id")?.stringValue,
                  let x = Double(marker.attribute(forName: "cx")?.stringValue ?? ""),
                  let y = Double(marker.attribute(forName: "cy")?.stringValue ?? "")
            else { continue }
            joints[id] = CGPoint(x: x, y: y)
        }
        return joints
    }

    // MARK: - Rasterising

    private static func rasterize(
        group: String, defs: String, viewBox: CGRect,
        pixelsPerUnit: CGFloat, part: String, sheet: String
    ) throws -> ArtPart {
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" \
        viewBox="\(viewBox.minX) \(viewBox.minY) \(viewBox.width) \(viewBox.height)" \
        width="\(viewBox.width)" height="\(viewBox.height)">\(defs)\(group)</svg>
        """
        guard let image = NSImage(data: Data(svg.utf8)) else {
            throw ArtError.malformed(sheet: sheet, reason: "part '\(part)' could not be decoded as SVG")
        }

        let width = Int((viewBox.width * pixelsPerUnit).rounded(.up))
        let height = Int((viewBox.height * pixelsPerUnit).rounded(.up))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ArtError.malformed(sheet: sheet, reason: "could not allocate a \(width)x\(height) canvas")
        }

        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()

        guard let bounds = opaqueBounds(of: context, width: width, height: height),
              let full = context.makeImage(),
              let cropped = full.cropping(to: bounds)
        else {
            throw ArtError.emptyPart(sheet: sheet, part: part)
        }

        let frame = CGRect(
            x: viewBox.minX + bounds.minX / pixelsPerUnit,
            y: viewBox.minY + bounds.minY / pixelsPerUnit,
            width: bounds.width / pixelsPerUnit,
            height: bounds.height / pixelsPerUnit
        )
        return ArtPart(name: part, image: cropped, frame: frame)
    }

    /// Pixel bounds (top-left origin) of everything that is not fully transparent,
    /// padded by one pixel so linear filtering never samples a hard texture edge.
    private static func opaqueBounds(of context: CGContext, width: Int, height: Int) -> CGRect? {
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            let row = y * width * 4
            for x in 0..<width where pixels[row + x * 4 + 3] != 0 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        minX = max(minX - 1, 0)
        minY = max(minY - 1, 0)
        maxX = min(maxX + 1, width - 1)
        maxY = min(maxY + 1, height - 1)
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
}
