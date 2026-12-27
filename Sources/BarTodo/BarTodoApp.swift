import SwiftUI

@main
struct BarTodoApp: App {
    @StateObject private var store = Store()
    @StateObject private var dictation = Dictation()

    var body: some Scene {
        // The window style is the same glass panel the system's own menu bar items use.
        MenuBarExtra("待办", systemImage: "checkmark.circle") {
            PanelView()
                .environmentObject(store)
                .environmentObject(dictation)
        }
        .menuBarExtraStyle(.window)
    }
}
