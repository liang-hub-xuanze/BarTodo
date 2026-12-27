import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device model (macOS 26 with Apple Intelligence on). It repairs misheard words, splits a
/// sentence into separate todos and files them. Dates stay with `Rules`, which is better at arithmetic.
/// Without the model the app runs on `Rules` alone.
enum Brain {
    struct Item: Decodable {
        var text: String
        var group: String?
        var label: String?
    }

    static var isReady: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    static func sort(_ text: String, groups: [TodoGroup]) async -> [Item]? {
        #if canImport(FoundationModels)
        guard #available(macOS 26.0, *), isReady else { return nil }
        let table = groups.map { "\($0.name)：\($0.labels.joined(separator: "、"))" }.joined(separator: "\n")
        let instructions = """
            你把用户说的话整理成待办清单，只输出 JSON 数组，不要别的文字。
            每件事一条：{"text":"…","group":"…","label":"…"}
            规则：
            1. 话里有几件事就拆成几条，不要增加用户没说的事。
            2. 输入来自语音识别，按意思改正同音错字，其余保留原话。
            3. text 必须保留原话里的日期和时间词，例如“明天下午三点”“周五前”。
            4. group 和 label 从下面的分类表里原样选，冒号前是 group，后面是 label。
            分类表：
            \(table)
            """
        do {
            let session = LanguageModelSession(instructions: instructions)
            let reply = try await session.respond(to: text).content
            return parse(reply, original: text)
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    /// Reads the reply, and drops it when it no longer resembles what was said.
    static func parse(_ reply: String, original: String) -> [Item]? {
        guard let start = reply.firstIndex(of: "["), let end = reply.lastIndex(of: "]"), start < end,
              let items = try? JSONDecoder().decode([Item].self, from: Data(reply[start...end].utf8))
        else { return nil }
        let said = Rules.tokens(original)
        let kept = items.filter { item in
            !item.text.isEmpty && (said.isEmpty || !Rules.tokens(item.text).isDisjoint(with: said))
        }
        return kept.isEmpty || kept.count > 10 ? nil : kept
    }
}
