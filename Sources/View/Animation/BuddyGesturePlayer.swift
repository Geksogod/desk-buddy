import Foundation
import simd

/// One way of doing a gesture: with the other hand (mirrored), a little bigger or smaller, a little quicker or slower.
struct BuddyGestureStyle {
    let isMirrored: Bool
    let intensity: Float
    let tempo: Float
}

/// Plays the short gestures laid over the body. No two are quite alike: each time a gesture starts it gets its own
/// style. A gesture that is cut off by the next one fades out instead of stopping dead.
@MainActor
final class BuddyGesturePlayer {
    private struct Playing {
        let gesture: BuddyGesture
        let style: BuddyGestureStyle
        let start: Float
    }

    private let _effects: BuddyEffects
    private var _library: [String: BuddyGesture] = [:]
    private var _current: Playing?
    private var _fading: (playing: Playing, fadeStart: Float)?
    private let _fadeTime: Float = 0.25

    init(gestures: [BuddyGesture], effects: BuddyEffects) {
        _effects = effects
        for gesture in gestures { _library[gesture.kind] = gesture }
    }

    var isPlaying: Bool { _current != nil }

    /// The kind of gesture playing now, if any.
    var playing: String? { _current?.gesture.kind }

    /// Cuts the current gesture short: it fades out.
    func stop(at clock: Float) {
        guard let current = _current else { return }
        _fading = (current, clock)
        _current = nil
    }

    /// Starts a gesture; `length` (seconds) plays one that can last any length (a meal) for that long.
    func start(_ kind: String, at clock: Float, length: Float = 0) {
        guard var gesture = _library[kind] else { return }
        if length > 0, let lasting = gesture as? BuddyLastingGesture { gesture = lasting.lasting(length) }
        if let current = _current { _fading = (current, clock) }
        let style = gesture.isExact ? BuddyGestureStyle(isMirrored: false, intensity: 1, tempo: 1)
            : BuddyGestureStyle(isMirrored: Bool.random(), intensity: Float.random(in: 0.85...1.12), tempo: Float.random(in: 0.9...1.1))
        _current = Playing(gesture: gesture, style: style, start: clock)
    }

    /// Lays the gestures over `pose`; `step` is this frame's length, for the effects that start during it.
    func apply(_ pose: inout BuddyPose, clock: Float, step: Float) {
        let base = pose
        if let fading = _fading {
            let fade = (clock - fading.fadeStart) / _fadeTime
            if fade >= 1 {
                _fading = nil
            } else {
                pose = moved(base, by: fading.playing, at: clock).mixed(with: base, amount: fade.smoothStep)
            }
        }
        guard let current = _current else { return }
        let t = (clock - current.start) * current.style.tempo
        guard t < current.gesture.duration else {
            _current = nil
            return
        }
        pose = moved(pose, by: current, at: clock)
        for cue in current.gesture.cues(from: t - step * current.style.tempo, to: t) {
            let mirror: SIMD3<Float> = current.style.isMirrored ? SIMD3(-1, 1, 1) : SIMD3(1, 1, 1)
            var spawned = BuddyEffectCue(kind: cue.kind, position: cue.position * mirror, size: cue.size,
                                         isMirrored: current.style.isMirrored, tempo: current.style.tempo)
            spawned.push = cue.push * mirror
            _effects.spawn(spawned)
        }
    }

    func expression(clock: Float) -> String? {
        guard let current = _current else { return nil }
        return current.gesture.expression(at: (clock - current.start) * current.style.tempo)
    }

    /// The gesture's change to the pose, in its style. Whole turns (spins) are kept whole.
    private func moved(_ base: BuddyPose, by playing: Playing, at clock: Float) -> BuddyPose {
        var moved = base
        playing.gesture.apply(&moved, at: (clock - playing.start) * playing.style.tempo)
        var change = moved.difference(from: base)
        if playing.style.isMirrored { change = change.mirrored() }
        var result = base.adding(change, times: playing.style.intensity)
        result.spin = base.spin + change.spin
        return result
    }
}
