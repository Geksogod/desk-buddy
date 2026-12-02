import Foundation

/// The small life between the big moves. The body is never quite still: its weight, sway and head drift slowly in a
/// pattern that never repeats. While it is calm (just standing or sitting) it fidgets now and then, changes how it
/// stands or sits, meets your eyes, and its resting face changes. The ears flick on their own and show the mood:
/// perked when alert, drooping when tired.
@MainActor
final class BuddyIdleLife {
    private struct Fidget {
        let kind: String
        let duration: Float
        let side: Float
        let start: Float
    }

    /// The fidgets it knows.
    private struct FidgetKind {
        static let tap = "tap"
        static let tilt = "tilt"
        static let lookDown = "lookDown"
        static let rock = "rock"
        static let sigh = "sigh"
        static let neck = "neck"
        static let eyeContact = "eyeContact"
        static let restyle = "restyle"

        private init() {}
    }

    private var _phases: [Float] = (0..<10).map { _ in Float.random(in: 0...(2 * .pi)) }
    private var _fidget: Fidget?
    private var _nextFidget: Float = 4
    private var _lastFidget = ""
    private var _earLeft = BuddySpring(stiffness: 160, damping: 8)
    private var _earRight = BuddySpring(stiffness: 160, damping: 8)
    private var _nextFlick: Float = 3
    private var _face = BuddyExpression.smile
    private var _nextFace: Float = 5
    private var _eyeContactUntil: Float = -10
    private var _restyle = false
    private var _clock: Float = 0

    // MARK: - What the poser reads

    /// Ear lift to add (left, right): positive perks them up.
    var ears: (left: Float, right: Float) { (_earLeft.value, _earRight.value) }

    /// Looking straight at you for a moment.
    var isMeetingEyes: Bool { _clock < _eyeContactUntil }

    /// The face while nothing else decides it.
    var restingFace: String {
        if let fidget = _fidget {
            if fidget.kind == FidgetKind.tilt { return BuddyExpression.curious }
            if fidget.kind == FidgetKind.lookDown { return BuddyExpression.neutral }
        }
        return isMeetingEyes ? BuddyExpression.content : _face
    }

    /// True once after it decided to stand or sit differently.
    func takeRestyle() -> Bool {
        defer { _restyle = false }
        return _restyle
    }

    // MARK: - Every frame

    /// `calm` 0...1: how much it is just standing or sitting, with nothing else going on. `alert` 0...1 perks the ears.
    func update(clock: Float, dt: Float, calm: Float, sitting: Bool, energy: Float, alert: Float, asleep: Bool) {
        _clock = clock
        if let fidget = _fidget, clock - fidget.start >= fidget.duration || calm < 0.5 { _fidget = nil }
        if !asleep, calm > 0.9, _fidget == nil, clock >= _nextFidget {
            startFidget(sitting: sitting, energy: energy)
            _nextFidget = clock + Float.random(in: 2.5...7) * (1.5 - 0.5 * energy)
        }
        if clock >= _nextFace {
            _face = pickFace(energy: energy)
            _nextFace = clock + Float.random(in: 3...9)
        }
        let tired = ((0.9 - energy) / 0.6).clamped01
        let lift = asleep ? -0.25 : 0.25 * alert - 0.22 * tired
        if !asleep, clock >= _nextFlick {
            let flick = Float.random(in: 5...9) * (Bool.random() ? 1 : -1)
            if Bool.random() { _earLeft.kick(flick) } else { _earRight.kick(flick) }
            if Float.random(in: 0...1) < 0.25 {
                _earLeft.kick(flick * 0.7)
                _earRight.kick(flick * 0.7)
            }
            _nextFlick = clock + Float.random(in: 2.5...9)
        }
        _earLeft.step(towards: lift, dt: dt)
        _earRight.step(towards: lift, dt: dt)
    }

    /// Lays the drift (all the time, less while moving) and the current fidget (while calm) over the pose.
    func apply(_ pose: inout BuddyPose, calm: Float, moving: Float) {
        let amount = min(1, calm + 0.4 * moving)
        let t = _clock
        pose.roll += 0.02 * drift(0, t) * amount
        pose.pitch += 0.012 * drift(1, t) * amount
        pose.headRoll += 0.045 * drift(2, t) * amount
        pose.headYaw += 0.06 * drift(3, t) * amount
        pose.headPitch += 0.03 * drift(4, t) * amount
        pose.armLeftRaise += 0.04 * drift(5, t) * amount
        pose.armRightRaise += 0.04 * drift(6, t) * amount
        pose.armLeftSwing += 0.05 * drift(7, t) * amount
        pose.armRightSwing += 0.05 * drift(8, t) * amount
        pose.squash += 0.006 * drift(9, t) * amount
        if let fidget = _fidget { apply(fidget, to: &pose, amount: calm) }
    }

    // MARK: - Drift

    /// Smooth wandering in -1...1 that never repeats: a few slow waves of unrelated speeds.
    private func drift(_ channel: Int, _ t: Float) -> Float {
        let phase = _phases[channel]
        let speed = 0.8 + 0.07 * Float(channel)
        return 0.55 * sin(t * 0.53 * speed + phase) + 0.3 * sin(t * 1.37 * speed + phase * 2.3) + 0.15 * sin(t * 0.21 * speed + phase * 4.1)
    }

    // MARK: - Fidgets

    private func startFidget(sitting: Bool, energy: Float) {
        let tired = 1 - energy
        var choices: [(String, Float)] = [
            (FidgetKind.tilt, 2), (FidgetKind.lookDown, 1.5), (FidgetKind.sigh, 1 + 2 * tired), (FidgetKind.neck, 1),
            (FidgetKind.eyeContact, 2), (FidgetKind.tap, 2 - tired), (FidgetKind.restyle, sitting ? 1.5 : 2.5),
        ]
        if !sitting { choices.append((FidgetKind.rock, 1.5 - tired)) }
        choices.removeAll { $0.0 == _lastFidget }
        let total = choices.reduce(0) { $0 + max(0, $1.1) }
        var roll = Float.random(in: 0..<total)
        var kind = choices[0].0
        for choice in choices {
            roll -= max(0, choice.1)
            if roll < 0 {
                kind = choice.0
                break
            }
        }
        _lastFidget = kind
        let side: Float = Bool.random() ? 1 : -1
        switch kind {
        case FidgetKind.eyeContact:
            _eyeContactUntil = _clock + Float.random(in: 1.2...2.2)
        case FidgetKind.restyle:
            _restyle = true
        default:
            let lengths: [String: Float] = [
                FidgetKind.tap: 1.3, FidgetKind.tilt: 1.7, FidgetKind.lookDown: 1.4, FidgetKind.rock: 1.7,
                FidgetKind.sigh: 1.9, FidgetKind.neck: 2.2,
            ]
            _fidget = Fidget(kind: kind, duration: lengths[kind] ?? 1.5, side: side, start: _clock)
        }
    }

    private func apply(_ fidget: Fidget, to p: inout BuddyPose, amount: Float) {
        let t = _clock - fidget.start
        let d = fidget.duration
        let on = t.window(0, 0.22, d - 0.32, d) * amount
        let s = fidget.side
        switch fidget.kind {
        case FidgetKind.tap:
            // Three little taps of one foot; sitting, the feet kick in turn.
            let tap = max(0, sin((t - 0.15) * 2 * .pi * 2.4)) * on
            if p.legLeftSwing > 0.8 {
                p.legLeftSwing += 0.22 * sin(t * 11) * on
                p.legRightSwing -= 0.22 * sin(t * 11) * on
            } else if s > 0 {
                p.legLeftSwing += 0.2 * tap
            } else {
                p.legRightSwing += 0.2 * tap
            }
            p.roll -= 0.015 * s * on
        case FidgetKind.tilt:
            p.headRoll += 0.22 * s * on
            p.headYaw += 0.08 * s * on
            p.lookY += 0.25 * on
        case FidgetKind.lookDown:
            p.headPitch += 0.2 * on
            p.lookY -= 0.7 * on
            p.lookX += 0.2 * s * on
        case FidgetKind.rock:
            let rock = sin(t * 2 * .pi * 1.2)
            p.pitch += 0.05 * rock * on
            p.lift += 0.015 * max(0, -rock) * on
        case FidgetKind.sigh:
            let breatheIn = t.window(0, 0.6, 0.7, 1.0) * amount
            let breatheOut = t.window(0.8, 1.1, 1.4, d) * amount
            p.squash += 0.04 * breatheIn - 0.03 * breatheOut
            p.armLeftRaise += 0.1 * breatheIn - 0.04 * breatheOut
            p.armRightRaise += 0.1 * breatheIn - 0.04 * breatheOut
            p.headPitch += -0.06 * breatheIn + 0.07 * breatheOut
        case FidgetKind.neck:
            p.headRoll += 0.18 * s * sin(t * 2 * .pi / d) * on
            p.headPitch += 0.04 * on
        default:
            break
        }
    }

    private func pickFace(energy: Float) -> String {
        let smile = 1 + 5 * energy
        let neutral = 2 + 2 * (1 - energy)
        let content: Float = 1.5
        let roll = Float.random(in: 0..<(smile + neutral + content))
        if roll < smile { return BuddyExpression.smile }
        if roll < smile + neutral { return BuddyExpression.neutral }
        return BuddyExpression.content
    }
}
