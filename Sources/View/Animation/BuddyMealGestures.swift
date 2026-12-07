import simd

/// Arm poses (swing, raise) for eating. They match where the dishes were placed in Blender/buddy/foods.py: change
/// one and the other must follow.
enum BuddyMealPose {
    /// Both hands up under the chin, holding a bite or a cup to the mouth.
    static let nibble: (Float, Float) = (1.85, -1.12)
    /// Holding it a little lower while chewing.
    static let nibbleLow: (Float, Float) = (1.68, -1.06)
    /// Tipping a cup up to drink.
    static let sip: (Float, Float) = (2.05, -1.18)
    /// The left hand holding a bowl or plate in front of the tummy.
    static let bowl: (Float, Float) = (1.45, -0.9)
    /// The right hand dipping the spoon or fork into it.
    static let dip: (Float, Float) = (1.45, -1.05)
    /// The right hand bringing the spoon or fork up to the mouth.
    static let mouth: (Float, Float) = (1.9, -1.15)
    /// Both hands on the tummy, full and happy.
    static let tummy: (Float, Float) = (0.95, -0.55)
}

private func mixArm(_ a: (Float, Float), _ b: (Float, Float), _ t: Float) -> (Float, Float) {
    (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)
}

/// Moves the arms towards (swing, raise) by `amount`; nil leaves that arm alone.
private func pose(_ p: inout BuddyPose, left: (Float, Float)?, right: (Float, Float)?, amount: Float) {
    if let left {
        p.armLeftSwing += (left.0 - p.armLeftSwing) * amount
        p.armLeftRaise += (left.1 - p.armLeftRaise) * amount
    }
    if let right {
        p.armRightSwing += (right.0 - p.armRightSwing) * amount
        p.armRightRaise += (right.1 - p.armRightRaise) * amount
    }
}

/// Full and happy at the end of a meal: pats its tummy a couple of times, eyes closed in a smile.
private func patTummy(_ p: inout BuddyPose, at t: Float, from start: Float, to end: Float) {
    let pat = t.window(start, start + 0.35, end - 0.4, end)
    let tap = abs(sin((t - start) * 2 * .pi * 1.6))
    pose(&p, left: (BuddyMealPose.tummy.0 + 0.12 * tap, BuddyMealPose.tummy.1),
         right: (BuddyMealPose.tummy.0 + 0.12 * tap, BuddyMealPose.tummy.1), amount: pat)
    p.headRoll += 0.08 * pat
    p.squash += 0.02 * tap * pat
    p.lift += 0.02 * tap * pat
}

/// Chewing: the head bobs and squashes a little, quickly, for a moment after each bite.
private func chew(_ p: inout BuddyPose, at t: Float, after bite: Float, length: Float = 0.9) {
    let chewing = t.window(bite + 0.05, bite + 0.15, bite + length - 0.2, bite + length)
    p.headSquash += 0.035 * sin((t - bite) * 26) * chewing
    p.headPitch += 0.03 * sin((t - bite) * 13) * chewing
}

/// The face while eating: mouth open just before a bite, chewing (big mouth and smile in turn) after it.
private func eatingFace(at t: Float, bites: [Float], chewFor: Float = 0.9) -> String? {
    for bite in bites {
        if t > bite - 0.35 && t <= bite + 0.05 { return BuddyExpression.wow }
        if t > bite + 0.05 && t < bite + chewFor { return Int((t - bite) * 7) % 2 == 0 ? BuddyExpression.joy : BuddyExpression.content }
    }
    return nil
}

/// Where the mouth is in front of, for crumbs and sparkles (model space, the head bent down to eat).
private let _mouth = SIMD3<Float>(0, 0.95, 0.66)

/// Eats something held up in both hands, bite by bite: it raises it to its mouth, opens wide, chomps (a bit is gone,
/// a crumb sparkles), lowers it and chews, four times; the last bite finishes it, and it pats its tummy.
final class EatNibbleGesture: BuddyGesture {
    let kind = BuddyGestureKind.eatNibble
    let duration: Float = 8.0
    let isExact = true
    private let _bites: [Float] = [1.5, 2.75, 4.0, 5.25]

    func apply(_ p: inout BuddyPose, at t: Float) {
        let finished = _bites.last ?? 5
        p.meal += t.ramp(0.05, 0.35) * (1 - t.ramp(finished, finished + 0.08))
        var eaten: Float = 0
        for bite in _bites { eaten += 0.25 * t.ramp(bite - 0.02, bite + 0.06) }
        p.mealEaten += min(1, eaten)

        let hold = t.window(0.05, 0.45, finished + 0.15, finished + 0.5)
        var raised: Float = 0
        for bite in _bites { raised = max(raised, t.window(bite - 0.5, bite - 0.12, bite + 0.12, bite + 0.55)) }
        pose(&p, left: mixArm(BuddyMealPose.nibbleLow, BuddyMealPose.nibble, raised),
             right: mixArm(BuddyMealPose.nibbleLow, BuddyMealPose.nibble, raised), amount: hold)
        p.headPitch += (0.08 + 0.18 * raised) * hold
        p.pitch += 0.03 * raised * hold
        for bite in _bites { chew(&p, at: t, after: bite) }
        patTummy(&p, at: t, from: finished + 0.4, to: duration - 0.2)
    }

    func expression(at t: Float) -> String? {
        if let face = eatingFace(at: t, bites: _bites) { return face }
        if t > 0.1 && t < (_bites.first ?? 1.5) - 0.35 { return BuddyExpression.joy }
        if t > (_bites.last ?? 5.25) + 0.9 && t < duration - 0.2 { return BuddyExpression.content }
        return t < duration - 0.2 ? BuddyExpression.smile : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        for (index, bite) in _bites.enumerated() where crossed(bite, from, to) {
            let side: Float = index % 2 == 0 ? 1 : -1
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: _mouth + SIMD3(0.22 * side, -0.05, 0.05), size: 0.1))
        }
        if crossed((_bites.last ?? 5.25) + 0.7, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.heart, position: SIMD3(0.6, 2.0, 0.3), size: 0.22))
        }
        return cues
    }
}

/// A cup of soup in both hands: it blows on it, sips with its head tipped back and eyes closed, says "ahh", sips
/// again, and the empty cup goes; a pat on the tummy.
final class EatSipGesture: BuddyGesture {
    let kind = BuddyGestureKind.eatSip
    let duration: Float = 8.0
    let isExact = true
    private let _sips: [(Float, Float)] = [(2.1, 3.5), (4.6, 6.0)]

    func apply(_ p: inout BuddyPose, at t: Float) {
        p.meal += t.ramp(0.05, 0.35) * (1 - t.ramp(6.5, 6.7))
        let hold = t.window(0.05, 0.45, 6.45, 6.8)
        // Blowing on it, held up close.
        let blow = t.window(0.7, 1.0, 1.7, 1.95)
        var drink: Float = 0
        for (start, end) in _sips { drink = max(drink, t.window(start, start + 0.45, end - 0.35, end)) }
        let arms = mixArm(mixArm(BuddyMealPose.nibbleLow, BuddyMealPose.nibble, blow), BuddyMealPose.sip, drink)
        pose(&p, left: arms, right: arms, amount: hold)
        p.headPitch += (0.06 + 0.14 * blow - 0.2 * drink) * hold
        p.pitch -= 0.04 * drink
        p.squash += 0.015 * sin(t * 18) * blow
        // Ahh: a little bounce between sips.
        let ahh = t.window(3.6, 3.8, 4.2, 4.45)
        p.lift += 0.04 * ahh
        p.headRoll += 0.08 * ahh
        patTummy(&p, at: t, from: 6.7, to: duration - 0.2)
    }

    func expression(at t: Float) -> String? {
        if t > 0.7 && t < 1.95 { return BuddyExpression.wow }
        for (start, end) in _sips where t > start + 0.2 && t < end - 0.1 { return BuddyExpression.content }
        if t > 3.6 && t < 4.45 { return BuddyExpression.joy }
        if t > 6.8 && t < duration - 0.2 { return BuddyExpression.content }
        return t < duration - 0.2 ? BuddyExpression.smile : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        // Steam curling up off the soup as it blows on it.
        for (index, moment) in [Float(0.8), 1.15, 1.5].enumerated() where crossed(moment, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0.06 * Float(index - 1), 1.02, 0.78), size: 0.08))
        }
        if crossed(3.75, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.heart, position: SIMD3(-0.6, 1.95, 0.3), size: 0.2)) }
        if crossed(6.55, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0, 0.8, 0.7), size: 0.16)) }
        return cues
    }
}

/// A bowl or plate in the left hand and a spoon or fork in the right: dips in (a fork twirls), lifts a spoonful to
/// its mouth, chomps and chews, four times, then puts it all away and pats its tummy.
class EatBowlGesture: BuddyGesture {
    let kind: String
    let duration: Float = 8.0
    let isExact = true
    private let _scoops: [Float] = [1.0, 2.35, 3.7, 5.05]
    private let _length: Float = 1.3
    private let _twirls: Bool

    init(kind: String, twirls: Bool) {
        self.kind = kind
        _twirls = twirls
    }

    /// The moment each bite goes in.
    private var bites: [Float] { _scoops.map { $0 + 0.62 * _length } }

    func apply(_ p: inout BuddyPose, at t: Float) {
        let shown = t.ramp(0.05, 0.4) * (1 - t.ramp(6.6, 6.8))
        p.meal += shown
        p.utensil += t.ramp(0.2, 0.5) * (1 - t.ramp(6.6, 6.8))
        let hold = t.window(0.05, 0.45, 6.55, 6.9)
        var lift: Float = 0
        var dipping: Float = 0
        var bite: Float = 0
        for start in _scoops {
            let u = (t - start) / _length
            guard u > -0.2 && u < 1.1 else { continue }
            // Down into the bowl, up to the mouth, a moment there, back down.
            lift = max(lift, ((u - 0.28) / 0.27).smoothStep * (1 - ((u - 0.7) / 0.3).smoothStep))
            dipping = max(dipping, (u / 0.1).clamped01 * (1 - ((u - 0.28) / 0.1).clamped01))
            bite = max(bite, ((u - 0.22) / 0.06).clamped01 * (1 - ((u - 0.6) / 0.04).clamped01))
        }
        p.bite += bite
        var right = mixArm(BuddyMealPose.dip, BuddyMealPose.mouth, lift)
        if _twirls {
            // Twirling the fork round in the pasta.
            right.1 += 0.08 * sin(t * 2 * .pi * 3) * dipping
            right.0 += 0.05 * cos(t * 2 * .pi * 3) * dipping
        } else {
            right.0 -= 0.06 * dipping
        }
        pose(&p, left: BuddyMealPose.bowl, right: right, amount: hold)
        p.headPitch += (0.14 + 0.12 * lift) * hold
        p.pitch += 0.03 * lift * hold
        for moment in bites { chew(&p, at: t, after: moment, length: 0.75) }
        patTummy(&p, at: t, from: 6.8, to: duration - 0.2)
    }

    func expression(at t: Float) -> String? {
        if let face = eatingFace(at: t, bites: bites, chewFor: 0.75) { return face }
        if t > 6.9 && t < duration - 0.2 { return BuddyExpression.content }
        return t < duration - 0.2 ? BuddyExpression.smile : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        for (index, moment) in bites.enumerated() where crossed(moment, from, to) {
            let side: Float = index % 2 == 0 ? 1 : -1
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: _mouth + SIMD3(0.24 * side, -0.02, 0.05), size: 0.1))
        }
        if crossed(6.6, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0.05, 0.55, 0.8), size: 0.16)) }
        if crossed(7.1, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.heart, position: SIMD3(0.6, 2.0, 0.3), size: 0.22)) }
        return cues
    }
}

final class EatSpoonGesture: EatBowlGesture {
    init() { super.init(kind: BuddyGestureKind.eatSpoon, twirls: false) }
}

final class EatForkGesture: EatBowlGesture {
    init() { super.init(kind: BuddyGestureKind.eatFork, twirls: true) }
}
