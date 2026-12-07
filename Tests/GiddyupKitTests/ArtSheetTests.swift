import CoreGraphics
import Foundation
import Testing
@testable import GiddyupKit

@Suite struct ArtSheetTests {
    @Test func clawdSheetHasEveryPartAndJoint() throws {
        let sheet = try ArtSheet.load(named: "clawd", pixelsPerUnit: 8)
        let expected = [
            "leg1", "leg2", "leg3", "leg4", "armL", "armR", "body",
            "eyesOpen", "eyesBlink", "eyesHurt", "eyesWide",
        ]
        for name in expected {
            #expect(sheet.parts[name] != nil, "missing part \(name)")
        }
        for joint in ["ground", "center", "top"] {
            #expect(sheet.joints[joint] != nil, "missing joint \(joint)")
        }
    }

    @Test func partsAreTrimmedToTheirPixels() throws {
        let sheet = try ArtSheet.load(named: "clawd", pixelsPerUnit: 8)
        // The body is a 12x8 block at (3,1); trimming adds at most one pixel of padding.
        let body = sheet.part("body").frame
        let slack = 1.0 / 8.0 + 0.001
        #expect(abs(body.minX - 3) <= slack)
        #expect(abs(body.minY - 1) <= slack)
        #expect(abs(body.width - 12) <= 2 * slack)
        #expect(abs(body.height - 8) <= 2 * slack)
    }

    @Test func hiddenAlternatesStillRender() throws {
        // Alternate parts are authored with display="none"; extraction must lift that.
        let sheet = try ArtSheet.load(named: "clawd", pixelsPerUnit: 8)
        #expect(sheet.part("eyesHurt").frame.width > 1)
    }

    @Test func malformedSheetsAreRejected() {
        #expect(throws: ArtError.self) {
            _ = try ArtSheet.load(svg: Data("<svg/>".utf8), name: "bad", pixelsPerUnit: 1)
        }
        #expect(throws: ArtError.self) {
            _ = try ArtSheet.load(svg: Data("not xml".utf8), name: "bad", pixelsPerUnit: 1)
        }
    }
}
