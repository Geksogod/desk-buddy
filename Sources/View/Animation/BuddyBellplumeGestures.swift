import simd

/// Where a hand (reach 0) or the head of the bell mic in it (reach about 0.38) is, model space from the feet, when the
/// arm on `side` (1 left, -1 right) is turned by `raise` and `swing` and the body rolled by `roll` and lifted by `lift`.
/// Matches the rig: the arm turns about its shoulder, the torso about its pivot.
private func bellHandPoint(side: Float, raise: Float, swing: Float, roll: Float = 0, lift: Float = 0, reach: Float = 0) -> SIMD3<Float> {
    let shoulder = SIMD3<Float>(0.30 * side, 0.56, 0.03)
    let stick = simd_normalize(SIMD3<Float>(0.45 * side, -0.17, 0.88))
    let rest = SIMD3<Float>(0.37 * side, -0.37, 0.08) + stick * reach
    let arm = buddyRotation(pitch: -swing, roll: raise * side).act(rest)
    let pivot = SIMD3<Float>(0, 0.30, 0)
    return pivot + buddyRotation(roll: roll).act(shoulder + arm - pivot) + SIMD3(0, lift, 0)
}

/// Moves both arms towards (swing, raise) by `amount`, from wherever they were.
private func reach(_ p: inout BuddyPose, left: (Float, Float), right: (Float, Float), amount: Float) {
    p.armLeftSwing += (left.0 - p.armLeftSwing) * amount
    p.armLeftRaise += (left.1 - p.armLeftRaise) * amount
    p.armRightSwing += (right.0 - p.armRightSwing) * amount
    p.armRightRaise += (right.1 - p.armRightRaise) * amount
}

/// A music note to float up from `position`; the effects pick the shape and colour.
private func note(_ position: SIMD3<Float>, size: Float = 0.2) -> BuddyEffectCue {
    BuddyEffectCue(kind: BuddyEffectKind.note, position: position, size: size)
}

/// An idol dance on a beat of half a second: steps side to side pointing up with one hand then the other, claps in
/// front of its chest, twirls with its twin tails flying, and ends in a pose pointing at the sky. Its arms are short:
/// raised much past level they would hide behind its head, so they reach out to the side and forward instead.
final class IdolDanceGesture: BuddyGesture {
    let kind = BuddyGestureKind.idolDance
    let duration: Float = 6.0
    private let _beat: Float = 0.5

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0, 0.3, 5.5, 6.0)
        let bounce = abs(sin(.pi * t / _beat))
        p.lift += 0.06 * bounce * amount
        p.squash += (0.04 * bounce - 0.03) * amount
        p.tailSpread += 0.1 * bounce * amount

        // Step and point: two beats to each side.
        let steps = t.window(0.2, 0.4, 2.2, 2.4)
        let sway = sin(.pi * t / (2 * _beat))
        p.roll += 0.12 * sway * steps
        p.twist += 0.15 * sway * steps
        p.headRoll -= 0.1 * sway * steps
        p.legLeftSpread += 0.14 * max(0, sway) * steps
        p.legRightSpread += 0.14 * max(0, -sway) * steps
        let leftUp = max(0, sway), rightUp = max(0, -sway)
        reach(&p, left: (0.35 + 0.5 * leftUp, 0.3 + 1.1 * leftUp), right: (0.35 + 0.5 * rightUp, 0.3 + 1.1 * rightUp), amount: steps)

        // Claps in front of its chest, on the beat.
        let claps = t.window(2.25, 2.45, 3.2, 3.4)
        let open = abs(cos(.pi * (t - 2.3) / _beat))
        reach(&p, left: (1.2, -0.45 + 0.5 * open), right: (1.2, -0.45 + 0.5 * open), amount: claps)
        p.headPitch -= 0.05 * claps

        // A twirl, arms out, the twin tails flying.
        let spinTime = t - 3.35
        if spinTime > 0 && spinTime < 0.9 {
            p.spin += 2 * .pi * (spinTime / 0.9).smoothStep
            p.lift += 0.12 * (spinTime / 0.9).hump
        }
        let twirl = t.window(3.25, 3.45, 4.15, 4.4)
        reach(&p, left: (0.1, 1.3), right: (0.1, 1.3), amount: twirl)
        p.tailSpread += 0.5 * t.window(3.35, 3.7, 4.1, 4.6)

        // The finish: a hop into a pose, one finger to the sky.
        let pose = t.window(4.3, 4.5, 5.35, 5.8)
        p.lift += 0.14 * ((t - 4.3) / 0.35).hump
        reach(&p, left: (0.95, 1.45), right: (0.25, 0.25), amount: pose)
        p.roll -= 0.1 * pose
        p.headRoll += 0.16 * pose
        p.pitch -= 0.04 * pose
        p.legRightSpread += 0.12 * pose
    }

    func expression(at t: Float) -> String? {
        t < 5.7 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        var beat: Float = 0.3
        var index = 0
        while beat < 4.3 {
            if crossed(beat, from, to) {
                let side: Float = index % 2 == 0 ? 1 : -1
                cues.append(note(SIMD3(side * (0.85 + 0.1 * Float(index % 3)), 1.95 + 0.12 * Float(index % 2), 0.2)))
            }
            beat += 2 * _beat
            index += 1
        }
        if crossed(4.45, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0.75, 2.45, 0.3), size: 0.22))
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(1.05, 2.1, 0.3), size: 0.16))
            cues.append(note(SIMD3(-0.9, 2.0, 0.2), size: 0.24))
        }
        return cues
    }
}

/// Clasps its hands in front of it, closes its eyes and loses itself in a song only it can hear: the head sways from
/// side to side, the body bobs, a foot taps, and notes drift up beside its head.
final class ListenMusicGesture: BuddyGesture {
    let kind = BuddyGestureKind.listenMusic
    let duration: Float = 6.0

    func apply(_ p: inout BuddyPose, at t: Float) {
        let listen = t.window(0.05, 0.5, 5.3, 5.8)
        // Hands together in front, rocking with the beat.
        let rock = 0.06 * sin(t * 2 * .pi)
        reach(&p, left: (1.12 + rock, -0.42), right: (1.12 - rock, -0.42), amount: listen)
        let groove = t.window(0.5, 0.9, 5.1, 5.5)
        let sway = sin(t * .pi)
        p.headRoll += (0.14 * sway - 0.06) * groove
        p.headYaw -= 0.08 * groove
        p.roll -= 0.05 * sway * groove
        let bob = abs(sin(t * 2 * .pi))
        p.lift += 0.025 * bob * groove
        p.squash -= 0.02 * bob * groove
        p.headPitch += 0.05 * bob * groove
        // Taps its left foot on every beat.
        p.legLeftSwing += 0.22 * max(0, sin(t * 2 * .pi)) * groove
        p.tailSpread += 0.05 * bob * groove
    }

    func expression(at t: Float) -> String? {
        if t > 0.4 && t < 5.3 { return BuddyExpression.content }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        var moment: Float = 0.8
        var index = 0
        while moment < 5.0 {
            if crossed(moment, from, to) {
                let wobble = Float(index % 3) * 0.12
                cues.append(note(SIMD3(-0.8 - wobble, 1.6 + wobble, 0.15), size: 0.17 + 0.03 * Float(index % 2)))
            }
            moment += 0.65
            index += 1
        }
        return cues
    }
}

/// A bell mic pops into each hand. It holds them up beside its head and swings them from side to side in time, each
/// swing a quick jingle that sends gold chimes off the bells, then rings them hard with little hops, throws its arms
/// wide, and the bells vanish in sparkles.
final class RingBellsGesture: BuddyGesture {
    let kind = BuddyGestureKind.ringBells
    let duration: Float = 5.6

    /// The arms at a moment, for both the pose and where the chimes ring from: (swing, raise) left and right,
    /// the body's roll and lift.
    private func arms(at t: Float) -> (left: (Float, Float), right: (Float, Float), roll: Float, lift: Float, amount: Float) {
        let up = t.window(0.3, 0.75, 4.95, 5.4)
        let wave = t.window(0.75, 0.95, 2.9, 3.05)
        let sweep = sin((t - 0.75) * .pi)
        // A jingle: a quick shake of the bells on top of the slow swing.
        let jingle = 0.07 * sin(t * 9 * .pi) * wave
        let ring = t.window(2.95, 3.1, 4.5, 4.65)
        let beat = max(0, sin((t - 2.95) * 4 * .pi))
        let cheer = t.window(4.5, 4.65, 4.95, 5.3)
        let swing = 0.85 + 0.35 * beat * ring - 0.2 * cheer + jingle
        let raiseLeft = 1.2 + 0.3 * sweep * wave - 0.3 * beat * ring + 0.2 * cheer
        let raiseRight = 1.2 - 0.3 * sweep * wave - 0.3 * beat * ring + 0.2 * cheer
        let roll = 0.08 * sweep * wave
        let lift = 0.09 * abs(sin((t - 2.95) * 2 * .pi)) * ring
        return ((swing, raiseLeft), (swing, raiseRight), roll, lift, up)
    }

    func apply(_ p: inout BuddyPose, at t: Float) {
        p.bells += t.window(0.15, 0.4, 5.05, 5.35)
        let a = arms(at: t)
        reach(&p, left: a.left, right: a.right, amount: a.amount)
        p.roll += a.roll
        p.headRoll -= a.roll * 0.8
        p.lift += a.lift
        p.squash -= 0.5 * a.lift
        p.headPitch -= 0.04 * a.amount
        p.lookY += 0.2 * a.amount
        p.tailSpread += 0.6 * a.lift + 0.06 * a.amount
    }

    func expression(at t: Float) -> String? {
        t > 0.2 && t < 5.4 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        if crossed(0.3, from, to) || crossed(5.2, from, to) {
            let arm = arms(at: to)
            for side in [Float(1), -1] {
                let hand = side > 0 ? arm.left : arm.right
                cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle,
                                           position: bellHandPoint(side: side, raise: hand.1, swing: hand.0, roll: arm.roll,
                                                                   lift: arm.lift, reach: 0.3) + SIMD3(0, 0, 0.15), size: 0.16))
            }
        }
        // Chimes ring off the bells as they swing: a little burst on every jingle.
        var moment: Float = 0.85
        var index = 0
        while moment < 4.9 {
            if crossed(moment, from, to) {
                let arm = arms(at: moment)
                for side in [Float(1), -1] where (index + (side > 0 ? 0 : 1)) % 2 == 0 {
                    let hand = side > 0 ? arm.left : arm.right
                    let head = bellHandPoint(side: side, raise: hand.1, swing: hand.0, roll: arm.roll, lift: arm.lift, reach: 0.42)
                    cues.append(BuddyEffectCue(kind: BuddyEffectKind.glow, position: head + SIMD3(0, 0, 0.12), size: 0.12))
                }
            }
            moment += 0.11
            index += 1
        }
        if crossed(1.6, from, to) { cues.append(note(SIMD3(0.95, 2.2, 0.2), size: 0.2)) }
        if crossed(3.3, from, to) { cues.append(note(SIMD3(-0.95, 2.25, 0.2), size: 0.2)) }
        if crossed(4.6, from, to) { cues.append(note(SIMD3(0.0, 2.55, 0.2), size: 0.24)) }
        return cues
    }
}

/// Its bell mic pops into its right hand and it sings into it, the other hand reaching out more and more with the
/// song; the last note is held with that arm flung out high and its head back. A little bow at the end, and the mic
/// is gone.
final class SingGesture: BuddyGesture {
    let kind = BuddyGestureKind.sing
    let duration: Float = 5.2

    func apply(_ p: inout BuddyPose, at t: Float) {
        let sing = t.window(0.05, 0.4, 4.5, 4.9)
        let open = t.ramp(0.4, 2.6)
        let finish = t.window(3.5, 3.75, 4.5, 4.8)
        p.mic += t.window(0.0, 0.25, 4.85, 5.15)
        let leftRaise = 0.2 + 0.95 * open + 0.12 * sin(t * 2.6)
        reach(&p, left: (0.4 + 0.45 * open, leftRaise), right: (1.1, -0.3), amount: sing * (1 - finish))
        reach(&p, left: (0.9, 1.45), right: (1.1, -0.3), amount: finish)
        p.roll += 0.05 * sin(t * .pi) * sing * (1 - finish)
        p.headRoll -= 0.06 * sin(t * .pi) * sing
        p.headPitch -= 0.05 * sing + 0.14 * finish
        p.lift += 0.06 * finish
        p.squash += 0.04 * finish
        p.lookY += 0.4 * finish
        // A bow.
        let bow = t.window(4.6, 4.8, 4.95, 5.2)
        p.pitch += 0.22 * bow
        p.headPitch += 0.15 * bow
        p.armLeftSwing += 0.3 * bow
        p.armRightSwing += 0.3 * bow
    }

    func expression(at t: Float) -> String? {
        if t > 0.35 && t < 3.55 {
            // Syllables: the mouth opens and rounds in turn.
            return Int((t - 0.35) / 0.32) % 3 == 1 ? BuddyExpression.wow : BuddyExpression.joy
        }
        if t >= 3.55 && t < 4.55 { return BuddyExpression.joy }
        if t >= 4.55 && t < 5.1 { return BuddyExpression.content }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        var moment: Float = 0.5
        var index = 0
        while moment < 4.5 {
            let held = moment >= 3.6
            if crossed(moment, from, to) {
                let spread = Float(index % 3) * 0.1
                cues.append(note(SIMD3(-0.6 - spread, 1.15 + spread, 0.6), size: held ? 0.24 : 0.18))
            }
            moment += held ? 0.2 : 0.42
            index += 1
        }
        if crossed(4.4, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0.85, 2.3, 0.3), size: 0.2))
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(-0.95, 2.1, 0.3), size: 0.17))
        }
        return cues
    }
}

/// Crouches, then twirls round twice on its toes with its arms out, so its twin tails fly out, and stops in a pose
/// with a hand in the air.
final class TailTwirlGesture: BuddyGesture {
    let kind = BuddyGestureKind.tailTwirl
    let duration: Float = 3.4

    func apply(_ p: inout BuddyPose, at t: Float) {
        p.squash -= 0.08 * (t / 0.35).hump
        let spinTime = t - 0.35
        if spinTime > 0 && spinTime < 1.4 {
            p.spin += 4 * .pi * (spinTime / 1.4).smoothStep
        }
        let spinning = t.window(0.3, 0.5, 1.6, 1.85)
        p.lift += 0.08 * spinning
        reach(&p, left: (0.15, 1.4), right: (0.15, 1.4), amount: spinning)
        p.headPitch -= 0.08 * spinning
        p.tailSpread += 0.6 * t.window(0.45, 0.85, 1.55, 2.1)
        let pose = t.window(1.75, 1.95, 2.85, 3.3)
        reach(&p, left: (0.3, 0.3), right: (0.9, 1.45), amount: pose)
        p.roll += 0.08 * pose
        p.headRoll -= 0.15 * pose
        p.squash -= 0.06 * ((t - 1.75) / 0.25).hump
    }

    func expression(at t: Float) -> String? {
        if t > 0.3 && t < 1.8 { return BuddyExpression.content }
        if t >= 1.8 && t < 3.1 { return BuddyExpression.joy }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        if crossed(1.0, from, to) { cues.append(note(SIMD3(1.1, 1.6, 0.0), size: 0.18)) }
        if crossed(1.4, from, to) { cues.append(note(SIMD3(-1.1, 1.75, 0.0), size: 0.18)) }
        if crossed(1.85, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(-0.75, 2.35, 0.3), size: 0.2))
        }
        return cues
    }
}
