import simd

/// The arm poses the Dragon Prince holds its props in: (swing, raise). Its scroll, coin and mug were modelled where
/// these poses put them (Blender/buddy/dragon.py: SCROLL_HOLD, COIN_HOLD, MUG_HOLD), so held like this they face the
/// viewer upright.
private enum DragonHold {
    static let scroll: (Float, Float) = (0.75, 0.55)
    static let coin: (Float, Float) = (2.0, -0.3)
    static let mug: (Float, Float) = (1.25, -0.35)
}

/// Moves one arm towards (swing, raise) by `amount`, from wherever it was. `side` 1 is the left arm.
private func arm(_ p: inout BuddyPose, side: Float, to target: (Float, Float), amount: Float) {
    if side > 0 {
        p.armLeftSwing += (target.0 - p.armLeftSwing) * amount
        p.armLeftRaise += (target.1 - p.armLeftRaise) * amount
    } else {
        p.armRightSwing += (target.0 - p.armRightSwing) * amount
        p.armRightRaise += (target.1 - p.armRightRaise) * amount
    }
}

private func ember(_ position: SIMD3<Float>, size: Float = 0.12, push: SIMD3<Float> = .zero) -> BuddyEffectCue {
    var cue = BuddyEffectCue(kind: BuddyEffectKind.ember, position: position, size: size)
    cue.push = push
    return cue
}

private func sparkle(_ position: SIMD3<Float>, size: Float = 0.16) -> BuddyEffectCue {
    BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: position, size: size)
}

/// Plan: unrolls its checklist scroll in its left hand, reads it with narrowed eyes, ticks off the three goals one by
/// one with its right hand (a sparkle at each tick), then gives a satisfied nod, tail swishing.
final class PlanScrollGesture: BuddyGesture {
    let kind = BuddyGestureKind.planScroll
    let duration: Float = 6.4
    let isExact = true
    private let _ticks: [Float] = [2.0, 2.9, 3.8]
    /// The scroll's three boxes while it is held up (model space).
    private let _boxes: [SIMD3<Float>] = [SIMD3(0.62, 1.03, 0.45), SIMD3(0.62, 0.9, 0.45), SIMD3(0.62, 0.76, 0.45)]

    func apply(_ p: inout BuddyPose, at t: Float) {
        p.scroll += t.ramp(0.2, 0.6) * (1 - t.ramp(5.7, 6.0))
        let hold = t.window(0.05, 0.55, 5.6, 6.2)
        arm(&p, side: 1, to: DragonHold.scroll, amount: hold)
        // Reads it: head turned to the scroll, tipped a little.
        let read = t.window(0.5, 0.9, 4.4, 4.9)
        p.headYaw += 0.2 * read
        p.headRoll -= 0.06 * read
        p.lookX += 0.6 * read
        p.lookY += 0.15 * read
        // Ticks: the right hand comes across to each box and dabs at it.
        let ticking = t.window(1.5, 1.8, 4.2, 4.6)
        let dab = _ticks.map { ((t - $0 + 0.25) / 0.5).hump }.max() ?? 0
        let row = Float(_ticks.filter { t > $0 - 0.4 }.count)
        arm(&p, side: -1, to: (1.25 + 0.15 * dab, -0.55 - 0.05 * row + 0.08 * dab), amount: ticking)
        p.twist += 0.12 * ticking
        // Done: a nod and a smug swish of the tail.
        let done = t.window(4.4, 4.7, 5.4, 5.9)
        p.headPitch += 0.12 * ((t - 4.5) / 0.7).hump
        p.tailSwish += 0.35 * sin((t - 4.4) * 7) * done
        p.lift += 0.05 * ((t - 4.6) / 0.4).hump
    }

    func expression(at t: Float) -> String? {
        if t > 0.6 && t < 4.4 { return BuddyExpression.focus }
        if t >= 4.4 && t < 5.8 { return BuddyExpression.joy }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        for (tick, box) in zip(_ticks, _boxes) where crossed(tick, from, to) {
            cues.append(sparkle(box, size: 0.13))
        }
        if crossed(4.5, from, to) { cues.append(sparkle(SIMD3(0.9, 1.15, 0.3), size: 0.2)) }
        return cues
    }
}

/// Hoard: a gold coin from its hoard in its right hand. It holds it up and turns it to catch the light (glints),
/// bites it to check it is real gold (a chomp and a "ting"), then lifts it higher, fist on hip and chin up, bobbing
/// on its toes with its tail swishing, sparkles all round its treasure.
final class HoardCountGesture: BuddyGesture {
    let kind = BuddyGestureKind.hoardCount
    let duration: Float = 6.0
    let isExact = true
    private let _bite: Float = 2.5
    /// Where the coin is: held up beside it, and at its mouth for the bite (model space).
    private let _held = SIMD3<Float>(-0.61, 1.01, 0.6)
    private let _atMouth = SIMD3<Float>(-0.09, 0.89, 0.71)

    func apply(_ p: inout BuddyPose, at t: Float) {
        p.coin += t.ramp(0.2, 0.6) * (1 - t.ramp(5.3, 5.6))
        let hold = t.window(0.05, 0.55, 5.2, 5.8)
        // Admires it, turning it in the light.
        let turn = t.window(0.9, 1.1, 1.6, 1.8) * sin((t - 0.9) * 9)
        var target = (DragonHold.coin.0 + 0.05 * turn, DragonHold.coin.1 + 0.07 * turn)
        // The bite: up to its mouth, a chomp, and back.
        let bite = t.window(1.9, 2.25, 2.8, 3.15)
        target = (target.0 + (1.8 - target.0) * bite, target.1 + (-1.0 - target.1) * bite)
        // Then lifted higher, proud.
        let proud = t.window(3.1, 3.5, 4.9, 5.3)
        target = (target.0 + (2.12 - target.0) * proud, target.1 + (-0.36 - target.1) * proud)
        arm(&p, side: -1, to: target, amount: hold)
        let admire = t.window(0.4, 0.8, 1.8, 2.0)
        p.headYaw -= 0.2 * admire + 0.14 * bite
        p.lookX -= 0.6 * admire + 0.4 * bite
        p.lookY += 0.2 * admire
        p.headPitch += 0.1 * bite - 0.12 * proud
        p.pitch += 0.05 * bite
        p.headRoll -= 0.05 * admire
        let chomp = ((t - _bite) / 0.25).hump
        p.squash += 0.05 * chomp
        p.headPitch += 0.06 * chomp
        // Fist on hip, chest out, bobbing on its toes.
        arm(&p, side: 1, to: (-0.25, 0.45), amount: proud)
        p.pitch -= 0.06 * proud
        let bob = abs(sin((t - 3.5) * 2 * .pi / 0.8))
        let bobbing = t.window(3.5, 3.7, 4.7, 5.0)
        p.lift += 0.05 * bob * bobbing
        p.squash -= 0.025 * bob * bobbing
        p.tailSwish += 0.3 * sin(t * 6) * bobbing + 0.25 * sin((t - 0.6) * 4) * admire
        p.wingSpread += 0.3 * proud
    }

    func expression(at t: Float) -> String? {
        if t > 0.4 && t < 0.9 { return BuddyExpression.curious }
        if t >= 0.9 && t < 1.9 { return BuddyExpression.wow }
        if t >= 1.9 && t < _bite + 0.05 { return BuddyExpression.effort }
        if t >= _bite + 0.05 && t < 5.2 { return BuddyExpression.joy }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        for moment in [Float(1.0), 1.45] where crossed(moment, from, to) {
            cues.append(sparkle(_held + SIMD3(0.04 * (moment - 1.2), 0.08, 0.05), size: 0.15))
        }
        if crossed(_bite, from, to) { cues.append(sparkle(_atMouth + SIMD3(-0.08, 0.06, 0.04), size: 0.18)) }
        for (moment, offset) in [(Float(3.7), SIMD3<Float>(-0.12, 0.12, 0.1)), (4.1, SIMD3(0.1, 0.18, 0.1)),
                                 (4.5, SIMD3(-0.05, 0.3, 0.1))] where crossed(moment, from, to) {
            cues.append(sparkle(SIMD3(-0.57, 1.08, 0.56) + offset, size: 0.16))
        }
        return cues
    }
}

/// Break: a coffee break: the dragon mug in its right hand, steam curling up; it blows on it, sips twice with its eyes
/// closed, sighs happily and relaxes, its wings drooping.
final class CoffeeBreakGesture: BuddyGesture {
    let kind = BuddyGestureKind.coffeeBreak
    let duration: Float = 7.2
    let isExact = true
    private let _sips: [Float] = [2.2, 4.4]

    func apply(_ p: inout BuddyPose, at t: Float) {
        p.mug += t.ramp(0.2, 0.6) * (1 - t.ramp(6.5, 6.8))
        let hold = t.window(0.05, 0.55, 6.4, 7.0)
        var sip: Float = 0
        for start in _sips where t > start && t < start + 1.4 { sip = max(sip, t.window(start, start + 0.4, start + 1.0, start + 1.4)) }
        // Up to its mouth for each sip; the other hand cupped under the mug.
        arm(&p, side: -1, to: (DragonHold.mug.0 + 0.3 * sip, DragonHold.mug.1 - 0.12 * sip), amount: hold)
        arm(&p, side: 1, to: (1.15, -0.3), amount: hold * (1 - sip))
        p.headPitch += (0.08 - 0.12 * sip) * hold
        p.headRoll += 0.05 * sip
        let relax = t.window(1.0, 1.5, 6.2, 6.8)
        p.wingSpread -= 0.5 * relax
        p.squash -= 0.02 * relax
        // A happy sigh after each sip.
        for start in _sips where t > start + 1.3 && t < start + 2.1 {
            let sigh = (t - start - 1.3) / 0.8
            p.lift += 0.03 * sigh.hump
            p.squash += 0.03 * sigh.hump
        }
        p.tailSwish += 0.12 * sin(t * 1.8) * relax
    }

    func expression(at t: Float) -> String? {
        for start in _sips where t > start + 0.2 && t < start + 1.3 { return BuddyExpression.calm }
        if t > 0.5 && t < 6.5 { return BuddyExpression.content }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        var moment: Float = 0.7
        var index = 0
        while moment < 6.2 {
            if crossed(moment, from, to) {
                cues.append(BuddyEffectCue(kind: BuddyEffectKind.steam, position: SIMD3(-0.46 + 0.03 * Float(index % 3 - 1), 0.82, 0.6),
                                           size: 0.11))
            }
            moment += 0.55
            index += 1
        }
        return cues
    }
}

/// Proud: throws its wings out wide and gives them a flap, fists on its hips, chin up, a smug little smile and a
/// swish of its tail; sparkles glint off the gold claws.
final class WingFlareGesture: BuddyGesture {
    let kind = BuddyGestureKind.wingFlare
    let duration: Float = 4.2

    func apply(_ p: inout BuddyPose, at t: Float) {
        let flare = t.window(0.2, 0.6, 3.2, 3.9)
        p.wingSpread += 1.2 * flare
        p.wingBeat += 1.0 * t.window(0.5, 0.7, 1.6, 2.0)
        arm(&p, side: 1, to: (-0.3, 0.5), amount: flare)
        arm(&p, side: -1, to: (-0.3, 0.5), amount: flare)
        p.pitch -= 0.07 * flare
        p.headPitch -= 0.12 * flare
        p.headRoll += 0.08 * flare
        p.lift += 0.08 * ((t - 0.3) / 0.5).hump
        p.squash += 0.04 * ((t - 0.2) / 0.3).hump - 0.03 * flare
        p.tailSwish += 0.45 * sin((t - 1.5) * 5) * t.window(1.5, 1.8, 3.0, 3.5)
        p.lookY += 0.2 * flare
    }

    func expression(at t: Float) -> String? {
        if t > 0.3 && t < 3.6 { return t < 1.6 ? BuddyExpression.joy : BuddyExpression.smile }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        if crossed(0.7, from, to) {
            cues.append(sparkle(SIMD3(1.25, 1.45, 0.0), size: 0.2))
            cues.append(sparkle(SIMD3(-1.25, 1.45, 0.0), size: 0.2))
        }
        if crossed(1.6, from, to) { cues.append(sparkle(SIMD3(0.0, 2.45, 0.3), size: 0.18)) }
        return cues
    }
}

/// Fire Breath: glares, furious, draws a huge breath, leaning back and swelling up with its wings rising, then lunges
/// and roars a long blast of fire off to one side, wings flared and tail lashing, and finishes with a grumpy huff of
/// smoke from its nostrils.
final class FireBreathGesture: BuddyGesture {
    let kind = BuddyGestureKind.fireBreath
    let duration: Float = 4.6
    private let _blastStart: Float = 1.45
    private let _blastEnd: Float = 2.85
    /// Where the fire leaves its mouth with the head turned and thrust forward, and which way it blasts.
    private let _mouth = SIMD3<Float>(-0.22, 0.98, 0.7)
    private let _aim = SIMD3<Float>(-2.6, 0.05, 1.0)

    func apply(_ p: inout BuddyPose, at t: Float) {
        // A low, glowering crouch.
        let glare = t.window(0.0, 0.35, 0.55, 0.8)
        p.headPitch += 0.14 * glare
        p.pitch += 0.05 * glare
        p.squash -= 0.04 * glare
        // The breath: rears back and swells, fists clenched by its sides, wings lifting.
        let inhale = t.window(0.5, 1.3, 1.35, 1.5)
        p.pitch -= 0.14 * inhale
        p.headPitch -= 0.24 * inhale
        p.headSquash += 0.08 * inhale
        p.squash += 0.07 * inhale
        p.wingSpread += 0.45 * inhale
        arm(&p, side: 1, to: (0.25, 0.35), amount: inhale)
        arm(&p, side: -1, to: (0.25, 0.35), amount: inhale)
        // The blast: lunges with its head turned, roaring, the whole body shaking with it.
        let blast = t.window(_blastStart - 0.12, _blastStart + 0.05, _blastEnd - 0.1, _blastEnd + 0.25)
        let shake = blast * sin(t * 55)
        p.pitch += 0.12 * blast
        p.headPitch += 0.06 * blast + 0.02 * shake
        p.headYaw -= 0.55 * blast
        p.headRoll -= 0.08 * blast + 0.015 * shake
        p.twist -= 0.18 * blast
        p.lookX -= 0.6 * blast
        p.squash -= 0.05 * blast
        p.wingSpread += 1.0 * blast
        p.wingBeat += 0.3 * blast
        p.tailSwish += 0.7 * blast * sin(t * 9)
        arm(&p, side: 1, to: (0.55, 0.15), amount: blast)
        arm(&p, side: -1, to: (0.55, 0.15), amount: blast)
        // The huff: a sharp little snort, then settles back, still cross.
        let huff = ((t - 3.35) / 0.35).hump
        p.headPitch += 0.12 * huff
        p.squash -= 0.04 * huff
        p.headRoll += 0.06 * t.window(3.2, 3.5, 4.1, 4.5)
    }

    func expression(at t: Float) -> String? {
        if t < 0.55 { return BuddyExpression.angry }
        if t < _blastStart - 0.05 { return BuddyExpression.effort }
        if t < _blastEnd + 0.15 { return BuddyExpression.angry }
        return t < 4.4 ? BuddyExpression.angry : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        // A steady stream of flame, a tongue every 30 ms, spraying a little and swelling to full strength.
        let step: Float = 0.03
        var moment = (max(from, _blastStart) / step).rounded(.up) * step
        while moment < to && moment <= _blastEnd {
            let index = Int((moment / step).rounded())
            let strength = min(1, (moment - _blastStart) / 0.2 + 0.4) * min(1, (_blastEnd - moment) / 0.25 + 0.3)
            let wobble = sin(moment * 23)
            var flame = BuddyEffectCue(kind: BuddyEffectKind.flame, position: _mouth, size: 0.2 + 0.14 * strength)
            flame.push = _aim * (0.75 + 0.25 * strength) + SIMD3(0, 0.3 * wobble, 0.35 * cos(moment * 17))
            cues.append(flame)
            if index % 4 == 0 {
                cues.append(ember(_mouth, size: 0.08, push: _aim * 0.9 + SIMD3(0, 0.5 * wobble + 0.3, 0)))
            }
            moment += step
        }
        // Smoke curling from its nostrils as the fire dies, then the huff.
        for (moment, count) in [(_blastEnd + 0.1, 2), (_blastEnd + 0.35, 2), (Float(3.35), 3)] where crossed(moment, from, to) {
            for k in 0..<count {
                let side: Float = k % 2 == 0 ? 1 : -1
                var puff = BuddyEffectCue(kind: BuddyEffectKind.smoke, position: SIMD3(0.1 * side, 1.0, 0.8), size: 2.2)
                puff.push = SIMD3(1.7 * side, -0.3, 0.6)
                cues.append(puff)
            }
        }
        return cues
    }
}
