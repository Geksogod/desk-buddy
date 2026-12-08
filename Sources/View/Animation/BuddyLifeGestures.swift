import simd

private extension BuddyPose {
    /// Moves the arms towards (swing, raise) by `amount`; nil leaves that arm alone.
    mutating func reachArms(left: (Float, Float)?, right: (Float, Float)?, amount: Float) {
        if let left {
            armLeftSwing += (left.0 - armLeftSwing) * amount
            armLeftRaise += (left.1 - armLeftRaise) * amount
        }
        if let right {
            armRightSwing += (right.0 - armRightSwing) * amount
            armRightRaise += (right.1 - armRightRaise) * amount
        }
    }
}

/// Wants you: it leans in and taps on the inside of the screen three times, as if on a window, then tilts its head
/// and gives a little wave.
final class KnockGesture: BuddyGesture {
    let kind = BuddyGestureKind.knock
    let duration: Float = 3.0
    private let _taps: [Float] = [0.55, 0.85, 1.15]

    func apply(_ p: inout BuddyPose, at t: Float) {
        let up = t.window(0.1, 0.4, 1.4, 1.75)
        var tap: Float = 0
        for moment in _taps { tap = max(tap, (1 - abs(t - moment) / 0.12).clamped01) }
        p.reachArms(left: nil, right: (1.62 + 0.22 * tap, 0.42), amount: up)
        p.pitch += 0.09 * up
        p.squash -= 0.02 * tap * up
        p.headPitch -= 0.06 * up
        let ask = t.window(1.6, 1.9, 2.6, 2.95)
        p.headRoll += 0.18 * ask
        p.reachArms(left: (0.85 + 0.12 * sin(t * 16), 1.05 + 0.18 * sin(t * 16 + 0.8)), right: nil, amount: ask)
    }

    func expression(at t: Float) -> String? {
        t < 1.6 ? BuddyExpression.curious : t < 2.9 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        // A little glint where the knuckles meet the glass.
        _taps.filter { crossed($0, from, to) }.map { _ in
            BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(-0.42, 1.0, 1.05), size: 0.12)
        }
    }
}

/// Cross: folds its arms, turns its head away with its chin up and gives a little stamp. Hmph.
final class HuffGesture: BuddyGesture {
    let kind = BuddyGestureKind.huff
    let duration: Float = 2.3

    func apply(_ p: inout BuddyPose, at t: Float) {
        let folded = t.window(0.05, 0.3, 1.8, 2.25)
        p.reachArms(left: (1.12, -0.72), right: (1.0, -0.78), amount: folded)
        p.headYaw += 0.55 * t.window(0.2, 0.45, 1.7, 2.2)
        p.headPitch -= 0.13 * folded
        let stamp = (t - 0.35) / 0.25
        p.lift += 0.05 * stamp.hump
        p.squash -= 0.04 * ((t - 0.6) / 0.2).hump
        p.legRightSwing += 0.3 * stamp.hump
    }

    func expression(at t: Float) -> String? {
        t < 2.1 ? BuddyExpression.grumpy : nil
    }
}

/// Bends down to the ground, picks something up, stands and holds it up to look at it: a find!
final class PickUpGesture: BuddyGesture {
    let kind = BuddyGestureKind.pickUp
    let duration: Float = 2.6

    func apply(_ p: inout BuddyPose, at t: Float) {
        let bend = t.window(0.05, 0.5, 0.85, 1.25)
        p.pitch += 0.55 * bend
        p.lift -= 0.16 * bend
        p.squash -= 0.06 * bend
        p.headPitch += 0.25 * bend
        p.reachArms(left: (0.5, -0.1), right: (0.75, -0.3), amount: bend)
        let look = t.window(1.1, 1.45, 2.2, 2.55)
        p.reachArms(left: nil, right: (1.45, -0.55), amount: look)
        p.headPitch += 0.12 * look
        p.headRoll += 0.1 * look
        p.lift += 0.04 * ((t - 1.6) / 0.35).hump
    }

    func expression(at t: Float) -> String? {
        t < 0.95 ? BuddyExpression.curious : t < 1.5 ? BuddyExpression.wow : t < 2.5 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        crossed(1.45, from, to) ? [BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(-0.55, 1.05, 0.5), size: 0.16),
                                   BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(-0.25, 1.3, 0.5), size: 0.12)] : []
    }
}

/// Takes its backpack off and sets it down beside it (screen left), opens it, bends down and puts what it holds inside,
/// shuts it with a pat, and puts it on again.
final class PackGesture: BuddyGesture {
    let kind = BuddyGestureKind.pack
    let duration: Float = 3.2
    /// The backpack is always on the same side.
    var isExact: Bool { true }

    func apply(_ p: inout BuddyPose, at t: Float) {
        // Off its back with the left hand.
        p.reachArms(left: (-0.55, 0.35), right: nil, amount: t.window(0.0, 0.25, 0.35, 0.6))
        p.bag = t.window(0.32, 0.55, 2.55, 2.95)
        p.bagLid = t.window(0.6, 0.85, 1.75, 2.05)
        // The arm reaches out over the open backpack beside it, and dips what it holds in through the top.
        let lean = t.window(0.7, 1.0, 1.75, 2.1)
        p.spin -= 0.1 * lean
        p.pitch += 0.3 * lean
        p.lift -= 0.04 * lean
        p.headPitch += 0.12 * lean
        p.headYaw -= 0.35 * lean
        let dip = t.window(1.15, 1.4, 1.55, 1.75)
        p.reachArms(left: nil, right: (1.58 + 0.14 * dip, 0.82 - 0.24 * dip), amount: lean)
        let pat = sin((t - 2.05) * 22) * t.window(2.0, 2.1, 2.35, 2.45)
        p.reachArms(left: nil, right: (1.62 + 0.1 * pat, 0.7), amount: t.window(1.95, 2.05, 2.4, 2.5))
        p.lift += 0.035 * t.window(2.7, 2.85, 2.95, 3.15)
    }

    func expression(at t: Float) -> String? {
        t < 1.0 ? BuddyExpression.smile : t < 1.9 ? BuddyExpression.focus : t < 3.1 ? BuddyExpression.content : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        crossed(1.5, from, to) ? [BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(-1.0, 0.75, 0.4), size: 0.15),
                                  BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(-1.25, 0.95, 0.4), size: 0.11)] : []
    }
}

/// Takes its backpack off, opens it, picks out one of its finds and holds it up to admire it, puts it back, and puts
/// the backpack on again.
final class RummageGesture: BuddyGesture {
    let kind = BuddyGestureKind.rummage
    let duration: Float = 4.4
    var isExact: Bool { true }

    func apply(_ p: inout BuddyPose, at t: Float) {
        p.reachArms(left: (-0.55, 0.35), right: nil, amount: t.window(0.0, 0.2, 0.3, 0.5))
        p.bag = t.window(0.25, 0.45, 3.75, 4.15)
        p.bagLid = t.window(0.45, 0.7, 3.35, 3.65)
        // Reaches out over the open backpack beside it and dips in: to take a find out, and later to put it back.
        let dig = t.window(0.65, 0.95, 1.3, 1.5) + t.window(2.85, 3.0, 3.2, 3.35)
        p.spin -= 0.1 * dig
        p.pitch += 0.3 * dig
        p.lift -= 0.04 * dig
        p.headPitch += 0.12 * dig
        p.headYaw -= 0.35 * dig
        let rummage = 0.08 * sin(t * 18) * t.window(1.0, 1.05, 1.3, 1.35)
        p.reachArms(left: nil, right: (1.72 + rummage, 0.58), amount: dig)
        // Holds it up and turns it in the light.
        let admire = t.window(1.5, 1.8, 2.6, 2.9)
        p.spin += 0.35 * admire
        p.reachArms(left: nil, right: (1.55, -0.5), amount: admire)
        p.headPitch -= 0.08 * admire
        p.headRoll += 0.12 * sin(t * 2.4) * admire
    }

    func expression(at t: Float) -> String? {
        t < 1.5 ? BuddyExpression.curious : t < 2.9 ? (t < 1.9 ? BuddyExpression.wow : BuddyExpression.joy) : t < 4.3 ? BuddyExpression.content : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        [1.85, 2.3].filter { crossed($0, from, to) }.map { moment in
            BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(-0.35 + Float(moment - 1.85) * 0.5, 1.45, 0.55), size: 0.14)
        }
    }
}

/// A sigh: the shoulders drop, the head hangs, the eyes half close for a moment.
final class SighGesture: BuddyGesture {
    let kind = BuddyGestureKind.sigh
    let duration: Float = 2.2

    func apply(_ p: inout BuddyPose, at t: Float) {
        let inhale = t.window(0.0, 0.35, 0.4, 0.7)
        let drop = t.window(0.55, 0.85, 1.6, 2.15)
        p.squash += 0.03 * inhale - 0.045 * drop
        p.lift += 0.02 * inhale
        p.headPitch += 0.22 * drop - 0.05 * inhale
        p.armLeftRaise -= 0.12 * drop
        p.armRightRaise -= 0.12 * drop
        p.eyeOpen *= 1 - 0.45 * drop
    }

    func expression(at t: Float) -> String? {
        t > 0.5 && t < 2.0 ? BuddyExpression.calm : nil
    }
}

/// Hungry: rubs its tummy with both hands and looks about for something to eat.
final class HungryGesture: BuddyGesture {
    let kind = BuddyGestureKind.hungry
    let duration: Float = 2.8

    func apply(_ p: inout BuddyPose, at t: Float) {
        let rub = t.window(0.1, 0.4, 2.3, 2.7)
        let circle = (t - 0.3) * 9
        p.reachArms(left: (0.95 + 0.1 * sin(circle), -0.58 + 0.06 * cos(circle)),
              right: (0.95 + 0.1 * sin(circle + .pi), -0.58 + 0.06 * cos(circle + .pi)), amount: rub)
        p.headYaw += 0.4 * sin(t * 2.4) * t.window(0.5, 0.8, 2.2, 2.6)
        p.headPitch -= 0.05 * rub
    }

    func expression(at t: Float) -> String? {
        t < 2.6 ? (Int(t * 2) % 2 == 0 ? BuddyExpression.think : BuddyExpression.wow) : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        crossed(0.9, from, to) ? [BuddyEffectCue(kind: BuddyEffectKind.question, position: SIMD3(0.75, 2.25, 0.3), size: 0.5)] : []
    }
}
