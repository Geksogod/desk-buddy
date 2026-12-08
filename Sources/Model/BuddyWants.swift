import Foundation

/// Things the buddy wants. Each builds up over time while it is not getting it, and is met by what it does.
struct BuddyNeed {
    /// To be somewhere else and see something new: builds up while it stays in one place.
    static let explore = "explore"
    /// To be with the user: noticed, clicked, petted. Builds up fastest while the user is away.
    static let company = "company"
    /// To move about and fool around: dance, bounce, show off. Builds up faster when lively.
    static let play = "play"
    /// To sit down and put its feet up: builds up with tiredness and with running about.
    static let rest = "rest"
    /// To make something of its own: a painting, a tower, a song, a garden.
    static let make = "make"
    /// To go out and find something for its collection, and put it in its backpack.
    static let hoard = "hoard"
    /// To eat: rises as a meal time comes near, set from the meal clock.
    static let hunger = "hunger"
    static let all = [explore, company, play, rest, make, hoard, hunger]

    private init() {}
}

/// How much the buddy wants each thing (0 content, 1 can't wait), and how it feels about the user right now.
/// Plain state: time comes in through `grow`, what it did through `satisfy`, `provoke` and `soothe`.
final class BuddyWants {
    /// Speeds everything up for a demo: 10 makes ten minutes of wanting pass in one.
    var pace: Double = 1
    /// Sulking after being thrown about: 0 fine, 1 very cross. Wears off in a few minutes, faster when petted.
    private(set) var grumpy: Double = 0
    /// How fond it is of the user: grows with petting and attention, fades slowly. Fond, it comes to you more.
    private(set) var fondness: Double = 0.35

    private var _levels: [String: Double]
    /// Minutes for each need to build from nothing to full while not met (at pace 1, fully lively).
    private let _fillMinutes: [String: Double] = [
        BuddyNeed.explore: 2.6, BuddyNeed.company: 14, BuddyNeed.play: 7, BuddyNeed.rest: 16,
        BuddyNeed.make: 20, BuddyNeed.hoard: 11,
    ]

    init(levels: [String: Double] = [:]) {
        var start: [String: Double] = [
            BuddyNeed.explore: 0.45, BuddyNeed.company: 0.25, BuddyNeed.play: 0.3, BuddyNeed.rest: 0.1,
            BuddyNeed.make: 0.35, BuddyNeed.hoard: 0.4, BuddyNeed.hunger: 0,
        ]
        for (need, level) in levels { start[need] = level }
        _levels = start
    }

    func level(_ need: String) -> Double {
        _levels[need] ?? 0
    }

    /// The need it feels most, and how much.
    var strongest: (need: String, level: Double) {
        let best = _levels.filter { $0.key != BuddyNeed.hunger }.max { $0.value < $1.value }
        return (best?.key ?? BuddyNeed.play, best?.value ?? 0)
    }

    /// Time passes. `energy` is how lively it feels; `isAway` the user has not touched the computer for a while;
    /// `isResting` it is sitting or lying down; `isActive` running, jumping or flying about.
    func grow(dt: Double, energy: Double, isAway: Bool, isResting: Bool, isActive: Bool) {
        let minutes = dt / 60 * pace
        func add(_ need: String, _ rate: Double) {
            _levels[need] = min(1, max(0, level(need) + rate * minutes))
        }
        let lively = max(0.2, energy)
        add(BuddyNeed.explore, lively / fill(BuddyNeed.explore) * (isResting ? 0.6 : 1))
        // Missed you: while the user is away it longs for them, so it comes to say hello when they are back.
        add(BuddyNeed.company, (isAway ? 2.5 : 1) * (0.7 + 0.6 * fondness) / fill(BuddyNeed.company))
        add(BuddyNeed.play, lively * lively / fill(BuddyNeed.play))
        add(BuddyNeed.make, (0.5 + 0.5 * lively) / fill(BuddyNeed.make))
        add(BuddyNeed.hoard, lively / fill(BuddyNeed.hoard))
        if isResting {
            add(BuddyNeed.rest, -1 / 4)
        } else {
            add(BuddyNeed.rest, ((1.4 - energy) + (isActive ? 1.2 : 0)) / fill(BuddyNeed.rest))
        }
        // Being cross wears off by itself in a few minutes; fondness fades over hours.
        grumpy = max(0, grumpy - minutes / 3.5)
        fondness = max(0.15, fondness - minutes / 240)
    }

    /// It did something that meets `need` by `amount` (0...1).
    func satisfy(_ need: String, _ amount: Double) {
        _levels[need] = max(0, level(need) - amount)
    }

    /// Set from outside (the meal clock): how hungry it is.
    func setLevel(_ need: String, _ level: Double) {
        _levels[need] = min(1, max(0, level))
    }

    /// Thrown about, dropped, grabbed again and again: it gets cross.
    func provoke(_ amount: Double) {
        grumpy = min(1, grumpy + amount)
    }

    /// Petted, played with: it cheers up, likes you a little more, and has had the attention it wanted.
    func soothe(_ amount: Double) {
        grumpy = max(0, grumpy - amount * 1.4)
        fondness = min(1, fondness + amount * 0.25)
        satisfy(BuddyNeed.company, amount)
    }

    private func fill(_ need: String) -> Double {
        _fillMinutes[need] ?? 10
    }
}

/// What the buddy sets out to do when it is free to choose (`BuddyWill`).
struct BuddyIntent {
    /// Stays where it is: a little gesture, or nothing in particular.
    static let linger = "linger"
    /// A few steps along where it is.
    static let wander = "wander"
    /// Somewhere else: up onto a window, down to the floor, over to the other screen.
    static let travel = "travel"
    static let sit = "sit"
    /// A big playful thing: a dance, a bounce, one of its outfit's own tricks.
    static let play = "play"
    /// Goes to the user's pointer, knocks on the screen and waits to be noticed.
    static let seekUser = "seekUser"
    /// Goes out to find something for its collection and puts it in its backpack.
    static let forage = "forage"
    /// Starts a long project of its own: painting, a tower, a book, its outfit's own.
    static let project = "project"
    /// Turns its back on the user for a while: it is cross.
    static let sulk = "sulk"
    /// Hungry before a meal: rubs its tummy, looks about for food.
    static let hungry = "hungry"
    /// Takes out its backpack, picks out one of its finds and admires it, and puts it back.
    static let rummage = "rummage"

    private init() {}
}

/// What is around the buddy when it chooses, as far as its wants are concerned.
struct BuddySituation {
    var energy: Double = 1
    var canRoam = true
    /// It has things in its backpack to look through.
    var hasCollection = false
    /// The user is at the computer (moved or typed in the last minute or so).
    var isUserAround = true
    /// There is room beside it for an easel or a tower.
    var hasRoom = true
    /// It holds files or a find: its hands are full.
    var handsFull = false
}

/// Chooses what to do next from what the buddy wants most, with a little chance: the stronger a want, the more
/// surely it wins. Small things (lingering, a few steps, a gesture) keep it lively in between.
final class BuddyWill {
    private let _random: BuddyRandomizing

    init(random: BuddyRandomizing) {
        _random = random
    }

    func choose(_ wants: BuddyWants, in situation: BuddySituation) -> String {
        let e = situation.energy
        let explore = wants.level(BuddyNeed.explore)
        let company = wants.level(BuddyNeed.company)
        let play = wants.level(BuddyNeed.play)
        let rest = wants.level(BuddyNeed.rest)
        let make = wants.level(BuddyNeed.make)
        let hoard = wants.level(BuddyNeed.hoard)
        let hunger = wants.level(BuddyNeed.hunger)
        var scores: [(String, Double)] = [
            (BuddyIntent.linger, 0.34),
            (BuddyIntent.sit, 0.1 + 0.55 * rest + 0.25 * (1 - e)),
            (BuddyIntent.play, 0.08 + 0.75 * play * play * e),
        ]
        if situation.canRoam {
            scores.append((BuddyIntent.wander, 0.2 + 0.3 * explore * e))
            scores.append((BuddyIntent.travel, 0.06 + 1.2 * explore * explore * e))
        }
        if situation.isUserAround, company > 0.45 {
            scores.append((BuddyIntent.seekUser, 1.3 * company * company + 0.35 * wants.fondness * company))
        }
        if situation.canRoam, !situation.handsFull, e > 0.35, hoard > 0.3 {
            scores.append((BuddyIntent.forage, 1.15 * hoard * hoard))
        }
        if situation.hasCollection, !situation.handsFull {
            scores.append((BuddyIntent.rummage, 0.08 + 0.3 * hoard))
        }
        if !situation.handsFull, make > 0.3 {
            scores.append((BuddyIntent.project, 1.1 * make * make * (situation.hasRoom ? 1 : 0.4)))
        }
        if wants.grumpy > 0.3 {
            scores.append((BuddyIntent.sulk, 1.3 * wants.grumpy))
        }
        if hunger > 0.4 {
            scores.append((BuddyIntent.hungry, 0.5 * hunger))
        }
        var best = BuddyIntent.linger
        var bestScore = -1.0
        for (intent, score) in scores {
            let noisy = score * (0.7 + 0.6 * _random.next())
            if noisy > bestScore {
                bestScore = noisy
                best = intent
            }
        }
        return best
    }
}
