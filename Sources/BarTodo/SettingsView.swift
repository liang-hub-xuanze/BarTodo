import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    let close: () -> Void
    @State private var groups = ""
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                store.setGroups(from: groups)
                close()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    Text("设置").fontWeight(.semibold)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Line()

            if !store.calendars.isEmpty {
                title("显示的日历")
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(store.calendars, id: \.self) { name in row(name, isOn: visible(name)) }
                    }
                }
                .frame(height: min(CGFloat(store.calendars.count) * 28, 140))
                Line()
            }

            title("提醒事项")
            row("导入没完成的提醒", isOn: $store.preferences.importReminders)
            row("新待办也存到提醒事项", isOn: $store.preferences.saveToReminders)
            Line()

            title("分类")
            TextEditor(text: $groups)
                .scrollContentBackground(.hidden)
                .padding(5)
                .frame(height: 112)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 14)
                .padding(.top, 2)
            Text("一行一个大类，冒号后面是小类。新课号会自动加到「学习」里。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(EdgeInsets(top: 4, leading: 14, bottom: 3, trailing: 14))
            Line()

            row("登录时打开", isOn: $atLogin)
                .onChange(of: atLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        atLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            Text(Brain.isReady ? "正在用这台 Mac 上的 Apple 智能整理待办。" : "Apple 智能不可用，正在用内置规则整理待办。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(EdgeInsets(top: 3, leading: 14, bottom: 3, trailing: 14))
            Line()
            RowButton(title: "退出") { NSApplication.shared.terminate(nil) }
        }
        .onAppear { groups = store.groupsText }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(EdgeInsets(top: 5, leading: 14, bottom: 3, trailing: 14))
    }

    private func row(_ name: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(name).lineLimit(1)
            Spacer()
            Toggle(name, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
        .rowFrame()
    }

    private func visible(_ name: String) -> Binding<Bool> {
        Binding(get: { !store.preferences.hiddenCalendars.contains(name) }, set: { on in
            var hidden = store.preferences.hiddenCalendars
            if on { hidden.remove(name) } else { hidden.insert(name) }
            store.preferences.hiddenCalendars = hidden
        })
    }
}
