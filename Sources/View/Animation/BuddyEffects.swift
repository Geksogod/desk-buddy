import AppKit
import SceneKit
import simd

/// Little things that pop up around the buddy: sparkles, hearts, a question mark, sleepy letters, sweat, confetti,
/// a raindrop, snowflakes, the forest fairy's leaves, petals, fairy dust and butterfly, and Bellplume's music notes
/// and chimes.
/// They live in the figure's own space, so they travel with the buddy.
@MainActor
final class BuddyEffects {
    private struct Particle {
        let node: SCNNode
        let kind: String
        var age: Float = 0
        let life: Float
        let origin: SIMD3<Float>
        var position: SIMD3<Float>
        var velocity: SIMD3<Float>
        let size: Float
        var angle: Float
        let spin: Float
        /// -1 follows its path mirrored.
        var mirror: Float = 1
        var tempo: Float = 1
    }

    private let _figure: BuddyFigure
    private let _root = SCNNode()
    private var _free: [String: [SCNNode]] = [:]
    private var _live: [Particle] = []

    /// Something is flying about (sparkles, hearts, letters...).
    var isBusy: Bool { !_live.isEmpty }
    private var _random = SystemRandomNumberGenerator()
    /// Icy white with a touch of blue, so flakes show on light and dark desktops alike.
    private let _snowColour = NSColor(srgbRed: 0.78, green: 0.88, blue: 1.0, alpha: 1)
    private let _classicConfetti = [
        NSColor(srgbRed: 1.0, green: 0.45, blue: 0.62, alpha: 1), NSColor(srgbRed: 1.0, green: 0.80, blue: 0.25, alpha: 1),
        NSColor(srgbRed: 0.36, green: 0.62, blue: 1.0, alpha: 1), NSColor(srgbRed: 0.62, green: 0.45, blue: 1.0, alpha: 1),
        NSColor(srgbRed: 0.35, green: 0.88, blue: 0.75, alpha: 1),
    ]
    /// The forest fairy celebrates in leaf greens, cream, daisy yellow and blossom pink.
    private let _forestConfetti = [
        NSColor(srgbRed: 0.71, green: 0.80, blue: 0.48, alpha: 1), NSColor(srgbRed: 0.43, green: 0.60, blue: 0.31, alpha: 1),
        NSColor(srgbRed: 0.96, green: 0.88, blue: 0.63, alpha: 1), NSColor(srgbRed: 1.0, green: 0.78, blue: 0.25, alpha: 1),
        NSColor(srgbRed: 0.97, green: 0.66, blue: 0.71, alpha: 1),
    ]
    /// Bellplume celebrates in its palette: cream, peach, coral, mulberry and gold.
    private let _bellplumeConfetti = [
        NSColor(srgbRed: 0.99, green: 0.94, blue: 0.88, alpha: 1), NSColor(srgbRed: 0.98, green: 0.69, blue: 0.53, alpha: 1),
        NSColor(srgbRed: 0.92, green: 0.37, blue: 0.41, alpha: 1), NSColor(srgbRed: 0.45, green: 0.13, blue: 0.25, alpha: 1),
        NSColor(srgbRed: 0.96, green: 0.74, blue: 0.29, alpha: 1),
    ]
    /// The Dragon Prince celebrates in its palette: crimson, ruby, antique gold, obsidian and silver white.
    private let _dragonConfetti = [
        NSColor(srgbRed: 0.62, green: 0.08, blue: 0.13, alpha: 1), NSColor(srgbRed: 0.85, green: 0.10, blue: 0.20, alpha: 1),
        NSColor(srgbRed: 0.86, green: 0.66, blue: 0.30, alpha: 1), NSColor(srgbRed: 0.12, green: 0.11, blue: 0.13, alpha: 1),
        NSColor(srgbRed: 0.93, green: 0.92, blue: 0.96, alpha: 1),
    ]
    /// Embers: hot orange, crimson and gold.
    private let _emberColours = [
        NSColor(srgbRed: 1.0, green: 0.45, blue: 0.12, alpha: 1), NSColor(srgbRed: 0.95, green: 0.16, blue: 0.14, alpha: 1),
        NSColor(srgbRed: 1.0, green: 0.78, blue: 0.32, alpha: 1),
    ]
    private var _nextEmber = 0
    private let _steamColour = NSColor(srgbRed: 0.95, green: 0.95, blue: 1.0, alpha: 0.8)
    /// Fire: a white-hot yellow core, orange, and red at the edges.
    private let _flameColours = [
        NSColor(srgbRed: 1.0, green: 0.92, blue: 0.45, alpha: 1), NSColor(srgbRed: 1.0, green: 0.62, blue: 0.12, alpha: 1),
        NSColor(srgbRed: 1.0, green: 0.4, blue: 0.08, alpha: 1), NSColor(srgbRed: 0.92, green: 0.16, blue: 0.08, alpha: 1),
    ]
    private var _nextFlame = 0
    private let _smokeColour = NSColor(srgbRed: 0.8, green: 0.78, blue: 0.8, alpha: 0.65)
    /// Music notes in gold, coral and pink, bright enough to read on light and dark desktops.
    private let _noteColours = [
        NSColor(srgbRed: 1.0, green: 0.76, blue: 0.27, alpha: 1), NSColor(srgbRed: 0.96, green: 0.42, blue: 0.45, alpha: 1),
        NSColor(srgbRed: 1.0, green: 0.55, blue: 0.70, alpha: 1),
    ]
    private var _nextNote = 0
    /// A bell's chime: warm gold.
    private let _glowColour = NSColor(srgbRed: 1.0, green: 0.86, blue: 0.5, alpha: 1)
    private lazy var _confettiColours = _classicConfetti
    /// Pale gold, so fairy dust glows on light and dark desktops alike.
    private let _pollenColour = NSColor(srgbRed: 1.0, green: 0.95, blue: 0.72, alpha: 1)
    private let _leafFlight = BuddyLeafFlight()
    private let _butterflyFlight = BuddyButterflyFlight()
    /// How long a caught leaf stays in the hands before it vanishes.
    private let _leafHold: Float = 1.0

    init(figure: BuddyFigure, parent: SCNNode) {
        _figure = figure
        parent.addChildNode(_root)
    }

    var isIdle: Bool { _live.isEmpty }

    /// Effects in the colours of an outfit (`BuddySkin`).
    func setSkin(_ skin: String) {
        switch skin {
        case BuddySkin.forestFairy: _confettiColours = _forestConfetti
        case BuddySkin.bellplume: _confettiColours = _bellplumeConfetti
        case BuddySkin.dragonPrince: _confettiColours = _dragonConfetti
        default: _confettiColours = _classicConfetti
        }
    }

    func spawn(_ cue: BuddyEffectCue) {
        if cue.kind == BuddyEffectKind.dizzy {
            for index in 0..<3 {
                add(kind: cue.kind, prop: "sparkle", life: 1.4, at: cue.position, velocity: .zero, size: cue.size, spin: 0)
                _live[_live.count - 1].angle = Float(index) * 2 * .pi / 3
            }
            return
        }
        if cue.kind == BuddyEffectKind.confetti {
            for index in 0..<44 {
                let colour = _confettiColours[index % _confettiColours.count]
                let velocity = SIMD3<Float>(Float.random(in: -1.6...1.6, using: &_random), Float.random(in: 1.8...3.2, using: &_random),
                                            Float.random(in: -0.4...1.0, using: &_random))
                add(kind: cue.kind, prop: "confetti", tint: colour, life: Float.random(in: 1.2...1.7, using: &_random),
                    at: cue.position, velocity: velocity, size: 1, spin: Float.random(in: -9...9, using: &_random))
            }
            return
        }
        if cue.kind == BuddyEffectKind.petals {
            for _ in 0..<12 {
                let velocity = SIMD3<Float>(Float.random(in: -1.1...1.1, using: &_random), Float.random(in: 0.7...1.7, using: &_random),
                                            Float.random(in: -0.2...0.8, using: &_random))
                add(kind: cue.kind, prop: "petal", life: Float.random(in: 2.0...2.7, using: &_random), at: cue.position,
                    velocity: velocity, size: cue.size * Float.random(in: 0.8...1.15, using: &_random),
                    spin: Float.random(in: -6...6, using: &_random))
            }
            return
        }
        switch cue.kind {
        case BuddyEffectKind.leaf:
            add(kind: cue.kind, prop: "leaf", life: (_leafFlight.duration + _leafHold) / cue.tempo, at: cue.position, velocity: .zero,
                size: cue.size, spin: 0)
            _live[_live.count - 1].mirror = cue.isMirrored ? -1 : 1
            _live[_live.count - 1].tempo = cue.tempo
        case BuddyEffectKind.butterfly:
            add(kind: cue.kind, prop: "butterfly", life: _butterflyFlight.duration / cue.tempo, at: cue.position, velocity: .zero,
                size: cue.size, spin: 0)
            _live[_live.count - 1].mirror = cue.isMirrored ? -1 : 1
            _live[_live.count - 1].tempo = cue.tempo
        case BuddyEffectKind.pollen:
            let velocity = SIMD3<Float>(Float.random(in: -0.12...0.12, using: &_random), -0.3, 0)
            add(kind: cue.kind, prop: "sparkle", tint: _pollenColour, life: 1.3, at: cue.position, velocity: velocity,
                size: cue.size, spin: Float.random(in: -3...3, using: &_random))
        case BuddyEffectKind.note:
            // Each note a different colour from the last, now and then two beamed together.
            let colour = _noteColours[_nextNote % _noteColours.count]
            let prop = _nextNote % 3 == 2 ? "notes" : "note"
            _nextNote += 1
            add(kind: cue.kind, prop: prop, tint: colour, life: 1.9, at: cue.position, velocity: SIMD3(0, 0.6, 0),
                size: cue.size, spin: Float.random(in: -1...1, using: &_random))
        case BuddyEffectKind.glow:
            add(kind: cue.kind, prop: "sparkle", tint: _glowColour, life: 0.45, at: cue.position,
                velocity: SIMD3(Float.random(in: -0.1...0.1, using: &_random), -0.15, 0), size: cue.size,
                spin: Float.random(in: -4...4, using: &_random))
        case BuddyEffectKind.ember:
            let colour = _emberColours[_nextEmber % _emberColours.count]
            _nextEmber += 1
            let velocity = SIMD3<Float>(Float.random(in: -0.25...0.25, using: &_random), Float.random(in: 0.5...0.9, using: &_random), 0)
            add(kind: cue.kind, prop: "sparkle", tint: colour, life: Float.random(in: 0.8...1.2, using: &_random), at: cue.position,
                velocity: velocity + cue.push, size: cue.size, spin: Float.random(in: -4...4, using: &_random))
        case BuddyEffectKind.flame:
            let colour = _flameColours[_nextFlame % _flameColours.count]
            _nextFlame += 1
            let jitter = SIMD3<Float>(Float.random(in: -0.15...0.15, using: &_random), Float.random(in: -0.12...0.18, using: &_random),
                                      Float.random(in: -0.1...0.1, using: &_random))
            add(kind: cue.kind, prop: "flame", tint: colour, life: Float.random(in: 0.5...0.75, using: &_random), at: cue.position,
                velocity: cue.push + jitter, size: cue.size * Float.random(in: 0.8...1.2, using: &_random), spin: 0)
        case BuddyEffectKind.smoke:
            add(kind: cue.kind, prop: "drop", tint: _smokeColour, life: 1.1, at: cue.position,
                velocity: cue.push + SIMD3(Float.random(in: -0.05...0.05, using: &_random), 0.35, 0), size: cue.size,
                spin: Float.random(in: -1...1, using: &_random))
        case BuddyEffectKind.steam:
            add(kind: cue.kind, prop: "sparkle", tint: _steamColour, life: 1.5, at: cue.position,
                velocity: SIMD3(Float.random(in: -0.06...0.06, using: &_random), 0.32, 0), size: cue.size,
                spin: Float.random(in: -1...1, using: &_random))
        case BuddyEffectKind.sparkle:
            add(kind: cue.kind, prop: "sparkle", life: 0.65, at: cue.position, velocity: SIMD3(0, 0.15, 0), size: cue.size, spin: 3.5)
        case BuddyEffectKind.heart:
            add(kind: cue.kind, prop: "heart", life: 1.4, at: cue.position, velocity: SIMD3(0, 0.75, 0), size: cue.size, spin: 0)
        case BuddyEffectKind.question:
            add(kind: cue.kind, prop: "glyph.question", life: 2.4, at: cue.position, velocity: .zero, size: cue.size, spin: 0)
        case BuddyEffectKind.exclaim:
            add(kind: cue.kind, prop: "emote.exclaim", life: 1.6, at: cue.position, velocity: .zero, size: cue.size, spin: 0)
        case BuddyEffectKind.anger:
            add(kind: cue.kind, prop: "emote.anger", life: 1.9, at: cue.position, velocity: .zero, size: cue.size, spin: 0)
        case BuddyEffectKind.idea:
            add(kind: cue.kind, prop: "emote.idea", life: 2.2, at: cue.position, velocity: SIMD3(0, 0.08, 0), size: cue.size, spin: 0)
        case BuddyEffectKind.sleepy, BuddyEffectKind.sleepyBig:
            let prop = cue.kind == BuddyEffectKind.sleepyBig ? "glyph.Z" : "glyph.z"
            add(kind: cue.kind, prop: prop, life: 2.6, at: cue.position, velocity: .zero, size: cue.size, spin: 0)
        case BuddyEffectKind.sweat:
            let side: Float = cue.position.x >= 0 ? 1 : -1
            add(kind: cue.kind, prop: "drop", life: 0.7, at: cue.position, velocity: SIMD3(side * 0.9, 1.3, 0.3), size: cue.size, spin: 0)
        case BuddyEffectKind.rain:
            // Falls `rainFall` units in `rainTime` seconds onto the spot the cue names.
            add(kind: cue.kind, prop: "drop", life: rainTime, at: cue.position + SIMD3(0, rainFall, 0), velocity: SIMD3(0, -1, 0),
                size: cue.size, spin: 0)
        case BuddyEffectKind.snow:
            add(kind: cue.kind, prop: "sparkle", tint: _snowColour, life: 6, at: cue.position, velocity: SIMD3(0, -0.3, 0),
                size: cue.size, spin: Float.random(in: -1.5...1.5, using: &_random))
        default:
            break
        }
    }

    /// How long a raindrop falls, and how far, with gravity pulling at 9 units per second squared.
    let rainTime: Float = 0.4
    var rainFall: Float { 1 * rainTime + 0.5 * 9 * rainTime * rainTime }

    func update(dt: Float) {
        var index = 0
        while index < _live.count {
            _live[index].age += dt
            if _live[index].age >= _live[index].life {
                release(_live[index])
                _live.remove(at: index)
                continue
            }
            move(&_live[index], dt: dt)
            index += 1
        }
    }

    // MARK: - Particles

    private func add(kind: String, prop: String, tint: NSColor? = nil, life: Float, at position: SIMD3<Float>,
                     velocity: SIMD3<Float>, size: Float, spin: Float) {
        let key = tint.map { "\(prop)#\($0)" } ?? prop
        let node: SCNNode
        if var pool = _free[key], let reused = pool.popLast() {
            _free[key] = pool
            node = reused
        } else {
            node = SCNNode()
            node.name = key
            let shape = _figure.makeProp(prop, tint: tint)
            // Flat props were modelled lying down; stand them up to face the camera.
            if prop != "drop" { shape.simdOrientation = simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0)) }
            node.addChildNode(shape)
            if prop != "confetti" && prop != "drop" && prop != "petal" { node.constraints = [SCNBillboardConstraint()] }
            _root.addChildNode(node)
        }
        node.isHidden = false
        node.simdScale = SIMD3(repeating: 0.001)
        _live.append(Particle(node: node, kind: kind, life: life, origin: position, position: position, velocity: velocity,
                              size: size, angle: Float.random(in: 0...6, using: &_random), spin: spin))
    }

    private func release(_ particle: Particle) {
        particle.node.isHidden = true
        _free[particle.node.name ?? "", default: []].append(particle.node)
    }

    private func move(_ p: inout Particle, dt: Float) {
        let progress = p.age / p.life
        var scale = p.size
        var turn = simd_quatf(angle: 0, axis: SIMD3(0, 0, 1))
        switch p.kind {
        case BuddyEffectKind.sparkle:
            p.position += p.velocity * dt
            p.angle += p.spin * dt
            scale = p.size * pow(progress.hump, 0.7)
            turn = simd_quatf(angle: p.angle, axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.heart:
            p.position.y += p.velocity.y * dt
            p.position.x = p.origin.x + 0.08 * sin(p.age * 5)
            scale = p.size * (p.age / 0.25).overshoot * (1 - p.age.ramp(p.life - 0.35, p.life))
            turn = simd_quatf(angle: 0.25 * sin(p.age * 6), axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.question:
            scale = p.size * (p.age / 0.3).overshoot * (1 - p.age.ramp(p.life - 0.3, p.life))
            turn = simd_quatf(angle: 0.15 * sin(p.age * 5), axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.exclaim:
            // Pops up with a jump, holds, and shrinks away.
            p.position.y = p.origin.y + 0.12 * (p.age / 0.35).hump
            scale = p.size * (p.age / 0.22).overshoot * (1 - p.age.ramp(p.life - 0.25, p.life))
            turn = simd_quatf(angle: 0.12 * sin(p.age * 9) * (1 - p.age.ramp(0, 0.8)), axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.anger:
            // Throbs.
            scale = p.size * (p.age / 0.2).overshoot * (1 + 0.16 * abs(sin(p.age * 9))) * (1 - p.age.ramp(p.life - 0.3, p.life))
        case BuddyEffectKind.idea:
            p.position += p.velocity * dt
            scale = p.size * (p.age / 0.3).overshoot * (1 - p.age.ramp(p.life - 0.35, p.life))
            turn = simd_quatf(angle: 0.08 * sin(p.age * 4), axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.sleepy, BuddyEffectKind.sleepyBig:
            p.position = p.origin + SIMD3(0.45 * progress + 0.05 * sin(progress * 7), 0.95 * progress, 0)
            scale = p.size * (0.45 + 0.6 * progress) * (progress / 0.15).smoothStep * ((1 - progress) / 0.25).smoothStep
            turn = simd_quatf(angle: 0.2 * sin(p.age * 3), axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.sweat:
            p.velocity.y -= 5 * dt
            p.position += p.velocity * dt
            scale = p.size * 1.6 * (progress / 0.15).smoothStep * (1 - progress)
        case BuddyEffectKind.rain:
            p.velocity.y -= 9 * dt
            p.position += p.velocity * dt
            scale = p.size * (p.age / 0.06).smoothStep * (1 - p.age.ramp(p.life - 0.04, p.life) * 0.7)
        case BuddyEffectKind.snow:
            p.position = p.origin + SIMD3(0.16 * sin(p.age * 1.3 + p.angle), p.velocity.y * p.age, 0)
            p.angle += p.spin * dt
            scale = p.size * (p.age / 0.8).smoothStep * (1 - p.age.ramp(p.life - 1.2, p.life))
            turn = simd_quatf(angle: p.angle, axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.dizzy:
            // Round and round above the head, in a flat ring seen a little from above.
            p.angle += 5.5 * dt
            p.position = p.origin + SIMD3(0.45 * cos(p.angle), 0.07 * sin(2 * p.angle), 0.45 * sin(p.angle))
            scale = p.size * (p.age / 0.2).smoothStep * (1 - p.age.ramp(p.life - 0.35, p.life))
            turn = simd_quatf(angle: p.age * 7, axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.note:
            // Rises, swaying from side to side and rocking, then fades.
            p.position.y += p.velocity.y * dt * (1 - 0.4 * progress)
            p.position.x = p.origin.x + 0.12 * sin(p.age * 3.4 + p.angle)
            scale = p.size * (p.age / 0.3).overshoot * (1 - p.age.ramp(p.life - 0.45, p.life))
            turn = simd_quatf(angle: 0.3 * sin(p.age * 4 + p.angle) + 0.1 * p.spin, axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.glow:
            p.position += p.velocity * dt
            p.angle += p.spin * dt
            scale = p.size * pow(1 - progress, 0.8)
            turn = simd_quatf(angle: p.angle, axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.ember:
            // Shoots out, slows as the air takes it, flickers and fades as it rises.
            p.velocity.x *= 1 - min(1, 2.5 * dt)
            p.velocity.z *= 1 - min(1, 2.5 * dt)
            p.position += p.velocity * dt
            p.angle += p.spin * dt
            scale = p.size * pow(progress.hump, 0.5) * (0.8 + 0.2 * sin(p.age * 31))
            turn = simd_quatf(angle: p.angle, axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.flame:
            // Blasts out along its push, the air slowing it as it swells, rises and flickers out; its tongues trail
            // back from where it is going.
            p.velocity.x *= 1 - min(1, 1.6 * dt)
            p.velocity.z *= 1 - min(1, 1.6 * dt)
            p.velocity.y += 1.4 * dt
            p.position += p.velocity * dt
            scale = p.size * (0.55 + 1.2 * progress) * (progress / 0.08).smoothStep * pow(1 - progress, 0.5)
                * (0.85 + 0.15 * sin(p.age * 37 + p.angle))
            turn = simd_quatf(angle: max(-1.1, min(1.1, p.velocity.x * 0.4)), axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.smoke:
            // Puffs out, drifts up, spreading and thinning.
            p.velocity.x *= 1 - min(1, 2 * dt)
            p.velocity.z *= 1 - min(1, 2 * dt)
            p.position += p.velocity * dt + SIMD3(0.04 * sin(p.age * 3 + p.angle) * dt, 0, 0)
            scale = p.size * (0.5 + 1.1 * progress) * pow(progress.hump, 0.6)
        case BuddyEffectKind.steam:
            // Curls up, swaying, growing as it thins out.
            p.position = p.origin + SIMD3(0.06 * sin(p.age * 3.2 + p.angle), p.velocity.y * p.age, 0)
            scale = p.size * (0.6 + 0.8 * progress) * pow(progress.hump, 0.7)
            turn = simd_quatf(angle: 0.4 * sin(p.age * 2), axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.pollen:
            p.position += p.velocity * dt
            p.angle += p.spin * dt
            scale = p.size * pow(progress.hump, 0.6)
            turn = simd_quatf(angle: p.angle, axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.leaf:
            let t = p.age * p.tempo
            var offset = _leafFlight.offset(at: t)
            offset.x *= p.mirror
            p.position = p.origin + offset
            // See-saws as it falls; caught, it rocks gently in the hands.
            let tilt = t < _leafFlight.duration ? _leafFlight.tilt(at: t) : 0.12 * sin((t - _leafFlight.duration) * 6)
            scale = p.size * (p.age / 0.35).smoothStep * (1 - p.age.ramp(p.life - 0.22, p.life))
            turn = simd_quatf(angle: tilt * p.mirror, axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.butterfly:
            let t = p.age * p.tempo
            var offset = _butterflyFlight.offset(at: t)
            offset.x *= p.mirror
            let ahead = _butterflyFlight.offset(at: t + 0.05)
            p.position = p.origin + offset
            scale = p.size * (p.age / 0.3).smoothStep * (1 - p.age.ramp(p.life - 0.3, p.life))
            // Leans into where it is going.
            turn = simd_quatf(angle: max(-0.5, min(0.5, -(ahead.x - offset.x * p.mirror) * p.mirror * 4)), axis: SIMD3(0, 0, 1))
        case BuddyEffectKind.petals:
            p.velocity *= exp(-2.4 * dt)
            p.velocity.y -= 1.1 * dt
            p.position += p.velocity * dt + SIMD3(0.3 * sin(p.age * 3 + p.angle) * dt, 0, 0)
            p.angle += p.spin * dt
            scale = p.size * (p.age / 0.15).smoothStep * (1 - p.age.ramp(p.life - 0.4, p.life))
            p.node.simdOrientation = simd_quatf(angle: p.angle, axis: simd_normalize(SIMD3(0.4, 1, 0.3)))
        case BuddyEffectKind.confetti:
            p.velocity *= exp(-1.3 * dt)
            p.velocity.y -= 6.4 * dt
            p.position += p.velocity * dt
            p.angle += p.spin * dt
            scale = 1 - p.age.ramp(p.life - 0.3, p.life)
            p.node.simdOrientation = simd_quatf(angle: p.angle, axis: simd_normalize(SIMD3(0.3, 1, 0.5)))
        default:
            break
        }
        p.node.simdPosition = p.position
        p.node.simdScale = SIMD3(repeating: max(0.001, scale))
        if p.kind == BuddyEffectKind.butterfly {
            // Flaps by folding its wings: seen from the front, they narrow and widen.
            let flap = 0.22 + 0.78 * abs(cos(p.age * 23))
            p.node.simdScale = SIMD3(max(0.001, scale * flap), max(0.001, scale), max(0.001, scale))
        }
        if p.kind != BuddyEffectKind.confetti && p.kind != BuddyEffectKind.petals {
            p.node.childNodes.first?.simdOrientation = turn * simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0))
        }
    }
}
