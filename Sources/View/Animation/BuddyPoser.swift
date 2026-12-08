import Foundation
import simd

/// Turns the body's state into a living pose every frame: blends the activities (each done in one of its styles),
/// lays the idle life, gestures and springy reactions on top, points the eyes and head, blinks, chooses the face,
/// and runs the props and effects.
@MainActor
final class BuddyPoser {
    private let _rig: BuddyFigureRig
    private let _effects: BuddyEffects
    private let _poses: BuddyActivityPoses
    private let _kinematics: BuddyKinematics
    private var _secondary: BuddySecondaryMotion
    private let _player: BuddyGesturePlayer
    private let _life = BuddyIdleLife()
    private let _onAffection: (Float) -> Void
    /// The style each activity is being done in, and the one it is changing from.
    private var _styles: [String: BuddyPoseStyle] = [:]
    private var _styleFades: [String: (from: BuddyPoseStyle, start: Float)] = [:]
    private let _styleFadeTime: Float = 0.9
    /// Activities that look as good the other way round.
    private let _mirrorable: Set<String> = [BuddyActivity.stand, BuddyActivity.sit, BuddyActivity.nap, BuddyActivity.deepSleep]
    private var _landStrength: Float = 1

    private var _clock: Float = 0
    private var _target = BuddyActivity.stand
    private var _weights: [String: Float] = [BuddyActivity.stand: 1]
    private var _started: [String: Float] = [:]
    private let _blendTimes: [String: Float] = [
        BuddyActivity.stand: 0.35, BuddyActivity.walk: 0.22, BuddyActivity.sit: 0.5, BuddyActivity.work: 0.6,
        BuddyActivity.workout: 0.4, BuddyActivity.nap: 0.9, BuddyActivity.deepSleep: 1.4, BuddyActivity.crouch: 0.1,
        BuddyActivity.air: 0.1, BuddyActivity.land: 0.05, BuddyActivity.held: 0.1, BuddyActivity.float: 0.3,
        BuddyActivity.fallen: 0.06, BuddyActivity.paint: 0.6, BuddyActivity.build: 0.5, BuddyActivity.read: 0.8,
    ]

    private var _walkPhase: Float = 0
    private var _walkAmount = BuddySpring(stiffness: 120, damping: 22)
    private var _facing = BuddySpring(stiffness: 150, damping: 23)
    private var _headYaw = BuddySpring(stiffness: 70, damping: 15)
    private var _headPitch = BuddySpring(stiffness: 70, damping: 15)
    private var _eyeX = BuddySpring(stiffness: 1400, damping: 75)
    private var _eyeY = BuddySpring(stiffness: 1400, damping: 75)
    private var _squash = BuddySpring(stiffness: 260, damping: 9)
    private var _headSquash = BuddySpring(stiffness: 320, damping: 11)
    private var _leanPitch = BuddySpring(stiffness: 90, damping: 13)
    private var _leanRoll = BuddySpring(stiffness: 90, damping: 13)
    private var _swing = BuddySpring(stiffness: 26, damping: 2.4)
    private var _affection = BuddySpring(stiffness: 25, damping: 10)
    private var _lastVelocity = SIMD2<Float>(0, 0)
    private var _acceleration = SIMD2<Float>(0, 0)
    /// Reaching out for files dragged over it.
    private var _reach = BuddySpring(stiffness: 140, damping: 17)
    /// Size of the held files' picture: pops in with a little overshoot, shrinks away when they are gone.
    private var _itemShown = BuddySpring(stiffness: 230, damping: 15)
    /// 1 holds the files in its arms, 0 has set them down beside it (busy with the laptop, the workout, deep sleep).
    private var _itemInArms = BuddySpring(stiffness: 40, damping: 12.6, value: 1)
    private var _reachTime: Float = -10
    private var _catchTime: Float = -10
    private var _wasOffered = false
    private var _lastHolding = 0
    private var _catchSparkles = false
    /// 1 lively, lower when tired: eased, so a change of mood shows gradually.
    private var _energy: Float = 1
    private var _nextRaindrop: Float = 6
    private var _raindropHitsAt: Float = -10
    private var _nextSnowflake: Float = 2
    private var _nextHeatSweat: Float = 8
    /// Activities that need the hands: the held files wait on the ground meanwhile.
    private let _handsBusy: Set<String> = [BuddyActivity.work, BuddyActivity.workout, BuddyActivity.paint, BuddyActivity.build,
                                            BuddyActivity.read]

    private var _nextBlink: Float = 2
    private var _microSaccade = SIMD2<Float>(0, 0)
    private var _nextMicroSaccade: Float = 0
    private var _lastEyeTarget = SIMD2<Float>(0, 0)
    private var _blinkStart: Float = -10
    private var _doubleBlink = false
    private var _nextSaccade: Float = 1
    private var _saccade = SIMD2<Float>(0, 0)
    private var _nextSleepy: Float = 0
    private var _sleepyCount = 0
    private var _nextSweat: Float = 0
    private var _nextTrail: Float = 0
    private var _landTime: Float = -10
    private var _heldTime: Float = -10
    private var _lastActivity = BuddyActivity.stand
    /// The outfit it wears (`BuddySkin`).
    private var _skin = BuddySkin.classic
    /// The forest fairy's wings: where they are in their beat, and how hard and wide they beat, eased.
    private var _wingPhase: Float = 0
    private var _wingBeat = BuddySpring(stiffness: 90, damping: 16)
    private var _wingSpread = BuddySpring(stiffness: 60, damping: 13)
    private var _nextWingFlex: Float = 6
    private var _wingFlexStart: Float = -10
    /// Bellplume's twin tails, on springs so they lag behind the head and swing back: how far they fly out, how they
    /// keep hanging down while the head tips, how far behind they trail, and how hard they beat in flight.
    private var _pigtailOut = BuddySpring(stiffness: 55, damping: 6.5)
    private var _pigtailHang = BuddySpring(stiffness: 38, damping: 4.5)
    private var _pigtailBack = BuddySpring(stiffness: 45, damping: 6)
    private var _pigtailFlap = BuddySpring(stiffness: 90, damping: 16)
    private var _pigtailPhase: Float = 0
    /// Bellplume hums along at the laptop now and then: a note drifts up beside its head.
    private var _nextHum: Float = 5
    /// The Dragon Prince's tail, on springs: swung round by turns and steps, lifted in the air, swishing idly.
    private var _tailSwing = BuddySpring(stiffness: 30, damping: 5)
    private var _tailLift = BuddySpring(stiffness: 40, damping: 7)
    private var _lastFacing: Float = 0
    /// Its projects: the easel, the tower, the book, and a find carried home.
    private let _props: BuddyProjectProps
    private let _projectPoses: BuddyProjectPoses
    private var _project: BuddyProjectTimeline?
    /// The find in its hand, shown by a spring so it pops in and shrinks away.
    private var _carried: String?
    private var _carryShown = BuddySpring(stiffness: 200, damping: 15)
    /// It says nothing: what it feels shows over its head (`BuddyThought` to the effect).
    private let _emotes: [String: String] = [
        BuddyThought.curious: BuddyEffectKind.question, BuddyThought.lonely: BuddyEffectKind.heart,
        BuddyThought.ignored: BuddyEffectKind.sweat, BuddyThought.nope: BuddyEffectKind.anger, BuddyThought.hmph: BuddyEffectKind.anger,
        BuddyThought.forgiven: BuddyEffectKind.heart, BuddyThought.idea: BuddyEffectKind.idea,
    ]
    private var _pendingEmotes: [String] = []
    /// Sulking: turned its back (on this side), and how far round it is.
    private var _sulkSide: Float = 1
    private var _wasSulking = false
    private var _sulkTurn = BuddySpring(stiffness: 45, damping: 11)

    init(rig: BuddyFigureRig, effects: BuddyEffects, kinematics: BuddyKinematics, gestures: [BuddyGesture],
         props: BuddyProjectProps, onAffection: @escaping (Float) -> Void) {
        _rig = rig
        _effects = effects
        _props = props
        _poses = BuddyActivityPoses()
        _projectPoses = BuddyProjectPoses(poses: _poses)
        _kinematics = kinematics
        _secondary = BuddySecondaryMotion(kinematics: kinematics)
        _player = BuddyGesturePlayer(gestures: gestures, effects: effects)
        _onAffection = onAffection
    }

    /// `pointsPerUnit` converts screen points to body units.
    func update(body: BuddyBody, events: [BuddyBodyEvent], dt rawDt: Float, pointsPerUnit: Float) {
        let dt = min(max(rawDt, 0.0001), 1.0 / 20)
        _clock += dt
        _clockStep = dt
        speedScale = pointsPerUnit * 2.3
        handle(events)
        retarget(body.activity)
        updateWeights(dt: dt)

        let velocity = SIMD2<Float>(Float(body.velocityX), Float(body.velocityY)) / pointsPerUnit
        let acceleration = (velocity - _lastVelocity) / dt
        _lastVelocity = velocity
        _acceleration += (simd_clamp(acceleration, SIMD2(repeating: -200), SIMD2(repeating: 200)) - _acceleration) * (1 - exp(-dt / 0.06))

        _energy += (Float(body.mood.energy) - _energy) * (1 - exp(-dt / 3))
        let calm = (weight(BuddyActivity.stand) + weight(BuddyActivity.sit)) * (_player.isPlaying ? 0.3 : 1)
        let asleep = weight(BuddyActivity.nap) + weight(BuddyActivity.deepSleep) > 0.5
        _life.update(clock: _clock, dt: dt, calm: calm, sitting: weight(BuddyActivity.sit) > weight(BuddyActivity.stand),
                     energy: _energy, alert: alertness(body), asleep: asleep)
        if _life.takeRestyle() { restyle(weight(BuddyActivity.sit) > weight(BuddyActivity.stand) ? BuddyActivity.sit : BuddyActivity.stand) }
        var pose = blendedPose(body: body, speed: abs(velocity.x), dt: dt)
        applyTiredness(&pose)
        _life.apply(&pose, calm: calm, moving: weight(BuddyActivity.walk))
        _player.apply(&pose, clock: _clock, step: _clockStep)
        applyHands(&pose, body: body, dt: dt)
        applyFacing(&pose, body: body, dt: dt)
        applyReactions(&pose, body: body, dt: dt)
        applyLook(&pose, body: body, pointsPerUnit: pointsPerUnit, dt: dt)
        pose.eyeOpen *= blink() * (1 - 0.3 * tiredness())

        let offset = SIMD3<Float>(Float(body.x), Float(body.y), 0) / pointsPerUnit
        var sway = _secondary.update(pose: pose, offset: offset, dt: dt)
        // Flying: the ears beat like little wings.
        let flying = weight(BuddyActivity.float)
        sway.earLeft = _life.ears.left * (1 - flying)
        sway.earRight = _life.ears.right * (1 - flying)
        if flying > 0 {
            sway.ears = sway.ears * (1 - flying) + 0.5 * sin(_clock * 2 * .pi * 5.2) * flying
            sway.tailsBack += 0.35 * flying
        }
        _rig.apply(pose, sway: sway)
        if BuddySkin.hasWings(_skin) { updateWings(pose: pose, body: body, dt: dt) }
        if _skin == BuddySkin.dragonPrince { updateDragonTail(pose: pose, body: body, dt: dt) }
        if _skin == BuddySkin.bellplume { updatePigtails(pose: pose, body: body, sway: sway, dt: dt) }
        _rig.setExpression(expression(body: body))
        _rig.update(dt: dt)
        updateProps(pose: pose, body: body, dt: dt)
        _affection.step(towards: Float(body.affection), dt: dt)
        // Out in the cold the cheeks are rosy.
        _onAffection(max(0, _affection.value, body.mood.weather?.isCold == true ? 0.4 : 0))
        _lastActivity = body.activity
    }

    // MARK: - Activities

    /// The project on the go, when it is `kind`.
    private func project(_ kind: String) -> BuddyProjectTimeline? {
        _project?.kind == kind ? _project : nil
    }

    /// Something is moving fast enough to need smooth frames: a gesture, effects, a change of activity, a bounce.
    var isAnimating: Bool {
        _player.isPlaying || _effects.isBusy || _weights.count > 1 || abs(_squash.speed) > 0.05 || abs(_headSquash.speed) > 0.05
            || abs(_facing.speed) > 0.05 || abs(_sulkTurn.speed) > 0.05
    }

    /// The painting it is about to paint: the easel gets a blank canvas for it.
    func startPainting(_ plan: BuddyPaintingPlan) {
        _props.startPainting(plan)
    }

    private func retarget(_ activity: String) {
        guard activity != _target else { return }
        _target = activity
        // A fresh start picks a fresh style; one still fading out keeps its own.
        if (_weights[activity] ?? 0) < 0.05 { _styles[activity] = pickStyle(for: activity, avoiding: nil) }
        _started[activity] = _clock
        if activity == BuddyActivity.land { _landTime = _clock }
        if activity == BuddyActivity.held { _heldTime = _clock }
        if _weights[activity] == nil { _weights[activity] = 0 }
    }

    private func updateWeights(dt: Float) {
        let rate = dt / (_blendTimes[_target] ?? 0.3)
        for (activity, weight) in _weights {
            if activity == _target {
                _weights[activity] = min(1, weight + rate)
            } else {
                let next = weight - rate
                _weights[activity] = next <= 0 ? nil : next
            }
        }
    }

    private func weight(_ activity: String) -> Float {
        (_weights[activity] ?? 0).smoothStep
    }

    private func localTime(_ activity: String) -> Float {
        _clock - (_started[activity] ?? 0)
    }

    /// The activity's pose in its current style; while the style is changing, blended from the old one.
    private func pose(for activity: String, body: BuddyBody, speed: Float) -> BuddyPose {
        let style = _styles[activity] ?? BuddyPoseStyle(index: 0, isMirrored: false)
        let current = pose(for: activity, style: style, body: body)
        guard let fade = _styleFades[activity] else { return current }
        let u = (_clock - fade.start) / _styleFadeTime
        guard u < 1 else {
            _styleFades[activity] = nil
            return current
        }
        return pose(for: activity, style: fade.from, body: body).mixed(with: current, amount: u.smoothStep)
    }

    private func pose(for activity: String, style: BuddyPoseStyle, body: BuddyBody) -> BuddyPose {
        let c = _clock
        let s = style.index
        var p: BuddyPose
        switch activity {
        case BuddyActivity.walk:
            p = _poses.walk(phase: _walkPhase, amount: _walkAmount.value.clamped01, c: c, gait: s)
        case BuddyActivity.sit: p = _poses.sit(c, style: s)
        case BuddyActivity.work: p = _poses.work(localTime(activity))
        case BuddyActivity.workout: p = _poses.workout(localTime(activity), c: c)
        case BuddyActivity.nap: p = _poses.nap(c, style: s)
        case BuddyActivity.deepSleep: p = _poses.deepSleep(c)
        case BuddyActivity.crouch: p = _poses.crouch(Float(body.crouch), c: c)
        case BuddyActivity.air: p = _poses.air(rise: Float(body.velocityY) / max(1, speedScale), mood: body.airMood, c: c, style: s)
        case BuddyActivity.land: p = _poses.land(localTime(activity), c: c, strength: _landStrength)
        case BuddyActivity.held: p = _poses.held(c, t: localTime(activity), style: s)
        case BuddyActivity.fallen:
            p = _poses.fallen(localTime(activity), side: body.fallSide, start: Float(body.tumble), c: c)
        case BuddyActivity.float: p = _poses.float(c, style: s)
        case BuddyActivity.paint:
            let timeline = project(BuddyProject.paint)
            p = _projectPoses.paint(timeline?.time(at: c) ?? localTime(activity), progress: timeline?.progress(at: c) ?? 0, c: c)
        case BuddyActivity.build:
            p = project(BuddyProject.tower).map { _projectPoses.build($0, clock: c, c: c) } ?? _poses.stand(c)
        case BuddyActivity.read: p = _projectPoses.read(localTime(activity), c: c)
        default: p = _poses.stand(c, style: s)
        }
        return style.isMirrored ? p.mirrored() : p
    }

    /// A style for an activity, different from `avoiding` when there is a choice. Walking picks its gait by mood:
    /// a shuffle when tired, now and then a bouncy walk when lively.
    private func pickStyle(for activity: String, avoiding old: BuddyPoseStyle?) -> BuddyPoseStyle {
        let mirrored = _mirrorable.contains(activity) && Bool.random()
        if activity == BuddyActivity.walk {
            let roll = Float.random(in: 0...1)
            let gait = _energy < 0.6 ? (roll < 0.8 ? 2 : 0) : (_energy > 0.85 && roll < 0.3 ? 1 : 0)
            return BuddyPoseStyle(index: gait, isMirrored: false)
        }
        let count = _poses.styles(of: activity)
        var index = Int.random(in: 0..<count)
        if let old, count > 1, index == old.index { index = (index + 1 + Int.random(in: 0..<(count - 1))) % count }
        return BuddyPoseStyle(index: index, isMirrored: mirrored)
    }

    /// Dresses it in an outfit (`BuddySkin`). `animated` changes it with a puff of sparkles (and petals for the fairy,
    /// notes for Bellplume).
    func setSkin(_ skin: String, animated: Bool) {
        _skin = skin
        _rig.setOutfit(skin)
        _effects.setSkin(skin)
        if !BuddySkin.hasWings(skin) { _rig.setWings(sweep: 0, lift: 0) }
        guard animated else { return }
        _squash.kick(-4)
        _headSquash.kick(-3)
        for index in 0..<7 {
            let angle = Float(index) / 7 * 2 * .pi
            _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(1.0 * cos(angle), 1.2 + 0.9 * sin(angle), 0.4),
                                          size: Float.random(in: 0.14...0.2)))
        }
        if skin == BuddySkin.forestFairy {
            _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.petals, position: SIMD3(0, 1.9, 0.3), size: 0.16))
        }
        if skin == BuddySkin.dragonPrince {
            for index in 0..<10 {
                _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.ember, position: SIMD3(Float.random(in: -0.9...0.9), 0.3 + Float(index) * 0.17, 0.3),
                                              size: Float.random(in: 0.1...0.15)))
            }
        }
        if skin == BuddySkin.bellplume {
            for (x, y) in [(Float(-1.05), Float(1.7)), (1.0, 1.95), (0.15, 2.45)] {
                _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.note, position: SIMD3(x, y, 0.3), size: 0.22))
            }
        }
    }

    /// For the off-screen probe: shows an activity in a chosen style.
    func setStyle(_ style: BuddyPoseStyle, for activity: String) {
        _styles[activity] = style
        _styleFades[activity] = nil
    }

    /// Stands or sits differently from now on, easing over from how it was.
    private func restyle(_ activity: String) {
        let old = _styles[activity] ?? BuddyPoseStyle(index: 0, isMirrored: false)
        _styleFades[activity] = (old, _clock)
        _styles[activity] = pickStyle(for: activity, avoiding: old)
    }

    /// How alert it is, 0...1: perks the ears.
    private func alertness(_ body: BuddyBody) -> Float {
        if body.isOffered { return 1 }
        if body.isHovered { return 0.65 }
        let busy = weight(BuddyActivity.air) + weight(BuddyActivity.held) + weight(BuddyActivity.float) + weight(BuddyActivity.crouch)
        return max(0.2, min(1, busy))
    }

    /// Points per body height, for turning screen speeds into body heights per second.
    private var speedScale: Float = 150

    private func blendedPose(body: BuddyBody, speed: Float, dt: Float) -> BuddyPose {
        let walking = body.activity == BuddyActivity.walk
        _walkAmount.step(towards: walking ? min(1, speed / 1.4) : 0, dt: dt)
        _walkPhase += speed * dt / 1.3
        var result: BuddyPose?
        var total: Float = 0
        for (activity, _) in _weights.sorted(by: { $0.key < $1.key }) {
            let w = weight(activity)
            guard w > 0.0001 else { continue }
            let next = pose(for: activity, body: body, speed: speed)
            if let current = result {
                total += w
                result = current.mixed(with: next, amount: w / total)
            } else {
                result = next
                total = w
            }
        }
        return result ?? _poses.stand(_clock)
    }

    // MARK: - Gestures

    private func handle(_ events: [BuddyBodyEvent]) {
        for event in events {
            switch event.kind {
            case BuddyBodyEventKind.gesture:
                _player.start(event.name, at: _clock, length: Float(event.amount))
            case BuddyBodyEventKind.land:
                let impact = Float(event.amount)
                _landStrength = max(0.45, min(1.6, 0.45 + impact / 10))
                _squash.kick(-min(9, 0.9 + impact * 0.9))
                _headSquash.kick(-min(6, impact * 0.5))
            case BuddyBodyEventKind.takeOff:
                _squash.kick(4)
            case BuddyBodyEventKind.boop:
                _squash.kick(-4.5)
                _headSquash.kick(-3)
            case BuddyBodyEventKind.bump:
                _headSquash.kick(-Float(event.amount) * 0.4)
            case BuddyBodyEventKind.grab:
                _squash.kick(3)
            case BuddyBodyEventKind.catchItem:
                caught(isNew: event.amount > 0)
            case BuddyBodyEventKind.thought:
                if let emote = _emotes[event.name] { _pendingEmotes.append(emote) }
            case BuddyBodyEventKind.found:
                _pendingEmotes.append(BuddyEffectKind.exclaim)
            case BuddyBodyEventKind.project:
                _project = BuddyProjectTimeline(kind: event.name, start: _clock, length: Float(event.amount))
            case BuddyBodyEventKind.projectEnded:
                // A tower that was finished still falls over; anything else is put away.
                if event.amount < 0.5 || event.name != BuddyProject.tower { _project = nil }
            case BuddyBodyEventKind.meal:
                if event.name.isEmpty {
                    // Stopped mid-meal: the rest of the dish goes.
                    if let playing = _player.playing, playing.hasPrefix("eat") { _player.stop(at: _clock) }
                } else {
                    _meal = BuddyMenu.food(id: event.name)
                }
            default:
                break
            }
        }
    }

    private var _clockStep: Float = 1.0 / 60

    // MARK: - Hands: reaching for files, holding them

    /// Files landed in the hands: they pop in there (even when busy, for a moment, to show them off).
    private func caught(isNew: Bool) {
        if _itemShown.value < 0.3 {
            _itemShown.value = 0
            _itemShown.speed = 0
            _itemInArms.value = 1
            _itemInArms.speed = 0
        } else {
            _itemShown.kick(4)
        }
        _squash.kick(-3)
        _catchSparkles = true
        if isNew { _catchTime = _clock }
    }

    /// Laid over everything else: arms out and grabby while files hover over the buddy, arms around the files it holds.
    private func applyHands(_ pose: inout BuddyPose, body: BuddyBody, dt: Float) {
        if body.isOffered, !_wasOffered {
            _reachTime = _clock
            _squash.kick(2.5)
        }
        _wasOffered = body.isOffered
        _reach.step(towards: body.isOffered ? 1 : 0, dt: dt)
        _itemShown.step(towards: body.holding > 0 ? 1 : 0, dt: dt)
        if body.holding > 0 {
            _itemInArms.step(towards: _clock - _catchTime < 0.9 ? 1 : handsFree(), dt: dt)
        }

        let hold = _itemInArms.value.clamped01 * _itemShown.value.clamped01
        if hold > 0.001 {
            let breath = _clock.wave(3.6)
            setArms(&pose, left: (1.08 + 0.03 * breath, -0.32), right: (1.08 + 0.03 * breath, -0.32), amount: hold)
        }
        // A find in its right hand, held up in front (picking it up and packing it away move the arm themselves).
        if let carrying = body.carrying, carrying != _carried { _carried = carrying }
        _carryShown.step(towards: body.carrying != nil ? 1 : 0, dt: dt)
        if body.carrying == nil, _carryShown.value < 0.01 { _carried = nil }
        let handling = [BuddyGestureKind.pickUp, BuddyGestureKind.pack, BuddyGestureKind.rummage].contains(_player.playing ?? "")
        let carry = _carryShown.value.clamped01 * (handling ? 0 : 1) * (1 - weight(BuddyActivity.held))
        if carry > 0.001 {
            pose.armRightSwing += (1.05 - pose.armRightSwing) * carry
            pose.armRightRaise += (-0.38 - pose.armRightRaise) * carry
        }
        // Sulking: arms folded.
        let sulk = (abs(_sulkTurn.value) / 2.4).clamped01
        if sulk > 0.001 { setArms(&pose, left: (1.12, -0.72), right: (1.0, -0.78), amount: sulk) }
        let reach = max(0, min(1.1, _reach.value))
        if reach > 0.001 {
            let grab = sin(_clock * 10)
            // Both arms up towards the files, hands opening and closing in turn: gimme.
            setArms(&pose, left: (0.8 + 0.1 * grab, 1.05 + 0.14 * grab), right: (0.8 - 0.1 * grab, 1.05 - 0.14 * grab), amount: reach)
            pose.squash += 0.02 * grab * reach
        }
    }

    /// How much of the current activity leaves the hands free to hold something, 0...1.
    private func handsFree() -> Float {
        var free: Float = 0
        var total: Float = 0
        for (activity, _) in _weights {
            let w = weight(activity)
            total += w
            if !_handsBusy.contains(activity) { free += w }
        }
        return total > 0.0001 ? free / total : 1
    }

    /// Moves both arms towards (swing, raise) by `amount`.
    private func setArms(_ pose: inout BuddyPose, left: (Float, Float), right: (Float, Float), amount: Float) {
        pose.armLeftSwing += (left.0 - pose.armLeftSwing) * amount
        pose.armLeftRaise += (left.1 - pose.armLeftRaise) * amount
        pose.armRightSwing += (right.0 - pose.armRightSwing) * amount
        pose.armRightRaise += (right.1 - pose.armRightRaise) * amount
    }

    // MARK: - Facing, reactions, look

    private func applyFacing(_ pose: inout BuddyPose, body: BuddyBody, dt: Float) {
        let moving = [BuddyActivity.walk, BuddyActivity.air, BuddyActivity.crouch, BuddyActivity.land,
                      BuddyActivity.float].contains(body.activity)
        var target: Float = moving ? Float(body.facing) * 0.95 : 0
        if body.activity == BuddyActivity.air && body.airMood != BuddyAirMood.jump { target *= 0.4 }
        _facing.step(towards: target, dt: dt)
        pose.facing += _facing.value
        // Cross: it turns its back on you, and peeks back over its shoulder now and then.
        if body.isSulking != _wasSulking {
            _wasSulking = body.isSulking
            if body.isSulking { _sulkSide = Bool.random() ? 1 : -1 }
        }
        _sulkTurn.step(towards: body.isSulking ? _sulkSide * 2.4 : 0, dt: dt)
        pose.facing += _sulkTurn.value
        let peek = body.isSulking ? (_clock.cycle(6.5) * 6.5).window(4.2, 4.5, 5.2, 5.6) : 0
        pose.headYaw -= _sulkSide * 0.95 * peek
    }

    private func applyReactions(_ pose: inout BuddyPose, body: BuddyBody, dt: Float) {
        _squash.step(towards: 0, dt: dt)
        _headSquash.step(towards: 0, dt: dt)
        pose.squash = max(0.55, pose.squash + _squash.value * 0.06)
        pose.headSquash = max(0.75, pose.headSquash + _headSquash.value * 0.04)

        let grounded = ![BuddyActivity.air, BuddyActivity.held, BuddyActivity.float].contains(body.activity)
        let forward = _acceleration.x * sin(_facing.value)
        let side = _acceleration.x * cos(_facing.value)
        _leanPitch.step(towards: grounded ? max(-0.16, min(0.16, forward * 0.012)) : 0, dt: dt)
        _leanRoll.step(towards: grounded ? max(-0.12, min(0.12, -side * 0.008)) : 0, dt: dt)
        pose.pitch += _leanPitch.value
        pose.roll += _leanRoll.value

        // Held: swings from the grab point like a pendulum. In the air: tumbles around the middle of the body.
        let held = body.activity == BuddyActivity.held
        _swing.step(towards: 0, force: held ? -_acceleration.x * 0.45 : 0, dt: dt)
        let heldWeight = weight(BuddyActivity.held)
        let airWeight = weight(BuddyActivity.air)
        let swing = max(-1.2, min(1.2, _swing.value)) * heldWeight
        // Landed a little rolled over: the landing straightens it (the brain eases the roll back to 0).
        let tumble = Float(body.tumble) * (airWeight + weight(BuddyActivity.land))
        rotate(&pose, by: swing, around: SIMD3(0, 2.1, 0))
        rotate(&pose, by: tumble, around: SIMD3(0, 1.1, 0))
    }

    /// Rolls the whole body by `angle` around a point of the body instead of around the feet.
    private func rotate(_ pose: inout BuddyPose, by angle: Float, around pivot: SIMD3<Float>) {
        guard abs(angle) > 0.0001 else { return }
        let before = simd_float3x3(buddyRotation(pitch: pose.flip, yaw: pose.facing + pose.spin, roll: pose.tumble)) * pivot
        pose.tumble += angle
        let after = simd_float3x3(buddyRotation(pitch: pose.flip, yaw: pose.facing + pose.spin, roll: pose.tumble)) * pivot
        pose.shiftX += before.x - after.x
        pose.shiftY += before.y - after.y
    }

    private func lookStrength(_ body: BuddyBody) -> Float {
        var strength: Float = 0
        let table: [String: Float] = [
            BuddyActivity.stand: 1, BuddyActivity.walk: 0.6, BuddyActivity.sit: 1, BuddyActivity.work: 0.15,
            BuddyActivity.workout: 0.4, BuddyActivity.held: 0.7, BuddyActivity.air: 0.3, BuddyActivity.land: 0.6,
            BuddyActivity.crouch: 0.8, BuddyActivity.float: 0.5, BuddyActivity.fallen: 0.25, BuddyActivity.paint: 0.12,
            BuddyActivity.build: 0.2, BuddyActivity.read: 0.08,
        ]
        for (activity, _) in _weights { strength += (table[activity] ?? 0) * weight(activity) }
        return min(1, strength)
    }

    private func applyLook(_ pose: inout BuddyPose, body: BuddyBody, pointsPerUnit: Float, dt: Float) {
        var yaw: Float = 0
        var pitch: Float = 0
        var eyes = SIMD2<Float>(0, 0)
        if let target = body.lookAt {
            let dx = Float(target.x - body.x) / pointsPerUnit
            let dy = Float(target.y - body.y) / pointsPerUnit - 1.25
            yaw = max(-0.55, min(0.55, dx / 3.2)) - _facing.value * 0.5
            // Reaching up for files, the head tips back less and the eyes look up instead.
            pitch = max(-0.32 + 0.2 * max(0, min(1, _reach.value)), min(0.28, -dy / 4.5))
            eyes = SIMD2(max(-1, min(1, dx / 2.4)), max(-1, min(1, dy / 2.4)))
            // Even fixed on something, eyes are never dead still: tiny darts around it.
            if _clock >= _nextMicroSaccade {
                _microSaccade = SIMD2(Float.random(in: -0.06...0.06), Float.random(in: -0.04...0.04))
                _nextMicroSaccade = _clock + Float.random(in: 0.25...0.8)
            }
            eyes += _microSaccade
        } else if _life.isMeetingEyes {
            // Looks right at you for a moment.
            eyes = .zero
        } else {
            // Nothing to watch: the eyes wander now and then.
            if _clock >= _nextSaccade {
                _saccade = SIMD2(Float.random(in: -0.4...0.4), Float.random(in: -0.25...0.25))
                if Float.random(in: 0...1) < 0.4 { _saccade = .zero }
                _nextSaccade = _clock + Float.random(in: 0.8...3.2)
            }
            eyes = _saccade
            yaw = _saccade.x * 0.15
        }
        let strength = lookStrength(body)
        // A big change of gaze comes with a blink, the way eyes do.
        if simd_length(eyes * strength - _lastEyeTarget) > 0.75, _clock - _blinkStart > 1.2 {
            _blinkStart = _clock
            _doubleBlink = false
            _nextBlink = max(_nextBlink, _clock + 1.5)
        }
        _lastEyeTarget = eyes * strength
        _headYaw.step(towards: yaw * strength, dt: dt)
        _headPitch.step(towards: pitch * strength, dt: dt)
        _eyeX.step(towards: eyes.x * strength, dt: dt)
        _eyeY.step(towards: eyes.y * strength, dt: dt)
        pose.headYaw += _headYaw.value
        pose.headPitch += _headPitch.value
        pose.lookX += _eyeX.value
        pose.lookY += _eyeY.value
    }

    /// Tired eyes blink more often and more slowly.
    private func blink() -> Float {
        let tired = tiredness()
        if _clock >= _nextBlink {
            _blinkStart = _clock
            _doubleBlink = Float.random(in: 0...1) < 0.22 + 0.2 * tired
            _nextBlink = _clock + Float.random(in: 2.2...6.0) * (1 - 0.35 * tired)
        }
        // Content (petted, meeting your eyes) blinks slowly, like a cat.
        let slow: Float = _affection.value > 0.3 || _life.isMeetingEyes ? 1.8 : 1
        let close = 0.06 * (1 + tired) * slow
        let open = 0.1 * (1 + 2 * tired) * slow
        var amount: Float = 1
        for start in _doubleBlink ? [_blinkStart, _blinkStart + close + open + 0.08] : [_blinkStart] {
            let x = _clock - start
            if x >= 0 && x < close { amount = min(amount, 1 - (x / close).smoothStep) }
            if x >= close && x < close + open { amount = min(amount, ((x - close) / open).smoothStep) }
        }
        return amount
    }

    /// 0 lively, 1 as tired as it gets.
    private func tiredness() -> Float {
        ((0.9 - _energy) / 0.6).clamped01
    }

    /// Tired, it slouches a little: head lower, shoulders down, a slower sway.
    private func applyTiredness(_ pose: inout BuddyPose) {
        let tired = tiredness() * (weight(BuddyActivity.stand) + weight(BuddyActivity.sit) + weight(BuddyActivity.walk))
        guard tired > 0.001 else { return }
        pose.pitch += 0.04 * tired
        pose.headPitch += 0.08 * tired
        pose.headRoll += 0.04 * tired * _clock.wave(7.7)
        pose.squash -= 0.015 * tired
        pose.armLeftRaise -= 0.04 * tired
        pose.armRightRaise -= 0.04 * tired
    }

    // MARK: - Face

    private func dominant() -> String {
        _weights.max(by: { $0.value < $1.value })?.key ?? BuddyActivity.stand
    }

    private func expression(body: BuddyBody) -> String {
        if let face = _player.expression(clock: _clock) { return face }
        if _reach.value > 0.4 { return _clock - _reachTime < 0.3 ? BuddyExpression.wow : BuddyExpression.joy }
        if _clock - _catchTime < 1.2 { return BuddyExpression.joy }
        switch dominant() {
        case BuddyActivity.work: return _poses.workGlance(localTime(BuddyActivity.work)) > 0.5 ? BuddyExpression.smile : BuddyExpression.focus
        case BuddyActivity.workout: return _poses.workoutExpression(localTime(BuddyActivity.workout))
        case BuddyActivity.nap: return BuddyExpression.calm
        case BuddyActivity.deepSleep: return BuddyExpression.sleep
        case BuddyActivity.crouch: return BuddyExpression.focus
        case BuddyActivity.air: return body.airMood == BuddyAirMood.jump ? BuddyExpression.joy : BuddyExpression.wow
        case BuddyActivity.land: return _clock - _landTime < 0.25 ? BuddyExpression.wow : BuddyExpression.smile
        case BuddyActivity.held:
            if _clock - _heldTime < 0.7 { return BuddyExpression.wow }
            return _styles[BuddyActivity.held]?.index == 1 ? BuddyExpression.content : BuddyExpression.joy
        case BuddyActivity.fallen: return fallenExpression(body)
        case BuddyActivity.float: return BuddyExpression.joy
        case BuddyActivity.paint:
            if let project = project(BuddyProject.paint) {
                return _projectPoses.paintFace(project.time(at: _clock), progress: project.progress(at: _clock))
            }
        case BuddyActivity.build:
            if let project = project(BuddyProject.tower) { return _projectPoses.buildFace(project, clock: _clock) }
        case BuddyActivity.read: return _projectPoses.readFace(localTime(BuddyActivity.read))
        default: break
        }
        if body.isSulking || body.grumpy > 0.55 { return BuddyExpression.grumpy }
        if _affection.value > 0.45 { return BuddyExpression.content }
        if body.isHovered { return BuddyExpression.smile }
        return _life.restingFace
    }

    /// Surprised at the hit, scrunched up while dazed, determined getting up, all smiles once up.
    private func fallenExpression(_ body: BuddyBody) -> String {
        let t = localTime(BuddyActivity.fallen)
        let up: Float = body.fallSide == 0 ? 0.9 : 1.3
        if t < 0.3 { return BuddyExpression.wow }
        if t < up { return BuddyExpression.effort }
        if t < up + 0.75 { return BuddyExpression.focus }
        return BuddyExpression.smile
    }

    /// Knocked over: little stars circle above its head while it is dazed.
    private func updateDizzy(pose: BuddyPose) {
        guard dominant() == BuddyActivity.fallen, let started = _started[BuddyActivity.fallen], started != _dizzyFor,
              _clock - started > 0.25 else { return }
        _dizzyFor = started
        _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.dizzy, position: _kinematics.headPoint(pose, SIMD3(0, 1.5, 0)) + SIMD3(0, 0.95, 0),
                                      size: 0.15))
    }

    private var _dizzyFor: Float = -1

    // MARK: - Props

    private func updateProps(pose: BuddyPose, body: BuddyBody, dt: Float) {
        let work = weight(BuddyActivity.work)
        _rig.setLaptop(scale: work > 0.01 ? (work / 0.5).overshoot : 0, lid: ((work - 0.4) / 0.6).clamped01,
                       facing: pose.facing + pose.spin)
        _rig.setDumbbells(_poses.dumbbells(localTime(BuddyActivity.workout)) * weight(BuddyActivity.workout))
        _rig.setBubble(_poses.bubble(_clock) * weight(BuddyActivity.deepSleep))
        updateHeldItem(body: body)
        updateWeather(pose: pose, body: body)
        updateDizzy(pose: pose)

        let napping = weight(BuddyActivity.nap) > 0.7
        let sleeping = weight(BuddyActivity.deepSleep) > 0.7
        if (napping || sleeping) && _clock >= _nextSleepy {
            let head = _kinematics.headPoint(pose, SIMD3(0.3, 1.75, 0.3))
            let big = sleeping && _sleepyCount % 3 == 2
            _effects.spawn(BuddyEffectCue(kind: big ? BuddyEffectKind.sleepyBig : BuddyEffectKind.sleepy, position: head,
                                          size: sleeping ? 1.25 : 0.9))
            _sleepyCount += 1
            _nextSleepy = _clock + (sleeping ? 1.5 : 1.15)
        }
        if weight(BuddyActivity.float) > 0.7 && _clock >= _nextTrail {
            let side: Float = Float.random(in: -0.5...0.5)
            if _skin == BuddySkin.bellplume {
                // Flying on its twin tails, it leaves a trail of notes.
                _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.note, position: SIMD3(side * 2.2, 0.6 + Float.random(in: 0...0.5), -0.3),
                                              size: Float.random(in: 0.13...0.17)))
                _nextTrail = _clock + 0.35
            } else if _skin == BuddySkin.dragonPrince {
                // The dragon's wings stir up embers.
                _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.ember, position: SIMD3(side * 1.8, 0.6 + Float.random(in: 0...0.5), -0.25),
                                              size: Float.random(in: 0.08...0.12)))
                _nextTrail = _clock + 0.16
            } else if _skin == BuddySkin.forestFairy {
                // The fairy's wings shed a trail of golden dust.
                _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.pollen,
                                              position: SIMD3(side * 1.6, 0.7 + Float.random(in: 0...0.5), -0.25),
                                              size: Float.random(in: 0.09...0.13)))
                _nextTrail = _clock + 0.13
            } else {
                _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.sparkle, position: SIMD3(side, 0.25 + Float.random(in: 0...0.4), -0.1),
                                              size: Float.random(in: 0.08...0.14)))
                _nextTrail = _clock + 0.22
            }
        }
        updateProjectProps(dt: dt)
        showEmotes(pose: pose)
        _props.setBackpack(skin: _skin, shown: pose.bag, lid: pose.bagLid)
        _rig.setBellMics(left: pose.bells, right: max(pose.bells, pose.mic))
        _rig.setDragonProps(scroll: pose.scroll, coin: pose.coin, mug: pose.mug)
        updateMeal(pose: pose, body: body)
        if _skin == BuddySkin.bellplume, weight(BuddyActivity.work) > 0.7, _clock >= _nextHum {
            _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.note, position: _kinematics.headPoint(pose, SIMD3(-0.75, 1.6, 0.1)),
                                          size: 0.15))
            _nextHum = _clock + Float.random(in: 2.5...6)
        }
        if weight(BuddyActivity.workout) > 0.7 && _clock >= _nextSweat {
            let side: Float = Int(_clock * 10) % 2 == 0 ? 1 : -1
            _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.sweat, position: _kinematics.headPoint(pose, SIMD3(side * 0.55, 1.5, 0.35)),
                                          size: 1))
            _nextSweat = _clock + 0.55
        }
        _effects.update(dt: dt)
    }

    /// The dish of the meal being eaten, and the fork or spoon in the other hand. Picked up, knocked over or sent to
    /// work mid-meal, it stops eating and the dish goes.
    private func updateMeal(pose: BuddyPose, body: BuddyBody) {
        let eating = [BuddyGestureKind.eatNibble, BuddyGestureKind.eatSip, BuddyGestureKind.eatSpoon, BuddyGestureKind.eatFork]
        if let playing = _player.playing, eating.contains(playing),
           ![BuddyActivity.sit, BuddyActivity.stand].contains(body.activity) {
            _player.stop(at: _clock)
            _meal = nil
        }
        guard let meal = _meal else {
            _rig.setMeal(food: nil, utensil: nil, shown: 0, eaten: 0, utensilShown: 0, bite: 0)
            return
        }
        let menu = BuddyMenu.menuSkin(_skin)
        let utensil = meal.style == BuddyEatStyle.fork ? "fork.\(menu)" : meal.style == BuddyEatStyle.spoon ? "spoon.\(menu)" : nil
        _rig.setMeal(food: meal.id, utensil: utensil, shown: pose.meal, eaten: pose.mealEaten, utensilShown: pose.utensil, bite: pose.bite)
        if pose.meal <= 0.001, pose.utensil <= 0.001, !eating.contains(_player.playing ?? "") { _meal = nil }
    }

    private var _meal: BuddyFood?

    /// What it feels, over its head: a mark that pops up and goes (hearts come in twos and threes, sweat flies off).
    private func showEmotes(pose: BuddyPose) {
        guard !_pendingEmotes.isEmpty else { return }
        for emote in _pendingEmotes {
            switch emote {
            case BuddyEffectKind.heart:
                for (index, x) in [Float(-0.3), 0.25, -0.05].enumerated() {
                    _effects.spawn(BuddyEffectCue(kind: emote, position: _kinematics.headPoint(pose, SIMD3(x, 1.9 + Float(index) * 0.12, 0.35)),
                                                  size: 0.2))
                }
            case BuddyEffectKind.sweat:
                _effects.spawn(BuddyEffectCue(kind: emote, position: _kinematics.headPoint(pose, SIMD3(0.55, 1.5, 0.35)), size: 1))
            default:
                // Beside the top of its head, clear of horns, plumes and tufts.
                _effects.spawn(BuddyEffectCue(kind: emote, position: _kinematics.headPoint(pose, SIMD3(0.95, 2.05, 0.4)), size: 0.68))
            }
        }
        _pendingEmotes.removeAll()
    }

    /// The easel and its painting, the brush and palette, the tower, the book, and the find in its hand.
    private func updateProjectProps(dt: Float) {
        let paint = weight(BuddyActivity.paint)
        _props.setEasel(shown: paint, progress: project(BuddyProject.paint)?.painted(at: _clock) ?? 0)
        _props.setTools(brush: paint, palette: paint)
        let build = weight(BuddyActivity.build)
        var blocks = 0, pop: Float = 1, carried: Float = 0, topple: Float = 0
        if let tower = project(BuddyProject.tower) {
            topple = tower.topple(at: _clock)
            blocks = tower.blocksPlaced(at: _clock)
            carried = _projectPoses.carriedBlock(tower, clock: _clock) * build
            let step = tower.blockStep(at: _clock)
            pop = step.index < 6 && step.u > 0.47 ? ((step.u - 0.47) / 0.12).clamped01 : 1
            if tower.time(at: _clock) > tower.pushTime + 3.2 { _project = nil }
        }
        _props.setTower(shown: topple > 0 ? 1 : build, blocks: blocks, pop: pop, carried: carried, topple: topple, dt: dt)
        _props.setBook(shown: weight(BuddyActivity.read))
        _props.setFind(_carried, shown: _carryShown.value)
    }

    /// The forest fairy's wings: a fast beat while flying, a flutter at the top of a jump, frantic flapping when it
    /// falls or is thrown, a buzz while dangling from the pointer, folded back while it sleeps, and now and then a
    /// little flex while it stands about. Gestures add their own beats and spreads through the pose.
    private func updateWings(pose: BuddyPose, body: BuddyBody, dt: Float) {
        var beat = pose.wingBeat + weight(BuddyActivity.float) + 0.4 * weight(BuddyActivity.held)
        let air = weight(BuddyActivity.air)
        if air > 0 {
            if body.airMood == BuddyAirMood.jump {
                // Flutters over the top of a jump, where it rises slowest.
                let rise = Float(body.velocityY) / max(1, speedScale)
                beat += air * max(0, 1 - abs(rise) / 3) * 0.8
            } else {
                beat += air * 0.95
            }
        }
        var spread = pose.wingSpread + 0.25 * weight(BuddyActivity.float) - 0.75 * (weight(BuddyActivity.nap) + weight(BuddyActivity.deepSleep))
            - 0.35 * weight(BuddyActivity.work) - 0.5 * weight(BuddyActivity.fallen)
        let calm = weight(BuddyActivity.stand) + weight(BuddyActivity.sit)
        if calm > 0.8, !_player.isPlaying, _clock >= _nextWingFlex {
            _wingFlexStart = _clock
            _nextWingFlex = _clock + Float.random(in: 5...12)
        }
        let flex = (_clock - _wingFlexStart).window(0, 0.12, 0.45, 0.75)
        beat += 0.45 * flex
        spread += 0.2 * flex
        _wingBeat.step(towards: min(1.2, max(0, beat)), dt: dt)
        _wingSpread.step(towards: max(-1, min(1.2, spread)), dt: dt)
        let amount = max(0, _wingBeat.value)
        // Slow while resting, a blur of beats in flight; a dragon's big leathery wings beat slower and deeper.
        let dragon = _skin == BuddySkin.dragonPrince
        _wingPhase += dt * 2 * .pi * (dragon ? 1.0 + 4.2 * min(1, amount) : 1.4 + 8.0 * min(1, amount))
        let flap = sin(_wingPhase)
        let breathe = 0.05 * sin(_clock * 1.7)
        let spreadValue = _wingSpread.value
        if dragon {
            // The dragon's wings rest half hidden behind its head: spreading them swings them forward and out to the
            // sides, tips raised, and opens them out bigger, so a proud flare reads from the front.
            let open = max(0, spreadValue)
            let sweep = -0.55 * spreadValue + amount * (0.45 * flap + 0.1) + breathe
            let lift = 0.22 * amount * cos(_wingPhase) + 0.5 * open + 0.18 * min(0, spreadValue)
            _rig.setWings(sweep: max(-0.75, sweep), lift: lift, scale: 1 + 0.3 * open)
            return
        }
        let sweep = -0.45 * spreadValue + amount * (0.55 * flap + 0.15) + breathe
        let lift = 0.2 * amount * cos(_wingPhase) + 0.18 * spreadValue
        _rig.setWings(sweep: max(-0.5, sweep), lift: lift)
    }

    /// The Dragon Prince's tail: it swishes lazily from side to side, swings out the other way when the body turns or
    /// walks, curls up in the air and in flight, lies flatter while it sleeps, and gestures add their own swishes.
    private func updateDragonTail(pose: BuddyPose, body: BuddyBody, dt: Float) {
        let turned = pose.facing + pose.spin
        let turnSpeed = (turned - _lastFacing) / max(dt, 0.001)
        _lastFacing = turned
        let calm = weight(BuddyActivity.stand) + weight(BuddyActivity.sit)
        let lying = weight(BuddyActivity.nap) + weight(BuddyActivity.deepSleep) + weight(BuddyActivity.fallen)
        let walk = weight(BuddyActivity.walk)
        var swing = 0.16 * sin(_clock * 1.3) * calm * (1 - min(1, lying)) + pose.tailSwish
        swing += 0.22 * sin(_clock * 2 * .pi * 1.6) * walk
        _tailSwing.step(towards: max(-0.9, min(0.9, swing)), force: -max(-12, min(12, turnSpeed)) * 1.5, dt: dt)
        let lift = 0.35 * weight(BuddyActivity.air) + 0.3 * weight(BuddyActivity.float) + 0.25 * weight(BuddyActivity.held)
            - 0.2 * min(1, lying) + 0.05 * sin(_clock * 0.9)
        _tailLift.step(towards: lift, dt: dt)
        _rig.setDragonTail(swing: _tailSwing.value, lift: _tailLift.value)
    }

    /// Bellplume's twin tails: they hang from where they are tied and keep hanging down while the head tips, trail behind
    /// on the move, stream up in a jump, fly out when it spins (through the pose) and beat like wings when it flies.
    /// Lying down they rest behind it. They never swing out past the edge of the picture.
    private func updatePigtails(pose: BuddyPose, body: BuddyBody, sway: BuddySway, dt: Float) {
        let flying = weight(BuddyActivity.float)
        let air = weight(BuddyActivity.air)
        let thrown = body.airMood == BuddyAirMood.jump ? 0 : air
        let lying = weight(BuddyActivity.nap) + weight(BuddyActivity.deepSleep) + weight(BuddyActivity.fallen)
        _pigtailOut.step(towards: pose.tailSpread + 0.28 * flying + 0.22 * air - 0.15 * min(1, lying), dt: dt)
        _pigtailFlap.step(towards: min(1.2, pose.tailFlap + flying + 0.7 * thrown + 0.3 * weight(BuddyActivity.held)), dt: dt)
        let flap = max(0, _pigtailFlap.value)
        _pigtailPhase += dt * 2 * .pi * (1.0 + 4.6 * min(1, flap))
        let beat = 0.25 * flap * sin(_pigtailPhase)
        let tip = pose.roll + pose.headRoll + pose.tumble
        _pigtailHang.step(towards: -max(-0.7, min(0.7, tip * 0.7)) * (1 - 0.6 * min(1, lying)), dt: dt)
        let nod = pose.pitch + pose.headPitch + pose.flip
        _pigtailBack.step(towards: max(-0.5, min(1.3, -nod * 0.5 + sway.tailsBack * 0.6 + 1.1 * min(1, lying))), dt: dt)
        let out = max(-0.25, _pigtailOut.value) + beat
        let widest: Float = 0.4
        _rig.setPigtails(left: (min(widest, out + _pigtailHang.value), _pigtailBack.value),
                         right: (min(widest, out - _pigtailHang.value), _pigtailBack.value))
    }

    /// The weather outside, a little: a raindrop now and then lands on its head (it blinks), snowflakes drift past,
    /// it sweats in the heat.
    private func updateWeather(pose: BuddyPose, body: BuddyBody) {
        guard let weather = body.mood.weather else { return }
        let asleep = weight(BuddyActivity.nap) + weight(BuddyActivity.deepSleep) > 0.5
        if weather.sky == BuddySky.rain || weather.sky == BuddySky.storm, _clock >= _nextRaindrop {
            let side = Float.random(in: -0.35...0.35)
            _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.rain, position: _kinematics.headPoint(pose, SIMD3(side, 2.0, 0.35)), size: 3))
            _raindropHitsAt = _clock + _effects.rainTime
            _nextRaindrop = _clock + (weather.sky == BuddySky.storm ? Float.random(in: 6...11) : Float.random(in: 10...18))
        }
        if _clock >= _raindropHitsAt, _clock - _raindropHitsAt < 0.1 {
            _raindropHitsAt = -10
            _headSquash.kick(-1.6)
            if !asleep { _blinkStart = _clock }
        }
        if weather.sky == BuddySky.snow, _clock >= _nextSnowflake {
            _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.snow,
                                          position: SIMD3(Float.random(in: -1.6...1.6), 3.1, Float.random(in: -0.2...0.6)),
                                          size: Float.random(in: 0.13...0.2)))
            _nextSnowflake = _clock + Float.random(in: 1.2...2.6)
        }
        if weather.isHot, !asleep, _clock >= _nextHeatSweat {
            let side: Float = Bool.random() ? 1 : -1
            _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.sweat, position: _kinematics.headPoint(pose, SIMD3(side * 0.55, 1.5, 0.35)), size: 1))
            _nextHeatSweat = _clock + Float.random(in: 5...10)
        }
    }

    /// Places the held files' picture, with sparkles when they arrive and a puff when they go.
    private func updateHeldItem(body: BuddyBody) {
        let place = _rig.heldItemPlacement
        _rig.setHeldItem(scale: max(0, _itemShown.value), inArms: _itemInArms.value)
        let sparkleAt = (_catchSparkles ? _rig.heldItemPlacement : nil) ?? (body.holding == 0 && _lastHolding > 0 ? place : nil)
        _catchSparkles = false
        _lastHolding = body.holding
        guard let sparkleAt else { return }
        let half = sparkleAt.size / 2
        for (x, y) in [(Float(-1), Float(0.75)), (1, 0.45), (-0.5, -0.2), (0.85, 1.0)] {
            _effects.spawn(BuddyEffectCue(kind: BuddyEffectKind.sparkle,
                                          position: sparkleAt.centre + SIMD3(x * half * 1.15, y * half, 0.25),
                                          size: Float.random(in: 0.12...0.17)))
        }
    }
}
