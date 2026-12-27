import CoreGraphics
import Foundation

struct Todo: Codable, Identifiable, Equatable {
    enum Status: Int, Codable { case open, done, crossed }

    var id = UUID()
    var text: String
    var group = ""
    var label = ""
    var due: Date?
    var hasTime = false
    var status = Status.open
    var created = Date()
    var closed: Date?
    var event: LinkedEvent?
    var reminder: LinkedReminder?

    var sortDue: Date { due ?? Date.distantFuture }
    var closedAt: Date { closed ?? Date.distantPast }
}

/// The calendar event a todo was matched to.
struct LinkedEvent: Codable, Equatable {
    var title: String
    var start: Date
    var allDay: Bool
}

/// The reminder a todo mirrors, as it looked when last read.
struct LinkedReminder: Codable, Equatable {
    var id: String
    var title: String
    var due: Date?
    var hasTime = false
}

struct TodoGroup: Codable, Equatable {
    var name: String
    var labels: [String]

    static let defaults = [
        TodoGroup(name: "学习", labels: ["其他学习"]),
        TodoGroup(name: "工作", labels: ["会议", "邮件", "其他工作"]),
        TodoGroup(name: "日常事务", labels: ["待取快递", "办理手续", "账单缴费", "预约", "其他"]),
        TodoGroup(name: "购物清单", labels: ["食品日用", "数码电子", "衣物", "其他"]),
        TodoGroup(name: "个人生活", labels: ["运动", "社交", "其他"]),
    ]
}

struct Preferences: Codable, Equatable {
    var hiddenCalendars: Set<String> = []
    var importReminders = true
    var saveToReminders = false
}

struct SavedState: Codable {
    var todos: [Todo] = []
    var groups = TodoGroup.defaults
    var preferences = Preferences()
}

/// One calendar event. Never written to disk.
struct DayEvent: Identifiable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var color: CGColor?
}
