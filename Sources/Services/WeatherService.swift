import Foundation

/// The weather where the user is, from Open-Meteo (free, no account). The place is the main city of the Mac's time
/// zone, read from the system's zone list, so no location permission is needed and only those approximate
/// coordinates leave the Mac. Asks every 30 minutes; after a failure, again in 10.
@MainActor
final class OpenMeteoWeather: BuddyWeatherSensing {
    private struct Reply: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
        }

        let current: Current
    }

    private let _session: URLSession
    private let _timeZone: TimeZone
    private let _zoneList = "/usr/share/zoneinfo/zone.tab"
    private let _every: TimeInterval = 30 * 60
    private let _retry: TimeInterval = 10 * 60
    private var _timer: Timer?
    private var _onChange: ((BuddyWeather) -> Void)?
    private var _place: (latitude: Double, longitude: Double)?

    init(timeZone: TimeZone) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        _session = URLSession(configuration: configuration)
        _timeZone = timeZone
    }

    func start(_ onChange: @escaping (BuddyWeather) -> Void) {
        stop()
        _onChange = onChange
        _place = place(of: _timeZone.identifier)
        guard _place != nil else { return }
        fetch()
    }

    func stop() {
        _timer?.invalidate()
        _timer = nil
        _onChange = nil
    }

    // MARK: - Asking

    private func fetch() {
        guard let place = _place, var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else { return }
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", place.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", place.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code"),
        ]
        guard let url = parts.url else { return }
        _session.dataTask(with: url) { [weak self] data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let reply = ok ? data.flatMap { try? JSONDecoder().decode(Reply.self, from: $0) } : nil
            Task { @MainActor in self?.received(reply) }
        }.resume()
    }

    private func received(_ reply: Reply?) {
        guard _onChange != nil else { return }
        if let reply {
            _onChange?(BuddyWeather(sky: sky(forCode: reply.current.weather_code), celsius: reply.current.temperature_2m))
        }
        let timer = Timer(timeInterval: reply == nil ? _retry : _every, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.fetch() }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        _timer = timer
    }

    /// WMO weather codes, as Open-Meteo sends them.
    private func sky(forCode code: Int) -> String {
        switch code {
        case 0, 1: return BuddySky.clear
        case 2, 3: return BuddySky.cloudy
        case 45, 48: return BuddySky.fog
        case 71...77, 85, 86: return BuddySky.snow
        case 95...99: return BuddySky.storm
        case 51...67, 80...82: return BuddySky.rain
        default: return BuddySky.cloudy
        }
    }

    // MARK: - Where

    /// The coordinates of a time zone's main city, from lines like "ES\t+4024-00341\tEurope/Madrid".
    private func place(of zone: String) -> (latitude: Double, longitude: Double)? {
        guard let list = try? String(contentsOfFile: _zoneList, encoding: .utf8) else { return nil }
        for line in list.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t")
            guard fields.count >= 3, fields[2] == zone else { continue }
            return coordinates(String(fields[1]))
        }
        return nil
    }

    /// ISO 6709 as the zone list writes it: ±DDMM±DDDMM or ±DDMMSS±DDDMMSS.
    private func coordinates(_ text: String) -> (latitude: Double, longitude: Double)? {
        guard let split = text.dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }) else { return nil }
        let latitude = String(text[..<split])
        let longitude = String(text[split...])
        guard let lat = angle(latitude, degreeDigits: 2), let lon = angle(longitude, degreeDigits: 3) else { return nil }
        return (lat, lon)
    }

    private func angle(_ text: String, degreeDigits: Int) -> Double? {
        let sign: Double = text.hasPrefix("-") ? -1 : 1
        let digits = Array(text.dropFirst())
        guard digits.count >= degreeDigits + 2, digits.allSatisfy(\.isNumber) else { return nil }
        let degrees = Double(String(digits[0..<degreeDigits])) ?? 0
        let minutes = Double(String(digits[degreeDigits..<degreeDigits + 2])) ?? 0
        let seconds = digits.count >= degreeDigits + 4 ? Double(String(digits[degreeDigits + 2..<degreeDigits + 4])) ?? 0 : 0
        return sign * (degrees + minutes / 60 + seconds / 3600)
    }
}

/// Always the same weather, for testing.
@MainActor
final class FixedWeather: BuddyWeatherSensing {
    private let _weather: BuddyWeather

    init(_ weather: BuddyWeather) {
        _weather = weather
    }

    func start(_ onChange: @escaping (BuddyWeather) -> Void) {
        onChange(_weather)
    }

    func stop() {}
}
