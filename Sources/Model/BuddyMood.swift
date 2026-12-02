import Foundation

/// The sky outside, as the buddy cares about it.
struct BuddySky {
    static let clear = "clear"
    static let cloudy = "cloudy"
    static let fog = "fog"
    static let rain = "rain"
    static let snow = "snow"
    static let storm = "storm"

    private init() {}
}

/// The weather where the user is.
struct BuddyWeather {
    let sky: String
    let celsius: Double

    var isHot: Bool { celsius >= 28 }
    var isCold: Bool { celsius <= 3 }
    /// Something falls from the sky.
    var isWet: Bool { sky == BuddySky.rain || sky == BuddySky.storm || sky == BuddySky.snow }
}

/// How lively the buddy feels right now.
struct BuddyMood {
    /// 1 wide awake, down to about 0.3 worn out.
    var energy: Double = 1
    /// Just up and still groggy (the morning), rather than worn out (the evening and night).
    var isGroggy = false
    var weather: BuddyWeather?

    var isTired: Bool { energy < 0.65 }
}

/// Works out the buddy's mood from the local time and the weather: groggy in the morning, lively in the day,
/// a bit tired in the evening and tired at night; grey and wet days take a little out of it, a sunny day gives a little.
final class BuddyDayMood {
    private let _calendar: Calendar
    /// Energy at each hour of the day (the hour's start); in between it changes smoothly.
    private let _energyByHour: [Double] = [
        0.35, 0.32, 0.3, 0.3, 0.3, 0.32, 0.38, 0.45, 0.55, 0.7, 0.85, 0.95,
        1, 1, 1, 1, 1, 0.95, 0.85, 0.75, 0.66, 0.56, 0.47, 0.4,
    ]

    init(calendar: Calendar) {
        _calendar = calendar
    }

    func mood(at date: Date, weather: BuddyWeather?) -> BuddyMood {
        let parts = _calendar.dateComponents([.hour, .minute], from: date)
        let hour = Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60
        let index = Int(hour) % 24
        let next = (index + 1) % 24
        let u = hour - Double(Int(hour))
        var energy = _energyByHour[index] + (_energyByHour[next] - _energyByHour[index]) * u
        if let weather {
            if weather.sky == BuddySky.clear, hour >= 8, hour < 19 { energy += 0.05 }
            if [BuddySky.cloudy, BuddySky.fog, BuddySky.rain].contains(weather.sky) { energy -= 0.06 }
            if weather.isHot { energy -= 0.1 }
            if weather.isCold { energy -= 0.04 }
        }
        return BuddyMood(energy: min(1, max(0.25, energy)), isGroggy: hour >= 5 && hour < 11, weather: weather)
    }
}
