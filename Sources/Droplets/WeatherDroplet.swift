import Foundation

/// Current conditions, from Open-Meteo.
@MainActor
final class WeatherDroplet: Droplet, ObservableObject {
    let id = "weather"
    let title = L("Weather")
    let symbol = "cloud.sun"
    let summary = L("Current conditions and today's range. Sends a rounded location to Open-Meteo.")

    let enabled = Pref(key: "weather.enabled", path: \Settings.weatherEnabled)
    let requiredPermissions: [Permission] = [.location]

    var state = DropletState()

    @Published private(set) var conditions: WeatherService.Conditions?
    @Published private(set) var fahrenheit = false

    private let service = WeatherService()

    func attach(to context: DropletContext) {
        state.context = context
        service.onChange = { [weak self] conditions in
            self?.conditions = conditions
        }
    }

    func apply(_ settings: Settings) {
        fahrenheit = settings.weatherFahrenheit
        service.useFahrenheit = settings.weatherFahrenheit
    }

    func start() { service.start() }

    func stop() {
        service.stop()
        conditions = nil
    }
}
