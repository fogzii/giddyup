import SpriteKit

/// Short-lived comic effects: the "CRACK!" sign, impact flash, speech bubbles, dust and
/// sweat. Each one animates itself with actions and removes itself when done.
@MainActor
final class EffectsLayer: SKNode {
    private let pixelsPerPoint: CGFloat
    private let crackSign: (texture: SKTexture, size: CGSize)
    private let flash: (texture: SKTexture, size: CGSize)
    /// A speech bubble that tracks its (moving) speaker.
    private struct Follower {
        let bubble: SKSpriteNode
        let anchor: () -> CGPoint
        let bounds: CGRect
        /// When, on the layer's clock, the bubble appears and can start being read.
        let readableFrom: CGFloat
    }

    /// How long a line gets to be read before the next may take its place.
    private static let readingTime: CGFloat = 0.9
    /// How long a CRACK! sign is up for, start to finish.
    private static let signLifetime: CGFloat = 0.95
    /// The closest a sign's centre comes to whoever swung the whip, so that it stays
    /// off him and off the speech bubble over his head.
    private static let signClearance: CGFloat = 255

    private var followers: [Follower] = []
    /// Signs that are still up, so that a new one can be stacked clear of them.
    private var liveSigns: [(position: CGPoint, until: CGFloat)] = []
    private var signTilt: CGFloat = 1
    private var clock: CGFloat = 0

    init(pixelsPerPoint: CGFloat) {
        self.pixelsPerPoint = pixelsPerPoint
        let sign = TextArt.crackSign(pixelsPerPoint: pixelsPerPoint)
        crackSign = (SKTexture(cgImage: sign.image), sign.size)
        let burst = TextArt.flash(pixelsPerPoint: pixelsPerPoint)
        flash = (SKTexture(cgImage: burst.image), burst.size)
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Keeps tracked effects attached to whatever they follow. Call once per frame.
    func update(dt: CGFloat) {
        clock += dt
        followers.removeAll { $0.bubble.parent == nil }
        for follower in followers {
            // Stay on the speaker, but never let the bubble slide off the screen: if he
            // backs into an edge the bubble stops there and only its tail drifts off him.
            let bubble = follower.bubble
            let leftOverhang = bubble.size.width * bubble.anchorPoint.x
            let rightOverhang = bubble.size.width - leftOverhang
            let lowest = follower.bounds.minX + leftOverhang
            var position = follower.anchor()
            position.x = clamp(position.x, lowest, max(lowest, follower.bounds.maxX - rightOverhang))
            bubble.position = position
        }
    }

    // MARK: - Whip crack

    /// The whip has landed at `point`: a flash on the spot and the sign popping up beside
    /// it, on the far side from `sourceX`, which is where the whip was swung from.
    func crack(at point: CGPoint, from sourceX: CGFloat, bounds: CGRect) {
        // Flash right where the tip hit.
        let spark = SKSpriteNode(texture: flash.texture, size: flash.size)
        spark.position = point
        spark.zPosition = 2
        spark.zRotation = signTilt * 0.4
        spark.setScale(0.2)
        addChild(spark)
        spark.run(.sequence([
            .scale(to: 0.8, duration: 0.05),
            .group([.scale(to: 0.55, duration: 0.14), .fadeOut(withDuration: 0.14)]),
            .removeFromParent(),
        ]))

        // Speed lines shooting outward.
        for index in 0..<7 {
            let angle = CGFloat(index) / 7 * 2 * .pi + 0.35
            let direction = CGPoint(angle: angle)
            let streak = SKSpriteNode(texture: Textures.bar)
            streak.color = SKColor(hex: 0xFFE9A8)
            streak.colorBlendFactor = 1
            streak.size = CGSize(width: 16, height: 3.4)
            streak.zRotation = angle
            streak.position = point + direction * 22
            streak.zPosition = 1
            addChild(streak)
            let travel = direction * 34
            let fly = SKAction.moveBy(x: travel.x, y: travel.y, duration: 0.2)
            fly.timingMode = .easeOut
            streak.run(.sequence([
                .group([fly, .sequence([.wait(forDuration: 0.08), .fadeOut(withDuration: 0.12)])]),
                .removeFromParent(),
            ]))
        }

        // The sign, tilted a different way each time.
        signTilt = -signTilt
        let sign = SKSpriteNode(texture: crackSign.texture, size: crackSign.size)
        sign.position = signPosition(for: point, from: sourceX, bounds: bounds)
        liveSigns.append((sign.position, clock + Self.signLifetime))
        sign.zPosition = 3
        sign.zRotation = signTilt * degrees(5)
        sign.setScale(0.15)
        addChild(sign)

        let popIn = SKAction.scale(to: 1.06, duration: 0.09)
        popIn.timingMode = .easeOut
        let settle = SKAction.scale(to: 0.92, duration: 0.07)
        let rattle = SKAction.sequence([
            .rotate(byAngle: degrees(3.5), duration: 0.035),
            .rotate(byAngle: degrees(-7), duration: 0.07),
            .rotate(byAngle: degrees(3.5), duration: 0.035),
        ])
        let leave = SKAction.group([
            .scale(to: 1.04, duration: 0.2),
            .fadeOut(withDuration: 0.2),
            .moveBy(x: 0, y: 14, duration: 0.2),
        ])
        sign.run(.sequence([popIn, settle, rattle, .wait(forDuration: 0.45), leave, .removeFromParent()]))
    }

    /// Where the sign for a hit at `point` goes: up and to the far side of the victim,
    /// kept on screen and clear of the whip's owner. When cracks come thick and fast the
    /// sign before is still up, so each is stacked up and across from the last, like a
    /// pile, rather than landing squarely on top of it.
    private func signPosition(for point: CGPoint, from sourceX: CGFloat, bounds: CGRect) -> CGPoint {
        liveSigns.removeAll { $0.until <= clock }
        let away: CGFloat = point.x >= sourceX ? 1 : -1
        let half = CGSize(width: crackSign.size.width / 2, height: crackSign.size.height / 2)
        let reach = max(abs(point.x - sourceX) + 66, Self.signClearance)

        var position = CGPoint.zero
        for step in 0..<4 {
            let x = sourceX + away * (reach + CGFloat(step % 2) * 46)
            position = CGPoint(
                x: clamp(x, bounds.minX + half.width, max(bounds.minX + half.width, bounds.maxX - half.width)),
                y: min(point.y + 96 + CGFloat(step) * 80, bounds.maxY - half.height)
            )
            let isCrowded = liveSigns.contains { other in
                abs(other.position.x - position.x) < half.width * 1.4 && abs(other.position.y - position.y) < half.height
            }
            if !isCrowded { break }
        }
        return position
    }

    // MARK: - Speech

    /// Whether there is room for a new line of speech: nothing is being said, or what
    /// is up has been there long enough to have been read. Lines asked for faster than
    /// that are best left unsaid, or none of them could be read at all.
    var canSay: Bool {
        followers.allSatisfy { clock - $0.readableFrom >= Self.readingTime }
    }

    /// A speech bubble over the speaker's head, taking the place of any already up.
    /// Its tail stays on `anchor` (a moving point) for as long as it is up. `delay`
    /// holds it back, so a line can land a beat after the action it comments on.
    func say(_ text: String, anchor: @escaping () -> CGPoint, facing: Facing, bounds: CGRect, delay: TimeInterval = 0) {
        // Whatever was being said makes way just before the new line arrives (unless
        // it was about to go of its own accord, in which case that happens first).
        for follower in followers {
            let popOut = SKAction.scale(to: 0.05, duration: 0.08)
            popOut.timingMode = .easeIn
            follower.bubble.run(.sequence([.wait(forDuration: max(delay - 0.08, 0)), popOut, .removeFromParent()]))
        }

        // Centred over the speaker but nudged behind him, leaving the space in front,
        // where the action is, clear. Slid back on screen if it would hang off an edge.
        let measure = TextArt.bubble(text, maxTextWidth: 230, tailOffset: 0, tailLean: 0, pixelsPerPoint: 1)
        let width = measure.size.width
        let tip = anchor()
        let preferredLeft = tip.x - width / 2 - facing.sign * 26
        let left = clamp(preferredLeft, bounds.minX + 6, max(bounds.minX + 6, bounds.maxX - 6 - width))

        let art = TextArt.bubble(
            text, maxTextWidth: 230, tailOffset: tip.x - left - 5, tailLean: -facing.sign * 12,
            pixelsPerPoint: pixelsPerPoint
        )
        let bubble = SKSpriteNode(texture: SKTexture(cgImage: art.image), size: art.size)
        bubble.anchorPoint = art.tailAnchor
        bubble.position = tip
        bubble.zPosition = 4
        bubble.setScale(0.05)
        bubble.isHidden = true
        addChild(bubble)
        followers.append(Follower(bubble: bubble, anchor: anchor, bounds: bounds, readableFrom: clock + CGFloat(delay)))

        let popIn = SKAction.scale(to: 1.1, duration: 0.1)
        popIn.timingMode = .easeOut
        let wobble = SKAction.sequence([
            .rotate(toAngle: facing.sign * degrees(-2.5), duration: 0.09),
            .rotate(toAngle: facing.sign * degrees(1.5), duration: 0.12),
            .rotate(toAngle: 0, duration: 0.1),
        ])
        let popOut = SKAction.scale(to: 0.05, duration: 0.1)
        popOut.timingMode = .easeIn
        bubble.run(.sequence([
            .wait(forDuration: delay), .unhide(),
            popIn, .scale(to: 1, duration: 0.06), wobble, .wait(forDuration: 1.05),
            popOut, .removeFromParent(),
        ]))
    }

    // MARK: - Dust and sweat

    /// A puff of dust kicked up from the floor. `strength` is roughly 0 to 1.
    func dust(at point: CGPoint, strength: CGFloat) {
        let count = 5 + Int(strength * 4)
        for index in 0..<count {
            let spread = CGFloat(index) / CGFloat(max(count - 1, 1)) * 2 - 1
            let puff = SKSpriteNode(texture: Textures.disc)
            puff.color = SKColor(hex: 0xD9CBB3)
            puff.colorBlendFactor = 1
            puff.alpha = 0.75
            let side = 7 + strength * 6
            puff.size = CGSize(width: side, height: side)
            puff.position = CGPoint(x: point.x + spread * 10, y: point.y + 4)
            puff.zPosition = 0
            addChild(puff)
            let drift = SKAction.moveBy(
                x: spread * (26 + strength * 30), y: 10 + (1 - abs(spread)) * (12 + strength * 16), duration: 0.42
            )
            drift.timingMode = .easeOut
            puff.run(.sequence([
                .group([drift, .scale(to: 1.9, duration: 0.42), .fadeOut(withDuration: 0.42)]),
                .removeFromParent(),
            ]))
        }
    }

    /// A bead of sweat flung off a runner. `direction` is which way they are running.
    func sweat(at point: CGPoint, direction: CGFloat) {
        let drop = SKSpriteNode(texture: Textures.disc)
        drop.color = SKColor(hex: 0x9EDCFF)
        drop.colorBlendFactor = 1
        drop.size = CGSize(width: 6, height: 7.5)
        drop.position = point
        drop.zPosition = 1
        addChild(drop)
        let rise = SKAction.moveBy(x: -direction * 16, y: 20, duration: 0.18)
        rise.timingMode = .easeOut
        let fall = SKAction.moveBy(x: -direction * 12, y: -26, duration: 0.24)
        fall.timingMode = .easeIn
        drop.run(.sequence([
            rise,
            .group([fall, .fadeOut(withDuration: 0.24)]),
            .removeFromParent(),
        ]))
    }
}
