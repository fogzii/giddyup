import SpriteKit

/// The whole show: the agents, the cowboy, his whip and the effects, on a transparent
/// stage the size of the screen whose floor is the bottom of the desktop.
///
/// The scene knows nothing about windows, menus or audio. Whoever hosts it forwards
/// pointer input, asks for cracks, chooses which agents are on stage, and listens to
/// `onEvent` (which is where sound hooks in).
@MainActor
public final class StageScene: SKScene {
    /// Things that happen on stage that a host may want to react to, for example with sound.
    public enum Event: Sendable {
        /// The cowboy has started winding up.
        case windup
        /// The whip has landed.
        case crack(at: CGPoint)
        /// An agent has been hit and yelps.
        case yelp(AgentKind)
        /// The cowboy hit the floor. `strength` runs from 0 to 1.
        case thud(strength: CGFloat)
    }

    public var onEvent: ((Event) -> Void)?
    /// Called once per rendered frame, after the stage has been stepped.
    public var onFrame: (() -> Void)?

    private let pixelsPerPoint: CGFloat
    private let cowboy: CowboyNode
    private let effects: EffectsLayer
    /// Every agent on stage, including any on their way out.
    private var agents: [AgentNode] = []
    /// Who the cowboy has his eye on: the last agent he whipped, or the next.
    private var victim: AgentNode?
    /// Who is still owed a whipping this round.
    private var round: [AgentKind] = []
    private var taunts: Taunts
    private var random: SeededRandom
    private var floorY: CGFloat
    private var lastUpdate: TimeInterval?
    private var lastThud: CGFloat = -1
    private var clock: CGFloat = 0

    /// A press on the cowboy that has not yet become either a click or a drag.
    private struct Press {
        let start: CGPoint
        var dragging: Bool
    }

    private var press: Press?
    /// How far the pointer may wander during a press and still count as a click.
    private static let clickSlop: CGFloat = 5
    /// A gap between frames longer than this, in seconds, means the stage was not being shown.
    private static let stallThreshold: TimeInterval = 0.5
    /// Where along the floor the opening cast stands, as fractions of the stage width.
    /// The cowboy takes 0.42.
    private static let openingMarks: [CGFloat] = [0.62, 0.22, 0.82, 0.08]

    /// - Parameters:
    ///   - size: Size of the stage in points (the screen).
    ///   - floorY: Height of the floor above the bottom of the stage.
    ///   - pixelsPerPoint: Backing scale to render textures at.
    ///   - seed: Seed for everything random, so runs can be reproduced.
    ///   - agents: Who starts on stage.
    public init(
        size: CGSize, floorY: CGFloat, pixelsPerPoint: CGFloat, seed: UInt64, agents kinds: [AgentKind] = [.claude]
    ) throws {
        self.floorY = floorY
        self.pixelsPerPoint = pixelsPerPoint
        let bounds = CGRect(origin: .zero, size: size)
        cowboy = try CowboyNode(pixelsPerPoint: pixelsPerPoint, x: size.width * 0.42, floorY: floorY, bounds: bounds)
        effects = EffectsLayer(pixelsPerPoint: pixelsPerPoint)
        taunts = Taunts(seed: seed &+ 1)
        random = SeededRandom(seed: seed)
        super.init(size: size)

        backgroundColor = .clear
        scaleMode = .resizeFill
        anchorPoint = .zero

        cowboy.zPosition = 100
        effects.zPosition = 1000
        addChild(cowboy)
        addChild(effects)
        wireCowboy()

        for (index, kind) in Self.unique(kinds).enumerated() {
            let mark = Self.openingMarks[index % Self.openingMarks.count]
            try addAgent(kind, x: size.width * mark)
        }
        victim = agents.first
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var stageBounds: CGRect { CGRect(origin: .zero, size: size) }
    private var cowboyX: CGFloat { cowboy.points[CowboyPoint.pelvis.rawValue].x }

    private static func unique(_ kinds: [AgentKind]) -> [AgentKind] {
        var seen = Set<AgentKind>()
        return kinds.filter { seen.insert($0).inserted }
    }

    // MARK: - The cast

    /// Agents currently on stage (not counting any that are on their way out), in the
    /// order they joined.
    public var agentKinds: [AgentKind] {
        agents.filter { !$0.isLeaving }.map(\.kind)
    }

    /// Changes who is on stage. Newcomers pop in somewhere along the floor; anyone no
    /// longer wanted shrinks away.
    public func setAgents(_ kinds: [AgentKind]) throws {
        let wanted = Self.unique(kinds)
        for agent in agents where !agent.isLeaving && !wanted.contains(agent.kind) {
            agent.dismiss()
        }
        let present = Set(agentKinds)
        for kind in wanted where !present.contains(kind) {
            let margin = min(120, size.width / 2)
            try addAgent(kind, x: CGFloat.random(in: margin...(size.width - margin), using: &random))
        }
        if victim == nil || victim?.isLeaving == true {
            victim = agents.first { !$0.isLeaving }
        }
    }

    private func addAgent(_ kind: AgentKind, x: CGFloat) throws {
        let agent = try AgentNode(
            kind: kind, pixelsPerPoint: pixelsPerPoint, x: x, floorY: floorY, bounds: stageBounds,
            seed: random.next()
        )
        agent.zPosition = 10 + CGFloat(agents.count)
        agent.onLanding = { [weak self] point in
            self?.effects.dust(at: point, strength: 0.15)
        }
        agent.onSweat = { [weak self] point, direction in
            self?.effects.sweat(at: point, direction: direction)
        }
        addChild(agent)
        agents.append(agent)
    }

    /// Picks who gets it next. Victims are dealt like a shuffled deck: everyone on stage
    /// gets a turn, in a random order, before anyone gets a second one, and nobody is
    /// picked twice running when there is a choice.
    private func chooseVictim() {
        let candidates = agents.filter { !$0.isLeaving }
        guard !candidates.isEmpty else {
            victim = nil
            return
        }
        round.removeAll { kind in !candidates.contains { $0.kind == kind } }
        if round.isEmpty {
            round = candidates.map(\.kind).shuffled(using: &random)
            if round.count > 1, round.last == victim?.kind { round.swapAt(0, round.count - 1) }
        }
        let kind = round.removeLast()
        victim = candidates.first { $0.kind == kind }
    }

    /// What the whip is aimed at right now. With nobody on stage, the cowboy cracks it
    /// at thin air in front of him.
    private var aim: CGPoint {
        victim?.whipTarget ?? CGPoint(x: cowboyX + cowboy.facing.sign * 190, y: floorY + 70)
    }

    private func wireCowboy() {
        cowboy.onWindup = { [weak self] in
            guard let self else { return }
            chooseVictim()
            onEvent?(.windup)
        }
        cowboy.onStrike = { [weak self] point in
            guard let self else { return }
            effects.crack(at: point, from: cowboyX, bounds: stageBounds)
            onEvent?(.crack(at: point))
            guard let victim, !victim.isLeaving else { return }

            victim.whip(from: cowboyX)
            onEvent?(.yelp(victim.kind))
            // In a flurry he cracks faster than he can talk, so not every crack gets a line.
            guard effects.canSay else { return }
            // The taunt lands a beat after the crack, once the sign has had its moment.
            effects.say(
                taunts.next(for: victim.kind),
                anchor: { [weak self] in
                    guard let self else { return .zero }
                    return cowboy.headTop + CGPoint(x: cowboy.facing.sign * 8, y: 4)
                },
                facing: cowboy.facing, bounds: stageBounds, delay: 0.3
            )
        }
        cowboy.onLanding = { [weak self] point, speed in
            guard let self else { return }
            // One thud per landing, not one per bounce of every limb.
            guard clock - lastThud > 0.25 else { return }
            lastThud = clock
            let strength = clamp((speed - 500) / 1500, 0, 1)
            effects.dust(at: point, strength: strength)
            onEvent?(.thud(strength: strength))
        }
    }

    // MARK: - Layout

    /// Call when the screen changes size or the floor (the top of the Dock) moves.
    public func layout(size newSize: CGSize, floorY newFloor: CGFloat) {
        size = newSize
        floorY = newFloor
        for agent in agents {
            agent.layout(bounds: stageBounds, floorY: newFloor)
        }
        cowboy.layout(bounds: stageBounds, floorY: newFloor)
    }

    // MARK: - Commands and queries

    /// Cracks the whip at one of the agents. Calls stack up: ask three times and he
    /// cracks it three times, back to back, choosing a victim for each. Any asked for
    /// while he is being thrown around wait until he is back on his feet.
    public func crackWhip() {
        cowboy.crack()
    }

    /// Height of the floor above the bottom of the stage.
    public var floorHeight: CGFloat { floorY }

    /// Centre of the cowboy's head, the natural place to grab him.
    public var cowboyHeadPosition: CGPoint { cowboy.points[CowboyPoint.head.rawValue] }

    /// Where an agent is standing on the floor, or nil if it is not on stage.
    public func position(of kind: AgentKind) -> CGPoint? {
        agents.first { $0.kind == kind && !$0.isLeaving }.map { CGPoint(x: $0.x, y: floorY) }
    }

    /// True while the cowboy is on his feet (not being dragged, falling or getting up).
    public var isCowboyStanding: Bool { cowboy.isStanding }

    // MARK: - Pointer input

    /// Whether the pointer at `point` is over something that reacts to it. The host uses
    /// this to decide when its window should stop being click-through.
    public func wantsPointer(at point: CGPoint) -> Bool {
        press != nil || cowboy.isHit(at: point)
    }

    public func pointerDown(at point: CGPoint) {
        guard cowboy.isHit(at: point) else { return }
        press = Press(start: point, dragging: false)
    }

    public func pointerMoved(to point: CGPoint) {
        guard var current = press else { return }
        if !current.dragging, point.distance(to: current.start) > Self.clickSlop {
            current.dragging = true
            cowboy.beginDrag(at: current.start)
        }
        if current.dragging {
            cowboy.drag(to: point)
        }
        press = current
    }

    public func pointerUp(at point: CGPoint) {
        guard let current = press else { return }
        press = nil
        if current.dragging {
            cowboy.drag(to: point)
            cowboy.endDrag()
        } else {
            crackWhip()
        }
    }

    // MARK: - Time

    override public func update(_ currentTime: TimeInterval) {
        let elapsed = lastUpdate.map { currentTime - $0 } ?? 0
        lastUpdate = currentTime
        // Frames stop coming while the display is asleep or the screen is locked. Cracks
        // asked for in the dark (the microphone still hears "faster") are forgotten:
        // nobody was watching, and a pile of them going off on wake-up would come out
        // of nowhere.
        if elapsed > Self.stallThreshold {
            cowboy.forgetQueuedCracks()
        }
        // After a stall just resume rather than fast-forward.
        advance(by: CGFloat(clamp(elapsed, 0, 1.0 / 20.0)))
        onFrame?()
    }

    /// Steps the simulation by `dt` seconds.
    public func advance(by dt: CGFloat) {
        guard dt > 0 else { return }
        clock += dt

        let watchX = cowboyX
        for agent in agents {
            agent.update(dt: dt, watchX: watchX)
        }
        // Anyone who has finished leaving comes off the stage for good.
        agents.removeAll { agent in
            guard agent.isGone else { return false }
            agent.removeFromParent()
            if victim === agent { victim = nil }
            return true
        }
        if victim == nil { victim = agents.first { !$0.isLeaving } }

        cowboy.update(dt: dt, aim: { aim })
        effects.update(dt: dt)
    }
}
