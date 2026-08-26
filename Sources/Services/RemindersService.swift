import EventKit
import Foundation

/// Apple Reminders, read and write.
///
/// Not a second to-do list: the point is that a reminder made in the notch is the *same* reminder
/// that shows up on the phone, which means EventKit and nothing else.
@MainActor
final class RemindersService {
    struct Item: Identifiable, Equatable {
        let id: String
        var title: String
        var due: Date?
        var completed: Bool
        var listName: String?

        var isOverdue: Bool {
            guard let due, !completed else { return false }
            return due < Date()
        }
    }

    var onChange: (([Item]) -> Void)?
    private(set) var items: [Item] = []

    /// How many to keep. A notch is not a project manager.
    var limit = 6

    private let store = EKEventStore()
    private var observing = false

    func start() {
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(storeChanged),
            name: .EKEventStoreChanged, object: store
        )
        requestAccess { [weak self] granted in
            guard granted else { return }
            self?.refresh()
        }
    }

    func stop() {
        guard observing else { return }
        observing = false
        NotificationCenter.default.removeObserver(self, name: .EKEventStoreChanged, object: store)
        items = []
        onChange?([])
    }

    @objc private func storeChanged() {
        Task { @MainActor [weak self] in self?.refresh() }
    }

    private func requestAccess(_ completion: @escaping @MainActor (Bool) -> Void) {
        let handler: (Bool, Error?) -> Void = { granted, _ in
            Task { @MainActor in completion(granted) }
        }
        // `requestFullAccessToReminders` is macOS 14; on 13 the combined request is the only one.
        if #available(macOS 14.0, *) {
            store.requestFullAccessToReminders(completion: handler)
        } else {
            store.requestAccess(to: .reminder, completion: handler)
        }
    }

    func refresh() {
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: nil
        )
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let mapped = Self.rank(reminders ?? [])
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.items = Array(mapped.prefix(self.limit))
                self.onChange?(self.items)
            }
        }
    }

    /// Overdue first, then soonest, then undated. Pure so `--self-test` can prove the order — the
    /// ordering *is* the feature, and a list that buries the overdue item is worse than no list.
    nonisolated static func rank(_ reminders: [EKReminder]) -> [Item] {
        let now = Date()
        let items = reminders.map { reminder in
            Item(
                id: reminder.calendarItemIdentifier,
                title: reminder.title ?? "Untitled",
                due: reminder.dueDateComponents?.date,
                completed: reminder.isCompleted,
                listName: reminder.calendar?.title
            )
        }
        return sort(items, now: now)
    }

    nonisolated static func sort(_ items: [Item], now: Date) -> [Item] {
        items.sorted { left, right in
            switch (left.due, right.due) {
            case (nil, nil): return left.title < right.title
            case (nil, _): return false
            case (_, nil): return true
            case (let a?, let b?): return a < b
            }
        }
    }

    func complete(_ id: String) {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        reminder.isCompleted = true
        try? store.save(reminder, commit: true)
        refresh()
    }

    /// Creates a reminder from a plain sentence. Returns nil when nothing could be made.
    @discardableResult
    func create(_ phrase: String) -> String? {
        let parsed = NaturalDate.parse(phrase)
        guard !parsed.title.isEmpty else { return nil }
        guard let calendar = store.defaultCalendarForNewReminders() else {
            Debug.log("reminders: no default list")
            return nil
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = parsed.title
        reminder.calendar = calendar
        if let date = parsed.date {
            reminder.dueDateComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: date
            )
        }
        do {
            try store.save(reminder, commit: true)
            refresh()
            return reminder.calendarItemIdentifier
        } catch {
            Debug.log("reminders: save failed — \(error.localizedDescription)")
            return nil
        }
    }
}
