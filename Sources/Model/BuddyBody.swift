import Foundation

/// What the body is doing, as decided by the brain. The view has a pose for each.
struct BuddyActivity {
    static let stand = "stand"
    static let walk = "walk"
    static let sit = "sit"
    static let work = "work"
    static let workout = "workout"
    static let nap = "nap"
    static let deepSleep = "deepSleep"
    /// Crouching before a jump.
    static let crouch = "crouch"
    /// In the air: jumping, falling, thrown.
    static let air = "air"
    /// Just landed: absorbing the impact.
    static let land = "land"
    /// Picked up by the pointer.
    static let held = "held"
    /// Knocked off its feet by a fall: lies on its side (or sits where it landed), dazed, then gets up.
    static let fallen = "fallen"
    /// Flying on its little ear-wings, to places too high or too far to jump to.
    static let float = "float"
    /// A project: painting at its easel, brush in one hand and palette in the other.
    static let paint = "paint"
    /// A project: stacking a tower of blocks beside it.
    static let build = "build"
    /// A project: sitting with a book, turning the pages.
    static let read = "read"

    private init() {}
}

/// The outfits the buddy can wear. Each has its own look, and a few things only it does.
struct BuddySkin {
    /// The scarf, the pouch and little ear-wings.
    static let classic = "classic"
    /// A cape of leaves, an acorn bag, a sprout on its head, and real wings it flies on.
    static let forestFairy = "forestFairy"
    /// Bellplume, a magical idol: pink curls fading to gold, chime plumes, bells, a mulberry capelet and a bell mic;
    /// it dances, sings and rings its bells.
    static let bellplume = "bellplume"
    /// The Vicious Dragon Prince: spiky silver hair, obsidian horns, a spiked ruby crown, bat wings it flies on and a scaled
    /// tail; a mantle of black and gold scales over a crimson cape. It plans, tracks its progress, takes coffee breaks
    /// and shows off its wings.
    static let dragonPrince = "dragonPrince"
    /// In the order the menu lists them.
    static let all = [classic, forestFairy, bellplume, dragonPrince]

    /// Outfits with real wings, which fly on them.
    static func hasWings(_ skin: String) -> Bool {
        skin == forestFairy || skin == dragonPrince
    }

    private init() {}
}

/// Short things the body does on top of what it is doing.
struct BuddyGestureKind {
    static let wave = "wave"
    static let giggle = "giggle"
    static let celebrate = "celebrate"
    static let yawn = "yawn"
    static let lookAround = "lookAround"
    static let think = "think"
    static let dance = "dance"
    static let startle = "startle"
    static let petted = "petted"
    static let nod = "nod"
    static let stretch = "stretch"
    /// Cold: hugs itself and trembles.
    static let shiver = "shiver"
    /// Hot: fans its face with a hand.
    static let fan = "fan"
    /// Tired: the eyes close, the head drops, and it jerks awake.
    static let doze = "doze"
    /// Tips its head to one side, curious.
    static let tilt = "tilt"
    /// Looks back over its shoulder.
    static let peek = "peek"
    /// Claps its little hands.
    static let clap = "clap"
    /// A couple of happy bounces on the spot.
    static let bounce = "bounce"
    /// Ah... ah... choo!
    static let sneeze = "sneeze"
    /// Forest fairy: rises on its wings, hovers a moment with its legs dangling, and floats back down.
    static let flutter = "flutter"
    /// Forest fairy: a leaf drifts down; it watches it all the way and catches it.
    static let catchLeaf = "catchLeaf"
    /// Forest fairy: a butterfly flits around its head, boops its nose and flies off; it waves goodbye.
    static let butterfly = "butterfly"
    /// Forest fairy: swirls a hand like a wand, trailing fairy dust, and petals rain down.
    static let fairyDust = "fairyDust"
    /// Forest fairy: spreads its wings wide, stretches, and gives them a shake.
    static let wingStretch = "wingStretch"
    /// Bellplume: an idol dance on the beat, its twin tails swinging, ending in a pose.
    static let idolDance = "idolDance"
    /// Bellplume: hands clasped, eyes closed, swaying and tapping its foot to the music; notes drift up.
    static let listenMusic = "listenMusic"
    /// Bellplume: rings a bell in each hand, swinging them in time, gold chimes sparkling off them.
    static let ringBells = "ringBells"
    /// Bellplume: sings into its bell mic, one arm flung out, holding the last note.
    static let sing = "sing"
    /// Bellplume: twirls round on the spot so its twin tails fly out.
    static let tailTwirl = "tailTwirl"
    /// Dragon Prince: unrolls its checklist scroll and ticks off three goals, one by one, pleased with itself.
    static let planScroll = "planScroll"
    /// Dragon Prince: admires a gold coin from its hoard, bites it to check it is real, and lifts it high, proud.
    static let hoardCount = "hoardCount"
    /// Dragon Prince: a coffee break: sips from its dragon mug, eyes closed, steam curling up.
    static let coffeeBreak = "coffeeBreak"
    /// Dragon Prince: throws its wings wide, chin up, tail swishing: proud and relentless.
    static let wingFlare = "wingFlare"
    /// Dragon Prince: glares, draws a huge breath and roars a long blast of fire off to one side, then huffs smoke.
    static let fireBreath = "fireBreath"
    /// Wants you: taps on the inside of the screen, as if on a window, and leans in.
    static let knock = "knock"
    /// Cross: folds its arms, turns its head away with its chin up. Hmph.
    static let huff = "huff"
    /// Bends down and picks something up off the ground, then holds it up to look at it.
    static let pickUp = "pickUp"
    /// Takes out its backpack, opens it, puts what it holds inside, gives it a pat and puts it away again.
    static let pack = "pack"
    /// Takes out its backpack, picks out one of its finds to admire, puts it back and puts the backpack away.
    static let rummage = "rummage"
    /// A sigh: the shoulders drop and the head hangs for a moment.
    static let sigh = "sigh"
    /// Hungry: rubs its tummy and looks around for something to eat.
    static let hungry = "hungry"
    /// Meal time: eats something held up to its mouth in both hands, bite by bite (`BuddyEatStyle.nibble`).
    static let eatNibble = "eatNibble"
    /// Meal time: blows on a cup of soup and sips it (`BuddyEatStyle.sip`).
    static let eatSip = "eatSip"
    /// Meal time: spoons from a bowl held in its other hand (`BuddyEatStyle.spoon`).
    static let eatSpoon = "eatSpoon"
    /// Meal time: eats from a plate or bowl with a fork, twirling pasta round it (`BuddyEatStyle.fork`).
    static let eatFork = "eatFork"

    /// The gesture that eats a food of `style`.
    static func eating(_ style: String) -> String {
        switch style {
        case BuddyEatStyle.sip: return eatSip
        case BuddyEatStyle.spoon: return eatSpoon
        case BuddyEatStyle.fork: return eatFork
        default: return eatNibble
        }
    }

    private init() {}
}

/// Moments the view reacts to: a gesture starts, the body lands, takes off, is grabbed, hits a wall.
struct BuddyBodyEventKind {
    static let gesture = "gesture"
    static let land = "land"
    static let takeOff = "takeOff"
    static let grab = "grab"
    static let bump = "bump"
    static let boop = "boop"
    /// Caught files dropped on it (`amount` is how many), or got them back after a drag that went nowhere.
    static let catchItem = "catchItem"
    /// Meal time: `name` is the id of the food (`BuddyFood`) it is about to eat; the eating gesture follows, its
    /// `amount` the meal's length in seconds. An empty `name`: it stopped eating before the end.
    static let meal = "meal"
    /// Something it says for a moment (`name` is a `BuddyThought`).
    static let thought = "thought"
    /// It picked up a find (`name` is the trinket id): it shows in its hand.
    static let found = "found"
    /// It put its find in its backpack (`name` is the trinket id).
    static let stash = "stash"
    /// It started a project (`name` is a `BuddyProject`, `amount` its length in seconds).
    static let project = "project"
    /// It finished the project (`name`); `amount` 1 done, 0 given up halfway.
    static let projectEnded = "projectEnded"

    private init() {}
}

struct BuddyBodyEvent {
    let kind: String
    /// The gesture name for `gesture`, the food id for `meal`.
    let name: String
    /// Strength: impact speed in body heights per second, a meal's length in seconds, and so on.
    let amount: Double
}

/// How the body feels in the air: a happy jump, or a surprised fall or throw.
struct BuddyAirMood {
    static let jump = "jump"
    static let fall = "fall"
    static let thrown = "thrown"

    private init() {}
}

/// The state of the body for one frame. Positions are screen points, y up; the point is under the feet.
struct BuddyBody {
    var x: Double = 0
    var y: Double = 0
    var velocityX: Double = 0
    var velocityY: Double = 0
    var activity = BuddyActivity.stand
    /// -1 faces left, 1 faces right, 0 faces the viewer.
    var facing = 0
    /// Roll of the body in the air, radians. Knocked off its feet: the roll it hit the ground with, within ±π.
    var tumble: Double = 0
    /// Knocked off its feet: 1 or -1 lies on that side (the sign of the roll), 0 landed on its bottom.
    var fallSide = 0
    /// 0...1 before a jump.
    var crouch: Double = 0
    var airMood = BuddyAirMood.jump
    /// Where the buddy looks, in screen points; nil looks at the viewer.
    var lookAt: (x: Double, y: Double)?
    /// The pointer is over the buddy.
    var isHovered = false
    /// The user is being affectionate (petting): cheeks glow, face melts.
    var affection: Double = 0
    /// How many files the buddy holds in its arms; 0 when its hands are empty.
    var holding = 0
    /// Files are being dragged over the buddy: it reaches out for them.
    var isOffered = false
    /// How lively it feels (time of day, weather), and the weather it knows about.
    var mood = BuddyMood()
    /// The find in its hand (a trinket id): just picked up, or taken out of the backpack to admire; nil when its hand is
    /// empty.
    var carrying: String?
    /// Cross with the user: turns its back, arms folded, and peeks back now and then.
    var isSulking = false
    /// 0 fine, 1 very cross: shows in the face.
    var grumpy: Double = 0
}
