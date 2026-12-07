import AppKit
import CoreGraphics
import Foundation
import GiddyupKit

/// A scripted run of the stage: what happens when, and which stretch of it to capture.
@MainActor
struct Scenario {
    let name: String
    let size: CGSize
    let floorY: CGFloat
    let duration: Double
    /// Frames before this time are simulated but not captured.
    let captureFrom: Double
    /// Every Nth captured frame goes on the contact sheet.
    let sheetStride: Int
    let sheetColumns: Int
    /// Every Nth captured frame goes in the GIF: 2 plays at 30 frames a second. Long
    /// scenarios use 3 to keep the file a sensible size.
    var gifStride = 2
    /// Who is on stage.
    var agents: [AgentKind] = [.claude]
    /// Called before each frame with the stage and the time that frame starts at.
    let script: (StageScene, Double) -> Void

    /// True when `time` falls inside the frame that starts at `now`.
    static func at(_ time: Double, _ now: Double) -> Bool {
        now <= time && time < now + 1 / OffscreenStage.frameRate
    }

    static let all: [Scenario] = [crack, longCrack, drag, walk, posse, flurry, pileUp]

    /// A click on the cowboy with Clawd a short way off.
    static let crack = Scenario(
        name: "crack", size: CGSize(width: 760, height: 380), floorY: 36,
        duration: 2.6, captureFrom: 0.42, sheetStride: 3, sheetColumns: 8
    ) { scene, now in
        if at(0.5, now) { scene.crackWhip() }
    }

    /// A crack right across a wide screen.
    static let longCrack = Scenario(
        name: "long-crack", size: CGSize(width: 1500, height: 380), floorY: 36,
        duration: 4.6, captureFrom: 3.2, sheetStride: 3, sheetColumns: 4
    ) { scene, now in
        // Carry the cowboy off to the far left first, then crack from over there.
        let grabAt = 0.05, releaseAt = 0.6
        let drop = CGPoint(x: 130, y: 170)
        if at(grabAt, now) { scene.pointerDown(at: scene.cowboyHeadPosition) }
        if now > grabAt, now < releaseAt {
            let progress = CGFloat((now - grabAt) / (releaseAt - grabAt))
            scene.pointerMoved(to: lerp(CGPoint(x: 630, y: 190), drop, Ease.smooth(progress)))
        }
        if at(releaseAt, now) { scene.pointerUp(at: drop) }
        if at(3.3, now) { scene.crackWhip() }
    }

    /// Picked up by the head, swung about, held still, and dropped from the middle of the screen.
    static let drag = Scenario(
        name: "drag", size: CGSize(width: 760, height: 520), floorY: 36,
        duration: 4.5, captureFrom: 0.2, sheetStride: 8, sheetColumns: 8
    ) { scene, now in
        let grabAt = 0.3, arriveAt = 1.15, releaseAt = 1.6
        let hold = CGPoint(x: 400, y: 440)
        if at(grabAt, now) { scene.pointerDown(at: scene.cowboyHeadPosition) }
        if now > grabAt, now < releaseAt {
            let progress = CGFloat(min((now - grabAt) / (arriveAt - grabAt), 1))
            // Up to the middle, with a sideways swing that dies away on the way.
            let swing = sin(progress * .pi * 3) * 120 * (1 - progress)
            let start = CGPoint(x: 320, y: 190)
            scene.pointerMoved(to: lerp(start, hold, Ease.smooth(progress)) + CGPoint(x: swing, y: 0))
        }
        if at(releaseAt, now) { scene.pointerUp(at: hold) }
    }

    /// The full cast, with the cowboy working his way round them.
    static let posse = Scenario(
        name: "posse", size: CGSize(width: 1100, height: 400), floorY: 36,
        duration: 8.4, captureFrom: 0.3, sheetStride: 12, sheetColumns: 6,
        gifStride: 3, agents: AgentKind.allCases
    ) { scene, now in
        for time in [0.7, 2.6, 4.5, 6.4] where at(time, now) {
            scene.crackWhip()
        }
    }

    /// Nine "faster"s in a row: three cracks asked for faster than he can finish one,
    /// with the whole cast to go round.
    static let flurry = Scenario(
        name: "flurry", size: CGSize(width: 1100, height: 400), floorY: 36,
        duration: 4.2, captureFrom: 0.3, sheetStride: 6, sheetColumns: 6,
        agents: AgentKind.allCases
    ) { scene, now in
        for time in [0.5, 1.2, 1.9] where at(time, now) {
            scene.crackWhip()
        }
    }

    /// Six cracks owed all at once, and only Clawd on stage to take them.
    static let pileUp = Scenario(
        name: "pile-up", size: CGSize(width: 900, height: 420), floorY: 36,
        duration: 5.6, captureFrom: 0.3, sheetStride: 6, sheetColumns: 6
    ) { scene, now in
        if at(0.5, now) {
            for _ in 0..<6 { scene.crackWhip() }
        }
    }

    /// Clawd going about its day.
    static let walk = Scenario(
        name: "walk", size: CGSize(width: 760, height: 300), floorY: 36,
        duration: 3.2, captureFrom: 1.0, sheetStride: 5, sheetColumns: 8
    ) { _, _ in }
}

@MainActor
enum ScenarioRunner {
    /// - Parameters:
    ///   - captureFrom: Overrides when capturing starts, to look at a different stretch.
    ///   - sheetStride: Overrides how many frames apart the contact sheet's cells are.
    static func run(
        _ scenario: Scenario, to directory: URL, scale: CGFloat = 2, seed: UInt64 = 7,
        captureFrom: Double? = nil, sheetStride: Int? = nil
    ) throws {
        let stage = try OffscreenStage(
            size: scenario.size, floorY: scenario.floorY, scale: scale, seed: seed, agents: scenario.agents
        )
        let backdrop = CGColor(red: 0.36, green: 0.47, blue: 0.62, alpha: 1)

        var frames: [(time: Double, image: CGImage)] = []
        let frameCount = Int(scenario.duration * OffscreenStage.frameRate)
        for _ in 0..<frameCount {
            scenario.script(stage.scene, stage.time)
            stage.step()
            if stage.time >= captureFrom ?? scenario.captureFrom {
                frames.append((stage.time, stage.snapshot(backdrop: backdrop, floorY: scenario.floorY)))
            }
        }

        // Full-resolution stills of every captured frame, for close inspection.
        let stills = directory.appendingPathComponent("\(scenario.name)-frames", isDirectory: true)
        try? FileManager.default.removeItem(at: stills)
        for frame in frames {
            let name = String(format: "%04d.png", Int((frame.time * 1000).rounded()))
            try Canvas.writePNG(frame.image, to: stills.appendingPathComponent(name))
        }

        let sheetFrames = stride(from: 0, to: frames.count, by: sheetStride ?? scenario.sheetStride).map { frames[$0] }
        let sheet = contactSheet(sheetFrames, columns: scenario.sheetColumns, cellScale: 0.25)
        let sheetURL = directory.appendingPathComponent("\(scenario.name)-sheet.png")
        try Canvas.writePNG(sheet, to: sheetURL)
        print("wrote \(sheetURL.path)")

        let gifFrames = stride(from: 0, to: frames.count, by: scenario.gifStride).map { Canvas.scaled(frames[$0].image, by: 0.5) }
        let gifURL = directory.appendingPathComponent("\(scenario.name).gif")
        try Canvas.writeGIF(gifFrames, frameDuration: Double(scenario.gifStride) / OffscreenStage.frameRate, to: gifURL)
        print("wrote \(gifURL.path)")
    }

    /// Tiles frames left to right, top to bottom, each stamped with its time.
    static func contactSheet(_ frames: [(time: Double, image: CGImage)], columns: Int, cellScale: CGFloat) -> CGImage {
        guard let first = frames.first else { return Canvas.context(width: 1, height: 1).makeImage()! }
        let cellWidth = Int(CGFloat(first.image.width) * cellScale)
        let cellHeight = Int(CGFloat(first.image.height) * cellScale)
        let rows = Int((Double(frames.count) / Double(columns)).rounded(.up))
        let gap = 4
        let context = Canvas.context(
            width: columns * cellWidth + (columns - 1) * gap, height: rows * cellHeight + (rows - 1) * gap
        )
        context.interpolationQuality = .high
        context.setFillColor(CGColor(gray: 0.08, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))

        for (index, frame) in frames.enumerated() {
            let origin = CGPoint(
                x: (index % columns) * (cellWidth + gap),
                y: (index / columns) * (cellHeight + gap)
            )
            Canvas.draw(frame.image, in: context, origin: origin, size: CGSize(width: cellWidth, height: cellHeight))
            Canvas.label(
                String(format: "%.2fs", frame.time), at: CGPoint(x: origin.x + 6, y: origin.y + 4),
                size: 12, color: .white, in: context
            )
        }
        return context.makeImage()!
    }
}
