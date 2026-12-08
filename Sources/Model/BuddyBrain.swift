import Foundation

/// How the body is moving.
struct BuddyMotionState {
    static let grounded = "grounded"
    static let crouching = "crouching"
    static let airborne = "airborne"
    static let landing = "landing"
    static let held = "held"
    static let floating = "floating"
    /// Knocked off its feet: lying there, then getting up.
    static let fallen = "fallen"

    private init() {}
}

/// The buddy's mind and body physics. It knows where it can stand (screen bottoms and window tops),
/// decides what to do and where to go, reacts to the pointer and the keyboard, and moves with simple
/// cartoon physics: walking, jumping, falling, being carried and thrown. Plain logic, no UI types.
final class BuddyBrain {
    private(set) var body = BuddyBody()
    /// When off, the buddy never wanders or jumps on its own.
    var isRoaming = true
    /// The outfit it wears (`BuddySkin`): the winged ones fly more; the fairy, Bellplume and the dragon prince have
    /// gestures of their own.
    var skin = BuddySkin.classic
    /// The files the buddy holds in its arms, in the order it caught them.
    private(set) var heldItems: [URL] = []

    private let _random: BuddyRandomizing
    private var _world = BuddyWorld()
    private var _bodyHeight: Double = 150
    private var _clock: Double = 0
    private var _state = BuddyMotionState.grounded
    private var _mode = BuddyMode.idle
    private var _surface: BuddySurface?
    private var _events: [BuddyBodyEvent] = []

    private var _idleActivity = BuddyActivity.stand
    private var _idleUntil: Double = 0
    private var _decideAt: Double = 4
    private var _walkTarget: Double?
    private var _jumpTarget: (x: Double, y: Double)?
    private var _sleepAt: Double = 0

    private var _crouchStart: Double = 0
    private var _crouchLength: Double = 0.22
    private var _launch: (vx: Double, vy: Double) = (0, 0)
    private var _landStart: Double = 0
    private var _landLength: Double = 0.3

    private var _grabOffset: (x: Double, y: Double) = (0, 0)
    private var _pointerTrail: [(t: Double, x: Double, y: Double)] = []
    private var _lastPointer: (x: Double, y: Double)?
    private var _pointerMovedAt: Double = -100
    private var _pointerSpeed: Double = 0
    private var _hovered = false
    private var _petDistance: Double = 0
    private var _petTurns = 0
    private var _petDirection: Double = 0
    private var _petStart: Double = 0
    private var _petQuietUntil: Double = 0
    private var _affectionUntil: Double = 0
    private var _clicks: [Double] = []
    private var _lookOverride: (x: Double, y: Double, until: Double)?
    private var _startleQuietUntil: Double = 0
    private var _gestureBusyUntil: Double = 0
    private var _mood = BuddyMood()
    /// Where it decided to go, waiting while it glances there first.
    private var _pendingWalk: Double?
    private var _pendingJump: BuddySurface?
    private var _goAt: Double = 0
    private var _lastIdleGesture = ""
    private var _nextThunder: Double = 60
    private var _isOffered = false
    /// The user is dragging the held files away: the arms are empty until the drag ends.
    private var _isHandingOver = false

    /// What it wants, and how it feels about the user.
    let wants: BuddyWants
    private let _will: BuddyWill
    private let _trinkets = BuddyTrinkets()
    private let _projects = BuddyProjects()

    init(random: BuddyRandomizing, wants: BuddyWants = BuddyWants()) {
        _random = random
        self.wants = wants
        _will = BuddyWill(random: random)
    }

    /// Speeds its life up for a demo: wants build up faster and projects are shorter.
    var pace: Double {
        get { wants.pace }
        set { wants.pace = max(1, newValue) }
    }

    var state: String { _state }
    /// The window the buddy is standing on, so its movement can be followed closely.
    var standingWindow: Int? {
        guard [BuddyMotionState.grounded, BuddyMotionState.landing, BuddyMotionState.fallen].contains(_state),
              let surface = _surface, !surface.isFloor else { return nil }
        return surface.owner
    }

    var canJumpToOtherScreen: Bool { _world.areas.count > 1 }

    /// For the debug trace: how many places there are to stand on, and which one the buddy is on.
    var debugWorld: String {
        let windows = _world.surfaces.filter { !$0.isFloor }.count
        let on = _surface.map { $0.isFloor ? "floor" : "window \($0.owner)" } ?? "-"
        return "surfaces \(_world.surfaces.count) (\(windows) window tops) on \(on)"
    }

    // MARK: - Setup

    func setBodyHeight(_ points: Double) {
        _bodyHeight = max(40, points)
    }

    func updateWorld(_ world: BuddyWorld) {
        _world = world
        guard let current = _surface else { return }
        // The surface may have been split or shortened by windows moving in front of it.
        if let match = segment(of: current.owner, containing: body.x) {
            _surface = match
        }
    }

    /// The top edge of the window the buddy stands on moved: ride along.
    func moveStandingWindow(to top: (minX: Double, maxX: Double, y: Double)?) {
        guard let surface = _surface, !surface.isFloor else { return }
        guard let top else {
            // The window closed or hid: it is no longer anything to stand on, even before the next full look around.
            _world.surfaces.removeAll { $0.owner == surface.owner }
            startFall()
            return
        }
        // Moved: same width, so the buddy rides along. Resized from an edge: it stays where it is.
        let isResized = _windowTopKnown && abs((top.maxX - top.minX) - _windowTopWidth) >= 1
        let dx = _windowTopKnown && !isResized && abs(top.minX - _windowTopMinX) < 4000 ? top.minX - _windowTopMinX : 0
        let dy = top.y - surface.y
        let elapsed = _clock - _windowSampleClock
        _windowSampleClock = _clock
        // Too fast to ride: yanked anywhere at a throw's speed, or dropping away faster than a fall would carry it
        // (a window minimized to the Dock or hidden with an animation).
        if _windowTopKnown, elapsed > 0, hypot(dx, dy) / elapsed > _bodyHeight * 16 || dy / elapsed < -_bodyHeight * 6 {
            loseFooting(on: surface, top: top, move: (dx, dy), elapsed: elapsed)
            return
        }
        if !_windowTopKnown, abs(dy) > _bodyHeight * 0.3 {
            // Just landed, and the window is already far from where it was seen (it is being minimized or flung away):
            // nothing to ride.
            loseFooting(on: surface, top: top, move: (0, dy), elapsed: 1.0 / 60)
            return
        }
        if isResized {
            // The edge under the buddy may have shrunk; past its new end the buddy falls off.
            _surface = BuddySurface(owner: surface.owner, minX: max(surface.minX, top.minX), maxX: min(surface.maxX, top.maxX), y: surface.y)
        }
        if dx != 0 || dy != 0 {
            body.x += dx
            body.y = top.y
            let current = _surface ?? surface
            _surface = BuddySurface(owner: surface.owner, minX: current.minX + dx, maxX: current.maxX + dx, y: top.y)
            if let target = _walkTarget { _walkTarget = target + dx }
            // Keep the rest of that window's edge in step until the next full look around.
            _world.surfaces = _world.surfaces.map { piece in
                piece.owner == surface.owner
                    ? BuddySurface(owner: piece.owner, minX: piece.minX + dx, maxX: piece.maxX + dx, y: top.y) : piece
            }
        }
        _windowTopMinX = top.minX
        _windowTopWidth = top.maxX - top.minX
        _windowTopKnown = true
    }

    private var _windowTopMinX: Double = 0
    private var _windowTopWidth: Double = 0
    private var _windowSampleClock: Double = 0

    /// The window under it was yanked away too fast to ride along (riding would look like teleporting). The buddy
    /// stays where it was, startled: the window slides on under its feet, and once it is out from under it, or jumped
    /// up or down, the buddy falls (with a little of the window's swing) to whatever is below.
    private func loseFooting(on surface: BuddySurface, top: (minX: Double, maxX: Double, y: Double), move: (dx: Double, dy: Double),
                             elapsed: Double) {
        _world.surfaces = _world.surfaces.map { piece in
            piece.owner == surface.owner ? BuddySurface(owner: piece.owner, minX: piece.minX + move.dx, maxX: piece.maxX + move.dx, y: top.y) : piece
        }
        let moved = BuddySurface(owner: surface.owner, minX: surface.minX + move.dx, maxX: surface.maxX + move.dx, y: top.y)
        _surface = moved
        _windowTopMinX = top.minX
        _windowTopWidth = top.maxX - top.minX
        if !isAsleep(_mode), _clock > _startleQuietUntil {
            _startleQuietUntil = _clock + 4
            gesture(BuddyGestureKind.startle)
        }
        guard abs(top.y - body.y) > 0.5 || !moved.contains(x: body.x) else { return }
        startFall()
        let limit = _bodyHeight * 6
        body.velocityX = max(-limit, min(limit, move.dx / elapsed * 0.2))
        body.velocityY = max(0, min(limit, move.dy / elapsed * 0.2))
    }
    private var _windowTopKnown = false

    func place(x: Double, y: Double) {
        body.x = x
        body.y = y
        if let surface = surfaceBelow(x: x, y: y + 1), y - surface.y < 2 {
            stand(on: surface)
        } else {
            startFall()
        }
    }

    func placeAtDefault() {
        guard let floor = _world.surfaces.first(where: { $0.isFloor }) else { return }
        body.x = floor.maxX - _bodyHeight * 1.2
        body.y = floor.y
        stand(on: floor)
    }

    func drainEvents() -> [BuddyBodyEvent] {
        let events = _events
        _events.removeAll()
        return events
    }

    // MARK: - Commands

    func setMode(_ mode: String) {
        guard mode != _mode else { return }
        let wasAsleep = isAsleep(_mode)
        if mode != BuddyMode.idle {
            stopEating()
            if _project != nil { finishProject(done: false) }
            _sulkUntil = 0
        }
        _mode = mode
        _walkTarget = nil
        _jumpTarget = nil
        clearPending()
        endErrand()
        if mode == BuddyMode.asleep, !wasAsleep {
            gesture(BuddyGestureKind.yawn)
            _sleepAt = _clock + 2.3
        } else if mode == BuddyMode.idle, wasAsleep {
            gesture(BuddyGestureKind.startle)
            _idleActivity = BuddyActivity.stand
        } else if mode == BuddyMode.idle {
            _idleActivity = BuddyActivity.stand
        }
    }

    /// How lively it feels: changes how often it roams and jumps, how fast it walks, what it does when idle.
    func setMood(_ mood: BuddyMood) {
        _mood = mood
    }

    func celebrate() {
        gesture(BuddyGestureKind.celebrate)
    }

    func greet() {
        gesture(BuddyGestureKind.wave)
    }

    func suggestStretch() {
        gesture(BuddyGestureKind.stretch)
    }

    func workOut(seconds: Double) {
        guard _mode == BuddyMode.idle else { return }
        stopEating()
        if _project != nil { finishProject(done: false) }
        endErrand()
        _sulkUntil = 0
        _walkTarget = nil
        _idleActivity = BuddyActivity.workout
        _idleUntil = _clock + seconds
    }

    @discardableResult
    func jumpToOtherScreen() -> Bool {
        let here = areaIndex(x: body.x, y: body.y + 1)
        let floors = _world.surfaces.filter { $0.isFloor && $0.owner != -(here + 1) }
        guard let floor = floors.first, _state == BuddyMotionState.grounded else { return false }
        let landing = (floor.minX + floor.maxX) / 2 + (_random.next() - 0.5) * (floor.maxX - floor.minX) * 0.5
        takeFlight(to: (landing, floor.y))
        return true
    }

    // MARK: - The user

    func setHovered(_ hovered: Bool) {
        guard hovered != _hovered else { return }
        _hovered = hovered
        _petDistance = 0
        _petTurns = 0
        _petStart = _clock
        if hovered, _errand == BuddyIntent.seekUser, _errandPhase == ErrandPhase.waiting {
            noticed()
            return
        }
        if hovered, _state == BuddyMotionState.grounded, !isAsleep(_mode), _clock > _gestureBusyUntil, _random.next() < 0.35 {
            gesture(isSulking ? BuddyGestureKind.huff : BuddyGestureKind.nod)
        }
    }

    func click() {
        _clicks = _clicks.filter { _clock - $0 < 0.9 } + [_clock]
        event(BuddyBodyEventKind.boop, amount: 1)
        guard _state == BuddyMotionState.grounded, !isAsleep(_mode), !isEating else { return }
        if _errand == BuddyIntent.seekUser, _errandPhase == ErrandPhase.waiting || _errandPhase == ErrandPhase.knocking {
            noticed()
            return
        }
        // Cross, it will not be won over by a poke: it turns its nose up. A pat works better.
        if wants.grumpy > 0.45 {
            _clicks.removeAll()
            wants.soothe(0.04)
            gesture(BuddyGestureKind.huff)
            think(BuddyThought.hmph, chance: 0.5)
            return
        }
        wants.soothe(0.05)
        if _clicks.count >= 3 {
            _clicks.removeAll()
            gesture(BuddyGestureKind.celebrate)
        } else if _clicks.count == 2, _mode == BuddyMode.idle {
            hop(height: 1.1)
        } else {
            gesture(BuddyGestureKind.giggle)
        }
    }

    /// The user clicked somewhere else on the screen: the buddy glances there.
    func noticeClick(x: Double, y: Double) {
        guard !isAsleep(_mode) else { return }
        _lookOverride = (x, y, _clock + 1.3)
        let distance = hypot(x - body.x, y - (body.y + _bodyHeight * 0.5))
        if distance < _bodyHeight * 1.6, _clock > _startleQuietUntil, _state == BuddyMotionState.grounded {
            _startleQuietUntil = _clock + 5
            gesture(BuddyGestureKind.startle)
        }
    }

    /// Picks it up at the pointer. False when it will not be picked up: cross, it hops out of the way (only once in a
    /// while, so the next try works).
    @discardableResult
    func grab(pointerX: Double, pointerY: Double) -> Bool {
        if wants.grumpy > 0.4, _state == BuddyMotionState.grounded, !isAsleep(_mode), !isEating, _clock > _dodgeQuietUntil,
           _random.next() < wants.grumpy * 0.95 {
            _dodgeQuietUntil = _clock + 10
            dodge(from: pointerX)
            return false
        }
        if _clock - _lastGrabAt < 25 { wants.provoke(0.08) }
        if isSulking { wants.provoke(0.1) }
        _lastGrabAt = _clock
        _sulkUntil = 0
        if _project != nil { finishProject(done: false) }
        if _errand == BuddyIntent.seekUser { endErrand() }
        _grabOffset = (body.x - pointerX, body.y - pointerY)
        _pointerTrail = [(_clock, pointerX, pointerY)]
        _walkTarget = nil
        _jumpTarget = nil
        _state = BuddyMotionState.held
        clearPending()
        body.airMood = BuddyAirMood.thrown
        body.tumble = 0
        body.fallSide = 0
        event(BuddyBodyEventKind.grab, amount: 1)
        return true
    }

    private var _lastGrabAt: Double = -100
    private var _dodgeQuietUntil: Double = 0

    /// Not now: it hops away from the pointer, then turns its nose up.
    private func dodge(from pointerX: Double) {
        guard let surface = _surface else { return }
        let low = surface.minX + margin(), high = surface.maxX - margin()
        let away: Double = pointerX > body.x ? -1 : 1
        var x = min(max(body.x + away * _bodyHeight * 1.3, low), high)
        if abs(x - body.x) < _bodyHeight * 0.5 { x = min(max(body.x - away * _bodyHeight * 1.3, low), high) }
        _walkTarget = nil
        _jumpTarget = nil
        clearPending()
        crouch(towards: (x, surface.y))
        think(BuddyThought.nope, force: true)
        schedule(after: 0.9) { [weak self] in self?.gesture(BuddyGestureKind.huff) }
    }

    func release() {
        guard _state == BuddyMotionState.held else { return }
        var vx = 0.0
        var vy = 0.0
        if let first = _pointerTrail.first(where: { _clock - $0.t < 0.09 }), let last = _pointerTrail.last, last.t - first.t > 0.005 {
            vx = (last.x - first.x) / (last.t - first.t)
            vy = (last.y - first.y) / (last.t - first.t)
        }
        let speed = hypot(vx, vy)
        let limit = _bodyHeight * 22
        if speed > limit {
            vx *= limit / speed
            vy *= limit / speed
        }
        // Flung about, it gets cross.
        if speed > _bodyHeight * 6 { wants.provoke(0.12 + 0.18 * min(1, speed / (_bodyHeight * 16))) }
        _state = BuddyMotionState.airborne
        body.velocityX = speed < _bodyHeight * 1.6 ? 0 : vx
        body.velocityY = speed < _bodyHeight * 1.6 ? 0 : vy
        body.airMood = speed < _bodyHeight * 1.6 ? BuddyAirMood.fall : BuddyAirMood.thrown
        _surface = nil
    }

    // MARK: - Meals

    /// Meal time: when it is free (awake, idle, standing about with empty hands), it sits down and eats one of the
    /// three dishes on its outfit's menu, picked at random, taking five to ten minutes over it. False when it is
    /// busy: try again a little later.
    @discardableResult
    func eat(_ meal: BuddyMealTime) -> Bool {
        let menu = BuddyMenu.foods(skin: skin, meal: meal)
        guard !menu.isEmpty else { return false }
        return eat(menu[Int(_random.next() * Double(menu.count)) % menu.count])
    }

    /// Eats `food` for `seconds` (five to ten minutes, picked at random, when nil).
    @discardableResult
    func eat(_ food: BuddyFood, seconds: Double? = nil) -> Bool {
        guard _state == BuddyMotionState.grounded, _mode == BuddyMode.idle, heldItems.isEmpty, !_isOffered, !_isHandingOver,
              _walkTarget == nil, _jumpTarget == nil, _pendingWalk == nil, _pendingJump == nil, _clock >= _gestureBusyUntil,
              _project == nil, _errand == nil, carrying == nil
        else { return false }
        _sulkUntil = 0
        wants.setLevel(BuddyNeed.hunger, 0)
        let length = max(8, seconds ?? 60 * (5 + 5 * _random.next()))
        _idleActivity = BuddyActivity.sit
        _idleUntil = _clock + length + 1.5
        _decideAt = max(_decideAt, _clock + length + 2)
        _mealUntil = _clock + length
        _gestureBusyUntil = _clock + length + 0.1
        _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.meal, name: food.id, amount: 0))
        _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.gesture, name: BuddyGestureKind.eating(food.style), amount: length))
        lastFood = food
        return true
    }

    /// Eating a meal now. It carries on through clicks, pats and the like (happy, but busy eating); picked up,
    /// knocked off, sent to work or to sleep, or handed files, it stops.
    var isEating: Bool { _clock < _mealUntil }
    private var _mealUntil: Double = 0

    /// Stops a meal before the end: the rest of the dish goes, and it is free to get on with other things.
    private func stopEating() {
        guard isEating else { return }
        _mealUntil = 0
        _gestureBusyUntil = min(_gestureBusyUntil, _clock)
        _idleUntil = min(_idleUntil, _clock)
        _decideAt = min(_decideAt, _clock + 3)
        _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.meal, name: "", amount: 0))
    }

    /// What it ate last, for the caption.
    private(set) var lastFood: BuddyFood?

    // MARK: - Things to hold

    /// Files are being dragged over the buddy (true) or went away (false). It stops where it is and reaches out.
    func offer(_ isOffered: Bool) {
        guard isOffered != _isOffered else { return }
        _isOffered = isOffered
        guard isOffered else { return }
        _walkTarget = nil
        _jumpTarget = nil
        _walkSpeed = 0
        clearPending()
    }

    /// Files were dropped on the buddy: it catches them and holds them with the ones it already has.
    func take(_ items: [URL]) {
        _isOffered = false
        let fresh = items.filter { !heldItems.contains($0) }
        guard !fresh.isEmpty else { return }
        stopEating()
        if _project != nil { finishProject(done: false) }
        // Its hands are needed: a find it was holding goes straight into its backpack.
        if let find = carrying {
            carrying = nil
            if find != _admiring {
                _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.stash, name: find, amount: 0))
                wants.satisfy(BuddyNeed.hoard, 0.6)
            }
            _admiring = nil
        }
        if _errand != nil { endErrand() }
        heldItems += fresh
        event(BuddyBodyEventKind.catchItem, amount: Double(fresh.count))
        _decideAt = max(_decideAt, _clock + 3)
        if _state == BuddyMotionState.grounded, !isAsleep(_mode) { gesture(BuddyGestureKind.giggle) }
    }

    /// The user started dragging the held files out of the buddy's arms.
    func startHandingOver() {
        guard !heldItems.isEmpty else { return }
        _isHandingOver = true
    }

    /// The drag ended. Dropped somewhere: the files are gone and the buddy waves. Dropped nowhere: they come back.
    func endHandingOver(isTaken: Bool) {
        guard _isHandingOver else { return }
        _isHandingOver = false
        if isTaken {
            heldItems.removeAll()
            if _state == BuddyMotionState.grounded, !isAsleep(_mode) { gesture(BuddyGestureKind.wave) }
        } else {
            event(BuddyBodyEventKind.catchItem, amount: 0)
        }
    }

    /// Lets go of everything it holds. The files themselves stay where they are.
    func letGo() {
        heldItems.removeAll()
        _isHandingOver = false
    }

    // MARK: - Time

    func advance(dt: Double, input: BuddyInput) {
        guard dt > 0 else { return }
        _clock += dt
        let oldX = body.x
        let oldY = body.y
        trackPointer(input, dt: dt)

        switch _state {
        case BuddyMotionState.held:
            body.x = input.pointerX + _grabOffset.x
            body.y = input.pointerY + _grabOffset.y
            _pointerTrail.append((_clock, input.pointerX, input.pointerY))
            _pointerTrail.removeAll { _clock - $0.t > 0.2 }
            body.activity = BuddyActivity.held
        case BuddyMotionState.crouching:
            body.crouch = min(1, (_clock - _crouchStart) / _crouchLength)
            body.activity = BuddyActivity.crouch
            if _clock - _crouchStart >= _crouchLength { takeOff() }
        case BuddyMotionState.airborne:
            fly(dt: dt)
        case BuddyMotionState.floating:
            float(dt: dt)
        case BuddyMotionState.fallen:
            lieThere(dt: dt)
        case BuddyMotionState.landing:
            body.velocityX *= exp(-9 * dt)
            body.x += body.velocityX * dt
            // A slight lean from the air straightens up as the knees take the landing.
            body.tumble *= exp(-14 * dt)
            guard keepOnSurface() else { break }
            body.activity = BuddyActivity.land
            if _clock - _landStart >= _landLength {
                _state = BuddyMotionState.grounded
                body.tumble = 0
                // A new place: it stays a while before it thinks of going anywhere else.
                _decideAt = max(_decideAt, _clock + (4 + 6 * _random.next()) * restFactor())
            }
        default:
            ground(dt: dt, input: input)
        }

        if _state != BuddyMotionState.airborne {
            body.velocityX = (body.x - oldX) / dt
            body.velocityY = (body.y - oldY) / dt
        }
        body.lookAt = lookTarget(input)
        body.isHovered = _hovered
        body.affection = _clock < _affectionUntil ? 1 : (_hovered ? 0.3 : 0)
        body.holding = _isHandingOver ? 0 : heldItems.count
        body.isOffered = _isOffered
        body.mood = _mood
        body.carrying = carrying
        body.isSulking = isSulking
        body.grumpy = wants.grumpy
        if isEating, _state != BuddyMotionState.grounded || _mode != BuddyMode.idle || _walkTarget != nil || !heldItems.isEmpty {
            stopEating()
        }
        if _project != nil, _state != BuddyMotionState.grounded || _mode != BuddyMode.idle || _walkTarget != nil || !heldItems.isEmpty {
            finishProject(done: false)
        }
        growWants(dt: dt, input: input)
        runScheduled()
        thunder()
    }

    /// Time makes it want things; sitting rests it, running about tires it, the pointer close by keeps it company.
    private func growWants(dt: Double, input: BuddyInput) {
        let resting = [BuddyActivity.sit, BuddyActivity.nap, BuddyActivity.deepSleep, BuddyActivity.read].contains(body.activity)
        let active = [BuddyActivity.walk, BuddyActivity.air, BuddyActivity.float, BuddyActivity.workout].contains(body.activity)
        wants.grow(dt: dt, energy: _mood.energy, isAway: input.userIdleSeconds > 120, isResting: resting, isActive: active)
        if _hovered { wants.satisfy(BuddyNeed.company, dt * 0.03) }
    }

    // MARK: - Later

    private var _scheduled: [(at: Double, action: () -> Void)] = []

    /// Does `action` a moment from now (a find shows in the hand partway through the bend to pick it up).
    private func schedule(after seconds: Double, _ action: @escaping () -> Void) {
        _scheduled.append((_clock + seconds, action))
    }

    private func runScheduled() {
        guard !_scheduled.isEmpty else { return }
        let due = _scheduled.filter { $0.at <= _clock }
        _scheduled.removeAll { $0.at <= _clock }
        for entry in due { entry.action() }
    }

    /// In a thunderstorm a clap now and then makes it jump.
    private func thunder() {
        guard _mood.weather?.sky == BuddySky.storm, _clock >= _nextThunder else { return }
        _nextThunder = _clock + 45 + 120 * _random.next()
        if _state == BuddyMotionState.grounded, !isAsleep(_mode), _clock > _gestureBusyUntil { gesture(BuddyGestureKind.startle) }
    }

    // MARK: - On the ground

    private func ground(dt: Double, input: BuddyInput) {
        body.tumble = 0
        guard let surface = _surface else {
            startFall()
            return
        }
        if !surface.contains(x: body.x) {
            if let next = segment(of: surface.owner, containing: body.x) {
                _surface = next
            } else {
                startFall()
                return
            }
        }
        guard followGround(dt: dt) else { return }

        if _clock >= _goAt, _pendingWalk != nil || _pendingJump != nil {
            let walk = _pendingWalk
            let jump = _pendingJump
            let landing = _pendingLanding
            let flies = _pendingFlight
            clearPending()
            if let walk { _walkTarget = walk }
            if let jump, flies, let landing {
                takeFlight(to: (landing, jump.y))
            } else if let jump {
                plan(jumpTo: jump, landingX: landing)
            }
            guard _state == BuddyMotionState.grounded else { return }
        }
        if _walkTarget == nil, !_isOffered, !isAsleep(_mode), let comfortable = comfortableX(), abs(comfortable - body.x) > 1 {
            // Landed near the edge: steps back from it instead of jumping in.
            _walkTarget = comfortable
        }
        if let target = _walkTarget {
            walk(towards: target, dt: dt)
            body.activity = BuddyActivity.walk
            return
        }
        body.facing = 0
        body.activity = groundActivity()
        let isFree = !_isOffered && _pendingWalk == nil && _pendingJump == nil
        if isFree, _project != nil {
            advanceProject()
        } else if isFree, _errand != nil, _mode == BuddyMode.idle {
            if _clock >= _gestureBusyUntil, _clock >= _errandNextAt { continueErrand(input: input) }
        } else if isFree, _mode == BuddyMode.idle, _clock >= _decideAt, _clock >= _gestureBusyUntil {
            decide(input: input)
        }
        if _idleActivity != BuddyActivity.stand, _clock >= _idleUntil {
            _idleActivity = BuddyActivity.stand
        }
    }

    private func groundActivity() -> String {
        if _mode == BuddyMode.focus { return BuddyActivity.work }
        if _mode == BuddyMode.rest { return BuddyActivity.workout }
        if _mode == BuddyMode.asleep { return _clock < _sleepAt ? BuddyActivity.stand : BuddyActivity.nap }
        if _mode == BuddyMode.deepAsleep { return BuddyActivity.deepSleep }
        return _idleActivity
    }

    /// Keeps the feet on the ground. Window tops carry the body exactly (they ride along); a floor that moves
    /// (the Dock shows or hides, a full-screen app) is followed smoothly, or fallen to when it dropped far.
    /// False when the buddy starts falling.
    private func followGround(dt: Double) -> Bool {
        guard let surface = _surface else { return false }
        let gap = surface.y - body.y
        if !surface.isFloor || abs(gap) < 0.5 {
            body.y = surface.y
        } else if gap < -_bodyHeight * 0.8 {
            startFall()
            return false
        } else {
            body.y += gap * (1 - exp(-dt * 10))
        }
        return true
    }

    private func walk(towards rawTarget: Double, dt: Double) {
        // The surface may have shrunk under it (a window moved in front): the goal moves with it.
        let target = comfortableX(for: rawTarget) ?? rawTarget
        let speed = _bodyHeight * 0.68 * (0.72 + 0.28 * _mood.energy)
        let braking = _bodyHeight * 2.4
        let dx = target - body.x
        let desired = (dx >= 0 ? 1 : -1) * min(speed, (2 * braking * abs(dx)).squareRoot())
        _walkSpeed += (desired - _walkSpeed) * (1 - exp(-dt * 7))
        body.x += _walkSpeed * dt
        body.facing = dx >= 0 ? 1 : -1
        guard keepOnSurface() else { return }
        if abs(target - body.x) < 1.5 || (abs(_walkSpeed) < 4 && abs(dx) < 6) {
            _walkTarget = nil
            _walkSpeed = 0
            if let jump = _jumpTarget {
                _jumpTarget = nil
                crouch(towards: jump)
            } else {
                _decideAt = max(_decideAt, _clock + (2 + 4 * _random.next()) * restFactor())
            }
        }
    }

    private var _walkSpeed: Double = 0

    private func margin() -> Double {
        _bodyHeight * 0.38
    }

    /// Keeps the feet on the surface. Past its end by more than a step (it shrank or slid away), the buddy falls off
    /// rather than being put back on it: nothing ever jumps. False when it starts falling.
    @discardableResult
    private func keepOnSurface() -> Bool {
        guard let surface = _surface else { return false }
        if surface.contains(x: body.x) { return true }
        if let next = segment(of: surface.owner, containing: body.x) {
            _surface = next
            return true
        }
        if max(surface.minX - body.x, body.x - surface.maxX) < 2 {
            body.x = min(max(body.x, surface.minX), surface.maxX)
            return true
        }
        startFall()
        return false
    }

    /// The nearest place to `x` (the body by default) that is a comfortable distance from the surface's edges.
    private func comfortableX(for x: Double? = nil) -> Double? {
        guard let surface = _surface else { return nil }
        let inset = min(margin(), (surface.maxX - surface.minX) / 2)
        return min(max(x ?? body.x, surface.minX + inset), surface.maxX - inset)
    }

    /// Tired, it takes longer over everything: 1 when lively, up to about 1.7.
    private func restFactor() -> Double {
        2 - _mood.energy
    }

    /// Every few seconds, when it is free to choose, the buddy does what it wants most: a want that has built up wins
    /// more surely, and small things (a gesture, a few steps, a sit) keep it lively in between. Tired, it roams and
    /// jumps less, sits more and longer, and yawns and nods off.
    private func decide(input: BuddyInput) {
        let energy = _mood.energy
        _decideAt = _clock + (3 + 6 * _random.next()) * restFactor()
        if isSulking { return }
        if input.keyIdleSeconds < 1.5, _typingSince > 0, _clock - _typingSince > 20, _random.next() < 0.35 {
            _idleActivity = BuddyActivity.work
            _idleUntil = _clock + 25 + 25 * _random.next()
            return
        }
        // A find in its hand goes into the backpack first.
        if carrying != nil {
            startErrand(BuddyIntent.forage, target: nil, phase: ErrandPhase.packing)
            return
        }
        // Sitting comfortably, it stays put a while, unless it really wants something.
        if _idleActivity == BuddyActivity.sit, wants.strongest.level < 0.65, _random.next() < 0.5 + 0.35 * (1 - energy) { return }
        _idleActivity = BuddyActivity.stand
        let intent = _will.choose(wants, in: situation(input))
        lastIntent = intent
        act(intent, input: input)
    }

    /// What it chose last, for the debug trace.
    private(set) var lastIntent = ""

    private func situation(_ input: BuddyInput) -> BuddySituation {
        var situation = BuddySituation()
        situation.energy = _mood.energy
        situation.canRoam = isRoaming
        situation.hasCollection = !collection.isEmpty
        situation.isUserAround = input.userIdleSeconds < 90
        situation.hasRoom = roomForProject() != nil
        situation.handsFull = !heldItems.isEmpty || carrying != nil
        return situation
    }

    private func act(_ intent: String, input: BuddyInput) {
        switch intent {
        case BuddyIntent.wander:
            wander()
            wants.satisfy(BuddyNeed.explore, 0.08)
        case BuddyIntent.travel:
            jumpSomewhere(eager: wants.level(BuddyNeed.explore) > 0.6)
        case BuddyIntent.sit:
            _idleActivity = BuddyActivity.sit
            _idleUntil = _clock + (10 + 18 * _random.next()) * restFactor()
        case BuddyIntent.play:
            gesture(pick(playGestures()))
            wants.satisfy(BuddyNeed.play, 0.35)
        case BuddyIntent.seekUser:
            startSeeking(input)
        case BuddyIntent.forage:
            startForage()
        case BuddyIntent.project:
            chooseProject()
        case BuddyIntent.rummage:
            rummage()
        case BuddyIntent.sulk:
            startSulk()
        case BuddyIntent.hungry:
            guard _clock - _lastHungryAt > 90 else { return linger(input) }
            _lastHungryAt = _clock
            gesture(BuddyGestureKind.hungry)
            think(BuddyThought.hungry, chance: 0.5)
        default:
            linger(input)
        }
    }

    private var _lastHungryAt: Double = -1000

    /// Nothing much: a little gesture now and then; fond of the user, it may come a little closer to the pointer.
    private func linger(_ input: BuddyInput) {
        let pointerNear = hypot(input.pointerX - body.x, input.pointerY - body.y) < _bodyHeight * 6
        if isRoaming, pointerNear, _clock - _pointerMovedAt > 2, _random.next() < 0.08 + 0.3 * wants.fondness {
            approach(x: input.pointerX)
            return
        }
        // Now and then it looks through its backpack.
        if !collection.isEmpty, carrying == nil, _random.next() < 0.06 { return rummage() }
        guard _random.next() < 0.6 else { return }
        gesture(pick(idleGestures()))
    }

    /// One of `choices`, never the same as last time.
    private func pick(_ choices: [String]) -> String {
        var index = Int(_random.next() * Double(choices.count)) % choices.count
        if choices[index] == _lastIdleGesture, choices.count > 1 { index = (index + 1) % choices.count }
        _lastIdleGesture = choices[index]
        return choices[index]
    }

    /// Big playful things, its outfit's own tricks among them.
    private func playGestures() -> [String] {
        var choices = [BuddyGestureKind.dance, BuddyGestureKind.bounce, BuddyGestureKind.clap, BuddyGestureKind.dance]
        if skin == BuddySkin.forestFairy { choices += [BuddyGestureKind.flutter, BuddyGestureKind.fairyDust, BuddyGestureKind.butterfly] }
        if skin == BuddySkin.bellplume { choices += [BuddyGestureKind.idolDance, BuddyGestureKind.tailTwirl, BuddyGestureKind.ringBells] }
        if skin == BuddySkin.dragonPrince { choices += [BuddyGestureKind.wingFlare, BuddyGestureKind.fireBreath, BuddyGestureKind.hoardCount] }
        return choices
    }

    // MARK: - Errands: things that take several steps

    private struct ErrandPhase {
        static let going = "going"
        static let searching = "searching"
        static let packing = "packing"
        static let packed = "packed"
        static let knocking = "knocking"
        static let waiting = "waiting"

        private init() {}
    }

    /// What it set out to do (`BuddyIntent`), and how far it got.
    private var _errand: String?
    private var _errandPhase = ""
    private var _errandTarget: (owner: Int, x: Double)?
    private var _errandProject: String?
    private var _errandNextAt: Double = 0
    private var _errandUntil: Double = 0
    private var _errandWaitUntil: Double = 0
    private var _travelTries = 0

    private func startErrand(_ errand: String, target: (owner: Int, x: Double)?, phase: String = ErrandPhase.going) {
        _errand = errand
        _errandPhase = phase
        _errandTarget = target
        _errandProject = nil
        _errandUntil = _clock + 150
        _errandNextAt = _clock + 0.3
        _travelTries = 0
    }

    private func endErrand() {
        guard _errand != nil else { return }
        _errand = nil
        _errandPhase = ""
        _errandTarget = nil
        _errandProject = nil
        _decideAt = max(_decideAt, _clock + 2 + 3 * _random.next())
    }

    private func continueErrand(input: BuddyInput) {
        guard let errand = _errand else { return }
        _errandNextAt = _clock + 0.35
        if _clock > _errandUntil {
            // Taking far too long (the world keeps changing under it): it gives up.
            endErrand()
            return
        }
        switch errand {
        case BuddyIntent.forage: continueForage()
        case BuddyIntent.seekUser: continueSeeking()
        case BuddyIntent.project: continueProjectErrand()
        default: endErrand()
        }
    }

    /// Heads for the errand's target: walks there on the same surface, jumps or flies otherwise. True once it is there
    /// (or it could not get there after a few tries, and does it where it is).
    private func reachTarget() -> Bool {
        guard let target = _errandTarget, let surface = _surface else { return true }
        let pieces = _world.surfaces.filter { $0.owner == target.owner }
        guard let piece = pieces.min(by: { gap(target.x, $0) < gap(target.x, $1) }) else { return true }
        let inset = min(margin(), (piece.maxX - piece.minX) / 2)
        let x = min(max(target.x, piece.minX + inset), piece.maxX - inset)
        if surface.owner == piece.owner, piece.contains(x: body.x) {
            if abs(x - body.x) < _bodyHeight * 0.3 { return true }
            _travelTries += 1
            if _travelTries > 6 { return true }
            _pendingWalk = x
            _goAt = _clock + 0.2
            return false
        }
        _travelTries += 1
        if _travelTries > 4 { return true }
        _pendingJump = piece
        _pendingLanding = x
        glance(at: (x, piece.y + _bodyHeight * 0.5), hold: 0.7)
        return false
    }

    private func gap(_ x: Double, _ surface: BuddySurface) -> Double {
        max(0, max(surface.minX - x, x - surface.maxX))
    }

    // MARK: Finding things for the collection

    /// Off to find something: up on a window, or along the floor a way.
    private func startForage() {
        guard let surface = _surface else { return }
        let options = _world.surfaces.filter { $0.maxX - $0.minX > margin() * 3 && $0.owner != surface.owner }
        let near = options.filter { distance(to: $0) < _bodyHeight * 9 }
        let pool = !near.isEmpty && _random.next() < 0.75 ? near : options
        let target: (owner: Int, x: Double)
        if !pool.isEmpty, _random.next() < 0.75 {
            let place = pool[Int(_random.next() * Double(pool.count)) % pool.count]
            target = (place.owner, place.minX + (place.maxX - place.minX) * (0.2 + 0.6 * _random.next()))
        } else {
            let low = surface.minX + margin(), high = surface.maxX - margin()
            let away: Double = body.x - low > high - body.x ? -1 : 1
            target = (surface.owner, min(max(body.x + away * _bodyHeight * (3 + 4 * _random.next()), low), high))
        }
        startErrand(BuddyIntent.forage, target: target)
        // Something caught its eye over there: it looks, then goes.
        _errandNextAt = _clock + 0.8
        think(BuddyThought.curious, chance: 0.2)
    }

    private func continueForage() {
        switch _errandPhase {
        case ErrandPhase.going:
            guard reachTarget() else { return }
            _errandPhase = ErrandPhase.searching
            gesture(BuddyGestureKind.lookAround)
        case ErrandPhase.searching:
            guard let find = _trinkets.pick(skin: skin, roll: _random.next()) else { return endErrand() }
            gesture(BuddyGestureKind.pickUp)
            schedule(after: 0.95) { [weak self] in self?.pickedUp(find.id) }
            _errandPhase = ErrandPhase.packing
            _errandNextAt = _clock + 3
        case ErrandPhase.packing:
            // Into the backpack with it.
            guard carrying != nil else { return endErrand() }
            _errandPhase = ErrandPhase.packed
            gesture(BuddyGestureKind.pack)
            schedule(after: 1.5) { [weak self] in self?.stashFind() }
        default:
            endErrand()
        }
    }

    private func pickedUp(_ find: String) {
        carrying = find
        _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.found, name: find, amount: 0))
        wants.satisfy(BuddyNeed.hoard, 0.3)
    }

    /// The find goes into the backpack, for good.
    private func stashFind() {
        guard let find = carrying else { return }
        carrying = nil
        // One it took out to admire just goes back.
        if find == _admiring {
            _admiring = nil
            return
        }
        _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.stash, name: find, amount: 1))
        wants.satisfy(BuddyNeed.hoard, 0.7)
    }

    /// The find in its hand; nil when its hand is empty.
    private(set) var carrying: String?

    /// What is in its backpack (trinket ids), so it can take one out to admire it.
    var collection: [String] = []

    /// Looks through its backpack: takes out one of its finds, holds it up to admire it, and puts it back.
    private func rummage() {
        guard !collection.isEmpty, carrying == nil else { return }
        let find = collection[Int(_random.next() * Double(collection.count)) % collection.count]
        gesture(BuddyGestureKind.rummage)
        schedule(after: 1.45) { [weak self] in
            guard let self, self.carrying == nil else { return }
            self._admiring = find
            self.carrying = find
        }
        schedule(after: 3.05) { [weak self] in
            guard let self, let admired = self._admiring, self.carrying == admired else { return }
            self.carrying = nil
            self._admiring = nil
        }
        wants.satisfy(BuddyNeed.hoard, 0.1)
        wants.satisfy(BuddyNeed.play, 0.1)
    }

    /// The find taken out of the backpack to admire, which goes back in (not a new find to pack).
    private var _admiring: String?

    // MARK: Coming to the user

    /// Has seen you, and wants you: looks over with its head tilted, then comes to the pointer.
    private func startSeeking(_ input: BuddyInput) {
        let side: Double = input.pointerX > body.x ? -1 : 1
        if isRoaming, let below = surfaceBelow(x: input.pointerX, y: input.pointerY + 1) {
            startErrand(BuddyIntent.seekUser, target: (below.owner, input.pointerX + side * _bodyHeight * 0.75))
        } else {
            startErrand(BuddyIntent.seekUser, target: nil)
        }
        _lookOverride = (input.pointerX, input.pointerY, _clock + 1.6)
        gesture(BuddyGestureKind.tilt)
        _errandNextAt = _clock + 1.5
    }

    private func continueSeeking() {
        switch _errandPhase {
        case ErrandPhase.going:
            guard reachTarget() else { return }
            _errandPhase = ErrandPhase.knocking
            gesture(BuddyGestureKind.knock)
            think(BuddyThought.lonely, chance: 0.5)
        case ErrandPhase.knocking:
            _errandPhase = ErrandPhase.waiting
            _errandWaitUntil = _clock + 7 + 4 * _random.next()
        case ErrandPhase.waiting:
            guard _clock >= _errandWaitUntil else { return }
            // Not noticed: a little sigh, and it gets on with its day.
            wants.satisfy(BuddyNeed.company, 0.45)
            gesture(BuddyGestureKind.sigh)
            think(BuddyThought.ignored, chance: 0.35)
            endErrand()
        default:
            endErrand()
        }
    }

    /// You noticed it: delighted.
    private func noticed() {
        endErrand()
        wants.soothe(0.45)
        gesture(BuddyGestureKind.bounce)
        _decideAt = _clock + 4
    }

    /// Coming to you, waiting for you to notice: it looks straight at you.
    private var isWaitingForUser: Bool {
        _errand == BuddyIntent.seekUser && (_errandPhase == ErrandPhase.knocking || _errandPhase == ErrandPhase.waiting)
    }

    // MARK: Sulking

    var isSulking: Bool { _clock < _sulkUntil }
    private var _sulkUntil: Double = 0

    /// Cross with you: turns its back, arms folded, for a while. A pat makes it up.
    private func startSulk() {
        _sulkUntil = _clock + 14 + 16 * _random.next()
        _idleActivity = _random.next() < 0.6 ? BuddyActivity.sit : BuddyActivity.stand
        _idleUntil = _sulkUntil
        _decideAt = _sulkUntil + 1
        gesture(BuddyGestureKind.huff)
        think(BuddyThought.hmph, chance: 0.6)
    }

    // MARK: - Projects

    private var _project: String?
    private var _projectUntil: Double = 0
    private var _routine: [String] = []
    private var _routineIndex = 0

    /// The project it is busy with, if any.
    var project: String? { _project }

    /// An idea: it thinks a moment, goes where there is room for the project, and starts.
    private func chooseProject() {
        let choices = _projects.choices(skin: skin, energy: _mood.energy, hasRoom: roomForProject() != nil)
        guard !choices.isEmpty else { return }
        let project = choices[Int(_random.next() * Double(choices.count)) % choices.count]
        planProject(project)
        gesture(BuddyGestureKind.think)
        think(BuddyThought.idea, force: true)
        _errandNextAt = _clock + 2.4
    }

    private func planProject(_ project: String) {
        if _projects.needsRoom(project), let surface = _surface, let x = roomForProject() {
            startErrand(BuddyIntent.project, target: (surface.owner, x))
        } else {
            startErrand(BuddyIntent.project, target: nil)
        }
        _errandProject = project
    }

    private func continueProjectErrand() {
        guard reachTarget(), let project = _errandProject else { return }
        endErrand()
        startProject(project)
    }

    /// Something the user's clock asks for (Bellplume's evening concert): it puts it on where it is. False when it is
    /// busy: try again a little later.
    @discardableResult
    func perform(_ project: String) -> Bool {
        guard _state == BuddyMotionState.grounded, _mode == BuddyMode.idle, _project == nil, _errand == nil, carrying == nil,
              heldItems.isEmpty, !isEating, !_isOffered, _clock >= _gestureBusyUntil else { return false }
        _sulkUntil = 0
        planProject(project)
        return true
    }

    /// Where on this surface it can stand with room for an easel or a tower on its right (screen left); nil when the
    /// surface is too short.
    private func roomForProject() -> Double? {
        guard let surface = _surface else { return nil }
        var low = surface.minX + _bodyHeight * 0.85
        let high = surface.maxX - _bodyHeight * 0.45
        if surface.owner != -1, !surface.isFloor { low = max(low, surface.minX + _bodyHeight * 0.85) }
        guard high > low else { return nil }
        return min(max(body.x, low), high)
    }

    private func startProject(_ project: String) {
        let length = max(_projects.shortest(project), _projects.length(of: project, roll: _random.next()) / pace)
        _project = project
        _projectUntil = _clock + length
        _routine = _projects.routine(of: project) ?? []
        _routineIndex = 0
        if let activity = _projects.activity(of: project) {
            _idleActivity = activity
            _idleUntil = _projectUntil + 0.5
        } else {
            _idleActivity = BuddyActivity.stand
        }
        _decideAt = max(_decideAt, _projectUntil + 2)
        _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.project, name: project, amount: length))
    }

    private func advanceProject() {
        guard _project != nil else { return }
        if !_routine.isEmpty {
            guard _clock >= _gestureBusyUntil + 0.6 else { return }
            if _clock >= _projectUntil { return finishProject(done: true) }
            let next = _routine[_routineIndex % _routine.count]
            _routineIndex += 1
            if next == BuddyGestureKind.rummage, !collection.isEmpty { return rummage() }
            gesture(next == BuddyGestureKind.rummage ? BuddyGestureKind.hoardCount : next)
            return
        }
        if _clock >= _projectUntil { finishProject(done: true) }
    }

    private func finishProject(done: Bool) {
        guard let project = _project else { return }
        _project = nil
        _routine = []
        _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.projectEnded, name: project, amount: done ? 1 : 0))
        if [BuddyActivity.paint, BuddyActivity.build, BuddyActivity.read].contains(_idleActivity) {
            _idleActivity = BuddyActivity.stand
            _idleUntil = _clock
        }
        guard done else {
            _decideAt = min(_decideAt, _clock + 3)
            return
        }
        wants.satisfy(BuddyNeed.make, 0.85)
        if [BuddyProject.tower, BuddyProject.rehearse, BuddyProject.concert].contains(project) { wants.satisfy(BuddyNeed.play, 0.5) }
        if project == BuddyProject.read { wants.satisfy(BuddyNeed.rest, 0.5) }
        _decideAt = _clock + 3 + 3 * _random.next()
        switch project {
        case BuddyProject.paint: gesture(BuddyGestureKind.celebrate)
        case BuddyProject.read: gesture(BuddyGestureKind.stretch)
        case BuddyProject.tower: gesture(BuddyGestureKind.giggle)
        default: break
        }
    }

    // MARK: - Saying things

    private var _lastThoughtAt: Double = -1000

    /// Says something now and then: at most one remark in a while, and only by `chance`. `force` always says it.
    private func think(_ thought: String, chance: Double = 1, force: Bool = false) {
        guard force || _clock - _lastThoughtAt > 40, _random.next() < chance else { return }
        _lastThoughtAt = _clock
        _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.thought, name: thought, amount: 0))
    }

    /// For the debug trace: what it wants and is up to.
    var debugMind: String {
        let levels = BuddyNeed.all.map { String(format: "%@ %.2f", String($0.prefix(4)), wants.level($0)) }.joined(separator: " ")
        return String(format: "%@ grumpy %.2f fond %.2f | %@ %@ %@ %@", levels, wants.grumpy, wants.fondness, lastIntent,
                      _errand ?? "-", _errandPhase, _project ?? "-")
    }

    /// Little things to do while idle, by mood: sleepy ones when tired, stretches in the morning, fanning in the heat,
    /// shivering in the cold.
    private func idleGestures() -> [String] {
        var choices = _mood.isTired
            ? [BuddyGestureKind.lookAround, BuddyGestureKind.think, BuddyGestureKind.stretch,
               BuddyGestureKind.yawn, BuddyGestureKind.yawn, BuddyGestureKind.doze, BuddyGestureKind.tilt]
            : [BuddyGestureKind.lookAround, BuddyGestureKind.think, BuddyGestureKind.dance,
               BuddyGestureKind.stretch, BuddyGestureKind.wave, BuddyGestureKind.lookAround,
               BuddyGestureKind.tilt, BuddyGestureKind.peek, BuddyGestureKind.clap, BuddyGestureKind.bounce,
               BuddyGestureKind.sneeze]
        if _mood.isGroggy, _mood.isTired { choices += [BuddyGestureKind.stretch, BuddyGestureKind.yawn] }
        if skin == BuddySkin.forestFairy {
            // Its own little things, often enough to be noticed.
            choices += _mood.isTired
                ? [BuddyGestureKind.wingStretch, BuddyGestureKind.catchLeaf, BuddyGestureKind.butterfly]
                : [BuddyGestureKind.flutter, BuddyGestureKind.catchLeaf, BuddyGestureKind.butterfly, BuddyGestureKind.fairyDust,
                   BuddyGestureKind.wingStretch, BuddyGestureKind.flutter, BuddyGestureKind.butterfly, BuddyGestureKind.catchLeaf]
        }
        if skin == BuddySkin.bellplume {
            // Music all day: dancing, listening, singing, ringing its bells. Quieter songs when tired.
            choices += _mood.isTired
                ? [BuddyGestureKind.listenMusic, BuddyGestureKind.listenMusic, BuddyGestureKind.sing]
                : [BuddyGestureKind.idolDance, BuddyGestureKind.listenMusic, BuddyGestureKind.ringBells, BuddyGestureKind.sing,
                   BuddyGestureKind.tailTwirl, BuddyGestureKind.idolDance, BuddyGestureKind.ringBells, BuddyGestureKind.listenMusic]
        }
        if skin == BuddySkin.dragonPrince {
            // Plans, tracks, breaks, and never misses a chance to show off. Coffee and planning when tired.
            choices += _mood.isTired
                ? [BuddyGestureKind.coffeeBreak, BuddyGestureKind.coffeeBreak, BuddyGestureKind.planScroll]
                : [BuddyGestureKind.planScroll, BuddyGestureKind.hoardCount, BuddyGestureKind.coffeeBreak, BuddyGestureKind.wingFlare,
                   BuddyGestureKind.fireBreath, BuddyGestureKind.planScroll, BuddyGestureKind.wingFlare, BuddyGestureKind.hoardCount]
        }
        if let weather = _mood.weather {
            if weather.isHot { choices += [BuddyGestureKind.fan, BuddyGestureKind.fan] }
            if weather.isCold { choices += [BuddyGestureKind.shiver, BuddyGestureKind.shiver, BuddyGestureKind.sneeze] }
        }
        return choices
    }

    private var _typingSince: Double = 0

    private func wander() {
        guard let surface = _surface else { return }
        let low = surface.minX + margin(), high = surface.maxX - margin()
        guard high - low > _bodyHeight else { return }
        var distance = (_bodyHeight * 0.9 + _bodyHeight * 3.5 * _random.next()) * (_random.next() < 0.5 ? -1 : 1)
        if body.x + distance < low || body.x + distance > high { distance = -distance }
        let target = min(max(body.x + distance, low), high)
        // With real wings it often flits over instead of walking.
        if BuddySkin.hasWings(skin), abs(target - body.x) > _bodyHeight * 1.5, _random.next() < 0.6 {
            _pendingJump = surface
            _pendingLanding = target
            _pendingFlight = true
        } else {
            _pendingWalk = target
        }
        glance(at: (target + (target > body.x ? 1 : -1) * _bodyHeight, body.y + _bodyHeight * 0.4))
    }

    /// It looks where it is about to go, and goes a moment later: a mind deciding, not a machine.
    private func glance(at point: (x: Double, y: Double), hold: Double = 0.45) {
        _lookOverride = (point.x, point.y, _clock + max(0.9, hold + 0.5))
        _goAt = _clock + hold
    }

    private func clearPending() {
        _pendingWalk = nil
        _pendingJump = nil
        _pendingLanding = nil
        _pendingFlight = false
    }

    private var _pendingFlight = false

    private var _pendingLanding: Double?

    private func approach(x: Double) {
        guard let surface = _surface else { return }
        let side: Double = x > body.x ? -1 : 1
        let target = x + side * _bodyHeight * 0.9
        _pendingWalk = min(max(target, surface.minX + margin()), surface.maxX - margin())
        _goAt = _clock + 0.3
    }

    /// Picks another place to be and goes there: up onto a window, down to the floor, over to the other screen.
    /// Window tops are the most interesting; the floor is home.
    private func jumpSomewhere(eager: Bool = false) {
        let options = _world.surfaces.filter { surface in
            guard surface.maxX - surface.minX > margin() * 2.5 else { return false }
            if let current = _surface, current.owner == surface.owner, abs(current.y - surface.y) < 1 { return false }
            return true
        }
        guard !options.isEmpty else {
            wander()
            return
        }
        // Mostly somewhere close by; a far trip (another screen, the other end) only now and then.
        let near = options.filter { distance(to: $0) < _bodyHeight * 8 }
        let reachable = !near.isEmpty && _random.next() < 0.85 ? near : options
        let windows = reachable.filter { !$0.isFloor }
        let pool = !windows.isEmpty && _random.next() < 0.7 ? windows : reachable
        let destination = pool[Int(_random.next() * Double(pool.count)) % pool.count]
        _pendingJump = destination
        // Itching to go, it gazes over there a good while first.
        glance(at: (min(max(body.x, destination.minX), destination.maxX), destination.y + _bodyHeight * 0.5), hold: eager ? 1.4 : 0.45)
        if eager { think(BuddyThought.curious, chance: 0.3) }
    }

    private func distance(to surface: BuddySurface) -> Double {
        let dx = max(0, max(surface.minX - body.x, body.x - surface.maxX))
        return hypot(dx, surface.y - body.y)
    }

    /// Jumps when the place is close, walks closer first when it is level but far, and flies when it is high or far away.
    private func plan(jumpTo surface: BuddySurface, landingX: Double? = nil) {
        let low = surface.minX + min(margin(), (surface.maxX - surface.minX) / 2)
        let high = surface.maxX - min(margin(), (surface.maxX - surface.minX) / 2)
        let landing = min(max(landingX ?? body.x + (_random.next() - 0.5) * _bodyHeight * 3, low), high)
        let reach = _bodyHeight * 3.5
        let dx = landing - body.x
        let rise = surface.y - body.y
        let bigDrop = rise < -_bodyHeight * 5 && _random.next() < 0.55
        // Big leaps look like teleporting: anything high or far is flown to instead.
        if bigDrop || rise > _bodyHeight * 3.2 || abs(dx) > _bodyHeight * 7
            || areaIndex(x: landing, y: surface.y + 1) != areaIndex(x: body.x, y: body.y + 1) || prefersWings(rise: rise, dx: dx) {
            takeFlight(to: (landing, surface.y))
        } else if abs(dx) > reach, let current = _surface {
            let launch = landing - (dx > 0 ? reach : -reach)
            _walkTarget = min(max(launch, current.minX + margin()), current.maxX - margin())
            _jumpTarget = (landing, surface.y)
        } else {
            crouch(towards: (landing, surface.y))
        }
    }

    /// The forest fairy and the dragon prince have real wings: they fly up onto anything more than a hop above them,
    /// and now and then fly even where they could jump.
    private func prefersWings(rise: Double, dx: Double) -> Bool {
        guard BuddySkin.hasWings(skin) else { return false }
        return rise > _bodyHeight * 1.2 || abs(dx) > _bodyHeight * 4 || _random.next() < 0.35
    }

    // MARK: - Flying

    private var _flightFrom: (x: Double, y: Double) = (0, 0)
    private var _flightTo: (x: Double, y: Double) = (0, 0)
    private var _flightStart: Double = 0
    private var _flightLength: Double = 1

    private func takeFlight(to target: (x: Double, y: Double)) {
        _flightFrom = (body.x, body.y)
        _flightTo = target
        _flightStart = _clock
        let distance = hypot(target.x - body.x, target.y - body.y)
        // An easy pace that can be followed with the eye, slower when tired; long trips take longer, not faster.
        _flightLength = max(1.6, min(12, distance / (_bodyHeight * (1.5 + 0.6 * _mood.energy))))
        _state = BuddyMotionState.floating
        _surface = nil
        _walkTarget = nil
        _jumpTarget = nil
        event(BuddyBodyEventKind.takeOff, amount: 2)
    }

    private func float(dt: Double) {
        body.activity = BuddyActivity.float
        let u = min(1, (_clock - _flightStart) / _flightLength)
        // Eases out of the start and into the landing, rising in a soft arc with a gentle bob.
        let eased = u * u * (3 - 2 * u)
        let lift = sin(.pi * u) * min(_bodyHeight * 1.2, hypot(_flightTo.x - _flightFrom.x, _flightTo.y - _flightFrom.y) * 0.15)
        let bob = sin((_clock - _flightStart) * 2 * .pi * 1.3) * _bodyHeight * 0.06 * sin(.pi * u)
        body.x = _flightFrom.x + (_flightTo.x - _flightFrom.x) * eased
        body.y = _flightFrom.y + (_flightTo.y - _flightFrom.y) * eased + lift + bob
        let dx = _flightTo.x - _flightFrom.x
        body.facing = abs(dx) < _bodyHeight * 0.5 ? 0 : (dx > 0 ? 1 : -1)
        body.airMood = BuddyAirMood.jump
        if u >= 1 {
            body.x = _flightTo.x
            body.y = _flightTo.y
            if let surface = surfaceBelow(x: body.x, y: body.y + 1), body.y - surface.y < 3 {
                body.velocityY = -_bodyHeight * 1.5
                land(on: surface)
            } else {
                startFall()
            }
        }
    }

    private func hop(height: Double) {
        _pendingLaunch = (0, (2 * gravity() * _bodyHeight * height).squareRoot())
        _state = BuddyMotionState.crouching
        _crouchStart = _clock
        _crouchLength = 0.14
        body.airMood = BuddyAirMood.jump
        body.facing = 0
    }

    private var _pendingLaunch: (vx: Double, vy: Double)?

    private func crouch(towards target: (x: Double, y: Double)) {
        let g = gravity()
        let dx = target.x - body.x
        let apex = max(body.y, target.y) + _bodyHeight * 0.9 + abs(dx) * 0.12
        let up = (2 * (apex - body.y) / g).squareRoot()
        let down = (2 * (apex - target.y) / g).squareRoot()
        _pendingLaunch = (dx / (up + down), g * up)
        _state = BuddyMotionState.crouching
        _crouchStart = _clock
        _crouchLength = apex - body.y > _bodyHeight * 3 ? 0.32 : 0.22
        body.airMood = BuddyAirMood.jump
        body.facing = abs(dx) < _bodyHeight * 0.3 ? 0 : (dx > 0 ? 1 : -1)
    }

    private func takeOff() {
        let launch = _pendingLaunch ?? (0, 0)
        _pendingLaunch = nil
        body.velocityX = launch.vx
        body.velocityY = launch.vy
        body.crouch = 0
        _state = BuddyMotionState.airborne
        _surface = nil
        event(BuddyBodyEventKind.takeOff, amount: launch.vy / _bodyHeight)
    }

    // MARK: - In the air

    private func gravity() -> Double {
        _bodyHeight * 16
    }

    private func startFall() {
        _state = BuddyMotionState.airborne
        _surface = nil
        _walkTarget = nil
        _jumpTarget = nil
        clearPending()
        body.velocityY = 0
        body.velocityX = _walkSpeed
        _walkSpeed = 0
        body.airMood = BuddyAirMood.fall
        body.fallSide = 0
    }

    private func fly(dt: Double) {
        body.activity = BuddyActivity.air
        body.velocityY -= gravity() * dt
        if body.airMood == BuddyAirMood.thrown { body.velocityX *= exp(-0.35 * dt) }
        var x = body.x + body.velocityX * dt
        var y = body.y + body.velocityY * dt

        if body.velocityY <= 0, let surface = landingSurface(fromY: body.y, toY: y, x: x) {
            body.x = x
            body.y = surface.y
            land(on: surface)
            return
        }
        // Walls and ceiling: the edges of the screens.
        let side = _bodyHeight * 0.35
        if !insideScreens(x: x, y: y, side: side) {
            let area = _world.areas[safe: areaIndex(x: body.x, y: body.y)]
            if let area {
                let low = area.minX + side
                let high = area.maxX - side
                if x < low || x > high, !insideScreens(x: x, y: body.y, side: side) {
                    if (x < low && body.velocityX < 0) || (x > high && body.velocityX > 0) {
                        event(BuddyBodyEventKind.bump, amount: abs(body.velocityX) / _bodyHeight)
                        body.velocityX = -body.velocityX * 0.45
                        x = body.x
                    }
                    // Let go outside the screen: it drifts back in rather than jumping.
                    x += (min(max(x, low), high) - x) * min(1, dt * 10)
                }
                if y + _bodyHeight > area.maxY, body.velocityY > 0, !insideScreens(x: body.x, y: y, side: side) {
                    y = body.y + _bodyHeight > area.maxY ? body.y : area.maxY - _bodyHeight
                    event(BuddyBodyEventKind.bump, amount: abs(body.velocityY) / _bodyHeight)
                    body.velocityY = -abs(body.velocityY) * 0.3
                }
                if y < area.minY {
                    // Onto the bottom of the screen, never further in than it overhangs it.
                    x = min(max(x, area.minX), area.maxX)
                    body.x = x
                    // It normally crosses the bottom this frame. If the floor rose past it instead (the Dock showed up),
                    // it stays where it is and the floor lifts it gently.
                    body.y = body.y >= area.minY ? area.minY : body.y
                    let floor = _world.surfaces.first { $0.isFloor && $0.contains(x: x) && abs($0.y - area.minY) < 2 }
                        ?? BuddySurface(owner: -1, minX: area.minX, maxX: area.maxX, y: area.minY)
                    land(on: floor)
                    return
                }
            }
        }
        body.x = x
        body.y = y
        if body.airMood == BuddyAirMood.thrown {
            let spin = max(-11, min(11, -body.velocityX / (_bodyHeight * 0.55)))
            body.tumble += spin * dt
        } else {
            body.tumble *= exp(-6 * dt)
        }
        if body.velocityX > 5 { body.facing = 1 } else if body.velocityX < -5 { body.facing = -1 }
    }

    private func land(on surface: BuddySurface) {
        let impact = abs(body.velocityY) / _bodyHeight
        let roll = remainder(body.tumble, 2 * .pi)
        body.velocityY = 0
        stand(on: surface)
        event(BuddyBodyEventKind.land, amount: impact)
        // Thrown or dropped, it comes down on its side when it was tumbling, or on its bottom from high up.
        if body.airMood != BuddyAirMood.jump, abs(roll) > _feetReach || impact > 11 {
            knockOver(roll: roll)
            return
        }
        body.tumble = roll
        _state = BuddyMotionState.landing
        _landStart = _clock
        _landLength = min(0.6, 0.22 + impact * 0.025)
        if body.airMood == BuddyAirMood.thrown, impact > 9 { gesture(BuddyGestureKind.startle) }
    }

    /// How far it may be rolled over in the air and still land on its feet, radians.
    private let _feetReach = 0.55
    private var _fallStart: Double = 0
    private var _fallLength: Double = 0

    private func knockOver(roll: Double) {
        if body.airMood == BuddyAirMood.thrown { wants.provoke(0.1) }
        body.tumble = roll
        body.fallSide = abs(roll) > _feetReach ? (roll > 0 ? 1 : -1) : 0
        // It skids a little along the ground, not across the screen.
        body.velocityX = max(-_bodyHeight * 3, min(_bodyHeight * 3, body.velocityX))
        _walkTarget = nil
        _jumpTarget = nil
        _state = BuddyMotionState.fallen
        _fallStart = _clock
        _fallLength = body.fallSide == 0 ? 1.9 : 2.9
    }

    /// Lies there (skidding to a stop) while the view plays the fall and the getting up, then stands again.
    private func lieThere(dt: Double) {
        body.velocityX *= exp(-6 * dt)
        body.x += body.velocityX * dt
        guard keepOnSurface() else { return }
        body.activity = BuddyActivity.fallen
        guard _clock - _fallStart >= _fallLength else { return }
        _state = BuddyMotionState.grounded
        body.tumble = 0
        body.fallSide = 0
        _decideAt = max(_decideAt, _clock + (3 + 4 * _random.next()) * restFactor())
    }

    private func stand(on surface: BuddySurface) {
        _surface = surface
        _windowTopKnown = false
        _state = BuddyMotionState.grounded
        // Somewhere new: that is what it was itching for.
        if surface.owner != _lastSurfaceOwner {
            _lastSurfaceOwner = surface.owner
            wants.satisfy(BuddyNeed.explore, 0.55)
        }
    }

    private var _lastSurfaceOwner: Int?

    private func landingSurface(fromY: Double, toY: Double, x: Double) -> BuddySurface? {
        _world.surfaces
            .filter { $0.contains(x: x) && fromY >= $0.y - 0.5 && toY <= $0.y }
            .max { $0.y < $1.y }
    }

    // MARK: - Places

    private func segment(of owner: Int, containing x: Double) -> BuddySurface? {
        _world.surfaces.first { $0.owner == owner && $0.contains(x: x) }
    }

    private func surfaceBelow(x: Double, y: Double) -> BuddySurface? {
        _world.surfaces.filter { $0.contains(x: x) && $0.y <= y }.max { $0.y < $1.y }
    }

    private func insideScreens(x: Double, y: Double, side: Double) -> Bool {
        _world.areas.contains { $0.contains(x: x - side, y: y) && $0.contains(x: x + side, y: y) && y + _bodyHeight <= $0.maxY }
    }

    private func areaIndex(x: Double, y: Double) -> Int {
        if let index = _world.areas.firstIndex(where: { $0.contains(x: x, y: y) }) { return index }
        var best = 0
        var bestDistance = Double.greatestFiniteMagnitude
        for (index, area) in _world.areas.enumerated() {
            let dx = max(0, max(area.minX - x, x - area.maxX))
            let dy = max(0, max(area.minY - y, y - area.maxY))
            if dx + dy < bestDistance {
                bestDistance = dx + dy
                best = index
            }
        }
        return best
    }

    // MARK: - Pointer

    private func trackPointer(_ input: BuddyInput, dt: Double) {
        if let last = _lastPointer {
            let dx = input.pointerX - last.x
            let dy = input.pointerY - last.y
            let moved = hypot(dx, dy)
            _pointerSpeed += (moved / dt - _pointerSpeed) * (1 - exp(-dt * 20))
            if moved > 0.5 { _pointerMovedAt = _clock }
            if _hovered, _state == BuddyMotionState.grounded { trackPetting(dx: dx, pointerY: input.pointerY) }
        }
        _lastPointer = (input.pointerX, input.pointerY)
        if input.keyIdleSeconds < 1.5 {
            if _typingSince == 0 { _typingSince = _clock }
        } else if input.keyIdleSeconds > 6 {
            _typingSince = 0
        }
        // A pointer racing past right next to the buddy makes it flinch.
        let distance = hypot(input.pointerX - body.x, input.pointerY - (body.y + _bodyHeight * 0.5))
        if _pointerSpeed > _bodyHeight * 22, distance < _bodyHeight * 1.2, _clock > _startleQuietUntil,
           _state == BuddyMotionState.grounded, !isAsleep(_mode), !_hovered {
            _startleQuietUntil = _clock + 6
            gesture(BuddyGestureKind.startle)
        }
    }

    /// Stroking the head back and forth with the pointer.
    private func trackPetting(dx: Double, pointerY: Double) {
        guard pointerY > body.y + _bodyHeight * 0.45, abs(dx) > 0.3 else { return }
        if _clock - _petStart > 1.6 {
            _petStart = _clock
            _petDistance = 0
            _petTurns = 0
        }
        let direction: Double = dx > 0 ? 1 : -1
        if direction != _petDirection {
            _petTurns += 1
            _petDirection = direction
        }
        _petDistance += abs(dx)
        if _petDistance > _bodyHeight * 1.3, _petTurns >= 3, _clock > _petQuietUntil {
            _petQuietUntil = _clock + 2.0
            _affectionUntil = _clock + 3.5
            _petDistance = 0
            _petTurns = 0
            let wasCross = wants.grumpy > 0.35 || isSulking
            wants.soothe(0.4)
            if wasCross, wants.grumpy < 0.35 {
                // All is forgiven.
                _sulkUntil = 0
                think(BuddyThought.forgiven, force: true)
            }
            if _errand == BuddyIntent.seekUser { noticed() }
            if !isAsleep(_mode) { gesture(BuddyGestureKind.petted) }
        }
    }

    private func lookTarget(_ input: BuddyInput) -> (x: Double, y: Double)? {
        // Asleep, sulking, or knocking and waiting for you: it looks out of the screen, at you, or nowhere at all.
        if isAsleep(_mode) || isSulking || isWaitingForUser { return nil }
        if let override = _lookOverride {
            if _clock < override.until { return (override.x, override.y) }
            _lookOverride = nil
        }
        let distance = hypot(input.pointerX - body.x, input.pointerY - body.y)
        if _clock - _pointerMovedAt < 7, distance < _bodyHeight * 10 { return (input.pointerX, input.pointerY) }
        if _hovered { return (input.pointerX, input.pointerY) }
        return nil
    }

    // MARK: - Helpers

    private func isAsleep(_ mode: String) -> Bool {
        mode == BuddyMode.asleep || mode == BuddyMode.deepAsleep
    }

    private func gesture(_ name: String) {
        // Mid-meal it carries on eating: a click or a pat still makes it happy, but no gesture cuts the meal short.
        guard !isEating else { return }
        _events.append(BuddyBodyEvent(kind: BuddyBodyEventKind.gesture, name: name, amount: 0))
        _gestureBusyUntil = _clock + (_gestureLengths[name] ?? 2.5)
    }

    /// Gestures that take longer than most: nothing else is started until they are done.
    private let _gestureLengths: [String: Double] = [
        BuddyGestureKind.flutter: 3.7, BuddyGestureKind.catchLeaf: 4.5, BuddyGestureKind.butterfly: 5.6,
        BuddyGestureKind.fairyDust: 3.1, BuddyGestureKind.wingStretch: 2.9,
        BuddyGestureKind.idolDance: 6.1, BuddyGestureKind.listenMusic: 6.1, BuddyGestureKind.ringBells: 5.7,
        BuddyGestureKind.sing: 5.3, BuddyGestureKind.tailTwirl: 3.5,
        BuddyGestureKind.planScroll: 6.4, BuddyGestureKind.hoardCount: 6.0, BuddyGestureKind.coffeeBreak: 7.2,
        BuddyGestureKind.wingFlare: 4.2, BuddyGestureKind.fireBreath: 4.6,
        BuddyGestureKind.knock: 3.0, BuddyGestureKind.huff: 2.3, BuddyGestureKind.pickUp: 2.6, BuddyGestureKind.pack: 3.2,
        BuddyGestureKind.rummage: 4.4, BuddyGestureKind.sigh: 2.2, BuddyGestureKind.hungry: 2.8,
    ]

    private func event(_ kind: String, amount: Double) {
        _events.append(BuddyBodyEvent(kind: kind, name: "", amount: amount))
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
