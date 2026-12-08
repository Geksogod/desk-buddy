import Foundation

/// Something the buddy found for its collection. `id` names its picture in the exported assets ("trinket.<id>").
struct BuddyTrinket {
    let id: String
    /// How often it turns up compared with the outfit's other finds.
    let weight: Double
}

/// What each outfit collects in its backpack, and what it finds for it out on its walks.
final class BuddyTrinkets {
    private let _finds: [String: [BuddyTrinket]] = [
        BuddySkin.classic: [
            BuddyTrinket(id: "keycapBlue", weight: 3),
            BuddyTrinket(id: "keycapPink", weight: 3),
            BuddyTrinket(id: "keycapGold", weight: 1.5),
            BuddyTrinket(id: "marble", weight: 2),
        ],
        BuddySkin.forestFairy: [
            BuddyTrinket(id: "acorn", weight: 3),
            BuddyTrinket(id: "daisy", weight: 2),
            BuddyTrinket(id: "mushroom", weight: 2),
            BuddyTrinket(id: "goldLeaf", weight: 1.5),
        ],
        BuddySkin.bellplume: [
            BuddyTrinket(id: "bell", weight: 2),
            BuddyTrinket(id: "bow", weight: 2.5),
            BuddyTrinket(id: "starCharm", weight: 2),
            BuddyTrinket(id: "pearl", weight: 1.5),
        ],
        BuddySkin.dragonPrince: [
            BuddyTrinket(id: "coin", weight: 7),
            BuddyTrinket(id: "ruby", weight: 1.5),
            BuddyTrinket(id: "ring", weight: 1.5),
        ],
    ]

    func finds(skin: String) -> [BuddyTrinket] {
        _finds[skin] ?? _finds[BuddySkin.classic] ?? []
    }

    func trinket(id: String) -> BuddyTrinket? {
        _finds.values.joined().first { $0.id == id }
    }

    /// One of the outfit's finds, by `roll` (0..<1) over their weights.
    func pick(skin: String, roll: Double) -> BuddyTrinket? {
        let finds = finds(skin: skin)
        let total = finds.reduce(0) { $0 + $1.weight }
        var left = roll * total
        for find in finds {
            left -= find.weight
            if left < 0 { return find }
        }
        return finds.last
    }
}

/// The long things the buddy does on its own, minutes at a time.
struct BuddyProject {
    /// Paints a picture at an easel, stroke by stroke; it is kept in the gallery.
    static let paint = "paint"
    /// Stacks up a tower of blocks, admires it, and knocks it down.
    static let tower = "tower"
    /// Sits down with a book, turning the pages.
    static let read = "read"
    /// Forest fairy: makes flowers bloom round it with fairy dust.
    static let garden = "garden"
    /// Bellplume: practises its songs and dances.
    static let rehearse = "rehearse"
    /// Bellplume: the evening concert, once a day.
    static let concert = "concert"
    /// Dragon Prince: counts its hoard out of its bag, ticking it off on its scroll.
    static let countHoard = "countHoard"

    private init() {}
}

/// Which projects each outfit takes up, how long they take, and the gestures of the ones made of gestures.
final class BuddyProjects {
    /// Seconds, at pace 1.
    private let _lengths: [String: ClosedRange<Double>] = [
        BuddyProject.paint: 240...420, BuddyProject.tower: 120...200, BuddyProject.read: 200...360,
        BuddyProject.garden: 30...40, BuddyProject.rehearse: 100...160, BuddyProject.concert: 60...70,
        BuddyProject.countHoard: 40...50,
    ]
    /// Projects made of the outfit's own gestures in a row.
    private let _routines: [String: [String]] = [
        BuddyProject.garden: [BuddyGestureKind.fairyDust, BuddyGestureKind.tilt, BuddyGestureKind.fairyDust, BuddyGestureKind.clap,
                              BuddyGestureKind.wingStretch],
        BuddyProject.rehearse: [BuddyGestureKind.listenMusic, BuddyGestureKind.sing, BuddyGestureKind.ringBells,
                                BuddyGestureKind.idolDance, BuddyGestureKind.think, BuddyGestureKind.sing, BuddyGestureKind.tailTwirl,
                                BuddyGestureKind.idolDance],
        BuddyProject.concert: [BuddyGestureKind.wave, BuddyGestureKind.idolDance, BuddyGestureKind.sing, BuddyGestureKind.ringBells,
                               BuddyGestureKind.tailTwirl, BuddyGestureKind.idolDance, BuddyGestureKind.sing, BuddyGestureKind.celebrate],
        BuddyProject.countHoard: [BuddyGestureKind.planScroll, BuddyGestureKind.rummage, BuddyGestureKind.hoardCount, BuddyGestureKind.think,
                                  BuddyGestureKind.rummage, BuddyGestureKind.planScroll, BuddyGestureKind.wingFlare],
    ]

    /// The projects it might take up now. Tired, it would rather read; each outfit has its own.
    func choices(skin: String, energy: Double, hasRoom: Bool) -> [String] {
        var choices: [String] = [BuddyProject.read]
        if energy > 0.45, hasRoom { choices += [BuddyProject.paint, BuddyProject.paint, BuddyProject.tower] }
        if energy < 0.6 { choices += [BuddyProject.read] }
        if skin == BuddySkin.forestFairy, energy > 0.4 { choices += [BuddyProject.garden, BuddyProject.garden] }
        if skin == BuddySkin.dragonPrince { choices += [BuddyProject.countHoard, BuddyProject.countHoard] }
        if skin == BuddySkin.bellplume, energy > 0.4 { choices += [BuddyProject.rehearse, BuddyProject.rehearse] }
        return choices
    }

    /// The shortest a project may be, even at a demo's pace: long enough to be seen through.
    func shortest(_ project: String) -> Double {
        project == BuddyProject.paint ? 60 : project == BuddyProject.tower ? 48 : project == BuddyProject.read ? 40 : 25
    }

    func length(of project: String, roll: Double) -> Double {
        let range = _lengths[project] ?? 120...180
        return range.lowerBound + (range.upperBound - range.lowerBound) * roll
    }

    /// The gestures a routine project is made of, played in turn; nil for the projects with an activity of their own.
    func routine(of project: String) -> [String]? {
        _routines[project]
    }

    /// Projects that need room beside it (an easel, a tower).
    func needsRoom(_ project: String) -> Bool {
        project == BuddyProject.paint || project == BuddyProject.tower
    }

    /// The activity a project is done in; nil for routines (it stands and gestures).
    func activity(of project: String) -> String? {
        switch project {
        case BuddyProject.paint: return BuddyActivity.paint
        case BuddyProject.tower: return BuddyActivity.build
        case BuddyProject.read: return BuddyActivity.read
        default: return nil
        }
    }
}

/// What the buddy feels for a moment. It never says it: the view shows it over its head (a "?", hearts, an anger mark).
struct BuddyThought {
    /// Itching to go somewhere new.
    static let curious = "curious"
    /// Wants you: came over and knocked.
    static let lonely = "lonely"
    /// You did not notice it after all.
    static let ignored = "ignored"
    /// Refused to be picked up.
    static let nope = "nope"
    /// Cross: turned its back.
    static let hmph = "hmph"
    /// Forgiven you, after a pat.
    static let forgiven = "forgiven"
    /// Hungry before a meal.
    static let hungry = "hungry"
    /// Starting a project (`detail` is the project).
    static let idea = "idea"

    private init() {}
}

/// What a painting shows, decided when the buddy starts it. The view paints it stroke by stroke from the seed, so the
/// same plan always gives the same picture (on the easel and in the gallery).
struct BuddyPaintingPlan {
    let seed: UInt64
    /// The outfit that painted it (`BuddySkin`): each paints its own kind of scene.
    let skin: String
    /// What is in it (`BuddyMotif`).
    let motif: String
    /// The light (`BuddyLight`), from the time of day it was painted.
    let light: String
    /// The weather outside when it was painted (`BuddySky`).
    let sky: String
    let title: String
}

/// What a painting shows.
struct BuddyMotif {
    /// A little tent among rolling hills, a tree, and the buddy itself.
    static let camp = "camp"
    /// Giant spotted mushrooms, flowers and a big old tree.
    static let meadow = "meadow"
    /// A stage with curtains and lights, stars and music notes.
    static let stage = "stage"
    /// A castle on a crag, mountains, a dragon in the sky and a glint of gold.
    static let castle = "castle"

    private init() {}
}

/// The light a painting is painted in.
struct BuddyLight {
    static let dawn = "dawn"
    static let day = "day"
    static let dusk = "dusk"
    static let night = "night"

    private init() {}
}

/// Decides what the buddy paints: its outfit's kind of scene, in the light and weather outside, with a title.
final class BuddyPaintingPlanner {
    private let _random: BuddyRandomizing
    private let _motifs: [String: String] = [
        BuddySkin.classic: BuddyMotif.camp, BuddySkin.forestFairy: BuddyMotif.meadow,
        BuddySkin.bellplume: BuddyMotif.stage, BuddySkin.dragonPrince: BuddyMotif.castle,
    ]
    private let _nouns: [String: [String]] = [
        BuddyMotif.camp: ["Camp", "Little Tent", "Hills", "Picnic"],
        BuddyMotif.meadow: ["Mushroom Meadow", "Forest Clearing", "Flower Field", "Old Oak"],
        BuddyMotif.stage: ["Concert", "Stage Lights", "Encore", "Duet"],
        BuddyMotif.castle: ["Castle", "Dragon Peak", "Hoard Mountain", "Keep"],
    ]

    init(random: BuddyRandomizing) {
        _random = random
    }

    func plan(skin: String, hour: Int, sky: String) -> BuddyPaintingPlan {
        let motif = _motifs[skin] ?? BuddyMotif.camp
        let light = hour >= 5 && hour < 9 ? BuddyLight.dawn : hour >= 9 && hour < 17 ? BuddyLight.day
            : hour >= 17 && hour < 20 ? BuddyLight.dusk : BuddyLight.night
        let nouns = _nouns[motif] ?? ["Picture"]
        let noun = nouns[Int(_random.next() * Double(nouns.count)) % nouns.count]
        let words: [String: [String]] = [
            BuddyLight.dawn: ["Morning", "Early"], BuddyLight.day: sky == BuddySky.clear ? ["Sunny", "Summer"] : ["Grey", "Quiet"],
            BuddyLight.dusk: ["Sunset", "Evening"], BuddyLight.night: ["Moonlit", "Starry"],
        ]
        let choices = words[light] ?? ["Little"]
        var title = "\(choices[Int(_random.next() * Double(choices.count)) % choices.count]) \(noun)"
        if sky == BuddySky.rain || sky == BuddySky.storm { title += " in the Rain" }
        if sky == BuddySky.snow { title += " in the Snow" }
        let seed = UInt64(_random.next() * 4_000_000_000) &+ 1
        return BuddyPaintingPlan(seed: seed, skin: skin, motif: motif, light: light, sky: sky, title: title)
    }
}
