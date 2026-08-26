import Foundation
import MapKit

/// "Leave in N minutes" for the next event that has an address.
///
/// Deliberately not live turn-by-turn: macOS exposes no way to read Maps' route state, so this
/// delivers the useful half from MapKit travel time.
@MainActor
final class RouteDroplet: Droplet {
    let id = "routes"
    let title = L("Leave-in time")
    let symbol = "car.fill"
    let summary = L("Works out when to leave for the next event that has a location.")

    let enabled = Pref(key: "showRoute", path: \Settings.showRoute)
    let isPro = true
    let killSwitch: FeatureFlags.Feature? = .routes
    let requiredPermissions: [Permission] = [.location]
    let slots = ["route"]

    /// There is nothing to route to without events.
    var dependsOn: (any Droplet)? { calendar }

    var state = DropletState()

    private let calendar: CalendarDroplet
    private let service = RouteService()

    init(calendar: CalendarDroplet) { self.calendar = calendar }

    func attach(to context: DropletContext) {
        state.context = context

        calendar.onEvents = { [weak self] events in
            self?.service.upcomingEvents = events
        }
        service.onAuthorizationChange = { status in
            Debug.log("route: location authorization now \(status.rawValue)")
        }
        service.onChange = { [weak self] estimate in
            guard let self else { return }
            if let estimate {
                self.ctx.islands.push(.route(estimate))
            } else {
                self.ctx.islands.withdraw(slot: "route")
            }
        }
    }

    func apply(_ settings: Settings) {
        service.bufferMinutes = settings.routeBufferMinutes
        service.urgentMinutes = settings.routeUrgentMinutes
        service.transportType = Self.transportType(settings.routeTransportType)
    }

    func start() { service.start() }
    func stop() { service.stop() }

    static func transportType(_ raw: String) -> MKDirectionsTransportType {
        switch raw {
        case "walking": return .walking
        case "transit": return .transit
        default: return .automobile
        }
    }
}
