import Foundation

extension String {
    func has(_ pattern: String) -> Bool {
        range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func removing(_ pattern: String) -> String {
        replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// The groups of the first match; index 0 is the whole match.
    func captures(_ pattern: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self))
        else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: self).map { String(self[$0]) }
        }
    }

    func allMatches(_ pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: self, range: NSRange(startIndex..., in: self)).compactMap { match in
            Range(match.range, in: self).map { String(self[$0]) }
        }
    }
}

/// Everything that needs no model: splitting, dates, categories and calendar matching.
enum Rules {

    // MARK: Splitting

    static func split(_ text: String) -> [String] {
        let separated = text.replacingOccurrences(
            of: "[。；;\\n]+|[，,、]?\\s*(?:然后|还有|另外)[，,]?", with: "\n", options: .regularExpression)
        let parts = separated.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ，,、。.")) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? [text] : parts
    }

    // MARK: Dates

    private static let numerals = ["一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6,
                                   "七": 7, "八": 8, "九": 9, "十": 10, "十一": 11, "十二": 12]
    private static let weekdays = "日一二三四五六"
    private static let period = "凌晨|上午|早上|中午|下午|晚上|今晚|明晚"

    /// 下午三点 → 下午3点. Leaves 买一点水果 alone.
    static func arabicHours(_ text: String) -> String {
        let after = "(?<=\(period)|天|[周期拜][一二三四五六日])\\s*(十[一二]?|[一二两三四五六七八九])(?=\\s*点)"
        let atStart = "(?<=^|\\s)(十[一二]?|[二两三四五六七八九])(?=\\s*点)"
        for pattern in [after, atStart] {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text),
                  let number = numerals[String(text[range])]
            else { continue }
            return text.replacingCharacters(in: range, with: String(number))
        }
        return text
    }

    static func when(_ raw: String, now: Date = Date()) -> (due: Date, hasTime: Bool)? {
        let calendar = Calendar.current
        let text = arabicHours(raw)
        let today = calendar.startOfDay(for: now)
        func plus(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today) ?? today }

        var day: Date?
        if text.has("大后天") {
            day = plus(3)
        } else if text.has("后天") {
            day = plus(2)
        } else if text.has("明天|明早|明晚|tomorrow") {
            day = plus(1)
        } else if text.has("今天|今晚|今早|tonight|today") {
            day = today
        } else if let found = text.captures("(下个?)?(?:周|星期|礼拜)([一二三四五六日天])"),
                  let character = found[2]?.first,
                  let index = weekdays.firstIndex(of: character == "天" ? "日" : character) {
            let target = weekdays.distance(from: weekdays.startIndex, to: index)
            let current = calendar.component(.weekday, from: today) - 1
            if found[1] != nil {
                day = plus(7 - (current + 6) % 7 + (target + 6) % 7)
            } else {
                day = plus((target - current + 7) % 7)
            }
        } else if let found = text.captures("(\\d{1,2})\\s*月\\s*(\\d{1,2})"),
                  let month = Int(found[1] ?? ""), let date = Int(found[2] ?? "") {
            var parts = calendar.dateComponents([.year], from: today)
            parts.month = month
            parts.day = date
            day = calendar.date(from: parts)
            if let past = day, past < plus(-60) { day = calendar.date(byAdding: .year, value: 1, to: past) }
        } else if let found = text.captures("(\\d{1,2})\\s*[号日](?!内)"), let date = Int(found[1] ?? "") {
            var parts = calendar.dateComponents([.year, .month], from: today)
            parts.day = date
            day = calendar.date(from: parts)
            if let past = day, past < plus(-1) { day = calendar.date(byAdding: .month, value: 1, to: past) }
        }

        var hour: Int?
        var minute = 0
        if let found = text.captures("(?<!\\d)(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)(?![a-z])"), let value = Int(found[1] ?? "") {
            hour = value % 12 + (found[3]?.lowercased() == "pm" ? 12 : 0)
            minute = Int(found[2] ?? "") ?? 0
        } else if let found = text.captures("(\(period))?\\s*(\\d{1,2})\\s*[点:：]\\s*(半|\\d{1,2})?"), var value = Int(found[2] ?? "") {
            let part = found[1] ?? ""
            minute = found[3] == "半" ? 30 : Int(found[3] ?? "") ?? 0
            if ["下午", "晚上", "今晚", "明晚"].contains(part), value < 12 { value += 12 }
            if part == "中午", value < 6 { value += 12 }
            if part.isEmpty, (1...6).contains(value) { value += 12 }   // 三点开会 means the afternoon
            hour = value
        }

        if let hour, hour < 24, minute < 60 {
            let base = day ?? today
            guard let exact = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base) else { return nil }
            if day == nil, exact < now {
                return (calendar.date(byAdding: .day, value: 1, to: exact) ?? exact, true)
            }
            return (exact, true)
        }
        guard let day else { return nil }
        return (day, false)
    }

    /// Drops the date and filler words, which the row already shows on its right.
    static func tidy(_ raw: String) -> String {
        let day = "(?:大后天|后天|明天|明早|明晚|今天|今晚|今早|tomorrow|tonight|today"
            + "|(?:下个?|这个?|本)?(?:周|星期|礼拜)[一二三四五六日天]"
            + "|\\d{1,2}\\s*月\\s*\\d{1,2}\\s*[号日]?|\\d{1,2}\\s*[号日](?!内))"
        let clock = "(?:(?:\(period))?\\s*\\d{1,2}\\s*[点:：]\\s*(?:半|\\d{1,2}分?)?|\\d{1,2}(?::\\d{2})?\\s*(?:am|pm)(?![a-z]))"
        let tail = "\\s*(?:之前|以前|前|截止)?[，,]?\\s*"
        let short = arabicHours(raw)
            .removing("(?:\(day)\\s*(?:\(clock)|\(period))?|\(clock))\(tail)")
            .removing("^(?:我要|我得|记得|提醒我|帮我|然后|还有|另外)+\\s*")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ，,、。"))
        return short.count < 2 ? raw : short
    }

    // MARK: Categories

    /// A course code such as STAC53, or CS101 when the text is about studying.
    static func courseCode(_ text: String) -> String? {
        // At most one space, wherever dictation puts it: STAC53, STA C53, STAC 53.
        if let found = text.captures("(?<![a-z])[a-z]{3}(?:\\s?[a-d]\\d{2}|[a-d]\\s\\d{2})(?!\\d)"), let whole = found[0] {
            return plain(whole).uppercased()
        }
        if text.has(study), let found = text.captures("(?<![a-z])[a-z]{2,4}\\s?\\d{3,4}(?!\\d)"), let whole = found[0] {
            return plain(whole).uppercased()
        }
        return nil
    }

    /// STAC五三 or STAC五十三 → STAC53, the way dictation may write it.
    static func arabicCourse(_ text: String) -> String {
        let digit = "[一二三四五六七八九]"
        let pattern = "(?<![A-Za-z])[A-Z]{3}\\s?[A-D]\\s?(\(digit)[零〇一二三四五六七八九]|\(digit)?十\(digit)?)(?![一二三四五六七八九十])"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else { return text }
        let spoken = String(text[range])
        let number: Int
        if spoken.contains("十") {
            let sides = spoken.components(separatedBy: "十")
            number = (numerals[sides[0]] ?? 1) * 10 + (numerals[sides[1]] ?? 0)
        } else {
            number = spoken.reduce(0) { $0 * 10 + (numerals[String($1)] ?? 0) }
        }
        return arabicCourse(text.replacingCharacters(in: range, with: String(number)))
    }

    private static func words(_ english: String, _ chinese: String) -> String {
        "(?<![a-z])(?:\(english))(?![a-z])|\(chinese)"
    }

    private static let study = words(
        "assignment|homework|quiz|midterm|final|exam|lecture|essay|lab|reading|project|tutorial",
        "作业|考试|复习|预习|网课|论文|报告|上课|课程")

    private static let table: [(pattern: String, group: String, label: String)] = [
        (words("parcel|package|ups|fedex|purolator|pick ?up", "快递|包裹|取件|驿站|丰巢"), "日常事务", "待取快递"),
        (words("email|e-mail|inbox", "邮件|回信"), "工作", "邮件"),
        (words("meeting|standup", "开会|会议|例会"), "工作", "会议"),
        (words("bill|rent|insurance", "账单|缴费|交费|付款|还款|信用卡|房租|保险|话费"), "日常事务", "账单缴费"),
        (words("appointment|booking|dentist", "预约|挂号|理发|牙医"), "日常事务", "预约"),
        (words("licen[cs]e|passport|visa", "办理|申请|续签|驾照|护照|银行|表格|材料|签证"), "日常事务", "办理手续"),
        (words("buy|grocery|groceries|costco|walmart", "买|超市|牛奶|鸡蛋|面包|纸巾|日用品|零食|水果|蔬菜"), "购物清单", "食品日用"),
        (words("gym|run|swim|workout", "健身|跑步|运动|游泳|篮球|羽毛球"), "个人生活", "运动"),
        (study, "学习", ""),
    ]

    static func plain(_ text: String) -> String {
        text.lowercased().removing("\\s")
    }

    /// The nearest real group and label for a pair that may be misspelt or missing.
    static func settle(_ group: String, _ label: String, in groups: [TodoGroup]) -> (group: String, label: String) {
        let home = groups.first { plain($0.name) == plain(group) }
            ?? groups.first { $0.name.contains("日常") } ?? groups.first
        guard let home else { return (group, label) }
        let name = home.labels.first { plain($0) == plain(label) }
            ?? home.labels.first { $0.contains("其他") } ?? home.labels.last ?? "其他"
        return (home.name, name)
    }

    /// Files a todo. A course code not seen before becomes a new label under 学习.
    static func classify(_ text: String, groups: inout [TodoGroup]) -> (group: String, label: String) {
        if let code = courseCode(text) {
            if let known = groups.first(where: { $0.labels.contains(code) }) { return (known.name, code) }
            if let index = groups.firstIndex(where: { $0.name.contains("学习") }) {
                let end = groups[index].labels.firstIndex { $0.contains("其他") } ?? groups[index].labels.endIndex
                groups[index].labels.insert(code, at: end)
                return (groups[index].name, code)
            }
        }
        let flat = plain(text)
        for group in groups {
            for label in group.labels where label.count > 1 && !label.contains("其他") && flat.contains(plain(label)) {
                return (group.name, label)
            }
        }
        for row in table where text.has(row.pattern) && groups.contains(where: { $0.name == row.group }) {
            return settle(row.group, row.label, in: groups)
        }
        return settle("", "", in: groups)
    }

    // MARK: Calendar matching

    private static let deadline = words(
        "due|deadline|assignment|quiz|exam|midterm|final|test|presentation|appointment",
        "截止|提交|考试|答辩|预约|牙医")

    static func isDeadline(_ title: String) -> Bool { title.has(deadline) }

    /// English words, and Chinese text cut into pairs of characters.
    static func tokens(_ text: String) -> Set<String> {
        var result = Set<String>()
        for run in text.lowercased().allMatches("[a-z]{3,}|[\\u4e00-\\u9fff]{2,}") {
            let characters = Array(run)
            if characters[0].isASCII {
                result.insert(run)
            } else {
                for index in 0..<(characters.count - 1) { result.insert(String(characters[index...(index + 1)])) }
            }
        }
        return result
    }

    /// The upcoming event a todo is about: same course (deadlines first), or mostly the same words.
    static func match(_ todo: Todo, in events: [DayEvent], now: Date = Date()) -> DayEvent? {
        let upcoming = events.filter { $0.end > now }
        let filed = todo.label.has("^[a-z]{2,4}\\d{2,4}$") ? todo.label : nil
        if let code = courseCode(todo.text) ?? filed {
            let same = upcoming.filter { plain($0.title).contains(plain(code)) }
            return same.first { isDeadline($0.title) } ?? same.first
        }
        let mine = tokens(todo.text)
        return upcoming.first { event in
            let theirs = tokens(event.title)
            return !theirs.isEmpty && Double(mine.intersection(theirs).count) >= Double(theirs.count) / 2
        }
    }
}
