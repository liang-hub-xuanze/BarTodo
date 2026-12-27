<img src="Resources/icon.png" width="96" alt="">

# BarTodo 菜单栏待办

点一下菜单栏图标，弹出一小块系统原生的毛玻璃，上面是今天的日程和要做的事。用 SwiftUI 写成，没有第三方依赖。

*A small, native macOS menu bar panel with today's schedule and your todos. [English below](#english).*

## 功能

- **一句话记几件事**：「明天下午三点取快递，然后周五前交 STAC53 作业」会变成两条，日期和分类都填好。
- **自动分类**：大类下面有小类，都可以改。说到新课号会自动加进「学习」。
- **对上日程**：待办和未来 15 天的日历比对，对上的日程写在那条下面。
- **提醒事项**：导入没完成的提醒，在任何一边勾掉都会同步。也可以把新待办存进提醒事项，这样 iPhone 上也能看到。
- **语音输入**：点麦克风说话，再点一下停止。

## 安装

需要 macOS 14 或更新的系统，以及苹果的命令行工具（没装的话脚本会提示安装，不需要完整的 Xcode）。

```bash
bash build.sh
```

应用会装到 `~/Applications/BarTodo.app` 并打开，图标在菜单栏，不在程序坞。

## 隐私

- 待办存在本机的 `~/Library/Application Support/BarTodo/todos.json`，应用自己没有服务器，也不发任何网络请求。
- 分类用本机的 Apple 智能（macOS 26 或更新，且已开启）。没有的话用内置规则。
- 语音用系统的语音识别，按系统设置，录音可能会发给苹果处理。

## 代码结构

| 文件 | 作用 |
|---|---|
| `Rules.swift` | 拆句、日期、分类、对日程的规则 |
| `Brain.swift` | 用本机 Apple 智能改错字、拆分和分类 |
| `CalendarService.swift` | 通过 EventKit 读日历和提醒事项 |
| `Dictation.swift` | 语音输入 |
| `Store.swift` | 数据和同步 |
| `PanelView.swift`、`SettingsView.swift` | 界面 |

测试：`swift test`（需要完整的 Xcode，或者用仓库里的 GitHub Actions）。

---

## English

- **Several todos in one sentence**, split, dated and filed automatically.
- **Calendar matching** against the next 15 days, shown under each todo.
- **Reminders sync**: imports open reminders; ticking one off works in both directions.
- **Voice input** through the system speech recogniser.

Needs macOS 14+ and Apple's command line tools. Run `bash build.sh`; the app is installed to `~/Applications` and appears in the menu bar. The interface and the date rules are mainly Chinese for now.

Todos stay on your Mac. Sorting uses Apple's on-device model when available (macOS 26+ with Apple Intelligence) and built-in rules otherwise. Speech may be processed by Apple, depending on your system settings.

## License

[MIT](LICENSE)

Built with the help of Claude.
