import simd

/// Something the effects layer should spawn at a moment of a gesture.
struct BuddyEffectCue {
    let kind: String
    /// Model space, relative to the figure's feet.
    let position: SIMD3<Float>
    let size: Float
    /// The gesture is being done the other way round: effects that follow a path mirror it too.
    var isMirrored = false
    /// The gesture's speed: effects that follow a path keep time with it.
    var tempo: Float = 1
    /// A push on top of the effect's own drift (embers snorted out forwards), units per second.
    var push: SIMD3<Float> = .zero
}

/// Kinds of effects.
struct BuddyEffectKind {
    static let sparkle = "sparkle"
    static let heart = "heart"
    static let confetti = "confetti"
    static let question = "question"
    static let sleepy = "sleepy"
    static let sleepyBig = "sleepyBig"
    static let sweat = "sweat"
    /// A raindrop falling onto its head.
    static let rain = "rain"
    /// A snowflake drifting down past it.
    static let snow = "snow"
    /// Three little stars circling above its head after a hard fall.
    static let dizzy = "dizzy"
    /// Forest fairy: a leaf drifting down along `BuddyLeafFlight` into the hands at the cue's position.
    static let leaf = "leaf"
    /// Forest fairy: a handful of daisy petals tossed up, fluttering down.
    static let petals = "petals"
    /// Forest fairy: a speck of golden fairy dust, drifting down.
    static let pollen = "pollen"
    /// Forest fairy: a butterfly flitting along `BuddyButterflyFlight` around the cue's position (the head).
    static let butterfly = "butterfly"
    /// Bellplume: a music note floating up, swaying, in gold, coral or pink.
    static let note = "note"
    /// Bellplume: a gold chime sparkling off a ringing bell.
    static let glow = "glow"
    /// Dragon Prince: a spark of crimson, orange or gold drifting up and fading.
    static let ember = "ember"
    /// Dragon Prince: a wisp of steam curling up off its coffee.
    static let steam = "steam"
    /// Dragon Prince: a tongue of fire breathed out along the cue's push, swelling, rising and fading.
    static let flame = "flame"
    /// Dragon Prince: a puff of dark smoke from its nostrils after breathing fire.
    static let smoke = "smoke"
    /// An exclamation mark over its head: it found something, it noticed something.
    static let exclaim = "exclaim"
    /// A throbbing anger mark over its head: cross.
    static let anger = "anger"
    /// A light bulb over its head: an idea.
    static let idea = "idea"

    private init() {}
}

/// A short movement laid over whatever the body is doing. It eases in and out by itself.
protocol BuddyGesture: AnyObject {
    var kind: String { get }
    var duration: Float { get }
    func apply(_ pose: inout BuddyPose, at t: Float)
    func expression(at t: Float) -> String?
    /// Effects that start between `from` (exclusive) and `to` (inclusive).
    func cues(from: Float, to: Float) -> [BuddyEffectCue]
    /// Done exactly as made, never mirrored, bigger or quicker: what it holds must meet its mouth.
    var isExact: Bool { get }
}

extension BuddyGesture {
    func cues(from: Float, to: Float) -> [BuddyEffectCue] { [] }
    var isExact: Bool { false }

    func crossed(_ moment: Float, _ from: Float, _ to: Float) -> Bool {
        from < moment && moment <= to
    }
}

final class WaveGesture: BuddyGesture {
    let kind = BuddyGestureKind.wave
    let duration: Float = 2.1

    func apply(_ p: inout BuddyPose, at t: Float) {
        let up = ((t - 0.08) / 0.32).overshoot.clamped01 * (1 - t.ramp(1.6, 2.0))
        p.lift += 0.09 * ((t - 0.12) / 0.3).hump
        p.squash -= 0.05 * (t / 0.14).hump
        // Out to the side and forward, like the still: raised higher, the short arm would hide behind the head.
        p.armLeftRaise = p.armLeftRaise * (1 - up) + (1.2 + 0.28 * sin((t - 0.3) * 13)) * up
        p.armLeftSwing = p.armLeftSwing * (1 - up) + (0.85 + 0.12 * sin((t - 0.3) * 13 + 0.8)) * up
        p.headRoll -= 0.14 * up
        p.roll -= 0.05 * up
    }

    func expression(at t: Float) -> String? {
        t > 0.12 && t < 1.85 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        [0.45, 0.85, 1.25].filter { crossed($0, from, to) }.enumerated().map { index, _ in
            BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0.95 + Float(index) * 0.12, 1.75 + Float(index % 2) * 0.2, 0.3), size: 0.16)
        }
    }
}

final class GiggleGesture: BuddyGesture {
    let kind = BuddyGestureKind.giggle
    let duration: Float = 1.1

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0, 0.08, 0.75, 1.1)
        p.roll += 0.05 * sin(t * 38) * amount
        p.headRoll += 0.09 * sin(t * 19) * amount
        p.squash += 0.035 * sin(t * 30) * amount
        p.armLeftRaise += 0.25 * amount
        p.armRightRaise += 0.25 * amount
        p.armLeftSwing += 0.5 * amount
        p.armRightSwing += 0.5 * amount
        p.headPitch += 0.06 * amount
    }

    func expression(at t: Float) -> String? {
        t < 0.95 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        crossed(0.15, from, to) ? [BuddyEffectCue(kind: BuddyEffectKind.heart, position: SIMD3(0.55, 2.05, 0.3), size: 0.22)] : []
    }
}

final class CelebrateGesture: BuddyGesture {
    let kind = BuddyGestureKind.celebrate
    let duration: Float = 2.5

    func apply(_ p: inout BuddyPose, at t: Float) {
        let arms = t.window(0.12, 0.35, 2.0, 2.4)
        p.armLeftRaise += (1.25 + 0.22 * sin(t * 14)) * arms
        p.armRightRaise += (1.25 - 0.22 * sin(t * 14)) * arms
        p.armLeftSwing += 0.8 * arms
        p.armRightSwing += 0.8 * arms
        p.headPitch -= 0.08 * arms
        for (start, spin) in [(Float(0.0), Float(0)), (Float(0.85), Float(1))] {
            let u = t - start
            if u >= 0 && u < 0.2 {
                p.squash -= 0.22 * (u / 0.2).smoothStep
                p.pitch += 0.08 * (u / 0.2).smoothStep
            } else if u >= 0.2 && u < 0.7 {
                let air = (u - 0.2) / 0.5
                p.lift += 0.5 * sin(air * .pi)
                p.squash += 0.1 * (1 - air)
                p.legLeftSpread += 0.25
                p.legRightSpread += 0.25
                p.spin += spin * 2 * .pi * air.smoothStep
            } else if u >= 0.7 && u < 0.85 {
                p.squash -= 0.2 * (1 - ((u - 0.7) / 0.15).overshoot)
            }
        }
    }

    func expression(at t: Float) -> String? {
        t < 2.2 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        if crossed(0.25, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.confetti, position: SIMD3(0, 2.0, 0.2), size: 1)) }
        for (index, moment) in [Float(1.0), 1.3, 1.6].enumerated() where crossed(moment, from, to) {
            let side: Float = index % 2 == 0 ? 1 : -1
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(side * 0.95, 1.6 + Float(index) * 0.2, 0.3), size: 0.2))
        }
        return cues
    }
}

final class YawnGesture: BuddyGesture {
    let kind = BuddyGestureKind.yawn
    let duration: Float = 2.6

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0.15, 0.85, 1.55, 2.3)
        p.armLeftRaise += 1.25 * amount
        p.armRightRaise += 1.25 * amount
        p.armLeftSwing += 0.75 * amount
        p.armRightSwing += 0.75 * amount
        p.squash += 0.06 * amount
        p.headPitch -= 0.26 * amount
        p.lift += 0.02 * amount
    }

    func expression(at t: Float) -> String? {
        if t < 0.25 || t > 2.2 { return nil }
        return t > 0.5 && t < 1.75 ? BuddyExpression.yawn : BuddyExpression.calm
    }
}

final class LookAroundGesture: BuddyGesture {
    let kind = BuddyGestureKind.lookAround
    let duration: Float = 3.2

    func apply(_ p: inout BuddyPose, at t: Float) {
        let left = t.window(0.15, 0.5, 1.05, 1.4)
        let right = t.window(1.3, 1.7, 2.35, 2.75)
        p.headYaw += 0.5 * left - 0.5 * right
        p.headPitch -= 0.08 * (left + right)
        p.twist += 0.15 * (left - right)
        let leadLeft = t.window(0.05, 0.25, 1.0, 1.25)
        let leadRight = t.window(1.2, 1.4, 2.3, 2.55)
        p.lookX += 0.8 * leadLeft - 0.8 * leadRight
        p.lookY += 0.2 * (leadLeft + leadRight)
        if abs(t - 1.32) < 0.08 { p.eyeOpen = min(p.eyeOpen, abs(t - 1.32) / 0.08) }
    }

    func expression(at t: Float) -> String? { nil }
}

final class ThinkGesture: BuddyGesture {
    let kind = BuddyGestureKind.think
    let duration: Float = 3.4

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0.0, 0.45, 2.8, 3.35)
        p.armRightSwing = p.armRightSwing * (1 - amount) + 1.35 * amount
        p.armRightRaise = p.armRightRaise * (1 - amount) - 0.45 * amount
        p.headRoll += 0.13 * amount
        p.headPitch -= 0.07 * amount
        p.headYaw += (0.22 * t.window(0.6, 1.0, 1.8, 2.2) - 0.12 * t.window(2.0, 2.3, 2.6, 2.9)) * amount
        p.lookY += 0.5 * amount
        p.lookX += 0.35 * amount
    }

    func expression(at t: Float) -> String? {
        t > 0.25 && t < 3.0 ? BuddyExpression.think : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        crossed(0.5, from, to) ? [BuddyEffectCue(kind: BuddyEffectKind.question, position: SIMD3(0.5, 2.55, 0.3), size: 1)] : []
    }
}

final class DanceGesture: BuddyGesture {
    let kind = BuddyGestureKind.dance
    let duration: Float = 4.0

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0, 0.3, 3.6, 4.0)
        let beat = t.wave(1.0)
        let bounce = abs(t.wave(1.0, 0.25))
        p.roll += 0.14 * beat * amount
        p.headRoll -= 0.12 * beat * amount
        p.lift += 0.07 * bounce * amount
        p.squash += (0.045 * bounce - 0.03) * amount
        p.armLeftRaise += (0.7 + 0.5 * max(0, beat)) * amount
        p.armRightRaise += (0.7 + 0.5 * max(0, -beat)) * amount
        p.armLeftSwing += 0.6 * amount
        p.armRightSwing += 0.6 * amount
        p.legLeftSpread += 0.12 * amount
        p.legRightSpread += 0.12 * amount
        p.legLeftSwing += 0.2 * beat * amount
        p.legRightSwing -= 0.2 * beat * amount
        let spinTime = t - 2.0
        if spinTime > 0 && spinTime < 0.8 {
            p.spin += 2 * .pi * (spinTime / 0.8).smoothStep
            p.lift += 0.15 * (spinTime / 0.8).hump
        }
    }

    func expression(at t: Float) -> String? {
        t < 3.8 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        crossed(2.4, from, to) ? [BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0.9, 2.0, 0.3), size: 0.22)] : []
    }
}

final class StartleGesture: BuddyGesture {
    let kind = BuddyGestureKind.startle
    let duration: Float = 0.9

    func apply(_ p: inout BuddyPose, at t: Float) {
        let jump = (t / 0.3).hump
        let settle = 1 - t.ramp(0.3, 0.8)
        p.lift += 0.22 * jump
        p.squash += 0.1 * jump
        p.armLeftRaise += 0.9 * settle
        p.armRightRaise += 0.9 * settle
        p.headPitch -= 0.1 * settle
        p.pitch -= 0.08 * settle
    }

    func expression(at t: Float) -> String? {
        t < 0.55 ? BuddyExpression.wow : nil
    }
}

final class PettedGesture: BuddyGesture {
    let kind = BuddyGestureKind.petted
    let duration: Float = 1.8

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0, 0.2, 1.3, 1.8)
        p.headRoll += (0.14 + 0.05 * sin(t * 9)) * amount
        p.headPitch += 0.08 * amount
        p.squash += 0.03 * sin(t * 12) * amount - 0.03 * amount
        p.roll += 0.04 * sin(t * 6) * amount
        p.armLeftSwing += 0.3 * amount
        p.armRightSwing += 0.3 * amount
    }

    func expression(at t: Float) -> String? {
        t < 1.6 ? BuddyExpression.content : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        [0.1, 0.55, 1.0].enumerated().compactMap { index, moment in
            crossed(moment, from, to) ? BuddyEffectCue(kind: BuddyEffectKind.heart, position: SIMD3(0.45 - Float(index) * 0.4, 2.1, 0.3), size: 0.2) : nil
        }
    }
}

final class NodGesture: BuddyGesture {
    let kind = BuddyGestureKind.nod
    let duration: Float = 0.7

    func apply(_ p: inout BuddyPose, at t: Float) {
        p.headPitch += 0.16 * (t / 0.3).hump + 0.1 * ((t - 0.3) / 0.3).hump
    }

    func expression(at t: Float) -> String? {
        BuddyExpression.content
    }
}

final class StretchGesture: BuddyGesture {
    let kind = BuddyGestureKind.stretch
    let duration: Float = 2.4

    func apply(_ p: inout BuddyPose, at t: Float) {
        let up = t.window(0.1, 0.6, 1.8, 2.3)
        let bend = t.window(0.6, 0.95, 1.05, 1.4) - t.window(1.2, 1.5, 1.6, 1.9)
        p.armLeftRaise += 1.3 * up
        p.armRightRaise += 1.3 * up
        p.armLeftSwing += 0.7 * up
        p.armRightSwing += 0.7 * up
        p.squash += 0.07 * up
        p.roll += 0.16 * bend
        p.headRoll += 0.1 * bend
    }

    func expression(at t: Float) -> String? {
        t > 0.3 && t < 2.0 ? BuddyExpression.content : nil
    }
}

/// Cold: arms wrapped around itself, hunched, trembling.
final class ShiverGesture: BuddyGesture {
    let kind = BuddyGestureKind.shiver
    let duration: Float = 2.2

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0, 0.25, 1.8, 2.2)
        let tremble = sin(t * 58) * (0.6 + 0.4 * sin(t * 7))
        p.armLeftSwing += (1.0 - p.armLeftSwing) * amount
        p.armLeftRaise += (-0.36 - p.armLeftRaise) * amount
        p.armRightSwing += (1.0 - p.armRightSwing) * amount
        p.armRightRaise += (-0.36 - p.armRightRaise) * amount
        p.roll += 0.022 * tremble * amount
        p.headRoll -= 0.03 * tremble * amount
        p.squash -= (0.04 + 0.012 * tremble) * amount
        p.headPitch += 0.09 * amount
    }

    func expression(at t: Float) -> String? {
        t > 0.15 && t < 1.9 ? BuddyExpression.effort : nil
    }
}

/// Hot: fans its face with one hand, a drop of sweat flying off.
final class FanGesture: BuddyGesture {
    let kind = BuddyGestureKind.fan
    let duration: Float = 2.4

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0, 0.3, 1.9, 2.4)
        // The hand up beside the face, flapping.
        p.armRightRaise += (1.35 + 0.22 * sin(t * 20) - p.armRightRaise) * amount
        p.armRightSwing += (1.45 + 0.12 * sin(t * 20 + 1) - p.armRightSwing) * amount
        p.headRoll += 0.1 * amount
        p.headYaw -= 0.12 * amount
        p.squash -= 0.02 * amount
    }

    func expression(at t: Float) -> String? {
        t > 0.2 && t < 2.1 ? BuddyExpression.calm : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        crossed(0.5, from, to) ? [BuddyEffectCue(kind: BuddyEffectKind.sweat, position: SIMD3(-0.55, 1.6, 0.35), size: 1)] : []
    }
}

/// Tired: the eyes close, the head sinks, and with a jerk it is awake again.
final class DozeGesture: BuddyGesture {
    let kind = BuddyGestureKind.doze
    let duration: Float = 3.2

    func apply(_ p: inout BuddyPose, at t: Float) {
        let sink = t.ramp(0.2, 1.9) * (1 - t.ramp(2.0, 2.15))
        let jolt = ((t - 2.0) / 0.35).hump
        p.headPitch += 0.34 * sink - 0.1 * jolt
        p.headRoll += 0.08 * sink
        p.squash -= 0.04 * sink
        p.armLeftRaise -= 0.05 * sink
        p.armRightRaise -= 0.05 * sink
        p.lift += 0.07 * jolt
        p.armLeftRaise += 0.5 * jolt
        p.armRightRaise += 0.5 * jolt
        if t < 2.0 { p.eyeOpen = min(p.eyeOpen, 1 - t.ramp(0.3, 1.1)) }
    }

    func expression(at t: Float) -> String? {
        if t > 1.0 && t < 2.0 { return BuddyExpression.calm }
        if t >= 2.0 && t < 2.55 { return BuddyExpression.wow }
        return nil
    }
}

/// Tips its head to one side, eyes up, curious about something.
final class TiltGesture: BuddyGesture {
    let kind = BuddyGestureKind.tilt
    let duration: Float = 1.9

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0, 0.3, 1.4, 1.9)
        // The head goes over in a quick little tip with an overshoot, then holds.
        let tip = ((t - 0.02) / 0.32).overshoot.clamped01 * (1 - t.ramp(1.4, 1.9))
        p.headRoll += 0.3 * tip
        p.headYaw += 0.1 * amount
        p.headPitch -= 0.04 * amount
        p.roll += 0.03 * amount
        p.lookY += 0.3 * amount
        p.lookX -= 0.2 * amount
    }

    func expression(at t: Float) -> String? {
        t > 0.1 && t < 1.6 ? BuddyExpression.curious : nil
    }
}

/// Looks back over its shoulder, as if it heard something behind it.
final class PeekGesture: BuddyGesture {
    let kind = BuddyGestureKind.peek
    let duration: Float = 2.3

    func apply(_ p: inout BuddyPose, at t: Float) {
        let turn = t.window(0.1, 0.55, 1.5, 2.0)
        let lead = t.window(0.0, 0.25, 1.45, 1.8)
        p.twist += 0.32 * turn
        p.headYaw += 0.7 * turn
        p.headRoll -= 0.06 * turn
        p.roll -= 0.03 * turn
        p.lookX += 0.9 * lead
        p.armLeftSwing -= 0.12 * turn
        p.armRightSwing += 0.12 * turn
    }

    func expression(at t: Float) -> String? {
        t > 0.3 && t < 1.7 ? BuddyExpression.curious : nil
    }
}

/// Claps its little hands four times, bouncing along.
final class ClapGesture: BuddyGesture {
    let kind = BuddyGestureKind.clap
    let duration: Float = 1.9
    private let _claps: [Float] = [0.42, 0.7, 0.98, 1.26]

    func apply(_ p: inout BuddyPose, at t: Float) {
        let amount = t.window(0, 0.3, 1.45, 1.85)
        let beat = 0.5 + 0.5 * cos((t - 0.42) * 2 * .pi / 0.28)
        let open = t < 0.3 ? 1 : 1 - beat
        p.armLeftSwing += (1.15 - p.armLeftSwing) * amount
        p.armRightSwing += (1.15 - p.armRightSwing) * amount
        p.armLeftRaise += (-0.5 + 0.45 * open - p.armLeftRaise) * amount
        p.armRightRaise += (-0.5 + 0.45 * open - p.armRightRaise) * amount
        p.lift += 0.03 * beat * amount
        p.squash -= 0.02 * beat * amount
        p.headPitch -= 0.05 * amount
    }

    func expression(at t: Float) -> String? {
        t > 0.2 && t < 1.7 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        _claps.enumerated().compactMap { index, moment in
            crossed(moment, from, to)
                ? BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3((index % 2 == 0 ? 0.35 : -0.35), 0.75 + Float(index) * 0.06, 1.0), size: 0.13)
                : nil
        }
    }
}

/// A couple of happy bounces on the spot, arms flung up at the top of each.
final class BounceGesture: BuddyGesture {
    let kind = BuddyGestureKind.bounce
    let duration: Float = 1.45

    func apply(_ p: inout BuddyPose, at t: Float) {
        for start in [Float(0.05), 0.65] {
            let u = t - start
            if u >= 0 && u < 0.12 {
                p.squash -= 0.14 * (u / 0.12).hump
            } else if u >= 0.12 && u < 0.52 {
                let air = (u - 0.12) / 0.4
                p.lift += 0.24 * air.hump
                p.squash += 0.07 * (1 - air)
                p.armLeftRaise += 0.9 * air.hump
                p.armRightRaise += 0.9 * air.hump
                p.legLeftSwing += 0.25 * air.hump
                p.legRightSwing -= 0.1 * air.hump
            } else if u >= 0.52 && u < 0.62 {
                p.squash -= 0.1 * ((u - 0.52) / 0.1).hump
            }
        }
        p.headRoll += 0.08 * sin(t * 9) * t.window(0, 0.1, 1.2, 1.45)
    }

    func expression(at t: Float) -> String? {
        t < 1.3 ? BuddyExpression.joy : nil
    }
}

/// Ah... ah... (breathing in, head back, eyes screwing shut) ...choo! (snaps forward, a little spray of sparkle).
final class SneezeGesture: BuddyGesture {
    let kind = BuddyGestureKind.sneeze
    let duration: Float = 1.9

    func apply(_ p: inout BuddyPose, at t: Float) {
        let build = t.ramp(0.05, 0.85) * (1 - t.ramp(0.85, 0.92))
        let snap = ((t - 0.85) / 0.35).hump
        let after = t.window(1.1, 1.25, 1.5, 1.9)
        p.headPitch += -0.24 * build + 0.36 * snap
        p.pitch += -0.05 * build + 0.14 * snap
        p.squash += 0.05 * build - 0.15 * snap
        p.armLeftRaise += 0.15 * build
        p.armRightRaise += 0.15 * build
        p.armLeftSwing += 0.45 * snap
        p.armRightSwing += 0.45 * snap
        p.headYaw += 0.12 * sin((t - 1.1) * 30) * after
        if t < 0.85 { p.eyeOpen = min(p.eyeOpen, 1 - 0.6 * t.ramp(0.3, 0.8)) }
    }

    func expression(at t: Float) -> String? {
        if t > 0.35 && t < 0.86 { return BuddyExpression.yawn }
        if t >= 0.86 && t < 1.15 { return BuddyExpression.effort }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        guard crossed(0.9, from, to) else { return [] }
        return [(-0.25, 1.35), (0.05, 1.5), (0.3, 1.3)].map { x, y in
            BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(Float(x), Float(y), 1.0), size: 0.11)
        }
    }
}
