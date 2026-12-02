import Foundation

/// The body's base pose for each activity. Looping activities take a running clock `c` in seconds.
final class BuddyActivityPoses {
    /// Whole workout routine: jumping jacks, squats, dumbbell curls.
    let workoutLength: Float = 9.0

    /// How many styles an activity has (see each pose); 1 for those with only one.
    func styles(of activity: String) -> Int {
        switch activity {
        case BuddyActivity.stand: return 4
        case BuddyActivity.sit: return 5
        case BuddyActivity.walk, BuddyActivity.air: return 3
        case BuddyActivity.nap, BuddyActivity.held, BuddyActivity.float: return 2
        default: return 1
        }
    }

    /// Standing. Styles: 0 plain, 1 its weight on one leg, 2 hands behind its back, 3 leaning in, curious.
    func stand(_ c: Float, style: Int = 0) -> BuddyPose {
        var p = BuddyPose()
        let breath = c.wave(3.6)
        p.squash = 1 + 0.013 * breath
        p.headSquash = 1 - 0.006 * breath
        p.armLeftRaise = 0.07 + 0.03 * breath
        p.armRightRaise = p.armLeftRaise
        p.roll = 0.012 * c.wave(7.3)
        p.headRoll = 0.032 * c.wave(5.9, 0.2)
        p.headPitch = -0.012 * c.wave(4.1)
        switch style {
        case 1:
            p.roll += 0.045
            p.shiftX += 0.035
            p.legLeftSpread = 0.13
            p.legRightSpread = -0.03
            p.armLeftRaise += 0.06
            p.armRightRaise -= 0.02
            p.headRoll -= 0.07
        case 2:
            // Arms in against the body and back, hands meeting behind it.
            p.armLeftSwing = -0.95
            p.armRightSwing = -0.95
            p.armLeftRaise = -0.32 + 0.02 * breath
            p.armRightRaise = p.armLeftRaise
            p.pitch -= 0.03 + 0.012 * c.wave(4.4)
            p.headPitch -= 0.03
            // Up onto its toes now and then.
            p.lift += 0.012 * max(0, c.wave(4.4))
        case 3:
            p.pitch += 0.06
            p.headRoll += 0.1
            p.headPitch -= 0.05
            p.armLeftSwing = 0.22
            p.armRightSwing = 0.22
            p.armLeftRaise += 0.04
            p.armRightRaise += 0.04
        default:
            break
        }
        return p
    }

    /// A waddle of small hops. `phase` counts walk cycles (two steps each); `amount` fades the gait in and out.
    /// Gaits: 0 the usual waddle, 1 bouncy and pleased with itself, 2 a tired shuffle, head low.
    func walk(phase: Float, amount a: Float, c: Float, gait: Int = 0) -> BuddyPose {
        var p = stand(c)
        let steps = phase * 2
        let u = steps - steps.rounded(.down)
        let side: Float = Int(steps.rounded(.down)) % 2 == 0 ? 1 : -1
        let air = 4 * u * (1 - u)
        let land = u < 0.6 ? (u / 0.12) * exp(1 - u / 0.12) : 0
        let bouncy = gait == 1
        let shuffle = gait == 2
        let hop: Float = bouncy ? 1.6 : (shuffle ? 0.35 : 1)
        let reach: Float = bouncy ? 1.1 : (shuffle ? 0.65 : 1)
        let arms: Float = bouncy ? 1.35 : (shuffle ? 0.45 : 1)
        p.lift = 0.13 * hop * air * a
        p.squash = 1 + (0.06 * hop * air - 0.09 * (bouncy ? 1.3 : 1) * land) * a
        p.roll = 0.06 * (shuffle ? 1.4 : 1) * side * sin(.pi * u) * a
        p.pitch = (shuffle ? 0.14 : (bouncy ? 0.06 : 0.09)) * a
        p.headPitch = (-0.03 + 0.035 * hop * air + (shuffle ? 0.09 : 0)) * a
        p.headRoll = -0.045 * side * sin(.pi * u) * a
        let stride = 0.42 * reach * side * cos(.pi * u) * a
        p.legLeftSwing = stride
        p.legRightSwing = -stride
        p.armLeftSwing = -0.4 * arms * side * cos(.pi * u) * a
        p.armRightSwing = 0.4 * arms * side * cos(.pi * u) * a
        p.armLeftRaise = 0.07 + (bouncy ? 0.3 : (shuffle ? 0.0 : 0.1)) * a
        p.armRightRaise = p.armLeftRaise
        return p
    }

    /// Sitting. Styles: 0 legs out, 1 swinging its feet, 2 leaning back on its hands, 3 hugging its knees,
    /// 4 cross-legged.
    func sit(_ c: Float, style: Int = 0) -> BuddyPose {
        var p = sitPlain(c)
        switch style {
        case 1:
            let kick = sin(c * 4.2)
            p.legLeftSwing = 1.15 + 0.28 * kick
            p.legRightSwing = 1.15 - 0.28 * kick
            p.headRoll += 0.04 * sin(c * 2.1)
            p.armLeftSwing = 0.35
            p.armRightSwing = 0.35
        case 2:
            p.pitch = -0.16
            p.armLeftSwing = -0.75
            p.armRightSwing = -0.75
            p.armLeftRaise = 0.3
            p.armRightRaise = 0.3
            p.legLeftSwing = 1.3
            p.legRightSwing = 1.3
            p.legLeftSpread = 0.1
            p.legRightSpread = 0.1
            p.headPitch = -0.06
        case 3:
            p.pitch = 0.12
            p.squash -= 0.02
            p.legLeftSwing = 1.6
            p.legRightSwing = 1.6
            p.legLeftSpread = 0.06
            p.legRightSpread = 0.06
            p.armLeftSwing = 1.25
            p.armRightSwing = 1.25
            p.armLeftRaise = -0.38
            p.armRightRaise = -0.38
            p.headRoll += 0.08
            p.headPitch = 0.06
        case 4:
            p.legLeftSwing = 1.0
            p.legRightSwing = 1.0
            p.legLeftSpread = 0.6
            p.legRightSpread = 0.6
            p.armLeftSwing = 0.55
            p.armRightSwing = 0.55
            p.armLeftRaise = -0.05
            p.armRightRaise = -0.05
            p.pitch = 0.02
        default:
            break
        }
        return p
    }

    private func sitPlain(_ c: Float) -> BuddyPose {
        var p = BuddyPose()
        let breath = c.wave(3.9)
        p.lift = -0.13
        p.squash = 1 + 0.014 * breath
        p.pitch = -0.03
        p.legLeftSwing = 1.25
        p.legRightSwing = 1.25
        p.legLeftSpread = 0.2
        p.legRightSpread = 0.2
        p.armLeftSwing = 0.22
        p.armRightSwing = 0.22
        p.armLeftRaise = 0.1 + 0.02 * breath
        p.armRightRaise = p.armLeftRaise
        p.headRoll = 0.04 * c.wave(6.1)
        // Now and then the feet wiggle.
        let wiggle = (c.cycle(8.3) * 8.3).window(2.0, 2.2, 3.0, 3.2) * sin(c * 13)
        p.legLeftSwing += 0.13 * wiggle
        p.legRightSwing -= 0.13 * wiggle
        p.shadow = 1.12
        return p
    }

    /// How much the worker looks up from the screen at you: a glance every 9 s.
    func workGlance(_ c: Float) -> Float {
        (c.cycle(9) * 9).window(5.6, 5.9, 6.8, 7.2)
    }

    func work(_ c: Float) -> BuddyPose {
        var p = sit(c)
        let glance = workGlance(c)
        let typing = ((c.wave(6.4) + 0.5) * 3).clamped01 * (1 - glance)
        p.spin = 0.45
        p.pitch = 0.1
        p.headPitch = 0.18 + 0.025 * c.wave(2.1) - 0.24 * glance
        p.headYaw = -0.42 * glance
        p.headRoll = 0.02 * c.wave(5.3)
        p.armLeftSwing = 1.0 + 0.11 * max(0, sin(c * 23)) * typing
        p.armRightSwing = 1.0 + 0.11 * max(0, sin(c * 23 + 2.6)) * typing
        p.armLeftRaise = -0.28
        p.armRightRaise = -0.28
        return p
    }

    /// Which exercise is on and how far into it: 0 jacks, 1 squats, 2 curls.
    func exercise(_ t: Float) -> (index: Int, local: Float) {
        let u = t.cycle(workoutLength) * workoutLength
        if u < 2.8 { return (0, u) }
        if u < 5.4 { return (1, u - 2.8) }
        return (2, u - 5.4)
    }

    func workout(_ t: Float, c: Float) -> BuddyPose {
        var p = stand(c)
        let (index, local) = exercise(t)
        if index == 0 {
            let active = local.window(0.05, 0.2, 2.55, 2.75)
            let u = (local - 0.1).cycle(0.64)
            let open = 0.5 - 0.5 * cos(2 * .pi * u)
            let hop = abs(sin(2 * .pi * u))
            p.lift += 0.17 * hop * active
            p.squash += (0.06 * hop - 0.07 * (1 - hop)) * active
            p.armLeftRaise += 1.35 * open * active
            p.armRightRaise = p.armLeftRaise
            p.armLeftSwing = 0.85 * open * active
            p.armRightSwing = p.armLeftSwing
            p.legLeftSpread = 0.5 * open * active
            p.legRightSpread = p.legLeftSpread
            p.headPitch -= 0.06 * open * active
        } else if index == 1 {
            let active = local.window(0.05, 0.25, 2.35, 2.6)
            let down = (0.5 - 0.5 * cos(2 * .pi * (local - 0.15).cycle(1.1))) * active
            p.lift -= 0.19 * down
            p.squash -= 0.13 * down
            p.pitch += 0.13 * down
            p.armLeftSwing = 0.25 * active + 1.2 * down
            p.armRightSwing = p.armLeftSwing
            p.armLeftRaise = 0.07 - 0.2 * active
            p.armRightRaise = p.armLeftRaise
            p.legLeftSpread = 0.28 * down
            p.legRightSpread = p.legLeftSpread
            p.legLeftSwing = 0.5 * down
            p.legRightSwing = p.legLeftSwing
        } else {
            let hold = local.window(0.0, 0.4, 3.2, 3.6)
            let left = (local - 0.45).window(0, 0.0001, 2.4, 2.4001) * (0.5 - 0.5 * cos(2 * .pi * (local - 0.45)))
            let right = (local - 0.95).window(0, 0.0001, 2.4, 2.4001) * (0.5 - 0.5 * cos(2 * .pi * (local - 0.95)))
            p.armLeftSwing = 0.35 * hold + 1.2 * left
            p.armRightSwing = 0.35 * hold + 1.2 * right
            p.armLeftRaise = 0.07 - 0.12 * hold
            p.armRightRaise = p.armLeftRaise
            p.roll += 0.04 * (left - right)
            p.squash -= 0.02 * max(left, right)
            p.legLeftSpread = 0.12 * hold
            p.legRightSpread = p.legLeftSpread
        }
        return p
    }

    /// Dumbbells show during the curls, popping in and out.
    func dumbbells(_ t: Float) -> Float {
        let (index, local) = exercise(t)
        guard index == 2 else { return 0 }
        return ((local - 0.0) / 0.35).overshoot * (1 - local.ramp(3.3, 3.55))
    }

    func workoutExpression(_ t: Float) -> String {
        let (index, local) = exercise(t)
        if index == 0 { return BuddyExpression.joy }
        if index == 1 {
            let down = 0.5 - 0.5 * cos(2 * .pi * (local - 0.15).cycle(1.1))
            return down > 0.55 ? BuddyExpression.effort : BuddyExpression.smile
        }
        return local > 0.4 && local < 3.3 ? BuddyExpression.effort : BuddyExpression.smile
    }

    /// Napping sitting up. Styles: 0 chin on its chest, 1 head fallen to one side.
    func nap(_ c: Float, style: Int = 0) -> BuddyPose {
        var p = sit(c)
        let breath = c.wave(4.4)
        let sink = (c.cycle(9.5) * 9.5).ramp(5.0, 5.6) * (1 - (c.cycle(9.5) * 9.5).ramp(5.6, 5.72))
        p.squash = 1 + 0.022 * breath
        p.pitch = 0.06
        p.headPitch = 0.3 + 0.05 * breath + 0.16 * sink
        p.headRoll = 0.12 + 0.02 * breath
        p.armLeftSwing = 0.35
        p.armRightSwing = 0.35
        p.eyeOpen = 0
        if style == 1 {
            p.headRoll = 0.36 + 0.02 * breath
            p.headPitch = 0.14 + 0.04 * breath + 0.1 * sink
            p.roll = 0.04
        }
        return p
    }

    func deepSleep(_ c: Float) -> BuddyPose {
        var p = BuddyPose()
        let breath = c.wave(5.2)
        p.tumble = -1.36
        p.shiftX = -1.0
        p.shiftY = 0.55
        p.headSquash = 1 + 0.03 * breath
        p.squash = 1 + 0.012 * breath
        p.headRoll = 0.1
        // Curled up: knees drawn in, one hand tucked by the cheek.
        let twitch = (c.cycle(11) * 11).window(6.0, 6.08, 6.15, 6.35)
        p.legLeftSwing = 0.95 + 0.25 * twitch
        p.legRightSwing = 0.7
        p.legLeftSpread = -0.1
        p.legRightSpread = 0.05
        p.armLeftSwing = 1.25
        p.armLeftRaise = -0.25
        p.armRightSwing = 0.7
        p.armRightRaise = 0.0
        p.pitch = 0.12
        p.headPitch = 0.08
        p.eyeOpen = 0
        p.shadow = 1.5
        return p
    }

    /// The nose bubble grows on the breath out and shrinks on the breath in.
    func bubble(_ c: Float) -> Float {
        0.5 - 0.5 * cos(2 * .pi * c / 5.2)
    }

    func crouch(_ amount: Float, c: Float) -> BuddyPose {
        var p = stand(c)
        let a = amount.smoothStep
        p.squash = 1 - 0.28 * a
        p.pitch = 0.14 * a
        p.headPitch = -0.08 * a
        p.armLeftSwing = -0.65 * a
        p.armRightSwing = -0.65 * a
        p.armLeftRaise = 0.07 + 0.3 * a
        p.armRightRaise = p.armLeftRaise
        return p
    }

    /// In the air. `rise` is the vertical speed in body heights per second (positive going up).
    /// Jumping styles: 0 arms up, 1 knees tucked, 2 a star, arms and legs flung wide.
    func air(rise: Float, mood: String, c: Float, style: Int = 0) -> BuddyPose {
        var p = BuddyPose()
        let up = (rise / 4).clamped01
        let down = (-rise / 4).clamped01
        if mood == BuddyAirMood.jump, style == 1 {
            p.squash = 0.95 + 0.06 * up
            p.pitch = 0.08
            p.legLeftSwing = 0.55 + 0.45 * up
            p.legRightSwing = 0.55 + 0.45 * up
            p.armLeftSwing = 1.0
            p.armRightSwing = 1.0
            p.armLeftRaise = 0.2 + 0.4 * down
            p.armRightRaise = 0.2 + 0.4 * down
            p.headPitch = 0.04
        } else if mood == BuddyAirMood.jump, style == 2 {
            p.squash = 1.05 + 0.05 * up
            p.armLeftRaise = 1.45 - 0.35 * down
            p.armRightRaise = 1.45 - 0.35 * down
            p.armLeftSwing = 0.25
            p.armRightSwing = 0.25
            p.legLeftSpread = 0.45 - 0.25 * down
            p.legRightSpread = 0.45 - 0.25 * down
            p.headPitch = -0.08
        } else if mood == BuddyAirMood.jump {
            p.squash = 1 + 0.12 * up - 0.02 * down
            p.pitch = -0.08 * up
            p.armLeftRaise = 1.1 + 0.15 * c.wave(0.45) - 0.5 * down
            p.armRightRaise = 1.1 - 0.15 * c.wave(0.45) - 0.5 * down
            p.armLeftSwing = 0.7
            p.armRightSwing = 0.7
            p.legLeftSwing = -0.45 * up + 0.15 * down
            p.legRightSwing = 0.35 * up + 0.15 * down
            p.headPitch = -0.06 * up + 0.04 * down
        } else {
            // Flailing: arms up and waving, legs kicking.
            p.squash = 1.07
            p.armLeftRaise = 1.2 + 0.25 * sin(c * 19)
            p.armRightRaise = 1.2 + 0.25 * sin(c * 19 + 1.7)
            p.armLeftSwing = 0.75
            p.armRightSwing = 0.75
            p.legLeftSwing = 0.35 * sin(c * 14)
            p.legRightSwing = -0.35 * sin(c * 14)
            p.headPitch = -0.08
        }
        p.shadow = 0
        return p
    }

    /// Just after touching down: knees give, arms out for balance. `strength` 0.45 for a light hop, up to 1.6 for
    /// a hard landing that goes deep and throws the arms wide.
    func land(_ t: Float, c: Float, strength: Float = 1) -> BuddyPose {
        var p = stand(c)
        let give = (1 - t.ramp(0.0, 0.25 + 0.12 * strength)) * strength
        p.squash -= 0.1 * give
        p.pitch += 0.05 * give
        p.armLeftRaise += 0.6 * give
        p.armRightRaise += 0.6 * give
        p.armLeftSwing += 0.2 * give
        p.armRightSwing += 0.2 * give
        p.legLeftSpread = 0.15 * give
        p.legRightSpread = 0.15 * give
        return p
    }

    /// Flying on the ears. Styles: 0 arms out like a glider, legs trailing together, a gentle sway; 1 paddling
    /// through the air, arms stroking in turn, feet kicking.
    func float(_ c: Float, style: Int = 0) -> BuddyPose {
        var p = glide(c)
        guard style == 1 else { return p }
        let stroke = sin(c * 5.5)
        p.armLeftSwing = 0.45 + 0.55 * stroke
        p.armRightSwing = 0.45 - 0.55 * stroke
        p.armLeftRaise = 0.75 + 0.15 * cos(c * 5.5)
        p.armRightRaise = 0.75 - 0.15 * cos(c * 5.5)
        p.legLeftSwing = -0.2 + 0.25 * sin(c * 7)
        p.legRightSwing = -0.2 - 0.25 * sin(c * 7)
        p.roll += 0.04 * stroke
        return p
    }

    private func glide(_ c: Float) -> BuddyPose {
        var p = BuddyPose()
        p.squash = 1.04 + 0.02 * c.wave(0.36)
        p.pitch = -0.04
        p.roll = 0.05 * c.wave(2.2)
        p.armLeftRaise = 0.95 + 0.12 * c.wave(0.36)
        p.armRightRaise = 0.95 + 0.12 * c.wave(0.36, 0.5)
        p.armLeftSwing = 0.25
        p.armRightSwing = 0.25
        p.legLeftSwing = -0.25 + 0.08 * c.wave(0.8)
        p.legRightSwing = -0.15 + 0.08 * c.wave(0.8, 0.5)
        p.legLeftSpread = -0.05
        p.legRightSpread = -0.05
        p.headPitch = -0.05
        p.shadow = 0
        return p
    }

    // MARK: - Knocked over

    /// Length of the whole fall, lying there and getting up: on its side, or on its bottom.
    let sideFallLength: Float = 2.9
    let seatFallLength: Float = 1.9

    /// Knocked off its feet. `side` 1 or -1 lies on that side, 0 landed on its bottom; `start` is the roll it hit the
    /// ground with, so the fall carries on from the air. `t` is the time since it hit.
    func fallen(_ t: Float, side: Int, start: Float, c: Float) -> BuddyPose {
        side == 0 ? seatFall(t, start: start, c: c) : sideFall(t, side: Float(side), start: start, c: c)
    }

    /// Hits the ground on its side and bounces a little; lies there dazed, limbs flopping out, a leg twitching;
    /// props itself up on the lower arm, sits up, stands with a hop and shakes its head.
    private func sideFall(_ t: Float, side s: Float, start: Float, c: Float) -> BuddyPose {
        let lying = lie(side: s, t: t, c: c)
        if t < 0.22 {
            // The roll from the air carries on onto its side, and its middle drops to the ground.
            var p = lying
            let u = 1 - pow(1 - t / 0.22, 2)
            roll(&p, start + (1.38 * s - start) * u, around: 1.1 + (0.7 - 1.1) * u)
            p.shadow = 1.5 * u
            return p
        }
        var p = lying
        p.shiftY += 0.09 * ((t - 0.22) / 0.26).hump
        guard t > 1.3 else { return p }
        p = p.mixed(with: propped(side: s, c: c), amount: t.ramp(1.3, 1.8))
        p = p.mixed(with: sit(c), amount: t.ramp(1.75, 2.2))
        getUp(&p, from: 2.15, t: t, c: c)
        return p
    }

    /// Lands on its bottom with a bump, legs flung up; sits there wobbling a moment, then gets up.
    private func seatFall(_ t: Float, start: Float, c: Float) -> BuddyPose {
        var seat = sit(c)
        let kick = 1 - t.ramp(0.05, 0.6)
        seat.lift = -0.18 + 0.05 * (1 - kick)
        seat.legLeftSwing += 0.35 * kick
        seat.legRightSwing += 0.35 * kick
        seat.armLeftRaise = 0.1 + 0.9 * kick
        seat.armRightRaise = seat.armLeftRaise
        seat.headRoll += 0.12 * sin(t * 7) * (1 - t.ramp(0.3, 0.9))
        var p = seat
        if t < 0.16 {
            // Still a little rolled from the air: straightens as it sits down hard.
            let u = (t / 0.16).smoothStep
            p = stand(c).mixed(with: seat, amount: u)
            roll(&p, start * (1 - u), around: 1.1)
        }
        getUp(&p, from: 0.9, t: t, c: c)
        return p
    }

    /// From sitting: up onto its feet with a little hop, arms out for balance, then a quick shake of the head.
    private func getUp(_ p: inout BuddyPose, from begin: Float, t: Float, c: Float) {
        guard t > begin else { return }
        p = p.mixed(with: stand(c), amount: t.ramp(begin, begin + 0.4))
        let hop = ((t - begin - 0.15) / 0.3).hump
        p.lift += 0.09 * hop
        p.squash += 0.05 * hop - 0.06 * ((t - begin) / 0.15).hump
        let balance = t.window(begin, begin + 0.15, begin + 0.4, begin + 0.6)
        p.armLeftRaise += 0.5 * balance
        p.armRightRaise += 0.5 * balance
        let shake = t.window(begin + 0.45, begin + 0.5, begin + 0.65, begin + 0.75)
        p.headYaw += 0.22 * sin((t - begin) * 32) * shake
        p.headRoll += 0.06 * sin((t - begin) * 32 + 1) * shake
    }

    /// On its side, dazed: limbs flung out at the hit settle into a sprawl, the head wobbles, a leg twitches.
    private func lie(side s: Float, t: Float, c: Float) -> BuddyPose {
        var p = BuddyPose()
        roll(&p, 1.38 * s, around: 0.7)
        let settle = t.ramp(0.12, 0.7)
        p.armLeftRaise = 1.15 - 0.6 * settle
        p.armRightRaise = p.armLeftRaise
        p.armLeftSwing = 0.5 - 0.25 * settle
        p.armRightSwing = 0.5 - 0.15 * settle
        p.legLeftSpread = 0.25
        p.legRightSpread = 0.2
        p.legLeftSwing = 0.4 - 0.25 * settle + 0.3 * t.window(0.95, 1.0, 1.05, 1.2)
        p.legRightSwing = -0.1 + 0.1 * settle
        p.headRoll = 0.1 * s + 0.07 * sin(c * 5) * (1 - t.ramp(0.6, 1.3))
        p.squash = 1 + 0.015 * c.wave(2.6)
        p.shadow = 1.5
        return p
    }

    /// Half up: propped on the arm it lies on, the other arm across, knees drawn in.
    private func propped(side s: Float, c: Float) -> BuddyPose {
        var p = BuddyPose()
        roll(&p, 0.55 * 1.38 * s, around: 0.7)
        // Rolled with a negative angle it lies on its left side (screen right), so the left arm braces.
        let brace: Float = 1.1
        let across: Float = -0.1
        p.armLeftRaise = s < 0 ? brace : across
        p.armRightRaise = s < 0 ? across : brace
        p.armLeftSwing = s < 0 ? 0.2 : 0.6
        p.armRightSwing = s < 0 ? 0.6 : 0.2
        p.legLeftSwing = 0.9
        p.legRightSwing = 0.9
        p.legLeftSpread = 0.15
        p.legRightSpread = 0.15
        p.headRoll = -0.12 * s
        p.squash = 0.97
        p.shadow = 1.2
        return p
    }

    /// Rolls the body by `angle` like a ball of radius `height` resting on the ground: it rolls in place and keeps
    /// touching the ground.
    private func roll(_ p: inout BuddyPose, _ angle: Float, around height: Float) {
        p.tumble = angle
        p.shiftX = height * sin(angle)
        p.shiftY = height * (1 - cos(angle))
    }

    /// Picked up. It always starts kicking and flailing; style 1 then calms down and just dangles, swinging.
    /// `t` is the time since it was picked up.
    func held(_ c: Float, t: Float = 0, style: Int = 0) -> BuddyPose {
        let p = kicking(c)
        guard style == 1 else { return p }
        var dangle = BuddyPose()
        dangle.squash = 1.09
        dangle.armLeftRaise = 0.32 + 0.05 * sin(c * 2.3)
        dangle.armRightRaise = 0.32 - 0.05 * sin(c * 2.3)
        dangle.armLeftSwing = 0.12
        dangle.armRightSwing = 0.12
        dangle.legLeftSwing = 0.14 * sin(c * 2.6)
        dangle.legRightSwing = 0.14 * sin(c * 2.6 + 0.9)
        dangle.headRoll = 0.1 * sin(c * 1.7)
        dangle.headPitch = 0.05
        dangle.shadow = 0
        return p.mixed(with: dangle, amount: t.ramp(0.6, 1.3))
    }

    private func kicking(_ c: Float) -> BuddyPose {
        var p = BuddyPose()
        p.squash = 1.07
        p.legLeftSwing = 0.45 * sin(c * 10)
        p.legRightSwing = -0.45 * sin(c * 10)
        p.armLeftRaise = 1.0 + 0.18 * sin(c * 8)
        p.armRightRaise = 1.0 - 0.18 * sin(c * 8)
        p.armLeftSwing = 0.6
        p.armRightSwing = 0.6
        p.headRoll = 0.06 * sin(c * 4.5)
        p.shadow = 0
        return p
    }
}
