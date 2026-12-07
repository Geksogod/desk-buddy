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

/// A gesture that can be played for any length: a meal takes five to ten minutes.
protocol BuddyLastingGesture: BuddyGesture {
    func lasting(_ duration: Float) -> BuddyGesture
}

/// When the bites (sips, spoonfuls) of a long meal happen: a few in a row, then a rest, then a few more, until
/// `lastBy`. The same length always gives the same meal.
private func mealMoments(duration: Float, first: Float, spacing: Float, perRound: ClosedRange<Int>, lastBy: Float) -> [Float] {
    var state = UInt64(max(1, duration * 1000)) &* 0x9E37_79B9_7F4A_7C15 | 1
    func next() -> Float {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Float(state % 10_000) / 10_000
    }
    var moments: [(t: Float, round: Int)] = []
    var t = first
    var round = 0
    while t <= lastBy {
        let count = perRound.lowerBound + Int(next() * Float(perRound.count)) % perRound.count
        for _ in 0..<count where t <= lastBy {
            moments.append((t, round))
            t += spacing
        }
        t += 12 + 22 * next()
        round += 1
    }
    guard let last = moments.last else { return [first] }
    // The time left after the last round is shared out among the rests, so the last bite comes near the end.
    let spare = lastBy - last.t
    return moments.map { last.round > 0 ? $0.t + spare * Float($0.round) / Float(last.round) : $0.t }
}

/// The rests of a long meal: from `busy` after a bite to the next bite, where that gap is long (not between the
/// bites of one round).
private func rests(_ moments: [Float], busy: Float) -> [(start: Float, end: Float)] {
    zip(moments, moments.dropFirst()).compactMap { a, b in b - a - busy > 4 ? (a + busy, b) : nil }
}

/// How much it is resting at `t`: 0 while eating, 1 in the middle of a rest.
private func resting(at t: Float, in rests: [(start: Float, end: Float)]) -> Float {
    for rest in rests where t > rest.start && t < rest.end {
        return t.window(rest.start, rest.start + 1.2, rest.end - 1.4, rest.end - 0.4)
    }
    return 0
}

/// Between rounds it takes its time: looks up from the food and around, sways a little.
private func restLife(_ p: inout BuddyPose, at t: Float, amount: Float) {
    guard amount > 0 else { return }
    p.headYaw += (0.26 * sin(t * 0.31) + 0.1 * sin(t * 0.83 + 1)) * amount
    p.headPitch -= 0.07 * amount
    p.headRoll += 0.06 * sin(t * 0.55) * amount
    p.roll += 0.025 * sin(t * 1.1) * amount
}

/// Happy while it rests: smiling, now and then eyes closed in contentment.
private func restFace(at t: Float) -> String {
    Int(t / 4.5) % 3 == 2 ? BuddyExpression.content : BuddyExpression.smile
}

/// A heart now and then in a long meal: in the middle of every third rest.
private func restHearts(_ rests: [(start: Float, end: Float)], from: Float, to: Float, side: Float) -> [BuddyEffectCue] {
    rests.enumerated().compactMap { index, rest in
        let middle = (rest.start + rest.end) / 2
        guard index % 3 == 1, from < middle && middle <= to else { return nil }
        return BuddyEffectCue(kind: BuddyEffectKind.heart, position: SIMD3(0.6 * side, 2.0, 0.3), size: 0.2)
    }
}

/// Eats something held up in both hands, bite by bite: it raises it to its mouth, opens wide, chomps (a bit is gone,
/// a crumb sparkles), lowers it and chews. Short, four bites; a long meal goes in rounds of a few bites with rests
/// between. The last bite finishes it, and it pats its tummy.
final class EatNibbleGesture: BuddyLastingGesture {
    let kind = BuddyGestureKind.eatNibble
    let duration: Float
    let isExact = true
    private let _bites: [Float]
    private let _rests: [(start: Float, end: Float)]

    init(duration: Float = 8) {
        self.duration = max(8, duration)
        _bites = self.duration <= 8 ? [1.5, 2.75, 4.0, 5.25]
            : mealMoments(duration: self.duration, first: 1.5, spacing: 1.25, perRound: 2...4, lastBy: self.duration - 2.75)
        _rests = rests(_bites, busy: 1.3)
    }

    func lasting(_ duration: Float) -> BuddyGesture { EatNibbleGesture(duration: duration) }

    func apply(_ p: inout BuddyPose, at t: Float) {
        let finished = _bites.last ?? 5
        p.meal += t.ramp(0.05, 0.35) * (1 - t.ramp(finished, finished + 0.08))
        var eaten: Float = 0
        for bite in _bites where t > bite - 0.02 { eaten += t.ramp(bite - 0.02, bite + 0.06) }
        p.mealEaten += min(1, eaten / Float(_bites.count))

        let hold = t.window(0.05, 0.45, finished + 0.15, finished + 0.5)
        var raised: Float = 0
        for bite in _bites where abs(t - bite) < 0.6 { raised = max(raised, t.window(bite - 0.5, bite - 0.12, bite + 0.12, bite + 0.55)) }
        pose(&p, left: mixArm(BuddyMealPose.nibbleLow, BuddyMealPose.nibble, raised),
             right: mixArm(BuddyMealPose.nibbleLow, BuddyMealPose.nibble, raised), amount: hold)
        p.headPitch += (0.08 + 0.18 * raised) * hold
        p.pitch += 0.03 * raised * hold
        for bite in _bites where t > bite && t < bite + 1 { chew(&p, at: t, after: bite) }
        restLife(&p, at: t, amount: resting(at: t, in: _rests))
        patTummy(&p, at: t, from: finished + 0.4, to: duration - 0.2)
    }

    func expression(at t: Float) -> String? {
        if resting(at: t, in: _rests) > 0.5 { return restFace(at: t) }
        if let face = eatingFace(at: t, bites: _bites.filter { abs(t - $0) < 1 }) { return face }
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
        return cues + restHearts(_rests, from: from, to: to, side: -1)
    }
}

/// A cup of soup in both hands: it blows on it, sips with its head tipped back and eyes closed, says "ahh" between
/// sips (a long meal sips in rounds, with rests between), and the empty cup goes; a pat on the tummy.
final class EatSipGesture: BuddyLastingGesture {
    let kind = BuddyGestureKind.eatSip
    let duration: Float
    let isExact = true
    private let _sips: [(Float, Float)]
    private let _rests: [(start: Float, end: Float)]

    init(duration: Float = 8) {
        self.duration = max(8, duration)
        let starts = self.duration <= 8 ? [2.1, 4.6]
            : mealMoments(duration: self.duration, first: 2.1, spacing: 2.5, perRound: 1...3, lastBy: self.duration - 3.4)
        _sips = starts.map { ($0, $0 + 1.4) }
        _rests = rests(starts, busy: 2.4)
    }

    func lasting(_ duration: Float) -> BuddyGesture { EatSipGesture(duration: duration) }

    /// The little "ahh" after each sip but the last.
    private var ahhs: [Float] { _sips.dropLast().map { $0.1 + 0.1 } }

    func apply(_ p: inout BuddyPose, at t: Float) {
        let gone = duration - 1.5
        p.meal += t.ramp(0.05, 0.35) * (1 - t.ramp(gone, gone + 0.2))
        let hold = t.window(0.05, 0.45, gone - 0.05, gone + 0.3)
        // Blowing on it, held up close.
        let blow = t.window(0.7, 1.0, 1.7, 1.95)
        var drink: Float = 0
        for (start, end) in _sips where t > start && t < end { drink = max(drink, t.window(start, start + 0.45, end - 0.35, end)) }
        let arms = mixArm(mixArm(BuddyMealPose.nibbleLow, BuddyMealPose.nibble, blow), BuddyMealPose.sip, drink)
        pose(&p, left: arms, right: arms, amount: hold)
        p.headPitch += (0.06 + 0.14 * blow - 0.2 * drink) * hold
        p.pitch -= 0.04 * drink
        p.squash += 0.015 * sin(t * 18) * blow
        // Ahh: a little bounce between sips.
        for start in ahhs where t > start && t < start + 0.85 {
            let ahh = t.window(start, start + 0.2, start + 0.6, start + 0.85)
            p.lift += 0.04 * ahh
            p.headRoll += 0.08 * ahh
        }
        restLife(&p, at: t, amount: resting(at: t, in: _rests))
        patTummy(&p, at: t, from: gone + 0.2, to: duration - 0.2)
    }

    func expression(at t: Float) -> String? {
        if resting(at: t, in: _rests) > 0.5 { return restFace(at: t) }
        if t > 0.7 && t < 1.95 { return BuddyExpression.wow }
        for (start, end) in _sips where t > start + 0.2 && t < end - 0.1 { return BuddyExpression.content }
        for start in ahhs where t > start && t < start + 0.85 { return BuddyExpression.joy }
        if t > duration - 1.2 && t < duration - 0.2 { return BuddyExpression.content }
        return t < duration - 0.2 ? BuddyExpression.smile : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        // Steam curling up off the soup as it blows on it.
        for (index, moment) in [Float(0.8), 1.15, 1.5].enumerated() where crossed(moment, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0.06 * Float(index - 1), 1.02, 0.78), size: 0.08))
        }
        for (index, start) in ahhs.enumerated() where index % 3 == 0 && crossed(start + 0.15, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.heart, position: SIMD3(-0.6, 1.95, 0.3), size: 0.2))
        }
        if crossed(duration - 1.45, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0, 0.8, 0.7), size: 0.16)) }
        return cues + restHearts(_rests, from: from, to: to, side: 1)
    }
}

/// A bowl or plate in the left hand and a spoon or fork in the right: dips in (a fork twirls), lifts a spoonful to
/// its mouth, chomps and chews; short, four times, a long meal in rounds with rests between. Then it puts it all
/// away and pats its tummy.
class EatBowlGesture: BuddyLastingGesture {
    let kind: String
    let duration: Float
    let isExact = true
    private let _scoops: [Float]
    private let _rests: [(start: Float, end: Float)]
    private let _length: Float = 1.3
    private let _twirls: Bool

    init(kind: String, twirls: Bool, duration: Float = 8) {
        self.kind = kind
        self.duration = max(8, duration)
        _twirls = twirls
        _scoops = self.duration <= 8 ? [1.0, 2.35, 3.7, 5.05]
            : mealMoments(duration: self.duration, first: 1.0, spacing: 1.35, perRound: 2...4, lastBy: self.duration - 2.95)
        _rests = rests(_scoops, busy: 1.6)
    }

    func lasting(_ duration: Float) -> BuddyGesture { EatBowlGesture(kind: kind, twirls: _twirls, duration: duration) }

    /// The moment each bite goes in.
    private var bites: [Float] { _scoops.map { $0 + 0.62 * _length } }

    func apply(_ p: inout BuddyPose, at t: Float) {
        let gone = duration - 1.4
        let shown = t.ramp(0.05, 0.4) * (1 - t.ramp(gone, gone + 0.2))
        p.meal += shown
        p.utensil += t.ramp(0.2, 0.5) * (1 - t.ramp(gone, gone + 0.2))
        let hold = t.window(0.05, 0.45, gone - 0.05, gone + 0.3)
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
        for moment in bites where t > moment && t < moment + 0.8 { chew(&p, at: t, after: moment, length: 0.75) }
        restLife(&p, at: t, amount: resting(at: t, in: _rests))
        patTummy(&p, at: t, from: gone + 0.2, to: duration - 0.2)
    }

    func expression(at t: Float) -> String? {
        if resting(at: t, in: _rests) > 0.5 { return restFace(at: t) }
        if let face = eatingFace(at: t, bites: bites.filter { abs(t - $0) < 1 }, chewFor: 0.75) { return face }
        if t > duration - 1.1 && t < duration - 0.2 { return BuddyExpression.content }
        return t < duration - 0.2 ? BuddyExpression.smile : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        for (index, moment) in bites.enumerated() where crossed(moment, from, to) {
            let side: Float = index % 2 == 0 ? 1 : -1
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: _mouth + SIMD3(0.24 * side, -0.02, 0.05), size: 0.1))
        }
        if crossed(duration - 1.4, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0.05, 0.55, 0.8), size: 0.16)) }
        if crossed(duration - 0.9, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.heart, position: SIMD3(0.6, 2.0, 0.3), size: 0.22)) }
        return cues + restHearts(_rests, from: from, to: to, side: -1)
    }
}

final class EatSpoonGesture: EatBowlGesture {
    init() { super.init(kind: BuddyGestureKind.eatSpoon, twirls: false) }
}

final class EatForkGesture: EatBowlGesture {
    init() { super.init(kind: BuddyGestureKind.eatFork, twirls: true) }
}
