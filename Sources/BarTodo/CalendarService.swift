import EventKit
import Foundation

/// Reads Calendar and Reminders through EventKit, and ticks reminders off.
final class CalendarService {
    private let store = EKEventStore()

    var canReadEvents: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var canReadReminders: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        _ = try? await store.requestFullAccessToReminders()
    }

    var calendarNames: [String] {
        guard canReadEvents else { return [] }
        let names = store.calendars(for: .event).map { calendar -> String in calendar.title ?? "" }
        return Set(names).filter { !$0.isEmpty }.sorted()
    }

    func events(days: Int, hiding hidden: Set<String>) -> [DayEvent] {
        guard canReadEvents else { return [] }
        let calendars = store.calendars(for: .event).filter { !hidden.contains($0.title ?? "") }
        let start = Calendar.current.startOfDay(for: Date())
        guard !calendars.isEmpty, let end = Calendar.current.date(byAdding: .day, value: days, to: start) else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate)
            .filter { $0.status != .canceled }
            .sorted { $0.startDate < $1.startDate }
            .enumerated()
            .map { index, event in
                DayEvent(id: "\(index)-\(event.eventIdentifier ?? "")", title: event.title ?? "（无标题）",
                         start: event.startDate, end: event.endDate, allDay: event.isAllDay,
                         color: event.calendar?.cgColor)
            }
    }

    /// Open reminders, or nil when they could not be read. Callers must not take nil for "none left".
    func openReminders() async -> [LinkedReminder]? {
        guard canReadReminders else { return nil }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                continuation.resume(returning: found?.map { reminder in
                    let parts = reminder.dueDateComponents
                    return LinkedReminder(id: reminder.calendarItemIdentifier, title: reminder.title ?? "（无标题）",
                                          due: parts.flatMap { Calendar.current.date(from: $0) },
                                          hasTime: parts?.hour != nil)
                })
            }
        }
    }

    func setCompleted(_ done: Bool, reminder id: String) {
        guard canReadReminders, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        reminder.isCompleted = done
        try? store.save(reminder, commit: true)
    }

    func createReminder(for todo: Todo) -> LinkedReminder? {
        guard canReadReminders, let list = store.defaultCalendarForNewReminders() else { return nil }
        let reminder = EKReminder(eventStore: store)
        reminder.title = todo.text
        reminder.calendar = list
        if let due = todo.due {
            let units: Set<Calendar.Component> = todo.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
            reminder.dueDateComponents = Calendar.current.dateComponents(units, from: due)
        }
        guard (try? store.save(reminder, commit: true)) != nil else { return nil }
        return LinkedReminder(id: reminder.calendarItemIdentifier, title: todo.text, due: todo.due, hasTime: todo.hasTime)
    }
}
