import SwiftUI

struct PanelView: View {
    @EnvironmentObject private var store: Store
    @State private var showingSettings = false
    @State private var addHeight: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showingSettings {
                SettingsView(close: { showingSettings = false })
            } else {
                TimelineView(.everyMinute) { context in
                    ListView(now: context.date, room: max(120, 508 - addHeight))
                }
                Line()
                AddRow().background(GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.size.height, initial: true) { _, new in addHeight = new }
                })
                Line()
                RowButton(title: "待办设置…") { showingSettings = true }
            }
        }
        .padding(.vertical, 6)
        .frame(width: 316)
        .font(.system(size: 13))
    }
}

// MARK: - The list

private struct ListView: View {
    @EnvironmentObject private var store: Store
    let now: Date
    /// The tallest the list may get. A long entry below takes its space from here, so the panel stays on screen.
    let room: CGFloat
    @State private var openedAt = Date()
    @State private var editing: UUID?
    @State private var height: CGFloat = 200
    @AppStorage("folded") private var folded = "已完成"

    private struct Block: Identifiable {
        var id: String
        var todos: [Todo]
    }

    private var endOfToday: Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
    }

    /// Due today first, then one block per group. What was closed since the panel opened stays in place.
    private var blocks: [Block] {
        let live = store.todos
            .filter { $0.status == .open || $0.closedAt > openedAt }
            .sorted { $0.sortDue == $1.sortDue ? $0.created > $1.created : $0.sortDue < $1.sortDue }
        let today = live.filter { $0.sortDue < endOfToday }
        let ids = Set(today.map(\.id))
        let rest = live.filter { !ids.contains($0.id) }
        let done = store.todos
            .filter { $0.status != .open && $0.closedAt <= openedAt }
            .sorted { $0.closedAt > $1.closedAt }
        var result = [Block(id: "今天要做", todos: today)]
        for group in store.groups { result.append(Block(id: group.name, todos: rest.filter { $0.group == group.name })) }
        result.append(Block(id: "已完成", todos: Array(done.prefix(15))))
        return result.filter { !$0.todos.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("待办").fontWeight(.semibold)
                Spacer()
                Text(now.formatted(.dateTime.month().day().weekday())).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            Line()
            ScrollView {
                content.background(GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.size.height, initial: true) { _, new in height = new }
                })
            }
            .scrollIndicators(.never)
            .frame(height: min(max(height, 40), room))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            openedAt = Date()
            store.refreshSoon()
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.missingAccess { AccessCard() }
            section("今天的日程") {
                let today = store.events.filter { $0.start < endOfToday && $0.end > Calendar.current.startOfDay(for: now) }
                if today.isEmpty { Hint("没有安排") }
                ForEach(today) { EventRow(event: $0, now: now) }
            }
            Line()
            let shown = blocks
            if !shown.contains(where: { $0.id != "已完成" }) {
                Hint(store.todos.isEmpty ? "还没有待办" : "都做完了").padding(.top, 4)
            }
            ForEach(shown) { block in
                section(block.id) {
                    ForEach(block.todos) { todo in
                        TodoRow(todo: todo, now: now, inToday: block.id == "今天要做") {
                            editing = editing == todo.id ? nil : todo.id
                        }
                        if editing == todo.id { EditorView(draft: todo) { editing = nil } }
                    }
                }
            }
        }
    }

    private func section<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        let names = folded.components(separatedBy: "\n")
        let isFolded = names.contains(title)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                folded = (isFolded ? names.filter { $0 != title } : names + [title]).joined(separator: "\n")
            } label: {
                HStack {
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(isFolded ? -90 : 0))
                }
                .foregroundStyle(.secondary)
                .padding(EdgeInsets(top: 7, leading: 14, bottom: 3, trailing: 14))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !isFolded { rows() }
        }
    }
}

// MARK: - Rows

private struct EventRow: View {
    let event: DayEvent
    let now: Date

    private var isNow: Bool { !event.allDay && event.start <= now && event.end > now }

    var body: some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(event.color.map { Color(cgColor: $0) } ?? .accentColor)
                .frame(width: 3, height: 16)
                .frame(width: 17)
            Text(event.title).lineLimit(1)
            Spacer(minLength: 4)
            Text(event.allDay ? "全天" : "\(clock(event.start)) – \(clock(event.end))")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(isNow ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .rowFrame()
        .opacity(event.end <= now ? 0.45 : 1)
        .help(event.title)
    }
}

private struct TodoRow: View {
    @EnvironmentObject private var store: Store
    let todo: Todo
    let now: Date
    let inToday: Bool
    let edit: () -> Void
    @State private var hovering = false

    private var isLate: Bool {
        guard let due = todo.due, todo.status == .open else { return false }
        return due < (todo.hasTime ? now : Calendar.current.startOfDay(for: now))
    }

    private var trailing: String {
        var parts: [String] = []
        if !todo.label.contains("其他"), !Rules.plain(todo.text).contains(Rules.plain(todo.label)), !(todo.hasTime && !inToday) {
            parts.append(todo.label)
        }
        if let due = todo.due {
            if !inToday || !Calendar.current.isDate(due, inSameDayAs: now) { parts.append(dayName(due, now: now)) }
            if todo.hasTime { parts.append(clock(due)) }
        }
        return parts.joined(separator: " ")
    }

    var body: some View {
        HStack(spacing: 9) {
            Button { store.mark(todo.id, .done) } label: {
                Image(systemName: todo.status == .done ? "checkmark.circle.fill" : todo.status == .crossed ? "minus.circle" : "circle")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(todo.status == .done ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .frame(width: 17)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(todo.status == .open ? "完成" : "恢复")

            VStack(alignment: .leading, spacing: 1) {
                Text(todo.text)
                    .strikethrough(todo.status == .crossed)
                    .foregroundStyle(todo.status == .open ? .primary : .secondary)
                    .lineLimit(1)
                if let event = todo.event, todo.status == .open {
                    Label(eventLine(event), systemImage: "calendar")
                        .labelStyle(.titleAndIcon)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: edit)

            Text(trailing)
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(isLate ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .fixedSize()
            if hovering, todo.status == .open {
                Button { store.mark(todo.id, .crossed) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 17, height: 17)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("划掉")
            }
        }
        .rowFrame(highlighted: hovering)
        .onHover { hovering = $0 }
        .help(todo.text)
    }

    private func eventLine(_ event: LinkedEvent) -> String {
        let time = event.allDay ? "" : " " + clock(event.start)
        return "\(dayName(event.start, now: now))\(time) \(event.title)"
    }
}

private struct EditorView: View {
    @EnvironmentObject private var store: Store
    @State var draft: Todo
    let close: () -> Void

    private struct Place: Hashable {
        var group: String
        var label: String
    }

    private var place: Binding<Place> {
        Binding(get: { Place(group: draft.group, label: draft.label) },
                set: { draft.group = $0.group; draft.label = $0.label })
    }

    private var date: Binding<Date> {
        Binding(get: { draft.due ?? Date() }, set: { draft.due = $0 })
    }

    private var hasDate: Binding<Bool> {
        Binding(get: { draft.due != nil }, set: { on in
            draft.due = on ? Date() : nil
            draft.hasTime = false
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            TextField("内容", text: $draft.text).textFieldStyle(.roundedBorder)
            Picker("分类", selection: place) {
                ForEach(store.groups, id: \.name) { group in
                    Section(group.name) {
                        ForEach(group.labels, id: \.self) { label in
                            Text("\(group.name) › \(label)").tag(Place(group: group.name, label: label))
                        }
                    }
                }
            }
            .labelsHidden()
            HStack(spacing: 8) {
                Toggle("日期", isOn: hasDate)
                if draft.due != nil {
                    DatePicker("", selection: date, displayedComponents: draft.hasTime ? [.date, .hourAndMinute] : [.date])
                        .labelsHidden()
                    Toggle("时间", isOn: $draft.hasTime)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Spacer()
                Button("取消", action: close)
                Button("好") {
                    if !draft.text.trimmingCharacters(in: .whitespaces).isEmpty { store.update(draft) }
                    close()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.small)
        .padding(9)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .padding(EdgeInsets(top: 2, leading: 9, bottom: 6, trailing: 9))
    }
}

private struct AddRow: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var dictation: Dictation
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 9) {
                ZStack {
                    if store.busy {
                        ProgressView().controlSize(.small).scaleEffect(0.8)
                    } else {
                        Image(systemName: "plus").foregroundStyle(.tertiary)
                    }
                }
                .frame(width: 17, height: 17)
                TextField(dictation.listening ? "在听…" : "添加待办", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...)
                    .onSubmit(submit)
                Button(action: toggleMic) {
                    Image(systemName: dictation.listening ? "stop.circle.fill" : "mic")
                        .foregroundStyle(dictation.listening ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(dictation.listening ? "说完了" : "语音输入")
            }
            if let problem = dictation.problem {
                Text(problem).font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 26)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
        .onChange(of: dictation.text) { _, heard in
            if dictation.listening { draft = heard }
        }
    }

    private func submit() {
        if dictation.listening { return toggleMic() }
        store.add(draft)
        draft = ""
    }

    private func toggleMic() {
        Task {
            if dictation.listening {
                draft = await dictation.stop()
                submit()
            } else {
                await dictation.start(hints: store.groups.flatMap(\.labels))
            }
        }
    }
}

private struct AccessCard: View {
    var body: some View {
        HStack {
            Text("还没允许读取日历或提醒事项。").fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("打开设置") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                    NSWorkspace.shared.open(url)
                }
            }
            .controlSize(.small)
        }
        .padding(9)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .padding(EdgeInsets(top: 3, leading: 9, bottom: 4, trailing: 9))
    }
}

// MARK: - Shared pieces

struct Line: View {
    var body: some View { Divider().padding(.horizontal, 14).padding(.vertical, 4) }
}

struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).foregroundStyle(.secondary).padding(EdgeInsets(top: 3, leading: 14, bottom: 5, trailing: 14))
    }
}

struct RowButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading).rowFrame(highlighted: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

extension View {
    func rowFrame(highlighted: Bool = false) -> some View {
        padding(.horizontal, 9)
            .padding(.vertical, 4)
            .frame(minHeight: 28)
            .background(Color.primary.opacity(highlighted ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .padding(.horizontal, 5)
    }
}

func clock(_ date: Date) -> String {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
}

func dayName(_ date: Date, now: Date) -> String {
    let calendar = Calendar.current
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    switch days {
    case -1: return "昨天"
    case 0: return "今天"
    case 1: return "明天"
    case 2...6: return "周" + ["日", "一", "二", "三", "四", "五", "六"][calendar.component(.weekday, from: date) - 1]
    default: return "\(calendar.component(.month, from: date))/\(calendar.component(.day, from: date))"
    }
}
