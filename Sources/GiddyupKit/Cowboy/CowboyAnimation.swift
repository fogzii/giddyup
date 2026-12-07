import CoreGraphics

/// The cowboy's hand-authored poses and how they are sequenced.
///
/// Angles are degrees away from the rest pose in the art, counterclockwise for a
/// right-facing cowboy. So for the arms a positive shoulder angle swings the arm
/// forward and up, and for the torso a positive angle leans him back.
enum CowboyAnimation {
    /// Whip arm cocked up and back over the shoulder, weight on the back leg.
    static let windup = CowboyPose(degrees: [
        .torso: 11, .head: 5,
        .shoulderF: 222, .elbowF: -26, .wristF: -28,
        .shoulderB: 38, .elbowB: 24,
        .hipF: 7, .kneeF: -4,
        .hipB: -5, .kneeB: -16,
    ], lift: 3)

    /// Arm thrown forward and down at the target, body lunging after it.
    static let strike = CowboyPose(degrees: [
        .torso: -17, .head: -5,
        .shoulderF: 86, .elbowF: -68, .wristF: -42,
        .shoulderB: -62, .elbowB: 6,
        .hipF: 24, .kneeF: -34,
        .hipB: -14, .kneeB: -4,
    ])

    /// Just past the hit: the arm overshoots downward before it comes back.
    static let followThrough = CowboyPose(degrees: [
        .torso: -11, .head: -2,
        .shoulderF: 62, .elbowF: -52, .wristF: -20,
        .shoulderB: -40, .elbowB: 10,
        .hipF: 16, .kneeF: -24,
        .hipB: -10, .kneeB: -4,
    ])

    /// Standing around: slow breathing, the whip hand bobbing a little.
    static func idle(at time: CGFloat) -> CowboyPose {
        let breath = sin(time * 2.1)
        let sway = sin(time * 1.3 + 0.7)
        return CowboyPose(degrees: [
            .torso: breath * 1.3,
            .head: -breath * 1.6 + sway * 1.2,
            .shoulderF: breath * 2.4,
            .elbowF: sway * 3,
            .wristF: sin(time * 2.6) * 5,
            .shoulderB: -breath * 2,
        ])
    }

    /// The pose `elapsed` seconds into a whip crack.
    ///
    /// - Parameters:
    ///   - start: The pose he was in when the crack began. Usually standing idle, but
    ///     in a flurry it is the tail end of the crack before.
    ///   - idle: The pose to come back to rest in.
    static func crack(at elapsed: CGFloat, from start: CowboyPose, idle: CowboyPose) -> CowboyPose {
        let windupEnd = CrackTiming.windup
        let strikeEnd = CrackTiming.impact
        let holdEnd = CrackTiming.release

        if elapsed < windupEnd {
            return start.blended(to: windup, Ease.outCubic(elapsed / windupEnd))
        }
        if elapsed < strikeEnd {
            let progress = (elapsed - windupEnd) / CrackTiming.strike
            return windup.blended(to: strike, Ease.inOutCubic(progress))
        }
        if elapsed < holdEnd {
            let progress = (elapsed - strikeEnd) / CrackTiming.hold
            return strike.blended(to: followThrough, Ease.outQuad(progress))
        }
        let progress = clamp((elapsed - holdEnd) / CrackTiming.recover, 0, 1)
        return followThrough.blended(to: idle, Ease.inOutCubic(progress))
    }
}
