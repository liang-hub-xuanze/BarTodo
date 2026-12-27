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
        /// "学习 › STAC53", one of the choices the model was given.
        var place: String?

        var group: String? { place?.components(separatedBy: Brain.arrow).first }
        var label: String? { place?.components(separatedBy: Brain.arrow).last }
    }

    private static let arrow = " › "

    static var isReady: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    static func sort(_ text: String, groups: [TodoGroup]) async -> [Item]? {
        #if canImport(FoundationModels)
        guard #available(macOS 26.0, *), isReady else { return nil }
        let instructions = """
            你把用户说的话整理成待办清单。
            1. 话里有几件事就拆成几条，一件都不能漏，也不要增加用户没说的事。
            2. 输入来自语音识别，按意思改正同音错字，其余保留原话，不要翻译。
            3. text 必须保留原话里的日期和时间词，例如“明天下午三点”“周五前”。
            4. place 选最贴切的分类。
            """
        let places = groups.flatMap { group in group.labels.map { group.name + arrow + $0 } }
        let item = DynamicGenerationSchema(name: "Item", properties: [
            .init(name: "text", schema: DynamicGenerationSchema(type: String.self)),
            .init(name: "place", schema: DynamicGenerationSchema(name: "Place", anyOf: places)),
        ])
        do {
            let schema = try GenerationSchema(root: DynamicGenerationSchema(arrayOf: item), dependencies: [])
            let session = LanguageModelSession(instructions: instructions)
            let reply = try await session.respond(to: text, schema: schema).content.jsonString
            return parse(reply, original: text)
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    /// Reads the reply, and drops it when it no longer resembles what was said or leaves part of it out.
    static func parse(_ reply: String, original: String) -> [Item]? {
        guard let start = reply.firstIndex(of: "["), let end = reply.lastIndex(of: "]"), start < end,
              let items = try? JSONDecoder().decode([Item].self, from: Data(reply[start...end].utf8))
        else { return nil }
        let said = Rules.tokens(original)
        let kept = items.filter { item in
            !item.text.isEmpty && (said.isEmpty || !Rules.tokens(item.text).isDisjoint(with: said))
        }
        let covered = kept.reduce(into: Set<String>()) { $0.formUnion(Rules.tokens($1.text)) }
        let complete = Rules.split(original).allSatisfy { part in
            let words = Rules.tokens(part)
            return words.intersection(covered).count * 2 >= words.count
        }
        return kept.isEmpty || kept.count > 10 || !complete ? nil : kept
    }
}
