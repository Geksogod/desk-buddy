import simd

/// The path of a leaf drifting down into the buddy's hands: swaying side to side and see-sawing as it falls.
/// The gesture that watches it and the effect that draws it share it, so the eyes and the leaf agree.
struct BuddyLeafFlight {
    let duration: Float = 2.6

    /// Where the leaf is `t` seconds after it starts, from the point where it is caught.
    func offset(at t: Float) -> SIMD3<Float> {
        let u = (t / duration).clamped01
        let left = 1 - u
        let sway = 0.55 * sin(u * 2 * .pi * 1.25) * pow(left, 0.6) + 0.6 * left * left
        return SIMD3(sway, 3.0 * pow(left, 1.15), 0.12 * sin(u * 7) * left)
    }

    /// Its see-saw turn in radians, in step with the sway.
    func tilt(at t: Float) -> Float {
        let u = (t / duration).clamped01
        return 0.65 * cos(u * 2 * .pi * 1.25) * (1 - u)
    }
}

/// The path of the butterfly that visits the buddy, from the middle of its head: it flies in from high on one side,
/// goes once round the head (in front, across, behind), lands on the nose for a moment, and flies off the other way.
struct BuddyButterflyFlight {
    let duration: Float = 5.2
    /// When it touches the nose.
    let boop: Float = 3.9
    private let _arrive: Float = 1.1
    private let _round: Float = 3.5
    private let _leave: Float = 4.15
    private let _orbitStart = SIMD3<Float>(0.95, 0.5, 0)
    private let _nose = SIMD3<Float>(0, -0.17, 0.86)

    func offset(at t: Float) -> SIMD3<Float> {
        let flutter = SIMD3<Float>(0, 0.06 * sin(t * 9), 0.03 * sin(t * 5))
        if t < _arrive {
            let u = (t / _arrive).smoothStep
            return SIMD3(2.3, 1.25, 0.6) + (_orbitStart - SIMD3(2.3, 1.25, 0.6)) * u + flutter * (1 - u)
        }
        if t < _round {
            let a = (t - _arrive) / (_round - _arrive) * 2 * .pi
            return SIMD3(0.95 * cos(a), 0.5 + 0.18 * sin(2 * a), 0.8 * sin(a)) + flutter * sin(a / 2)
        }
        if t < _leave {
            let u = ((t - _round) / (boop - _round)).smoothStep
            return _orbitStart + (_nose - _orbitStart) * u + SIMD3(0, 0.03 * sin(t * 14), 0) * (1 - u)
        }
        let u = ((t - _leave) / (duration - _leave)).clamped01
        return _nose + (SIMD3(-2.5, 1.9, 0.4) - _nose) * (u * u) + flutter * u
    }
}

/// Eyes and head turned to follow something at `point` (model space, from the feet), laid onto a pose.
private func follow(_ p: inout BuddyPose, _ point: SIMD3<Float>, amount: Float) {
    let dx = point.x
    let dy = point.y - 1.3
    p.lookX += max(-1, min(1, dx / 1.1)) * amount
    p.lookY += max(-1, min(1, dy / 1.3)) * amount
    p.headYaw += max(-0.5, min(0.5, dx * 0.3)) * amount
    // Looking up tips the head back (negative pitch), looking down nods it.
    p.headPitch += max(-0.3, min(0.18, -dy * 0.14)) * amount
}

/// Rises on its wings, hovers a moment with its legs dangling and arms out, and floats back down.
final class FlutterGesture: BuddyGesture {
    let kind = BuddyGestureKind.flutter
    let duration: Float = 3.6

    func apply(_ p: inout BuddyPose, at t: Float) {
        let up = t.window(0.18, 1.0, 2.55, 3.3)
        let wings = t.window(0.02, 0.2, 3.15, 3.5)
        p.squash -= 0.1 * (t / 0.22).hump + 0.08 * ((t - 3.25) / 0.3).hump
        p.lift += 0.6 * up + 0.05 * sin(t * 6.5) * up
        p.wingBeat += wings
        p.wingSpread += 0.35 * up
        p.legLeftSwing += (-0.28 + 0.16 * sin(t * 5)) * up
        p.legRightSwing += (-0.14 - 0.16 * sin(t * 5)) * up
        p.legLeftSpread -= 0.05 * up
        p.armLeftRaise += (0.55 + 0.12 * sin(t * 6.5)) * up
        p.armRightRaise += (0.55 + 0.12 * sin(t * 6.5 + 1)) * up
        p.armLeftSwing += 0.2 * up
        p.armRightSwing += 0.2 * up
        p.pitch -= 0.04 * up
        p.headPitch -= 0.08 * up
        p.roll += 0.04 * sin(t * 2.4) * up
    }

    func expression(at t: Float) -> String? {
        t > 0.25 && t < 3.25 ? BuddyExpression.joy : nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        [0.7, 1.05, 1.4, 1.75, 2.1, 2.45].enumerated().compactMap { index, moment in
            crossed(moment, from, to)
                ? BuddyEffectCue(kind: BuddyEffectKind.pollen, position: SIMD3(index % 2 == 0 ? 0.3 : -0.35, 0.55, 0.2), size: 0.11)
                : nil
        }
    }
}

/// A leaf drifts down from above. It spots it, follows it all the way with its eyes and head, holds out its hands,
/// catches it, and shows it off before it vanishes in a twinkle.
final class CatchLeafGesture: BuddyGesture {
    let kind = BuddyGestureKind.catchLeaf
    let duration: Float = 4.4
    private let _flight = BuddyLeafFlight()
    private let _start: Float = 0.05
    /// In front of the chest, where the hands meet.
    private let _catchPoint = SIMD3<Float>(0, 0.55, 0.8)
    private var caught: Float { _start + _flight.duration }

    func apply(_ p: inout BuddyPose, at t: Float) {
        let watching = t.window(0.1, 0.5, caught - 0.1, caught + 0.4)
        follow(&p, _catchPoint + _flight.offset(at: t - _start), amount: watching)
        // Hands out and ready, then closing round the leaf and holding it up.
        let ready = t.window(caught - 1.0, caught - 0.35, caught, caught + 0.15)
        let hold = t.window(caught - 0.1, caught + 0.05, caught + 1.0, caught + 1.5)
        p.armLeftSwing += (1.0 - p.armLeftSwing) * ready + (1.15 - p.armLeftSwing) * hold
        p.armRightSwing += (1.0 - p.armRightSwing) * ready + (1.15 - p.armRightSwing) * hold
        p.armLeftRaise += (0.3 - p.armLeftRaise) * ready + (-0.3 - p.armLeftRaise) * hold
        p.armRightRaise += (0.3 - p.armRightRaise) * ready + (-0.3 - p.armRightRaise) * hold
        p.pitch += 0.06 * ready
        // A happy little bounce on catching it, then looking down at it.
        p.squash -= 0.07 * ((t - caught) / 0.25).hump
        p.lift += 0.07 * ((t - caught - 0.15) / 0.35).hump
        p.headPitch += 0.12 * hold
        p.lookY -= 0.5 * hold
        p.headRoll += 0.08 * hold
    }

    func expression(at t: Float) -> String? {
        if t > 0.1 && t < 0.55 { return BuddyExpression.wow }
        if t >= 0.55 && t < caught - 0.05 { return BuddyExpression.curious }
        if t >= caught - 0.05 && t < caught + 1.4 { return BuddyExpression.joy }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        if crossed(_start, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.leaf, position: _catchPoint, size: 0.95)) }
        if crossed(caught + 0.02, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: _catchPoint + SIMD3(0.35, 0.3, 0.1), size: 0.14))
        }
        if crossed(caught + 1.0, from, to) {
            for (x, y) in [(Float(-0.25), Float(0.15)), (0.25, 0.25), (0, 0.4)] {
                cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: _catchPoint + SIMD3(x, y, 0.1), size: 0.15))
            }
        }
        return cues
    }
}

/// A butterfly comes to visit: it watches it fly in and once round its head (turning to keep it in sight), looks down
/// at the tip of its nose in delight when it lands there, and waves goodbye as it flies away.
final class ButterflyGesture: BuddyGesture {
    let kind = BuddyGestureKind.butterfly
    let duration: Float = 5.5
    private let _flight = BuddyButterflyFlight()
    private let _start: Float = 0.05
    private let _head = SIMD3<Float>(0, 1.3, 0)

    func apply(_ p: inout BuddyPose, at t: Float) {
        let u = t - _start
        let where_ = _head + _flight.offset(at: u)
        let watching = t.window(0.1, 0.5, 5.0, 5.45)
        follow(&p, where_, amount: watching)
        // Turns further to keep it in sight while it is round the back.
        let behind = max(0, -where_.z) / 0.8
        p.twist += 0.18 * (where_.x > 0 ? 1 : -1) * behind * watching
        p.headYaw += 0.25 * (where_.x > 0 ? 1 : -1) * behind * watching
        // Nose to nose: eyes meet in the middle, a delighted squeeze.
        let boop = t.window(_start + _flight.boop - 0.15, _start + _flight.boop, _start + _flight.boop + 0.25,
                            _start + _flight.boop + 0.45)
        p.lookX *= 1 - boop
        p.lookY += (-0.6 - p.lookY) * boop
        p.squash -= 0.05 * boop
        p.headPitch += 0.06 * boop
        p.armLeftSwing += 0.4 * boop
        p.armRightSwing += 0.4 * boop
        // Waves it goodbye.
        let wave = t.window(4.35, 4.6, 5.1, 5.45)
        p.armLeftRaise += (1.2 + 0.28 * sin((t - 4.4) * 13) - p.armLeftRaise) * wave
        p.armLeftSwing += (0.85 - p.armLeftSwing) * wave
    }

    func expression(at t: Float) -> String? {
        let boop = _start + _flight.boop
        if t > 0.1 && t < 0.6 { return BuddyExpression.wow }
        if t >= 0.6 && t < boop - 0.15 { return BuddyExpression.curious }
        if t >= boop - 0.15 && t < boop + 0.3 { return BuddyExpression.wow }
        if t >= boop + 0.3 && t < 5.3 { return BuddyExpression.joy }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        if crossed(_start, from, to) { cues.append(BuddyEffectCue(kind: BuddyEffectKind.butterfly, position: _head, size: 0.5)) }
        if crossed(_start + _flight.boop + 0.3, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.heart, position: SIMD3(0.45, 2.1, 0.4), size: 0.2))
        }
        return cues
    }
}

/// Swirls one hand round and round like a wand, trailing fairy dust, then flings both arms up: petals rain down.
final class FairyDustGesture: BuddyGesture {
    let kind = BuddyGestureKind.fairyDust
    let duration: Float = 3.0
    /// Two turns of the hand, from `_swirlStart` for `_swirlLength` seconds.
    private let _swirlStart: Float = 0.35
    private let _swirlLength: Float = 1.6

    func apply(_ p: inout BuddyPose, at t: Float) {
        let swirl = t.window(0.05, _swirlStart, _swirlStart + _swirlLength, _swirlStart + _swirlLength + 0.25)
        let a = (t - _swirlStart) / _swirlLength * 4 * .pi
        p.armRightRaise += (1.05 + 0.3 * cos(a) - p.armRightRaise) * swirl
        p.armRightSwing += (0.95 + 0.3 * sin(a) - p.armRightSwing) * swirl
        p.twist -= 0.1 * swirl
        p.headRoll -= 0.08 * swirl
        p.lookX -= 0.5 * swirl
        p.lookY += 0.2 * swirl
        p.headYaw -= 0.15 * swirl
        // Ta-da: both arms up with a hop and a flurry of wings.
        let flourish = t.window(2.0, 2.15, 2.5, 2.95)
        p.armLeftRaise += (1.25 - p.armLeftRaise) * flourish
        p.armRightRaise += (1.25 - p.armRightRaise) * flourish
        p.armLeftSwing += (0.8 - p.armLeftSwing) * flourish
        p.armRightSwing += (0.8 - p.armRightSwing) * flourish
        p.lift += 0.16 * ((t - 2.0) / 0.45).hump
        p.squash -= 0.08 * ((t - 1.88) / 0.16).hump
        p.wingBeat += t.window(1.95, 2.05, 2.5, 2.8)
        p.wingSpread += 0.4 * flourish
    }

    func expression(at t: Float) -> String? {
        if t > 0.2 && t < 1.95 { return BuddyExpression.content }
        if t >= 1.95 && t < 2.85 { return BuddyExpression.joy }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        var cues: [BuddyEffectCue] = []
        // Dust where the hand is, about: round a circle beside and above the right shoulder.
        var moment = _swirlStart + 0.1
        while moment < _swirlStart + _swirlLength {
            if crossed(moment, from, to) {
                let a = (moment - _swirlStart) / _swirlLength * 4 * .pi
                cues.append(BuddyEffectCue(kind: BuddyEffectKind.pollen,
                                           position: SIMD3(-0.78 - 0.18 * cos(a), 1.05 + 0.2 * sin(a), 0.45), size: 0.12))
            }
            moment += 0.12
        }
        if crossed(2.1, from, to) {
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.petals, position: SIMD3(0, 2.0, 0.3), size: 0.17))
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(0.8, 1.9, 0.3), size: 0.2))
            cues.append(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(-0.8, 1.7, 0.3), size: 0.18))
        }
        return cues
    }
}

/// Spreads its wings as wide as they go and stretches its arms out with them, then gives the wings a quick shake,
/// shaking off a little fairy dust.
final class WingStretchGesture: BuddyGesture {
    let kind = BuddyGestureKind.wingStretch
    let duration: Float = 2.8

    func apply(_ p: inout BuddyPose, at t: Float) {
        let spread = t.window(0.15, 0.7, 1.55, 2.0)
        p.wingSpread += 1.0 * spread
        p.armLeftRaise += 0.95 * spread
        p.armRightRaise += 0.95 * spread
        p.armLeftSwing -= 0.12 * spread
        p.armRightSwing -= 0.12 * spread
        p.squash += 0.05 * spread
        p.pitch -= 0.05 * spread
        p.headPitch -= 0.12 * spread
        let shake = t.window(1.7, 1.8, 2.25, 2.5)
        p.wingBeat += shake
        p.roll += 0.045 * sin(t * 42) * shake
        p.headRoll -= 0.05 * sin(t * 42) * shake
    }

    func expression(at t: Float) -> String? {
        if t > 0.25 && t < 1.65 { return BuddyExpression.content }
        if t >= 1.65 && t < 2.5 { return BuddyExpression.joy }
        return nil
    }

    func cues(from: Float, to: Float) -> [BuddyEffectCue] {
        [(Float(1.8), Float(0.95)), (1.95, -0.9), (2.1, 0.85), (2.25, -0.8)].compactMap { moment, x in
            crossed(moment, from, to)
                ? BuddyEffectCue(kind: BuddyEffectKind.pollen, position: SIMD3(x, 1.05, -0.15), size: 0.12)
                : nil
        }
    }
}
