import Foundation

/// Upcoming events: the ambient chip beside the notch and the month grid in the expanded card.
@MainActor
final class CalendarDroplet: Droplet {
    let id = "calendar"
    let title = L("Calendar")
    let symbol = "calendar"
    let summary = L("Shows what is next beside the notch, and a month grid when the island is open.")

    let enabled = Pref(key: "showCalendar", path: \Settings.showCalendar)
    let isPro = true
    let requiredPermissions: [Permission] = [.calendar]

    var state = DropletState()

    /// Set by `RouteDroplet` at attach time. Data flows calendar → route; enablement flows the
    /// other way (`RouteDroplet.dependsOn`), which is why this is a closure and not a stored
    /// reference — two stored references would deadlock the registry's lazy initialisers.
    var onEvents: (([CalendarEvent]) -> Void)?

    private let service = CalendarService()

    func attach(to context: DropletContext) {
        state.context = context

        service.onChange = { [weak self] events in
            guard let self else { return }
            // The debug seed must survive the first real fetch, which fires after launch and would
            // otherwise overwrite it with an empty list on a machine with no calendar.
            let seeded = UserDefaults.standard.bool(forKey: "debugDemoEvents")
                ? CalendarPanel.demoEvents : events
            self.ctx.islands.each { $0.events = seeded }
            self.onEvents?(events)
        }
    }

    func apply(_ settings: Settings) {
        service.lookaheadHours = settings.calendarLookaheadHours
        service.eventLimit = settings.calendarEventLimit
    }

    /// Makes an event from a plain sentence. Surfaced on the calendar widget.
    @discardableResult
    func add(_ phrase: String) -> Bool {
        guard service.create(phrase) else { return false }
        ctx.sound.play(.plugIn)
        return true
    }

    func start() { service.start() }

    func stop() {
        service.stop()
        ctx.islands.each { $0.events = [] }
        onEvents?([])
    }
}
