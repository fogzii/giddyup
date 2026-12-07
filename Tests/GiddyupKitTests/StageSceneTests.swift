import CoreGraphics
import Foundation
import Testing
@testable import GiddyupKit

/// End-to-end checks of the stage, driven the way the app drives it: pointer input in,
/// frames stepped at 60 Hz, events and positions out.
@MainActor
@Suite struct StageSceneTests {
    static let size = CGSize(width: 760, height: 520)
    static let floorY: CGFloat = 36
    static let frame: CGFloat = 1.0 / 60.0

    private func makeScene(seed: UInt64 = 7) throws -> StageScene {
        try StageScene(size: Self.size, floorY: Self.floorY, pixelsPerPoint: 1, seed: seed)
    }

    /// Steps the scene for `seconds`, calling `each` before every frame with the time so far.
    private func run(_ scene: StageScene, for seconds: CGFloat, from start: CGFloat = 0, each: (CGFloat) -> Void = { _ in }) {
        var time = start
        while time < start + seconds {
            each(time)
            scene.advance(by: Self.frame)
            time += Self.frame
        }
    }

    /// Picks the cowboy up by the head, carries him to `hold`, and lets go.
    private func carry(_ scene: StageScene, to hold: CGPoint, over seconds: CGFloat = 0.8) {
        let start = scene.cowboyHeadPosition
        scene.pointerDown(at: start)
        run(scene, for: seconds) { time in
            scene.pointerMoved(to: lerp(start, hold, Ease.smooth(time / seconds)))
        }
        // Hold still for a moment so he is released at rest rather than thrown.
        run(scene, for: 0.4) { _ in scene.pointerMoved(to: hold) }
        scene.pointerUp(at: hold)
    }

    @Test func clickCracksTheWhipOnce() throws {
        let scene = try makeScene()
        var cracks = 0
        var yelps = 0
        scene.onEvent = { event in
            switch event {
            case .crack: cracks += 1
            case .yelp: yelps += 1
            default: break
            }
        }
        run(scene, for: 0.3)
        let head = scene.cowboyHeadPosition
        scene.pointerDown(at: head)
        scene.pointerUp(at: head)
        run(scene, for: 2)
        #expect(cracks == 1)
        #expect(yelps == 1)
    }

    @Test func crackLandsOnClawdWhereverItIs() throws {
        // A wide stage puts Clawd far outside the lash's natural reach.
        let scene = try StageScene(size: CGSize(width: 1600, height: 400), floorY: 36, pixelsPerPoint: 1, seed: 3)
        var hit: CGPoint?
        scene.onEvent = { event in
            if case .crack(let point) = event { hit = point }
        }
        run(scene, for: 0.2)
        let clawdBefore = try #require(scene.position(of: .claude))
        scene.crackWhip()
        run(scene, for: 1)
        let point = try #require(hit)
        // Clawd only walks a few points in the time a crack takes.
        #expect(abs(point.x - clawdBefore.x) < 40)
        #expect(point.y > Self.floorY)
    }

    @Test func clickingEmptySpaceDoesNothing() throws {
        let scene = try makeScene()
        var events = 0
        scene.onEvent = { _ in events += 1 }
        let nowhere = CGPoint(x: 20, y: 480)
        #expect(!scene.wantsPointer(at: nowhere))
        scene.pointerDown(at: nowhere)
        scene.pointerUp(at: nowhere)
        run(scene, for: 1)
        #expect(events == 0)
    }

    @Test func droppedCowboyFallsLandsAndGetsBackUp() throws {
        let scene = try makeScene()
        var thuds = 0
        scene.onEvent = { event in
            if case .thud = event { thuds += 1 }
        }
        let standingHeight = scene.cowboyHeadPosition.y
        carry(scene, to: CGPoint(x: 400, y: 440))
        #expect(!scene.isCowboyStanding)

        // Once he has hit the floor he must stay down: nothing may fling him back up.
        run(scene, for: 0.8)
        var highestAfterLanding: CGFloat = 0
        run(scene, for: 4) { _ in
            highestAfterLanding = max(highestAfterLanding, scene.cowboyHeadPosition.y)
        }
        #expect(highestAfterLanding < standingHeight + 60)
        #expect(thuds >= 1)
        #expect(scene.isCowboyStanding)
        #expect(abs(scene.cowboyHeadPosition.y - standingHeight) < 6)
    }

    @Test func thrownAgainstAWallHeStaysDown() throws {
        // Hurled into the bottom-left corner, the hardest case for the physics: limbs
        // are jammed against both the wall and the floor at once.
        let scene = try StageScene(size: CGSize(width: 1500, height: 380), floorY: 36, pixelsPerPoint: 1, seed: 7)
        let start = scene.cowboyHeadPosition
        let corner = CGPoint(x: 130, y: 170)
        scene.pointerDown(at: start)
        run(scene, for: 0.55) { time in
            scene.pointerMoved(to: lerp(start, corner, Ease.smooth(time / 0.55)))
        }
        scene.pointerUp(at: corner)

        // Give him a second to crash, then he may never be airborne again.
        run(scene, for: 1.0)
        var highest: CGFloat = 0
        run(scene, for: 3.5) { _ in
            highest = max(highest, scene.cowboyHeadPosition.y)
        }
        #expect(highest < 36 + 190, "relaunched to \(highest)")
        #expect(scene.isCowboyStanding)
    }

    @Test func ragdollAlwaysSettles() throws {
        // Throw him around in several different ways; he must end up on his feet each time.
        for seed in UInt64(1)...6 {
            let scene = try makeScene(seed: seed)
            var random = SeededRandom(seed: seed)
            let start = scene.cowboyHeadPosition
            scene.pointerDown(at: start)
            run(scene, for: 0.6) { _ in
                scene.pointerMoved(to: CGPoint(
                    x: CGFloat.random(in: 60...700, using: &random),
                    y: CGFloat.random(in: 120...500, using: &random)
                ))
            }
            scene.pointerUp(at: CGPoint(x: 380, y: 300))
            run(scene, for: 9)
            #expect(scene.isCowboyStanding, "seed \(seed) never got back up")
            #expect(scene.cowboyHeadPosition.y < Self.floorY + 220, "seed \(seed) ended up in the air")
        }
    }

    @Test func crackRequestedMidAirHappensAfterHeGetsUp() throws {
        let scene = try makeScene()
        var cracks = 0
        scene.onEvent = { event in
            if case .crack = event { cracks += 1 }
        }
        carry(scene, to: CGPoint(x: 400, y: 440))
        scene.crackWhip()
        run(scene, for: 0.5)
        #expect(cracks == 0)
        run(scene, for: 6)
        #expect(cracks == 1)
    }

    // MARK: - Cracks that stack up

    /// Runs the scene and reports when, in seconds from now, each crack landed and how
    /// high off the floor it landed.
    private func cracks(in scene: StageScene, over seconds: CGFloat, each: (CGFloat) -> Void = { _ in }) -> [(time: CGFloat, height: CGFloat)] {
        var landed: [(time: CGFloat, height: CGFloat)] = []
        var now: CGFloat = 0
        scene.onEvent = { event in
            if case .crack(let point) = event { landed.append((now, point.y - Self.floorY)) }
        }
        run(scene, for: seconds) { time in
            now = time
            each(time)
        }
        return landed
    }

    @Test func cracksAskedForTogetherAllHappenBackToBack() throws {
        let scene = try makeScene()
        run(scene, for: 0.3)
        for _ in 0..<3 { scene.crackWhip() }
        let landed = cracks(in: scene, over: 3)
        #expect(landed.count == 3)
        // He does not stop to recover in between: each lands as soon as the whip can
        // be brought round again, which is well inside the time one crack takes alone.
        for index in landed.indices.dropFirst() {
            let gap = landed[index].time - landed[index - 1].time
            #expect(gap < CrackTiming.total * 0.6, "crack \(index + 1) came \(gap)s after the one before")
            #expect(gap > CrackTiming.impact * 0.9)
        }
    }

    @Test func aCrackAskedForMidCrackCutsTheRecoveryShort() throws {
        let scene = try makeScene()
        run(scene, for: 0.3)
        scene.crackWhip()
        // The second is asked for while the first is still on its way down.
        let landed = cracks(in: scene, over: 3) { time in
            if abs(time - 0.2) < Self.frame / 2 { scene.crackWhip() }
        }
        #expect(landed.count == 2)
        #expect(landed[1].time - landed[0].time < CrackTiming.total * 0.6)
    }

    @Test func cracksAskedForInAStreamKeepPaceWithIt() throws {
        // Nine "faster"s said briskly are a crack every 0.8 seconds or so. He must keep
        // up rather than fall behind and bunch them at the end.
        let scene = try makeScene()
        run(scene, for: 0.3)
        let asked: [CGFloat] = [0, 0.8, 1.6, 2.4, 3.2]
        let landed = cracks(in: scene, over: 5) { time in
            if asked.contains(where: { abs($0 - time) < Self.frame / 2 }) { scene.crackWhip() }
        }
        #expect(landed.count == asked.count)
        for (request, crack) in zip(asked, landed) {
            #expect(crack.time - request < CrackTiming.impact + 0.25, "asked at \(request), landed at \(crack.time)")
        }
    }

    @Test func aBigPileOfCracksIsWorkedThroughInFull() throws {
        let scene = try makeScene()
        run(scene, for: 0.3)
        for _ in 0..<9 { scene.crackWhip() }
        var yelps = 0
        let landed = cracks(in: scene, over: 8)
        scene.onEvent = { event in
            if case .yelp = event { yelps += 1 }
        }
        #expect(landed.count == 9)
        // And then he is done: nothing more once the pile is cleared.
        run(scene, for: 3)
        #expect(yelps == 0)
        #expect(scene.isCowboyStanding)
    }

    @Test func thePileHasALimit() throws {
        let scene = try makeScene()
        run(scene, for: 0.3)
        for _ in 0..<40 { scene.crackWhip() }
        #expect(cracks(in: scene, over: 30).count == CowboyNode.maxQueuedCracks)
    }

    @Test func cracksAskedForWhileTheStageIsDarkAreForgotten() throws {
        // Driven by frame timestamps this time, the way the app's view drives it.
        let scene = try makeScene()
        var cracks = 0
        scene.onEvent = { event in
            if case .crack = event { cracks += 1 }
        }
        var clock: TimeInterval = 100
        func show(for seconds: TimeInterval) {
            let end = clock + seconds
            while clock < end {
                scene.update(clock)
                clock += 1.0 / 60.0
            }
        }
        show(for: 0.3)

        // The display sleeps for ten minutes. Someone keeps saying "faster".
        for _ in 0..<5 { scene.crackWhip() }
        clock += 600
        show(for: 4)
        #expect(cracks == 0)

        // Once it is back, he does as he is told again.
        for _ in 0..<2 { scene.crackWhip() }
        show(for: 3)
        #expect(cracks == 2)
    }

    @Test func aVictimWhippedInMidAirIsJuggledNotLaunched() throws {
        // The Gemini star hangs in the air the longest, so a flurry catches it before
        // it has come down. However long that goes on, it must not climb away.
        let scene = try makeWideScene(agents: [.gemini])
        run(scene, for: 0.3)
        scene.crackWhip()
        let single = try #require(cracks(in: scene, over: 3).first)

        for _ in 0..<CowboyNode.maxQueuedCracks { scene.crackWhip() }
        let landed = cracks(in: scene, over: 10)
        #expect(landed.count == CowboyNode.maxQueuedCracks)
        let highest = try #require(landed.map(\.height).max())
        // Caught in the air at least once, yet never more than a jump or so higher.
        #expect(highest > single.height + 20)
        #expect(highest < single.height + 180)
    }

    @Test func everyoneGetsATurnInAFlurryToo() throws {
        let scene = try makeWideScene(agents: AgentKind.allCases, seed: 3)
        run(scene, for: 0.3)
        var yelped: [AgentKind] = []
        scene.onEvent = { event in
            if case .yelp(let kind) = event { yelped.append(kind) }
        }
        for _ in 0..<8 { scene.crackWhip() }
        run(scene, for: 6)
        #expect(yelped.count == 8)
        #expect(Set(yelped.prefix(4)) == Set(AgentKind.allCases))
        #expect(Set(yelped.suffix(4)) == Set(AgentKind.allCases))
    }

    @Test func charactersStayOnTheStage() throws {
        let scene = try makeScene(seed: 11)
        run(scene, for: 30) { time in
            // Crack every few seconds to send Clawd sprinting at the walls.
            if Int(time * 60) % 200 == 0 { scene.crackWhip() }
            if let clawd = scene.position(of: .claude) {
                #expect(clawd.x > 0 && clawd.x < Self.size.width)
            }
        }
    }

    // MARK: - Several agents

    /// Cracks the whip `count` times, waiting for each to play out, and reports who yelped.
    private func victims(of scene: StageScene, cracks count: Int) -> [AgentKind] {
        var yelped: [AgentKind] = []
        scene.onEvent = { event in
            if case .yelp(let kind) = event { yelped.append(kind) }
        }
        for _ in 0..<count {
            scene.crackWhip()
            run(scene, for: 1.6)
        }
        return yelped
    }

    private func makeWideScene(agents: [AgentKind], seed: UInt64 = 5) throws -> StageScene {
        try StageScene(size: CGSize(width: 1400, height: 500), floorY: 36, pixelsPerPoint: 1, seed: seed, agents: agents)
    }

    @Test func everyAgentGetsATurnBeforeAnyoneGetsASecond() throws {
        for seed in UInt64(1)...5 {
            let scene = try makeWideScene(agents: AgentKind.allCases, seed: seed)
            run(scene, for: 0.3)
            let yelped = victims(of: scene, cracks: 8)
            #expect(yelped.count == 8)
            #expect(Set(yelped.prefix(4)) == Set(AgentKind.allCases), "seed \(seed): first round was \(yelped.prefix(4))")
            #expect(Set(yelped.suffix(4)) == Set(AgentKind.allCases), "seed \(seed): second round was \(yelped.suffix(4))")
            // Nobody is whipped twice running, even across the two rounds.
            for index in 1..<yelped.count {
                #expect(yelped[index] != yelped[index - 1])
            }
        }
    }

    @Test func aLoneAgentTakesEveryCrack() throws {
        let scene = try makeWideScene(agents: [.gemini])
        run(scene, for: 0.3)
        #expect(victims(of: scene, cracks: 3) == [.gemini, .gemini, .gemini])
    }

    @Test func agentsCanJoinAndLeaveMidShow() throws {
        let scene = try makeWideScene(agents: [.claude])
        run(scene, for: 0.3)
        #expect(scene.agentKinds == [.claude])

        try scene.setAgents([.claude, .grok, .openai])
        #expect(scene.agentKinds == [.claude, .grok, .openai])
        run(scene, for: 0.5)
        #expect(scene.position(of: .grok) != nil)

        // Claude is sent away: gone from the roster at once, and never whipped again.
        try scene.setAgents([.grok, .openai])
        #expect(scene.agentKinds == [.grok, .openai])
        #expect(scene.position(of: .claude) == nil)
        let yelped = victims(of: scene, cracks: 4)
        #expect(yelped.count == 4)
        #expect(!yelped.contains(.claude))
        #expect(Set(yelped) == [.grok, .openai])
    }

    @Test func settingTheSameCastTwiceChangesNothing() throws {
        let scene = try makeWideScene(agents: [.claude, .grok])
        run(scene, for: 0.5)
        let before = scene.position(of: .grok)
        try scene.setAgents([.grok, .claude, .grok])
        #expect(scene.agentKinds == [.claude, .grok])
        #expect(scene.position(of: .grok) == before)
    }

    @Test func withNobodyOnStageTheWhipCracksAtThinAir() throws {
        let scene = try makeWideScene(agents: [])
        var cracks = 0
        var yelps = 0
        scene.onEvent = { event in
            switch event {
            case .crack: cracks += 1
            case .yelp: yelps += 1
            default: break
            }
        }
        run(scene, for: 0.3)
        scene.crackWhip()
        run(scene, for: 1.6)
        #expect(cracks == 1)
        #expect(yelps == 0)
    }

    @Test func everyAgentStaysOnTheStage() throws {
        let scene = try makeWideScene(agents: AgentKind.allCases, seed: 9)
        run(scene, for: 25) { time in
            if Int(time * 60) % 150 == 0 { scene.crackWhip() }
            for kind in AgentKind.allCases {
                if let position = scene.position(of: kind) {
                    #expect(position.x > 0 && position.x < 1400)
                }
            }
        }
    }
}
