import CoreLocation
import Foundation

/// Current conditions from Open-Meteo.
///
/// **This is the only thing in Tyland that talks to a third party**, which is why it is off by
/// default and why the coordinates are rounded to one decimal place — roughly 11 km, so what leaves
/// the Mac is a city rather than an address. Open-Meteo needs no account and no API key, which
/// matters here: WeatherKit would need a paid Developer Program entitlement, and this app is
/// deliberately buildable with nothing but Command Line Tools.
@MainActor
final class WeatherService: NSObject {
    struct Conditions: Equatable {
        var temperature: Double
        var apparent: Double
        var code: Int
        var isDay: Bool
        var high: Double?
        var low: Double?
        var updated: Date

        var symbol: String { WeatherService.symbol(for: code, isDay: isDay) }
        var summary: String { WeatherService.summary(for: code) }
    }

    var onChange: ((Conditions?) -> Void)?
    private(set) var conditions: Conditions?

    /// Celsius or Fahrenheit, pushed in from settings.
    var useFahrenheit = false

    private let manager = CLLocationManager()
    private var token: Heartbeat.Token?
    private var lastFetch = Date.distantPast
    private var fetching = false

    /// Fifteen minutes. Weather does not change faster than that, and a menubar app hammering a
    /// free public API is how the free public API stops being free.
    static let refreshInterval: TimeInterval = 15 * 60

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        guard token == nil else { return }
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
        token = Heartbeat.shared.subscribe(.slow) { [weak self] in self?.refreshIfStale() }
        refreshIfStale()
    }

    func stop() {
        if let token { Heartbeat.shared.cancel(token) }
        token = nil
        manager.stopUpdatingLocation()
        conditions = nil
        onChange?(nil)
    }

    private func refreshIfStale() {
        guard !fetching, Date().timeIntervalSince(lastFetch) >= Self.refreshInterval else { return }
        guard let location = manager.location else { return }
        fetch(location.coordinate)
    }

    /// One decimal place. `round(_:to:)` is separated out so `--self-test` can prove the coarsening
    /// actually happens — a silently exact coordinate would be a privacy regression nobody sees.
    static func coarsen(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    static func url(latitude: Double, longitude: Double, fahrenheit: Bool) -> URL? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.1f", coarsen(latitude))),
            URLQueryItem(name: "longitude", value: String(format: "%.1f", coarsen(longitude))),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,is_day,weather_code"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
        ]
        return components?.url
    }

    private func fetch(_ coordinate: CLLocationCoordinate2D) {
        guard let url = Self.url(latitude: coordinate.latitude,
                                 longitude: coordinate.longitude,
                                 fahrenheit: useFahrenheit)
        else { return }
        fetching = true
        lastFetch = Date()
        Task { [weak self] in
            defer { Task { @MainActor in self?.fetching = false } }
            var request = URLRequest(url: url, timeoutInterval: 12)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let parsed = Self.parse(data)
            else {
                Debug.log("weather: fetch failed")
                return
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.conditions = parsed
                self.onChange?(parsed)
            }
        }
    }

    /// Pure, so `--self-test` can feed it a recorded payload without a network.
    nonisolated static func parse(_ data: Data) -> Conditions? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = root["current"] as? [String: Any],
              let temperature = current["temperature_2m"] as? Double,
              let code = current["weather_code"] as? Int
        else { return nil }
        let daily = root["daily"] as? [String: Any]
        return Conditions(
            temperature: temperature,
            apparent: current["apparent_temperature"] as? Double ?? temperature,
            code: code,
            isDay: (current["is_day"] as? Int ?? 1) == 1,
            high: (daily?["temperature_2m_max"] as? [Double])?.first,
            low: (daily?["temperature_2m_min"] as? [Double])?.first,
            updated: Date()
        )
    }

    /// WMO weather codes. Grouped rather than enumerated one by one: the API defines 28 of them and
    /// the difference between "slight" and "moderate" drizzle is not worth 28 SF Symbols.
    nonisolated static func symbol(for code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    nonisolated static func summary(for code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1, 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51, 53, 55, 56, 57: return "Drizzle"
        case 61, 63, 65, 66, 67: return "Rain"
        case 80, 81, 82: return "Showers"
        case 71, 73, 75, 77, 85, 86: return "Snow"
        case 95, 96, 99: return "Thunderstorms"
        default: return "Cloudy"
        }
    }
}

extension WeatherService: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in self?.refreshIfStale() }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.refreshIfStale() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Debug.log("weather: location failed — \(error.localizedDescription)")
    }
}
