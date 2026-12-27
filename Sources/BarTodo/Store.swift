import Combine
import EventKit
import Foundation

@MainActor
final class Store: ObservableObject {
    @Published private(set) var todos: [Todo]
    @Published private(set) var groups: [TodoGroup]
    @Published var preferences: Preferences { didSet { if preferences != oldValue { save(); refreshSoon() } } }
    @Published private(set) var events: [DayEvent] = []
    @Published private(set) var calendars: [String] = []
    @Published private(set) var missingAccess = false
    @Published private(set) var busy = false

    private let service = CalendarService()
    private let file: URL
    private var watcher: AnyCancellable?
    private var pending: Task<Void, Never>?

    init() {
        let folder = URL.applicationSupportDirectory.appending(path: "BarTodo")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appending(path: "todos.json")
        var saved = SavedState()
        if let data = try? Data(contentsOf: file) {
            if let decoded = try? JSONDecoder().decode(SavedState.self, from: data) {
                saved = decoded
            } else {
                // Never overwrite a list this version cannot read.
                try? data.write(to: folder.appending(path: "todos-unreadable.json"))
            }
        }
        todos = saved.todos
        groups = saved.groups
        preferences = saved.preferences

        watcher = NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshSoon() }
            }
        Task {
            await service.requestAccess()
            await refresh()
        }
    }

    // MARK: Editing

    func add(_ raw: String) {
        let text = Rules.arabicCourse(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !text.isEmpty else { return }
        let quick = Rules.split(text).map { make($0) }
        todos.insert(contentsOf: quick, at: 0)
        save()
        guard Brain.isReady else { return export(quick) }
        busy = true
        Task {
            let items = await Brain.sort(text, groups: groups)
            busy = false
            let ids = Set(quick.map(\.id))
            // Only replace the quick version while nobody has touched it.
            guard let items, todos.filter({ ids.contains($0.id) }) == quick else {
                return export(todos.filter { ids.contains($0.id) })
            }
            let better = items.map { make($0.text, group: $0.group, label: $0.label) }
            todos.removeAll { ids.contains($0.id) }
            todos.insert(contentsOf: better, at: 0)
            save()
            export(better)
        }
    }

    private func make(_ raw: String, group: String? = nil, label: String? = nil) -> Todo {
        var todo = Todo(text: Rules.tidy(raw))
        let when = Rules.when(raw)
        todo.due = when?.due
        todo.hasTime = when?.hasTime ?? false
        (todo.group, todo.label) = Rules.classify(raw, groups: &groups)
        // A course code decides the label by itself; otherwise the model's choice wins over the word list,
        // unless it only says 其他 where the word list knows better.
        if Rules.courseCode(raw) == nil, let group, let label, groups.contains(where: { $0.name == group }) {
            let chosen = Rules.settle(group, label, in: groups)
            if !chosen.label.contains("其他") || todo.label.contains("其他") { (todo.group, todo.label) = chosen }
        }
        link(&todo)
        return todo
    }

    private func link(_ todo: inout Todo) {
        guard let event = Rules.match(todo, in: events) else {
            todo.event = nil
            return
        }
        todo.event = LinkedEvent(title: event.title, start: event.start, allDay: event.allDay)
        if todo.due == nil, Rules.isDeadline(event.title) {
            todo.due = event.start
            todo.hasTime = !event.allDay
        }
    }

    private func export(_ list: [Todo]) {
        guard preferences.saveToReminders else { return }
        for todo in list where todo.reminder == nil && todo.status == .open {
            guard let index = todos.firstIndex(where: { $0.id == todo.id }) else { continue }
            todos[index].reminder = service.createReminder(for: todo)
        }
        save()
    }

    /// Ticks or crosses a todo off; the same press on a closed one reopens it.
    func mark(_ id: UUID, _ status: Todo.Status) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        let reopening = todos[index].status != .open
        todos[index].status = reopening ? .open : status
        todos[index].closed = reopening ? nil : Date()
        if let reminder = todos[index].reminder { service.setCompleted(!reopening, reminder: reminder.id) }
        save()
    }

    func update(_ todo: Todo) {
        guard let index = todos.firstIndex(where: { $0.id == todo.id }) else { return }
        var edited = todo
        link(&edited)
        todos[index] = edited
        save()
    }

    /// One group per line: 学习：MATH101、其他学习
    var groupsText: String {
        groups.map { "\($0.name)：\($0.labels.joined(separator: "、"))" }.joined(separator: "\n")
    }

    func setGroups(from text: String) {
        var fresh: [TodoGroup] = []
        for line in text.components(separatedBy: .newlines) {
            let sides = line.split(maxSplits: 1, whereSeparator: { "：:".contains($0) }).map(String.init)
            let name = (sides.first ?? "").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !fresh.contains(where: { $0.name == name }) else { continue }
            var labels: [String] = []
            for piece in (sides.count > 1 ? sides[1] : "").split(whereSeparator: { "、,，".contains($0) }) {
                let label = piece.trimmingCharacters(in: .whitespaces)
                if !label.isEmpty, !labels.contains(label) { labels.append(label) }
            }
            fresh.append(TodoGroup(name: name, labels: labels.isEmpty ? ["其他"] : labels))
        }
        guard !fresh.isEmpty, fresh != groups else { return }
        let old = groups
        groups = fresh
        for index in todos.indices {
            var name = todos[index].group
            // A renamed line keeps its place, so its todos follow it.
            if !fresh.contains(where: { $0.name == name }), old.count == fresh.count,
               let place = old.firstIndex(where: { $0.name == name }) {
                name = fresh[place].name
            }
            (todos[index].group, todos[index].label) = Rules.settle(name, todos[index].label, in: fresh)
        }
        save()
    }

    // MARK: Calendar and Reminders

    func refreshSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { await refresh() }
        }
    }

    func refresh() async {
        missingAccess = !service.canReadEvents || !service.canReadReminders
        calendars = service.calendarNames
        events = service.events(days: 15, hiding: preferences.hiddenCalendars)
        // Anything ticked, reopened or added while the reminders load must not be judged by this reading.
        let expected = Set(todos.filter { $0.status == .open }.compactMap { $0.reminder?.id })
        let open = await service.openReminders()
        var list = todos
        if let open { merge(open, into: &list, expected: expected) }
        for index in list.indices where list[index].status == .open { link(&list[index]) }
        if list != todos {
            todos = list
            save()
        }
    }

    private func merge(_ open: [LinkedReminder], into list: inout [Todo], expected: Set<String>) {
        let byID = Dictionary(open.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for index in list.indices {
            guard let known = list[index].reminder else { continue }
            guard let current = byID[known.id] else {
                if list[index].status == .open, expected.contains(known.id) {   // finished on another device
                    list[index].status = .done
                    list[index].closed = Date()
                }
                continue
            }
            if list[index].status != .open, Date().timeIntervalSince(list[index].closedAt) > 60 {
                list[index].status = .open
                list[index].closed = nil
            }
            // Only take over what changed there, so edits made here survive.
            if current.title != known.title { list[index].text = current.title }
            if current.due != known.due || current.hasTime != known.hasTime {
                list[index].due = current.due
                list[index].hasTime = current.hasTime
            }
            list[index].reminder = current
        }
        guard preferences.importReminders else { return }
        let known = Set(list.compactMap { $0.reminder?.id })
        for reminder in open where !known.contains(reminder.id) {
            var todo = Todo(text: reminder.title)
            todo.due = reminder.due
            todo.hasTime = reminder.hasTime
            todo.reminder = reminder
            (todo.group, todo.label) = Rules.classify(reminder.title, groups: &groups)
            list.append(todo)
        }
    }

    private func save() {
        let limit = Date().addingTimeInterval(-45 * 86_400)
        if todos.contains(where: { ($0.closed ?? .distantFuture) < limit }) {
            todos.removeAll { ($0.closed ?? .distantFuture) < limit }
        }
        let state = SavedState(todos: todos, groups: groups, preferences: preferences)
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: file, options: .atomic) }
    }
}
