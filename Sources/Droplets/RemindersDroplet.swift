import Foundation

/// Apple Reminders in the island, including making one from a plain sentence.
@MainActor
final class RemindersDroplet: Droplet, ObservableObject {
    let id = "reminders"
    let title = L("Reminders")
    let symbol = "checklist"
    let summary = L("What is due, and a box to add one in plain English. Syncs with Apple Reminders.")

    let enabled = Pref(key: "reminders.enabled", path: \Settings.remindersEnabled)
    let requiredPermissions: [Permission] = [.reminders]

    var state = DropletState()

    @Published private(set) var items: [RemindersService.Item] = []

    private let service = RemindersService()

    func attach(to context: DropletContext) {
        state.context = context
        service.onChange = { [weak self] items in self?.items = items }
    }

    func apply(_ settings: Settings) {
        service.limit = settings.reminderLimit
    }

    func start() { service.start() }

    func stop() {
        service.stop()
        items = []
    }

    func complete(_ id: String) {
        service.complete(id)
        ctx.sound.play(.downloadComplete)
    }

    @discardableResult
    func add(_ phrase: String) -> Bool {
        guard service.create(phrase) != nil else { return false }
        ctx.sound.play(.plugIn)
        return true
    }
}
