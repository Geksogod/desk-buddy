import Foundation

// Scripted checks of the brain's logic and physics, without any UI.
// Build: swiftc -O Sources/Model/*.swift tests/BrainScenarios/main.swift -o build/brain-scenarios && build/brain-scenarios

final class FixedRandom: BuddyRandomizing {
    private var _values: [Double]
    private var _index = 0
    init(_ values: [Double]) { _values = values }
    func next() -> Double {
        defer { _index += 1 }
        return _values[_index % _values.count]
    }
}

final class SeededRandom: BuddyRandomizing {
    private var _state: UInt64
    init(_ seed: UInt64) { _state = seed }
    func next() -> Double {
        _state = _state &* 6364136223846793005 &+ 1442695040888963407
        return Double(_state >> 11) / Double(UInt64(1) << 53)
    }
}

struct Scenario {
    var failures: [String] = []
    mutating func expect(_ condition: Bool, _ message: String) {
        if !condition { failures.append(message) }
    }
}

func world() -> BuddyWorld {
    var world = BuddyWorld()
    world.areas = [BuddyArea(minX: 0, minY: 74, maxX: 2560, maxY: 1410), BuddyArea(minX: -1728, minY: -185, maxX: 0, maxY: 900)]
    world.surfaces = [
        BuddySurface(owner: -1, minX: 0, maxX: 2560, y: 74),
        BuddySurface(owner: -2, minX: -1728, maxX: 0, y: -185),
        BuddySurface(owner: 42, minX: 900, maxX: 1700, y: 600),
    ]
    return world
}

func run(_ brain: BuddyBrain, seconds: Double, input: BuddyInput = BuddyInput(pointerX: 5000, pointerY: 5000), each: ((Double) -> Void)? = nil) {
    var t = 0.0
    while t < seconds {
        each?(t)
        brain.advance(dt: 1.0 / 120, input: input)
        t += 1.0 / 120
    }
}

var results: [(String, [String])] = []

do {
    var s = Scenario()
    let brain = BuddyBrain(random: FixedRandom([0.99]))
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.isRoaming = false
    brain.place(x: 1200, y: 74)
    s.expect(brain.state == BuddyMotionState.grounded, "starts grounded, got \(brain.state)")
    // Grab and throw hard to the right: it must bounce off the right edge and come down on the floor.
    brain.grab(pointerX: 1200, pointerY: 150)
    var input = BuddyInput(pointerX: 1200, pointerY: 150)
    for step in 0..<12 {
        input.pointerX = 1200 + Double(step) * 40
        input.pointerY = 150 + Double(step) * 25
        brain.advance(dt: 1.0 / 120, input: input)
    }
    brain.release()
    s.expect(brain.state == BuddyMotionState.airborne, "thrown is airborne, got \(brain.state)")
    s.expect(brain.body.airMood == BuddyAirMood.thrown, "thrown mood, got \(brain.body.airMood)")
    var bumped = false
    var maxX = 0.0
    run(brain, seconds: 4, input: input) { _ in
        maxX = max(maxX, brain.body.x)
        if brain.drainEvents().contains(where: { $0.kind == BuddyBodyEventKind.bump }) { bumped = true }
    }
    s.expect(bumped, "bounced off a wall")
    s.expect(maxX <= 2560, "stayed inside the screen, max x \(Int(maxX))")
    s.expect(brain.state == BuddyMotionState.grounded, "landed, got \(brain.state)")
    s.expect(abs(brain.body.y - 74) < 1 || abs(brain.body.y - 600) < 1, "on the floor or the window, y \(Int(brain.body.y))")
    results.append(("throw right", s.failures))
}

do {
    var s = Scenario()
    let brain = BuddyBrain(random: FixedRandom([0.99]))
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.isRoaming = false
    brain.place(x: 1200, y: 74)
    // Carry it over the window and let go gently: it falls onto the window top.
    brain.grab(pointerX: 1200, pointerY: 150)
    var input = BuddyInput(pointerX: 1200, pointerY: 900)
    run(brain, seconds: 0.3, input: input)
    brain.release()
    s.expect(brain.body.airMood == BuddyAirMood.fall, "gentle release falls, got \(brain.body.airMood)")
    run(brain, seconds: 2, input: input)
    s.expect(abs(brain.body.y - 600) < 1, "landed on the window top, y \(Int(brain.body.y))")
    s.expect(brain.standingWindow == 42, "stands on window 42, got \(String(describing: brain.standingWindow))")
    // The window moves: the buddy rides along.
    brain.moveStandingWindow(to: (900, 1700, 600))
    brain.moveStandingWindow(to: (1000, 1800, 650))
    run(brain, seconds: 0.1, input: input)
    s.expect(abs(brain.body.y - 650) < 1, "rode up with the window, y \(Int(brain.body.y))")
    s.expect(abs(brain.body.x - (1200 + 100)) < 2, "rode sideways with the window, x \(Int(brain.body.x))")
    // The window closes: it falls to the floor.
    brain.moveStandingWindow(to: nil)
    input.pointerX = 5000
    run(brain, seconds: 2, input: input)
    s.expect(abs(brain.body.y - 74) < 1, "fell to the floor, y \(Int(brain.body.y))")
    results.append(("carry, ride, fall", s.failures))
}

do {
    var s = Scenario()
    let brain = BuddyBrain(random: SeededRandom(3))
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.place(x: 1300, y: 74)
    // With roaming on it wants to see somewhere new before long, and goes up onto the window.
    var reachedWindow = false
    var flew = false
    run(brain, seconds: 180) { _ in
        if brain.state == BuddyMotionState.floating { flew = true }
        if brain.standingWindow == 42 { reachedWindow = true }
        _ = brain.drainEvents()
    }
    s.expect(reachedWindow || flew, "went up to the window (flew: \(flew))")
    results.append(("roams up", s.failures))
}

do {
    var s = Scenario()
    let brain = BuddyBrain(random: FixedRandom([0.99]))
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.isRoaming = false
    brain.place(x: 1200, y: 74)
    run(brain, seconds: 3)
    _ = brain.drainEvents()
    // Pointer strokes back and forth over the head: petting.
    brain.setHovered(true)
    var input = BuddyInput(pointerX: 1200, pointerY: 74 + 120)
    var petted = false
    var t = 0.0
    while t < 1.5 {
        input.pointerX = 1200 + 45 * sin(t * 14)
        brain.advance(dt: 1.0 / 120, input: input)
        if brain.drainEvents().contains(where: { $0.name == BuddyGestureKind.petted }) { petted = true }
        t += 1.0 / 120
    }
    s.expect(petted, "petting is noticed")
    s.expect(brain.body.affection > 0.9, "affection after petting, \(brain.body.affection)")
    // A click makes it giggle; a quick second click makes it hop.
    brain.click()
    let first = brain.drainEvents()
    s.expect(first.contains(where: { $0.name == BuddyGestureKind.giggle }), "click giggles")
    brain.advance(dt: 0.2, input: input)
    brain.click()
    run(brain, seconds: 0.2, input: input)
    s.expect(brain.state == BuddyMotionState.airborne || brain.state == BuddyMotionState.crouching, "double click hops, got \(brain.state)")
    run(brain, seconds: 2, input: input)
    s.expect(brain.state == BuddyMotionState.grounded && abs(brain.body.y - 74) < 1, "lands back, \(brain.state) y \(Int(brain.body.y))")
    results.append(("petting and clicks", s.failures))
}

do {
    var s = Scenario()
    let brain = BuddyBrain(random: FixedRandom([0.99]))
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.place(x: 2000, y: 74)
    s.expect(brain.jumpToOtherScreen(), "can go to the other screen")
    run(brain, seconds: 8)
    s.expect(brain.body.x < 0 && abs(brain.body.y + 185) < 1, "arrived on the other screen's floor, at \(Int(brain.body.x)),\(Int(brain.body.y))")
    results.append(("other screen", s.failures))
}

do {
    var s = Scenario()
    let brain = BuddyBrain(random: FixedRandom([0.99]))
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.place(x: 1200, y: 74)
    brain.setMode(BuddyMode.focus)
    run(brain, seconds: 1)
    s.expect(brain.body.activity == BuddyActivity.work, "focus works, got \(brain.body.activity)")
    brain.setMode(BuddyMode.asleep)
    run(brain, seconds: 3)
    s.expect(brain.body.activity == BuddyActivity.nap, "naps after the yawn, got \(brain.body.activity)")
    brain.setMode(BuddyMode.deepAsleep)
    run(brain, seconds: 1)
    s.expect(brain.body.activity == BuddyActivity.deepSleep, "deep sleep, got \(brain.body.activity)")
    brain.setMode(BuddyMode.idle)
    let woke = brain.drainEvents().contains { $0.name == BuddyGestureKind.startle }
    s.expect(woke, "wakes with a start")
    results.append(("modes", s.failures))
}

do {
    var s = Scenario()
    let brain = BuddyBrain(random: FixedRandom([0.1, 0.9]))
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.place(x: 1200, y: 74)
    let report = URL(fileURLWithPath: "/tmp/report.pdf")
    let photo = URL(fileURLWithPath: "/tmp/photo.png")
    // A file dragged over a walking buddy: it stops and waits for it.
    run(brain, seconds: 6) { _ in _ = brain.drainEvents() }
    brain.offer(true)
    run(brain, seconds: 0.2)
    let x = brain.body.x
    run(brain, seconds: 5)
    s.expect(brain.body.isOffered, "reaches out while offered")
    s.expect(abs(brain.body.x - x) < 1 && brain.state == BuddyMotionState.grounded, "waits in place, moved \(Int(brain.body.x - x)) \(brain.state)")
    // Dropped: it catches it and holds it.
    _ = brain.drainEvents()
    brain.take([report])
    let caught = brain.drainEvents()
    run(brain, seconds: 0.1)
    s.expect(caught.contains { $0.kind == BuddyBodyEventKind.catchItem && $0.amount == 1 }, "catches the file")
    s.expect(!brain.body.isOffered && brain.body.holding == 1, "holds 1, offered \(brain.body.isOffered), holding \(brain.body.holding)")
    // More files join the ones it holds; the same file twice is held once.
    brain.take([report, photo])
    run(brain, seconds: 0.1)
    s.expect(brain.heldItems == [report, photo], "holds both files once, \(brain.heldItems.count)")
    // Dragged out and dropped nowhere: the files come back. Dropped somewhere: they are gone.
    brain.startHandingOver()
    run(brain, seconds: 0.1)
    s.expect(brain.body.holding == 0, "arms empty while handing over")
    brain.endHandingOver(isTaken: false)
    run(brain, seconds: 0.1)
    s.expect(brain.body.holding == 2, "files come back after a cancelled drag, \(brain.body.holding)")
    brain.startHandingOver()
    brain.endHandingOver(isTaken: true)
    run(brain, seconds: 0.1)
    s.expect(brain.heldItems.isEmpty && brain.body.holding == 0, "files handed over")
    brain.take([photo])
    brain.letGo()
    run(brain, seconds: 0.1)
    s.expect(brain.heldItems.isEmpty && brain.body.holding == 0, "lets go")
    // Carried and thrown, it keeps holding on.
    brain.take([report])
    brain.grab(pointerX: 1200, pointerY: 150)
    run(brain, seconds: 0.2, input: BuddyInput(pointerX: 1400, pointerY: 500))
    brain.release()
    run(brain, seconds: 3)
    s.expect(brain.body.holding == 1 && brain.state == BuddyMotionState.grounded, "still holds after a throw, \(brain.body.holding) \(brain.state)")
    results.append(("holding files", s.failures))
}


/// Half an hour of roaming while the world misbehaves: the window it may stand on moves and is resized, the floor
/// moves (the Dock hides), it is thrown at walls and let go above the screen. It must never jump from place to place:
/// no frame may move it faster than a hard throw, except riding a window that the user moved.
for (seed, energy) in [(UInt64(7), 1.0), (UInt64(11), 1.0), (UInt64(23), 0.4)] {
    var s = Scenario()
    let brain = BuddyBrain(random: SeededRandom(seed))
    brain.setBodyHeight(150)
    brain.setMood(BuddyMood(energy: energy, isGroggy: false, weather: nil))
    var window = (minX: 900.0, maxX: 1700.0, y: 600.0)
    var floorY = 74.0
    func currentWorld() -> BuddyWorld {
        var world = BuddyWorld()
        world.areas = [BuddyArea(minX: 0, minY: floorY, maxX: 2560, maxY: 1410), BuddyArea(minX: -1728, minY: -185, maxX: 0, maxY: 900)]
        world.surfaces = [
            BuddySurface(owner: -1, minX: 0, maxX: 2560, y: floorY),
            BuddySurface(owner: -2, minX: -1728, maxX: 0, y: -185),
            BuddySurface(owner: 42, minX: window.minX, maxX: window.maxX, y: window.y),
        ]
        return world
    }
    brain.updateWorld(currentWorld())
    brain.place(x: 1300, y: floorY)
    let dt = 1.0 / 120
    var worstStep = 0.0
    var worstWhat = ""
    var worldAge = 0.0
    var pointer = BuddyInput(pointerX: 5000, pointerY: 5000)
    var carried = false
    var frame = 0
    while Double(frame) * dt < 1800 {
        let t = Double(frame) * dt
        var windowMoved = false
        if frame % Int(37 / dt) == 0, frame > 0 {
            window = (window.minX + 150, window.maxX + 150, window.y + 40)
            if window.maxX > 2500 { window = (300, 1100, 500) }
            windowMoved = true
        }
        if frame % Int(71 / dt) == 0, frame > 0 { window.minX += 200; if window.maxX - window.minX < 400 { window.minX = window.maxX - 800 } }
        if frame % Int(53 / dt) == 0, frame > 0 { floorY = floorY == 74 ? 0 : 74; brain.updateWorld(currentWorld()) }
        // Picked up, carried to the right edge or up above the screen, and thrown or let go.
        let cycle = t.truncatingRemainder(dividingBy: 97)
        if cycle > 60, cycle < 60 + dt, brain.state == BuddyMotionState.grounded {
            brain.grab(pointerX: brain.body.x, pointerY: brain.body.y + 60)
            pointer = BuddyInput(pointerX: brain.body.x, pointerY: brain.body.y + 60)
            carried = true
        }
        if carried {
            let high = Int(t / 97) % 2 == 0
            pointer.pointerX += high ? 0 : 12
            pointer.pointerY += high ? 14 : 4
            if cycle > 61.5 || pointer.pointerX > 2700 || pointer.pointerY > 1500 {
                brain.release()
                carried = false
                pointer = BuddyInput(pointerX: 5000, pointerY: 5000)
            }
        }
        let ridingBefore = brain.standingWindow == 42
        if let number = brain.standingWindow, number == 42 { brain.moveStandingWindow(to: window) }
        worldAge += dt
        if worldAge >= 0.25 {
            worldAge = 0
            brain.updateWorld(currentWorld())
        }
        let before = (brain.body.x, brain.body.y, brain.state)
        brain.advance(dt: dt, input: pointer)
        _ = brain.drainEvents()
        let step = hypot(brain.body.x - before.0, brain.body.y - before.1) / dt
        if !(windowMoved && ridingBefore), !carried, step > worstStep {
            worstStep = step
            worstWhat = "\(before.2) -> \(brain.state) at t \(Int(t)) s"
        }
        frame += 1
    }
    s.expect(worstStep < 150 * 23, "fastest move \(Int(worstStep)) pt/s (\(worstWhat))")
    results.append(("no jumps in place (seed \(seed), energy \(energy)): fastest \(Int(worstStep)) pt/s", s.failures))
}

do {
    var s = Scenario()
    // A window dragged at a hand's pace is ridden; one yanked away (snapped, tiled) is not: it falls instead.
    let brain = BuddyBrain(random: FixedRandom([0.99]))
    brain.setBodyHeight(150)
    brain.isRoaming = false
    brain.updateWorld(world())
    brain.place(x: 1200, y: 600)
    run(brain, seconds: 1)
    var top = (minX: 900.0, maxX: 1700.0, y: 600.0)
    for _ in 0..<120 {
        top.minX += 2
        top.maxX += 2
        brain.moveStandingWindow(to: top)
        brain.advance(dt: 1.0 / 120, input: BuddyInput(pointerX: 5000, pointerY: 5000))
    }
    s.expect(brain.standingWindow == 42 && abs(brain.body.x - 1440) < 4, "rides a slow drag, x \(Int(brain.body.x)) on \(String(describing: brain.standingWindow))")
    // Yanked to the left, 60 pt a frame: the window slides out from under it and it drops to the floor.
    var fastest = 0.0
    var startled = false
    var fell = false
    for _ in 0..<24 {
        let x = brain.body.x
        top.minX -= 60
        top.maxX -= 60
        if brain.standingWindow == 42 { brain.moveStandingWindow(to: top) }
        brain.advance(dt: 1.0 / 120, input: BuddyInput(pointerX: 5000, pointerY: 5000))
        if brain.drainEvents().contains(where: { $0.name == BuddyGestureKind.startle }) { startled = true }
        if brain.state == BuddyMotionState.airborne { fell = true }
        fastest = max(fastest, abs(brain.body.x - x) * 120)
    }
    s.expect(startled && fell, "startled, and falls once the window is gone from under it (startled \(startled), fell \(fell))")
    s.expect(fastest < 150 * 23, "no teleport with the window, \(Int(fastest)) pt/s")
    run(brain, seconds: 3)
    s.expect(brain.state == BuddyMotionState.grounded && abs(brain.body.y - 74) < 1, "lands on the floor, \(brain.state) at \(Int(brain.body.x)),\(Int(brain.body.y))")
    // Lands on a window that is already far below where it was seen (being minimized): it falls, no snap.
    brain.updateWorld(world())
    brain.place(x: 1200, y: 600)
    var top2 = (minX: 900.0, maxX: 1700.0, y: 140.0)
    var biggest = 0.0
    for _ in 0..<60 {
        let before = (brain.body.x, brain.body.y)
        top2.y = max(80, top2.y - 10)
        if brain.standingWindow == 42 { brain.moveStandingWindow(to: top2) }
        brain.advance(dt: 1.0 / 120, input: BuddyInput(pointerX: 5000, pointerY: 5000))
        biggest = max(biggest, hypot(brain.body.x - before.0, brain.body.y - before.1))
    }
    s.expect(biggest < 40, "no snap onto a window that moved away, biggest step \(Int(biggest)) pt")
    // The window shrinks from under its feet while it lands: it falls off, not pulled back on.
    brain.updateWorld(world())
    brain.place(x: 1650, y: 600)
    var top3 = (minX: 900.0, maxX: 1700.0, y: 600.0)
    biggest = 0
    for _ in 0..<60 {
        let before = (brain.body.x, brain.body.y)
        top3.maxX = max(1300, top3.maxX - 40)
        if brain.standingWindow == 42 { brain.moveStandingWindow(to: top3) }
        brain.advance(dt: 1.0 / 120, input: BuddyInput(pointerX: 5000, pointerY: 5000))
        biggest = max(biggest, abs(brain.body.x - before.0))
    }
    s.expect(biggest < 40, "no sideways snap when the window shrinks away, biggest step \(Int(biggest)) pt")
    // Sitting on a window that is minimized: it shrinks and sinks to the Dock in half a second, then is gone.
    // The buddy is left in the air and falls; it never slides down with it or snaps anywhere.
    brain.updateWorld(world())
    brain.place(x: 1300, y: 600)
    run(brain, seconds: 0.5)
    var genie = (minX: 900.0, maxX: 1700.0, y: 600.0)
    biggest = 0
    var rode = 0
    for frame in 0..<240 {
        let before = (brain.body.x, brain.body.y)
        if frame < 60 {
            genie = (genie.minX + 6, genie.maxX - 6, genie.y - 8.8)
            if brain.standingWindow == 42 { brain.moveStandingWindow(to: genie); if brain.standingWindow == 42 { rode += 1 } }
        } else if brain.standingWindow == 42 {
            brain.moveStandingWindow(to: nil)
        }
        brain.advance(dt: 1.0 / 120, input: BuddyInput(pointerX: 5000, pointerY: 5000))
        biggest = max(biggest, hypot(brain.body.x - before.0, brain.body.y - before.1))
    }
    s.expect(rode < 3, "does not ride a minimizing window down, rode \(rode) frames")
    s.expect(biggest < 40, "no snap while it is minimized, biggest step \(Int(biggest)) pt")
    s.expect(brain.state == BuddyMotionState.grounded && abs(brain.body.y - 74) < 1, "ends on the floor, \(brain.state) y \(Int(brain.body.y))")
    results.append(("window yanked away", s.failures))
}

do {
    var s = Scenario()
    // Thrown spinning: it comes down on its side, lies there, gets up. Dropped from high up: on its bottom. A hop: feet.
    func fall(_ brain: BuddyBrain, seconds: Double) -> (sides: Set<Int>, fallen: Double) {
        var sides = Set<Int>()
        var fallen = 0.0
        run(brain, seconds: seconds) { _ in
            if brain.state == BuddyMotionState.fallen { sides.insert(brain.body.fallSide); fallen += 1.0 / 120 }
            _ = brain.drainEvents()
        }
        return (sides, fallen)
    }
    let brain = BuddyBrain(random: FixedRandom([0.99]))
    brain.setBodyHeight(150)
    brain.isRoaming = false
    brain.updateWorld(world())
    brain.place(x: 400, y: 74)
    brain.grab(pointerX: 400, pointerY: 150)
    var input = BuddyInput(pointerX: 400, pointerY: 150)
    for step in 0..<12 {
        input.pointerX = 400 + Double(step) * 30
        input.pointerY = 150 + Double(step) * 12
        brain.advance(dt: 1.0 / 120, input: input)
    }
    brain.release()
    let thrown = fall(brain, seconds: 6)
    s.expect(thrown.sides.contains(1) || thrown.sides.contains(-1), "a spinning throw lands on its side, sides \(thrown.sides)")
    s.expect(thrown.fallen > 2.5 && thrown.fallen < 3.2, "lies there and gets up in about 3 s, \(thrown.fallen)")
    s.expect(brain.state == BuddyMotionState.grounded && brain.body.tumble == 0 && brain.body.fallSide == 0, "back on its feet, \(brain.state)")
    // Let go high above the floor, upright: it lands on its bottom.
    brain.grab(pointerX: brain.body.x, pointerY: brain.body.y + 60)
    run(brain, seconds: 0.3, input: BuddyInput(pointerX: 1200, pointerY: 1300))
    brain.release()
    let dropped = fall(brain, seconds: 5)
    s.expect(dropped.sides == [0], "a high drop lands on its bottom, sides \(dropped.sides)")
    s.expect(brain.state == BuddyMotionState.grounded, "gets up after the drop, \(brain.state)")
    // Clicked twice: a hop, which always lands on its feet.
    brain.click()
    brain.advance(dt: 0.2, input: BuddyInput(pointerX: 5000, pointerY: 5000))
    brain.click()
    let hopped = fall(brain, seconds: 2)
    s.expect(hopped.sides.isEmpty, "a hop lands on its feet, sides \(hopped.sides)")
    results.append(("knocked over and up again", s.failures))
}

do {
    var s = Scenario()
    // Lively in the day, groggy in the morning, a bit tired in the evening, tired at night.
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let rules = BuddyDayMood(calendar: calendar)
    func at(_ hour: Int, _ minute: Int = 0, _ weather: BuddyWeather? = nil) -> BuddyMood {
        rules.mood(at: calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: hour, minute: minute))!, weather: weather)
    }
    s.expect(at(14).energy > 0.95 && !at(14).isTired, "afternoon lively, \(at(14).energy)")
    s.expect(at(7, 30).isGroggy && at(7, 30).isTired, "morning groggy and sleepy, \(at(7, 30).energy)")
    s.expect(at(19).energy < 0.85 && at(19).energy > at(22).energy, "evening a bit tired, \(at(19).energy)")
    s.expect(at(23).isTired && !at(23).isGroggy, "night tired, \(at(23).energy)")
    s.expect(at(14, 0, BuddyWeather(sky: BuddySky.rain, celsius: 12)).energy < at(14).energy, "rain takes a little energy")
    // Tired, it jumps and flies much less, and walks slower.
    var flights: [Double: Int] = [:]
    for energy in [1.0, 0.35] {
        let brain = BuddyBrain(random: SeededRandom(5))
        brain.setBodyHeight(150)
        brain.updateWorld(world())
        brain.setMood(BuddyMood(energy: energy, isGroggy: false, weather: nil))
        brain.place(x: 1300, y: 74)
        var count = 0
        run(brain, seconds: 1200) { _ in count += brain.drainEvents().filter { $0.kind == BuddyBodyEventKind.takeOff }.count }
        flights[energy] = count
    }
    s.expect((flights[0.35] ?? 0) * 2 < (flights[1.0] ?? 0), "tired jumps less: \(flights[0.35] ?? 0) vs \(flights[1.0] ?? 0)")
    results.append(("time of day", s.failures))
}

do {
    var s = Scenario()
    // The forest fairy flies on its wings more often than the classic buddy, does its own little things, and like
    // any flight its flights never jump from place to place.
    let fairyGestures: Set<String> = [BuddyGestureKind.flutter, BuddyGestureKind.catchLeaf, BuddyGestureKind.butterfly,
                                      BuddyGestureKind.fairyDust, BuddyGestureKind.wingStretch]
    var flights: [String: Int] = [:]
    var seen: [String: Set<String>] = [:]
    var fastest = 0.0
    for skin in BuddySkin.all {
        let brain = BuddyBrain(random: SeededRandom(9))
        brain.skin = skin
        brain.setBodyHeight(150)
        brain.updateWorld(world())
        brain.place(x: 1300, y: 74)
        var count = 0
        var kinds: Set<String> = []
        var last = (x: brain.body.x, y: brain.body.y)
        var wasFloating = false
        run(brain, seconds: 1800) { _ in
            for event in brain.drainEvents() where event.kind == BuddyBodyEventKind.gesture { kinds.insert(event.name) }
            let floating = brain.state == BuddyMotionState.floating
            if floating && !wasFloating { count += 1 }
            if floating { fastest = max(fastest, hypot(brain.body.x - last.x, brain.body.y - last.y) * 120) }
            wasFloating = floating
            last = (brain.body.x, brain.body.y)
        }
        flights[skin] = count
        seen[skin] = kinds
    }
    let fairyFlights = flights[BuddySkin.forestFairy] ?? 0, classicFlights = flights[BuddySkin.classic] ?? 0
    s.expect(fairyFlights > classicFlights * 2 && fairyFlights >= 6, "fairy flies more: \(fairyFlights) vs \(classicFlights)")
    let fairyOwn = (seen[BuddySkin.forestFairy] ?? []).intersection(fairyGestures)
    s.expect(fairyOwn.count >= 3, "fairy does its own gestures, saw \(fairyOwn.sorted())")
    s.expect((seen[BuddySkin.classic] ?? []).intersection(fairyGestures).isEmpty, "classic never does fairy gestures")
    s.expect(fastest < 150 * 23, "flights stay smooth, fastest \(Int(fastest)) pt/s")
    results.append(("forest fairy: \(fairyFlights) flights vs \(classicFlights), own gestures \(fairyOwn.count)", s.failures))
}

do {
    var s = Scenario()
    // Bellplume spends its days making music: it does its own gestures, and only it does them.
    let bellplumeGestures: Set<String> = [BuddyGestureKind.idolDance, BuddyGestureKind.listenMusic, BuddyGestureKind.ringBells,
                                     BuddyGestureKind.sing, BuddyGestureKind.tailTwirl]
    var seen: [String: Set<String>] = [:]
    for skin in BuddySkin.all {
        let brain = BuddyBrain(random: SeededRandom(11))
        brain.skin = skin
        brain.setBodyHeight(150)
        brain.updateWorld(world())
        brain.place(x: 1300, y: 74)
        var kinds: Set<String> = []
        run(brain, seconds: 1800) { _ in
            for event in brain.drainEvents() where event.kind == BuddyBodyEventKind.gesture { kinds.insert(event.name) }
        }
        seen[skin] = kinds
    }
    let own = (seen[BuddySkin.bellplume] ?? []).intersection(bellplumeGestures)
    s.expect(own.count >= 4, "Bellplume does its own gestures, saw \(own.sorted())")
    for skin in BuddySkin.all where skin != BuddySkin.bellplume {
        s.expect((seen[skin] ?? []).intersection(bellplumeGestures).isEmpty, "\(skin) never does Bellplume's gestures")
    }
    let fairyOnly: Set<String> = [BuddyGestureKind.flutter, BuddyGestureKind.catchLeaf, BuddyGestureKind.butterfly,
                                  BuddyGestureKind.fairyDust, BuddyGestureKind.wingStretch]
    s.expect((seen[BuddySkin.bellplume] ?? []).intersection(fairyOnly).isEmpty, "Bellplume never does the fairy's gestures")
    results.append(("bellplume: own gestures \(own.count)", s.failures))
}

do {
    var s = Scenario()
    // The Dragon Prince plans, tracks, takes coffee breaks and shows off: its own gestures, only it does them, and it
    // flies on its wings like the fairy.
    let dragonGestures: Set<String> = [BuddyGestureKind.planScroll, BuddyGestureKind.hoardCount, BuddyGestureKind.coffeeBreak,
                                       BuddyGestureKind.wingFlare, BuddyGestureKind.fireBreath]
    var seen: [String: Set<String>] = [:]
    for skin in BuddySkin.all {
        let brain = BuddyBrain(random: SeededRandom(13))
        brain.skin = skin
        brain.setBodyHeight(150)
        brain.updateWorld(world())
        brain.place(x: 1300, y: 74)
        var kinds: Set<String> = []
        run(brain, seconds: 1800) { _ in
            for event in brain.drainEvents() where event.kind == BuddyBodyEventKind.gesture { kinds.insert(event.name) }
        }
        seen[skin] = kinds
    }
    let own = (seen[BuddySkin.dragonPrince] ?? []).intersection(dragonGestures)
    s.expect(own.count >= 4, "the dragon prince does its own gestures, saw \(own.sorted())")
    for skin in BuddySkin.all where skin != BuddySkin.dragonPrince {
        s.expect((seen[skin] ?? []).intersection(dragonGestures).isEmpty, "\(skin) never does the dragon's gestures")
    }
    s.expect(BuddySkin.hasWings(BuddySkin.dragonPrince) && !BuddySkin.hasWings(BuddySkin.bellplume), "the dragon has wings")
    s.expect(BuddyMenu.menuSkin(BuddySkin.dragonPrince) == BuddySkin.dragonPrince, "the dragon eats from its own menu")
    results.append(("dragon prince: own gestures \(own.count)", s.failures))
}

// Meal times: due at each meal's hour on the user's clock, once a day, for a while after; each outfit eats only from
// its own menu, picking among the three dishes; never while asleep, carried or holding files.
do {
    var s = Scenario()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    func at(_ hour: Int, _ minute: Int, day: Int = 7) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    let clock = BuddyMealClock(calendar: calendar)
    s.expect(clock.due(at: at(7, 59)) == nil, "nothing before breakfast")
    s.expect(clock.due(at: at(8, 0))?.name == "breakfast", "breakfast at 8")
    s.expect(clock.due(at: at(9, 30))?.name == "breakfast", "breakfast can still be eaten at 9:30")
    clock.markEaten(BuddyMealTime.breakfast, at: at(8, 5))
    s.expect(clock.due(at: at(8, 30)) == nil, "breakfast only once")
    s.expect(clock.due(at: at(10, 30)) == nil, "too late for breakfast, too early for lunch")
    s.expect(clock.due(at: at(12, 10))?.name == "lunch", "lunch at 12")
    s.expect(clock.due(at: at(15, 0))?.name == "snack", "snack at 3 PM")
    s.expect(clock.due(at: at(19, 45))?.name == "dinner", "dinner at 7 PM")
    s.expect(clock.due(at: at(8, 5, day: 8))?.name == "breakfast", "breakfast again the next day")

    for skin in BuddySkin.all {
        let foods = BuddyMealTime.all.flatMap { BuddyMenu.foods(skin: skin, meal: $0) }
        s.expect(foods.count == 12 && Set(foods.map(\.id)).count == 12, "\(skin) has 12 dishes")
    }
    s.expect(Set(BuddyMenu.allFoods.map(\.id)).count == 12 * BuddySkin.all.count, "every dish has its own id")

    var eaten: [String: Set<String>] = [:]
    for skin in BuddySkin.all {
        for seed in 0..<12 {
            let brain = BuddyBrain(random: SeededRandom(UInt64(seed + 1)))
            brain.skin = skin
            brain.setBodyHeight(150)
            brain.updateWorld(world())
            brain.place(x: 1300, y: 74)
            run(brain, seconds: 0.5)
            _ = brain.drainEvents()
            var accepted = false
            for _ in 0..<600 where !accepted {
                accepted = brain.eat(BuddyMealTime.lunch)
                run(brain, seconds: 0.1)
            }
            s.expect(accepted, "\(skin) sits down to lunch")
            let events = brain.drainEvents()
            guard let meal = events.first(where: { $0.kind == BuddyBodyEventKind.meal }), let food = BuddyMenu.food(id: meal.name) else {
                s.expect(false, "\(skin) says what it eats")
                continue
            }
            s.expect(BuddyMenu.foods(skin: skin, meal: BuddyMealTime.lunch).contains { $0.id == food.id }, "\(skin) eats from its own lunch menu")
            s.expect(events.contains { $0.kind == BuddyBodyEventKind.gesture && $0.name == BuddyGestureKind.eating(food.style) },
                     "\(food.id) is eaten the \(food.style) way")
            eaten[skin, default: []].insert(food.id)
            run(brain, seconds: 2)
            s.expect(brain.body.activity == BuddyActivity.sit, "\(skin) sits while it eats")
        }
        s.expect((eaten[skin] ?? []).count >= 2, "\(skin) picks different dishes, ate \((eaten[skin] ?? []).sorted())")
    }

    let sleepy = BuddyBrain(random: SeededRandom(3))
    sleepy.setBodyHeight(150)
    sleepy.updateWorld(world())
    sleepy.place(x: 1300, y: 74)
    sleepy.setMode(BuddyMode.asleep)
    run(sleepy, seconds: 3)
    s.expect(!sleepy.eat(BuddyMealTime.dinner), "no dinner while asleep")
    sleepy.setMode(BuddyMode.idle)
    run(sleepy, seconds: 3)
    sleepy.take([URL(fileURLWithPath: "/etc/hosts")])
    run(sleepy, seconds: 3)
    s.expect(!sleepy.eat(BuddyMealTime.dinner), "no dinner with its arms full")
    sleepy.letGo()
    sleepy.grab(pointerX: 1300, pointerY: 150)
    s.expect(!sleepy.eat(BuddyMealTime.dinner), "no dinner while carried")

    // A meal takes five to ten minutes. Clicks don't stop it (no hop either); being picked up does.
    func sitDown(_ seed: UInt64) -> (BuddyBrain, Double) {
        let diner = BuddyBrain(random: SeededRandom(seed))
        diner.setBodyHeight(150)
        diner.updateWorld(world())
        diner.place(x: 1300, y: 74)
        run(diner, seconds: 0.5)
        var accepted = false
        for _ in 0..<600 where !accepted {
            accepted = diner.eat(BuddyMealTime.snack)
            run(diner, seconds: 0.1)
        }
        let length = diner.drainEvents().first { $0.kind == BuddyBodyEventKind.gesture && $0.name.hasPrefix("eat") }?.amount ?? 0
        return (diner, length)
    }
    var lengths: [Double] = []
    for seed in UInt64(1)...6 {
        let (diner, length) = sitDown(seed)
        lengths.append(length)
        s.expect(length >= 300 && length <= 600, "a meal takes five to ten minutes, took \(Int(length)) s")
        run(diner, seconds: 120)
        diner.click()
        run(diner, seconds: 0.2)
        diner.click()
        run(diner, seconds: 2)
        s.expect(diner.isEating && diner.body.activity == BuddyActivity.sit, "still eating after clicks, two minutes in")
        run(diner, seconds: length - 120)
        s.expect(!diner.isEating, "the meal ends on time")
    }
    s.expect(Set(lengths.map { Int($0) }).count > 3, "meals take different lengths: \(lengths.map { Int($0) })")
    let (carried, _) = sitDown(9)
    run(carried, seconds: 30)
    carried.grab(pointerX: 1300, pointerY: 150)
    run(carried, seconds: 0.1)
    s.expect(!carried.isEating, "picked up, it stops eating")
    s.expect(carried.drainEvents().contains { $0.kind == BuddyBodyEventKind.meal && $0.name.isEmpty }, "and the dish goes")
    results.append(("meals: on the clock, from each menu", s.failures))
}

// Wants: it finds things on its own and puts them in its backpack.
do {
    var s = Scenario()
    let brain = BuddyBrain(random: SeededRandom(21), wants: BuddyWants(levels: [BuddyNeed.hoard: 1, BuddyNeed.explore: 0, BuddyNeed.make: 0,
                                                                                  BuddyNeed.play: 0, BuddyNeed.company: 0]))
    brain.skin = BuddySkin.dragonPrince
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.place(x: 900, y: 74)
    var found: String?
    var foundAt = (x: 0.0, y: 0.0)
    var stashed: String?
    var stashedAt = (x: 0.0, y: 0.0)
    var packed = false
    run(brain, seconds: 240) { _ in
        for event in brain.drainEvents() {
            if event.kind == BuddyBodyEventKind.found, found == nil {
                found = event.name
                foundAt = (brain.body.x, brain.body.y)
            }
            if event.name == BuddyGestureKind.pack { packed = true }
            if event.kind == BuddyBodyEventKind.stash, stashed == nil {
                stashed = event.name
                stashedAt = (brain.body.x, brain.body.y)
            }
        }
    }
    s.expect(found != nil, "found something")
    s.expect(packed, "took out its backpack")
    s.expect(stashed != nil && stashed == found, "into the backpack: found \(found ?? "-"), stashed \(stashed ?? "-")")
    s.expect(["coin", "ruby", "ring"].contains(found ?? ""), "the dragon finds treasure, got \(found ?? "-")")
    s.expect(hypot(stashedAt.x - foundAt.x, stashedAt.y - foundAt.y) < 150 * 0.5, "packs it where it found it")
    s.expect(brain.carrying == nil, "hands empty again")
    // With things in its backpack, now and then it takes one out to admire and puts it back.
    brain.collection = ["coin", "ruby"]
    var admired = false
    var newFinds = 0
    run(brain, seconds: 900, input: BuddyInput(pointerX: 5000, pointerY: 5000)) { _ in
        for event in brain.drainEvents() {
            if event.name == BuddyGestureKind.rummage { admired = true }
            if event.kind == BuddyBodyEventKind.found { newFinds += 1 }
            // What it takes out to admire goes back without counting as a new find.
            if event.kind == BuddyBodyEventKind.stash { newFinds -= 1 }
        }
    }
    s.expect(newFinds == 0 || newFinds == 1, "every new find packed once, none of the admired ones, \(newFinds)")
    s.expect(admired, "looks through its backpack")
    results.append(("wants: finds treasure, packs it away", s.failures))
}

// Thrown about, it gets cross: it hops out of the way of the next grab and sulks; a pat makes it up.
do {
    var s = Scenario()
    let brain = BuddyBrain(random: SeededRandom(5))
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.isRoaming = false
    brain.place(x: 1200, y: 74)
    for _ in 0..<3 {
        brain.grab(pointerX: brain.body.x, pointerY: brain.body.y + 100)
        var input = BuddyInput(pointerX: brain.body.x, pointerY: brain.body.y + 100)
        for step in 0..<10 {
            input.pointerX += 45
            input.pointerY += Double(step) * 3
            brain.advance(dt: 1.0 / 120, input: input)
        }
        brain.release()
        run(brain, seconds: 6)
    }
    s.expect(brain.wants.grumpy > 0.4, "cross after three throws, \(brain.wants.grumpy)")
    var refused = false
    for _ in 0..<6 where !refused {
        if brain.state == BuddyMotionState.grounded, !brain.grab(pointerX: brain.body.x, pointerY: brain.body.y + 100) { refused = true }
        if !refused { brain.release(); run(brain, seconds: 3) }
    }
    s.expect(refused, "hops out of the way of a grab")
    _ = brain.drainEvents()
    run(brain, seconds: 3)
    // Petting makes it up.
    brain.setHovered(true)
    var input = BuddyInput(pointerX: brain.body.x, pointerY: brain.body.y + 120)
    var t = 0.0
    while t < 6 {
        input.pointerX = brain.body.x + 45 * sin(t * 14)
        brain.advance(dt: 1.0 / 120, input: input)
        t += 1.0 / 120
    }
    brain.setHovered(false)
    s.expect(brain.wants.grumpy < 0.2, "petting makes it up, grumpy \(brain.wants.grumpy)")
    s.expect(!brain.isSulking, "no longer sulking")
    results.append(("cross: refuses, sulks, forgiven", s.failures))
}

// Lonely, it comes over to the pointer and knocks; noticed (a click), it is delighted.
do {
    var s = Scenario()
    let brain = BuddyBrain(random: SeededRandom(8), wants: BuddyWants(levels: [BuddyNeed.company: 1, BuddyNeed.explore: 0, BuddyNeed.make: 0,
                                                                                 BuddyNeed.hoard: 0, BuddyNeed.play: 0]))
    brain.setBodyHeight(150)
    brain.updateWorld(world())
    brain.place(x: 2200, y: 74)
    let input = BuddyInput(pointerX: 400, pointerY: 300, userIdleSeconds: 2)
    var knocked = false
    var t = 0.0
    while t < 40, !knocked {
        brain.advance(dt: 1.0 / 120, input: input)
        if brain.drainEvents().contains(where: { $0.name == BuddyGestureKind.knock }) { knocked = true }
        t += 1.0 / 120
    }
    run(brain, seconds: 3, input: input)
    _ = brain.drainEvents()
    s.expect(knocked, "knocks on the screen")
    s.expect(abs(brain.body.x - 400) < 150 * 1.5, "came over to the pointer, at \(Int(brain.body.x))")
    let before = brain.wants.level(BuddyNeed.company)
    brain.click()
    s.expect(brain.drainEvents().contains { $0.name == BuddyGestureKind.bounce }, "a click: delighted")
    s.expect(brain.wants.level(BuddyNeed.company) < before - 0.3, "and has had its company")
    results.append(("lonely: comes over and knocks", s.failures))
}

// Projects: with an urge to make something, it takes up a project of its own and sees it through.
do {
    var s = Scenario()
    var seen: Set<String> = []
    for seed in [UInt64(2), 4, 6, 10, 12] {
        let brain = BuddyBrain(random: SeededRandom(seed), wants: BuddyWants(levels: [BuddyNeed.make: 1, BuddyNeed.explore: 0,
                                                                                       BuddyNeed.hoard: 0, BuddyNeed.company: 0, BuddyNeed.play: 0]))
        brain.setBodyHeight(150)
        brain.updateWorld(world())
        brain.isRoaming = false
        brain.place(x: 1200, y: 74)
        var started: (name: String, length: Double)?
        var ended: Double?
        var activity: String?
        var startedAt = 0.0
        run(brain, seconds: 600) { now in
            for event in brain.drainEvents() {
                if event.kind == BuddyBodyEventKind.project, started == nil {
                    started = (event.name, event.amount)
                    startedAt = now
                }
                if event.kind == BuddyBodyEventKind.projectEnded, ended == nil { ended = event.amount }
            }
            if started != nil, activity == nil, now > startedAt + 2 { activity = brain.body.activity }
        }
        guard let started else {
            s.expect(false, "seed \(seed): no project started")
            continue
        }
        seen.insert(started.name)
        s.expect(started.length >= 20, "\(started.name) lasts a while: \(Int(started.length)) s")
        s.expect(ended == 1, "\(started.name) seen through, ended \(String(describing: ended))")
        if started.name == BuddyProject.paint { s.expect(activity == BuddyActivity.paint, "paints at the easel, \(activity ?? "-")") }
        if started.name == BuddyProject.read { s.expect(activity == BuddyActivity.read, "reads, \(activity ?? "-")") }
    }
    s.expect(seen.count >= 2, "more than one kind of project: \(seen.sorted())")
    results.append(("projects: \(seen.sorted().joined(separator: ", "))", s.failures))
}

// Paintings: twenty subjects in ten styles, an outfit's favourites most often, never the same twice in a row.
do {
    var s = Scenario()
    let planner = BuddyPaintingPlanner(random: SeededRandom(31))
    var subjects: [String: Int] = [:]
    var styles: Set<String> = []
    var last: BuddyPaintingPlan?
    var repeats = 0
    for index in 0..<2000 {
        let plan = planner.plan(skin: BuddySkin.dragonPrince, hour: index % 24, sky: BuddySky.clear, finds: index < 1000 ? [] : ["coin", "ruby"])
        subjects[plan.subject, default: 0] += 1
        styles.insert(plan.style)
        if let last, last.subject == plan.subject || last.style == plan.style { repeats += 1 }
        if index < 1000, plan.subject == BuddySubject.treasure { s.expect(false, "no treasure still life with an empty backpack") }
        if plan.subject == BuddySubject.treasure { s.expect(plan.items == ["ruby", "coin"], "paints its finds, \(plan.items)") }
        last = plan
    }
    s.expect(subjects.count == 20, "all twenty subjects, saw \(subjects.count)")
    s.expect(styles.count == 10, "all ten styles, saw \(styles.count)")
    s.expect(repeats == 0, "never the same subject or style twice in a row, \(repeats)")
    s.expect((subjects[BuddySubject.castle] ?? 0) > 2 * (subjects[BuddySubject.city] ?? 0), "the dragon's favourites come up more")
    results.append(("paintings: \(subjects.count) subjects × \(styles.count) styles", s.failures))
}

var failed = 0
for (name, failures) in results {
    if failures.isEmpty {
        print("PASS  \(name)")
    } else {
        failed += 1
        print("FAIL  \(name)")
        for failure in failures { print("      - \(failure)") }
    }
}
exit(failed == 0 ? 0 : 1)
