import Foundation

/// How a food is eaten, which picks the gesture and what is held.
struct BuddyEatStyle {
    /// Held up to the mouth in both hands and eaten in bites, getting smaller: toast, cookies, a wrap.
    static let nibble = "nibble"
    /// A cup held in both hands: blown on, then sipped with the head tipped back.
    static let sip = "sip"
    /// A bowl in the left hand, a spoon in the right going from the bowl to the mouth.
    static let spoon = "spoon"
    /// A plate or bowl in the left hand, a fork in the right: stabbed or twirled, then eaten.
    static let fork = "fork"

    private init() {}
}

/// One dish on an outfit's menu. `id` names its parts in the exported assets ("food.<id>").
struct BuddyFood {
    let id: String
    let name: String
    let style: String
}

/// The four meals of the buddy's day, at fixed times on the user's clock.
struct BuddyMealTime {
    let name: String
    /// The hour (local time) the meal is served.
    let hour: Int

    static let breakfast = BuddyMealTime(name: "breakfast", hour: 8)
    static let lunch = BuddyMealTime(name: "lunch", hour: 12)
    static let snack = BuddyMealTime(name: "snack", hour: 15)
    static let dinner = BuddyMealTime(name: "dinner", hour: 19)
    static let all = [breakfast, lunch, snack, dinner]
}

/// What each outfit eats: three dishes for every meal, one picked at random each time.
enum BuddyMenu {
    private static let _menus: [String: [String: [BuddyFood]]] = [
        BuddySkin.classic: [
            BuddyMealTime.breakfast.name: [
                BuddyFood(id: "checkmarkWaffle", name: "Checkmark Waffle", style: BuddyEatStyle.fork),
                BuddyFood(id: "eggMuffin", name: "Egg Muffin", style: BuddyEatStyle.nibble),
                BuddyFood(id: "blueberryOats", name: "Blueberry Oats", style: BuddyEatStyle.spoon),
            ],
            BuddyMealTime.lunch.name: [
                BuddyFood(id: "keyboardSandwich", name: "Keyboard Sandwich", style: BuddyEatStyle.nibble),
                BuddyFood(id: "classicTomatoSoup", name: "Tomato Soup", style: BuddyEatStyle.sip),
                BuddyFood(id: "rainbowSalad", name: "Rainbow Salad", style: BuddyEatStyle.fork),
            ],
            BuddyMealTime.snack.name: [
                BuddyFood(id: "cursorCookie", name: "Cursor Cookie", style: BuddyEatStyle.nibble),
                BuddyFood(id: "appleChips", name: "Apple Chips", style: BuddyEatStyle.nibble),
                BuddyFood(id: "yogurtBites", name: "Yogurt Bites", style: BuddyEatStyle.spoon),
            ],
            BuddyMealTime.dinner.name: [
                BuddyFood(id: "bowtiePasta", name: "Bowtie Pasta", style: BuddyEatStyle.fork),
                BuddyFood(id: "veggieRiceBowl", name: "Veggie Rice Bowl", style: BuddyEatStyle.spoon),
                BuddyFood(id: "potatoGratin", name: "Potato Gratin", style: BuddyEatStyle.spoon),
            ],
        ],
        BuddySkin.forestFairy: [
            BuddyMealTime.breakfast.name: [
                BuddyFood(id: "daisyPancakes", name: "Daisy Pancakes", style: BuddyEatStyle.fork),
                BuddyFood(id: "bramblePorridge", name: "Bramble Porridge", style: BuddyEatStyle.spoon),
                BuddyFood(id: "honeyToast", name: "Honey Toast", style: BuddyEatStyle.nibble),
            ],
            BuddyMealTime.lunch.name: [
                BuddyFood(id: "gardenPeaSoup", name: "Garden Pea Soup", style: BuddyEatStyle.sip),
                BuddyFood(id: "leafRavioli", name: "Leaf Ravioli", style: BuddyEatStyle.fork),
                BuddyFood(id: "picnicTart", name: "Picnic Tart", style: BuddyEatStyle.nibble),
            ],
            BuddyMealTime.snack.name: [
                BuddyFood(id: "acornBiscuit", name: "Acorn Biscuit", style: BuddyEatStyle.nibble),
                BuddyFood(id: "berryBasket", name: "Berry Basket", style: BuddyEatStyle.nibble),
                BuddyFood(id: "flowerCrackers", name: "Flower Crackers", style: BuddyEatStyle.nibble),
            ],
            BuddyMealTime.dinner.name: [
                BuddyFood(id: "mushroomPotPie", name: "Mushroom Pot Pie", style: BuddyEatStyle.spoon),
                BuddyFood(id: "pumpkinRisotto", name: "Pumpkin Risotto", style: BuddyEatStyle.spoon),
                BuddyFood(id: "rootVegStew", name: "Root Veg Stew", style: BuddyEatStyle.spoon),
            ],
        ],
        BuddySkin.bellplume: [
            BuddyMealTime.breakfast.name: [
                BuddyFood(id: "berryPancakes", name: "Berry Pancakes", style: BuddyEatStyle.fork),
                BuddyFood(id: "sunnyToast", name: "Sunny Toast", style: BuddyEatStyle.nibble),
                BuddyFood(id: "yogurtCup", name: "Yogurt Cup", style: BuddyEatStyle.spoon),
            ],
            BuddyMealTime.lunch.name: [
                BuddyFood(id: "miniBento", name: "Mini Bento", style: BuddyEatStyle.fork),
                BuddyFood(id: "bellTomatoSoup", name: "Tomato Soup", style: BuddyEatStyle.sip),
                BuddyFood(id: "veggieWrap", name: "Veggie Wrap", style: BuddyEatStyle.nibble),
            ],
            BuddyMealTime.snack.name: [
                BuddyFood(id: "appleBunnies", name: "Apple Bunnies", style: BuddyEatStyle.nibble),
                BuddyFood(id: "starCrackers", name: "Star Crackers", style: BuddyEatStyle.nibble),
                BuddyFood(id: "bellCookie", name: "Bell Cookie", style: BuddyEatStyle.nibble),
            ],
            BuddyMealTime.dinner.name: [
                BuddyFood(id: "mushroomPasta", name: "Mushroom Pasta", style: BuddyEatStyle.fork),
                BuddyFood(id: "salmonRice", name: "Salmon Rice", style: BuddyEatStyle.spoon),
                BuddyFood(id: "pumpkinStew", name: "Pumpkin Stew", style: BuddyEatStyle.spoon),
            ],
        ],
        BuddySkin.dragonPrince: [
            BuddyMealTime.breakfast.name: [
                BuddyFood(id: "hornCroissants", name: "Horn Croissants", style: BuddyEatStyle.nibble),
                BuddyFood(id: "rubyWaffles", name: "Ruby Waffles", style: BuddyEatStyle.fork),
                BuddyFood(id: "crownEggs", name: "Crown Eggs", style: BuddyEatStyle.nibble),
            ],
            BuddyMealTime.lunch.name: [
                BuddyFood(id: "emberRamen", name: "Ember Ramen", style: BuddyEatStyle.fork),
                BuddyFood(id: "dragonBao", name: "Dragon Bao", style: BuddyEatStyle.nibble),
                BuddyFood(id: "scaleSalad", name: "Scale Salad", style: BuddyEatStyle.fork),
            ],
            BuddyMealTime.snack.name: [
                BuddyFood(id: "royalSealCookie", name: "Royal Seal Cookie", style: BuddyEatStyle.nibble),
                BuddyFood(id: "rubyJelly", name: "Ruby Jelly", style: BuddyEatStyle.spoon),
                BuddyFood(id: "goldCoins", name: "Gold Coins", style: BuddyEatStyle.nibble),
            ],
            BuddyMealTime.dinner.name: [
                BuddyFood(id: "dragonScalePie", name: "Dragon Scale Pie", style: BuddyEatStyle.spoon),
                BuddyFood(id: "crimsonRisotto", name: "Crimson Risotto", style: BuddyEatStyle.spoon),
                BuddyFood(id: "emberRoast", name: "Ember Roast", style: BuddyEatStyle.fork),
            ],
        ],
    ]

    /// The three dishes `skin` can have for `meal`.
    /// The outfit whose menu (and fork and spoon) one wearing `skin` eats from: its own, or the classic one.
    static func menuSkin(_ skin: String) -> String {
        _menus[skin] == nil ? BuddySkin.classic : skin
    }

    static func foods(skin: String, meal: BuddyMealTime) -> [BuddyFood] {
        _menus[skin]?[meal.name] ?? _menus[BuddySkin.classic]?[meal.name] ?? []
    }

    /// Every dish of every outfit.
    static var allFoods: [BuddyFood] {
        BuddySkin.all.flatMap { skin in BuddyMealTime.all.flatMap { foods(skin: skin, meal: $0) } }
    }

    static func food(id: String) -> BuddyFood? {
        allFoods.first { $0.id == id }
    }
}

/// Knows when a meal is due on the user's clock. A meal is served at its hour and can still be eaten for a while
/// after (the buddy may be asleep, busy or being carried at the hour itself), but only once a day.
final class BuddyMealClock {
    /// How long after its hour a meal can still be eaten.
    let window: TimeInterval = 2 * 3600
    /// The last meal eaten, as "yyyy-mm-dd meal", so a meal is not eaten twice in a day, even across launches.
    var lastEaten: String?

    private let _calendar: Calendar

    init(calendar: Calendar = .current, lastEaten: String? = nil) {
        _calendar = calendar
        self.lastEaten = lastEaten
    }

    /// The meal to eat now, if one is due and not yet eaten today.
    func due(at date: Date) -> BuddyMealTime? {
        for meal in BuddyMealTime.all {
            guard let served = _calendar.date(bySettingHour: meal.hour, minute: 0, second: 0, of: date) else { continue }
            let since = date.timeIntervalSince(served)
            if since >= 0, since < window, key(meal, date) != lastEaten { return meal }
        }
        return nil
    }

    /// How hungry it is (0...1): it starts to look forward to a meal half an hour before it is served.
    func hunger(at date: Date) -> Double {
        for meal in BuddyMealTime.all {
            guard let served = _calendar.date(bySettingHour: meal.hour, minute: 0, second: 0, of: date) else { continue }
            let until = served.timeIntervalSince(date)
            if until > 0, until < 1800, key(meal, date) != lastEaten { return 1 - until / 1800 }
        }
        return 0
    }

    func markEaten(_ meal: BuddyMealTime, at date: Date) {
        lastEaten = key(meal, date)
    }

    private func key(_ meal: BuddyMealTime, _ date: Date) -> String {
        let day = _calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d %@", day.year ?? 0, day.month ?? 0, day.day ?? 0, meal.name)
    }
}
