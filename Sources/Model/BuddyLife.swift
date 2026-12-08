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
    /// The outfit that painted it (`BuddySkin`): the colours it paints itself in.
    let skin: String
    /// What is in it (`BuddySubject`).
    let subject: String
    /// How it is painted (`BuddyPaintStyle`).
    let style: String
    /// The light (`BuddyLight`), from the time of day it was painted.
    let light: String
    /// The weather outside when it was painted (`BuddySky`).
    let sky: String
    /// Things of its own day in it: its finds for a still life of its treasures, today's dish for a picnic.
    let items: [String]
    let title: String
}

/// What a painting shows: twenty subjects.
struct BuddySubject {
    static let camp = "camp"
    static let meadow = "meadow"
    static let stage = "stage"
    static let castle = "castle"
    static let seaside = "seaside"
    static let lake = "lake"
    static let forest = "forest"
    static let city = "city"
    static let village = "village"
    static let garden = "garden"
    static let stillLife = "stillLife"
    static let portrait = "portrait"
    static let space = "space"
    static let underwater = "underwater"
    static let desert = "desert"
    static let winter = "winter"
    static let rainbow = "rainbow"
    static let desk = "desk"
    /// A still life of the finds in its backpack.
    static let treasure = "treasure"
    /// A picnic with today's dish on the blanket.
    static let picnic = "picnic"
    static let all = [camp, meadow, stage, castle, seaside, lake, forest, city, village, garden, stillLife, portrait, space,
                      underwater, desert, winter, rainbow, desk, treasure, picnic]
    /// Indoors: a wall behind, no sky, no weather.
    static let indoors: Set<String> = [stillLife, portrait, desk, treasure]

    private init() {}
}

/// How a painting is painted: ten ways, each over any subject.
struct BuddyPaintStyle {
    /// Thick, flat strokes of paint.
    static let gouache = "gouache"
    /// Dots of pure colour.
    static let pointillism = "pointillism"
    /// See-through washes that bleed at the edges.
    static let watercolor = "watercolor"
    /// Waxy hatching.
    static let crayon = "crayon"
    /// Soft, chalky, pale.
    static let pastel = "pastel"
    /// One colour in many shades.
    static let monochrome = "monochrome"
    /// Loud colours, dark outlines.
    static let pop = "pop"
    /// Little square tiles.
    static let mosaic = "mosaic"
    /// Pencil lines with a touch of colour.
    static let sketch = "sketch"
    /// Glowing colour between thick dark leads.
    static let stainedGlass = "stainedGlass"
    static let all = [gouache, pointillism, watercolor, crayon, pastel, monochrome, pop, mosaic, sketch, stainedGlass]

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

/// Decides what the buddy paints next: any of the twenty subjects, its outfit's favourites most often, never the same
/// subject or style twice in a row; in the light and weather outside; with the things of its day (its finds, today's
/// dish) when the subject wants them; and a title.
final class BuddyPaintingPlanner {
    private let _random: BuddyRandomizing
    private var _lastSubject = ""
    private var _lastStyle = ""
    private let _favourites: [String: [String]] = [
        BuddySkin.classic: [BuddySubject.camp, BuddySubject.desk, BuddySubject.city, BuddySubject.village, BuddySubject.rainbow,
                            BuddySubject.space, BuddySubject.seaside],
        BuddySkin.forestFairy: [BuddySubject.meadow, BuddySubject.forest, BuddySubject.garden, BuddySubject.lake, BuddySubject.winter,
                                BuddySubject.underwater],
        BuddySkin.bellplume: [BuddySubject.stage, BuddySubject.rainbow, BuddySubject.stillLife, BuddySubject.portrait,
                              BuddySubject.picnic, BuddySubject.garden],
        BuddySkin.dragonPrince: [BuddySubject.castle, BuddySubject.treasure, BuddySubject.desert, BuddySubject.lake,
                                 BuddySubject.space, BuddySubject.winter],
    ]
    private let _nouns: [String: String] = [
        BuddySubject.camp: "Camp", BuddySubject.meadow: "Mushroom Meadow", BuddySubject.stage: "Concert", BuddySubject.castle: "Castle",
        BuddySubject.seaside: "Seaside", BuddySubject.lake: "Mountain Lake", BuddySubject.forest: "Forest", BuddySubject.city: "City",
        BuddySubject.village: "Village", BuddySubject.garden: "Garden", BuddySubject.stillLife: "Still Life",
        BuddySubject.portrait: "Self-Portrait", BuddySubject.space: "Outer Space", BuddySubject.underwater: "Under the Sea",
        BuddySubject.desert: "Desert", BuddySubject.winter: "Winter", BuddySubject.rainbow: "Rainbow", BuddySubject.desk: "My Desk",
        BuddySubject.treasure: "My Treasures", BuddySubject.picnic: "Picnic",
    ]
    private let _styleWords: [String: String] = [
        BuddyPaintStyle.gouache: "", BuddyPaintStyle.pointillism: "Dotted", BuddyPaintStyle.watercolor: "Watercolour",
        BuddyPaintStyle.crayon: "Crayon", BuddyPaintStyle.pastel: "Pastel", BuddyPaintStyle.monochrome: "Blue",
        BuddyPaintStyle.pop: "Pop", BuddyPaintStyle.mosaic: "Mosaic", BuddyPaintStyle.sketch: "Sketch:",
        BuddyPaintStyle.stainedGlass: "Stained-Glass",
    ]

    init(random: BuddyRandomizing) {
        _random = random
    }

    /// `finds` are the trinkets in its backpack, `food` the dish it ate last, if any.
    func plan(skin: String, hour: Int, sky: String, finds: [String] = [], food: String? = nil) -> BuddyPaintingPlan {
        let favourites = _favourites[skin] ?? []
        var pool: [String] = []
        for subject in BuddySubject.all where subject != _lastSubject {
            if subject == BuddySubject.treasure, finds.isEmpty { continue }
            pool += Array(repeating: subject, count: favourites.contains(subject) ? 3 : 1)
        }
        let subject = pick(pool)
        let style = pick(BuddyPaintStyle.all.filter { $0 != _lastStyle })
        _lastSubject = subject
        _lastStyle = style
        let light = hour >= 5 && hour < 9 ? BuddyLight.dawn : hour >= 9 && hour < 17 ? BuddyLight.day
            : hour >= 17 && hour < 20 ? BuddyLight.dusk : BuddyLight.night
        var items: [String] = []
        if subject == BuddySubject.treasure {
            // Its favourite finds: one of each kind it has, the most recent first, five at most.
            for find in finds.reversed() where !items.contains(find) && items.count < 5 { items.append(find) }
        } else if subject == BuddySubject.picnic, let food {
            items = [food]
        }
        let seed = UInt64(_random.next() * 4_000_000_000) &+ 1
        return BuddyPaintingPlan(seed: seed, skin: skin, subject: subject, style: style, light: light, sky: sky, items: items,
                                 title: title(subject: subject, style: style, light: light, sky: sky))
    }

    private func title(subject: String, style: String, light: String, sky: String) -> String {
        var words = [_styleWords[style] ?? "", _nouns[subject] ?? "Picture"].filter { !$0.isEmpty }
        if !BuddySubject.indoors.contains(subject), subject != BuddySubject.space, subject != BuddySubject.underwater {
            let times: [String: String] = [BuddyLight.dawn: "at Dawn", BuddyLight.dusk: "at Sunset", BuddyLight.night: "by Night"]
            if let time = times[light] { words.append(time) }
            if sky == BuddySky.rain || sky == BuddySky.storm { words.append("in the Rain") }
            if sky == BuddySky.snow { words.append("in the Snow") }
        }
        return words.joined(separator: " ")
    }

    private func pick(_ choices: [String]) -> String {
        choices.isEmpty ? BuddySubject.camp : choices[Int(_random.next() * Double(choices.count)) % choices.count]
    }
}
