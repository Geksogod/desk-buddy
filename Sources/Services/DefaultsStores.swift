import Foundation

final class DefaultsSettingsStore: BuddySettingsStoring {
    private let _defaults: UserDefaults
    private let _heightKey = "bodyHeight"
    private let _soundKey = "sound"
    private let _visibleKey = "visible"
    private let _roamKey = "roam"
    private let _skinKey = "skin"
    private let _placeXKey = "placeX"
    private let _placeYKey = "placeY"
    private let _mealKey = "lastMeal"

    init(defaults: UserDefaults) {
        _defaults = defaults
        _defaults.register(defaults: [_heightKey: 150, _soundKey: true, _visibleKey: true, _roamKey: true,
                                      _skinKey: BuddySkin.classic])
    }

    var bodyHeight: Int {
        get { _defaults.integer(forKey: _heightKey) }
        set { _defaults.set(newValue, forKey: _heightKey) }
    }

    var isSoundOn: Bool {
        get { _defaults.bool(forKey: _soundKey) }
        set { _defaults.set(newValue, forKey: _soundKey) }
    }

    var isVisible: Bool {
        get { _defaults.bool(forKey: _visibleKey) }
        set { _defaults.set(newValue, forKey: _visibleKey) }
    }

    var isRoaming: Bool {
        get { _defaults.bool(forKey: _roamKey) }
        set { _defaults.set(newValue, forKey: _roamKey) }
    }

    var skin: String {
        get {
            let skin = _defaults.string(forKey: _skinKey) ?? BuddySkin.classic
            return BuddySkin.all.contains(skin) ? skin : BuddySkin.classic
        }
        set { _defaults.set(newValue, forKey: _skinKey) }
    }

    var lastMeal: String? {
        get { _defaults.string(forKey: _mealKey) }
        set { _defaults.set(newValue, forKey: _mealKey) }
    }

    var lastPlace: (x: Double, y: Double)? {
        get {
            guard _defaults.object(forKey: _placeXKey) != nil else { return nil }
            return (_defaults.double(forKey: _placeXKey), _defaults.double(forKey: _placeYKey))
        }
        set {
            guard let place = newValue else {
                _defaults.removeObject(forKey: _placeXKey)
                _defaults.removeObject(forKey: _placeYKey)
                return
            }
            _defaults.set(place.x, forKey: _placeXKey)
            _defaults.set(place.y, forKey: _placeYKey)
        }
    }
}

/// Finished focus sessions per day, kept in the app's preferences.
final class DefaultsStatsStore: BuddyStatsStoring {
    private let _defaults: UserDefaults
    private let _key = "focusStats"
    private let _sessionsKey = "sessions"
    private let _minutesKey = "minutes"

    init(defaults: UserDefaults) {
        _defaults = defaults
    }

    func sessions(onDay day: String) -> Int {
        all()[day]?[_sessionsKey] ?? 0
    }

    func minutes(onDay day: String) -> Int {
        all()[day]?[_minutesKey] ?? 0
    }

    func addSession(minutes: Int, onDay day: String) {
        var stats = all()
        var entry = stats[day] ?? [:]
        entry[_sessionsKey, default: 0] += 1
        entry[_minutesKey, default: 0] += minutes
        stats[day] = entry
        _defaults.set(stats, forKey: _key)
    }

    private func all() -> [String: [String: Int]] {
        _defaults.dictionary(forKey: _key) as? [String: [String: Int]] ?? [:]
    }
}

/// Stats that live only while the app runs, for the self-test.
final class MemoryStatsStore: BuddyStatsStoring {
    private var _sessions: [String: Int] = [:]
    private var _minutes: [String: Int] = [:]

    func sessions(onDay day: String) -> Int { _sessions[day] ?? 0 }
    func minutes(onDay day: String) -> Int { _minutes[day] ?? 0 }

    func addSession(minutes: Int, onDay day: String) {
        _sessions[day, default: 0] += 1
        _minutes[day, default: 0] += minutes
    }
}

/// What the buddy keeps between launches, in the app's preferences.
final class DefaultsLifeStore: BuddyLifeStoring {
    private let _defaults: UserDefaults
    private let _findsKey = "finds."
    private let _concertKey = "lastConcert"

    init(defaults: UserDefaults) {
        _defaults = defaults
    }

    func finds(skin: String) -> [String] {
        _defaults.stringArray(forKey: _findsKey + skin) ?? []
    }

    func addFind(_ id: String, skin: String) {
        _defaults.set(finds(skin: skin) + [id], forKey: _findsKey + skin)
    }

    var lastConcert: String? {
        get { _defaults.string(forKey: _concertKey) }
        set { _defaults.set(newValue, forKey: _concertKey) }
    }
}
