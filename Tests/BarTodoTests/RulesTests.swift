import XCTest
@testable import BarTodo

final class RulesTests: XCTestCase {
    /// Friday 4 December 2026, 13:30
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 13, minute: 30))!

    private func stamp(_ text: String) -> String? {
        guard let when = Rules.when(text, now: now) else { return nil }
        let parts = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: when.due)
        let day = "\(parts.month!)-\(parts.day!)"
        return when.hasTime ? day + String(format: " %02d:%02d", parts.hour!, parts.minute!) : day
    }

    func testDates() {
        XCTAssertEqual(stamp("明天下午三点去驿站取快递"), "12-5 15:00")
        XCTAssertEqual(stamp("下周三交 STAC53 作业"), "12-9")
        XCTAssertEqual(stamp("周五三点半开会"), "12-4 15:30")
        XCTAssertEqual(stamp("今晚十一点交 lab"), "12-4 23:00")
        XCTAssertEqual(stamp("12月10日 下午2点半 牙医"), "12-10 14:30")
        XCTAssertEqual(stamp("15号还信用卡"), "12-15")
        XCTAssertEqual(stamp("call mom tomorrow 5pm"), "12-5 17:00")
        XCTAssertEqual(stamp("上午9点 office hour"), "12-5 09:00")
        XCTAssertNil(stamp("买一点水果"))
    }

    func testTidy() {
        XCTAssertEqual(Rules.tidy("明天下午三点去驿站取快递"), "去驿站取快递")
        XCTAssertEqual(Rules.tidy("周五前交 STAC53 作业"), "交 STAC53 作业")
        XCTAssertEqual(Rules.tidy("买一点水果"), "买一点水果")
        XCTAssertEqual(Rules.tidy("整理下午茶清单"), "整理下午茶清单")
    }

    func testSplit() {
        XCTAssertEqual(Rules.split("明天取快递，然后买牛奶。周五交作业"), ["明天取快递", "买牛奶", "周五交作业"])
    }

    func testClassify() {
        var groups = TodoGroup.defaults
        XCTAssertEqual(Rules.classify("交 stac 53 作业", groups: &groups).label, "STAC53")
        XCTAssertEqual(groups[0].labels, ["STAC53", "其他学习"])
        XCTAssertEqual(Rules.classify("去驿站取包裹", groups: &groups).label, "待取快递")
        XCTAssertEqual(Rules.classify("买牛奶", groups: &groups).group, "购物清单")
        XCTAssertEqual(Rules.classify("clean up groups", groups: &groups).label, "其他")
        XCTAssertNil(Rules.courseCode("买 SSD 1000"))
        XCTAssertEqual(Rules.arabicCourse("提交STAC五三作业"), "提交STAC53作业")
        XCTAssertEqual(Rules.arabicCourse("STAC五十三和 MAT B四一"), "STAC53和 MAT B41")
        XCTAssertEqual(Rules.arabicCourse("send 二十封邮件，周五三点开会"), "send 二十封邮件，周五三点开会")
    }

    func testMatch() {
        func event(_ title: String, _ hours: Double) -> DayEvent {
            DayEvent(id: title, title: title, start: now.addingTimeInterval(hours * 3600),
                     end: now.addingTimeInterval(hours * 3600 + 3600), allDay: false)
        }
        let events = [event("STAC53 Lecture", 2), event("牙医", 5), event("STAC53 A4 due", 30)]
        XCTAssertEqual(Rules.match(Todo(text: "交 STAC53 作业"), in: events, now: now)?.title, "STAC53 A4 due")
        XCTAssertEqual(Rules.match(Todo(text: "带医保卡去看牙医"), in: events, now: now)?.title, "牙医")
        XCTAssertNil(Rules.match(Todo(text: "买牛奶"), in: events, now: now))
    }

    func testModelReply() {
        let reply = "好的：[{\"text\":\"明天取快递\",\"place\":\"日常事务 › 待取快递\"},{\"text\":\"完全无关\"}]"
        XCTAssertEqual(Brain.parse(reply, original: "明天取快递")?.map(\.text), ["明天取快递"])
        XCTAssertEqual(Brain.parse(reply, original: "明天取快递")?.first?.label, "待取快递")
        XCTAssertNil(Brain.parse("抱歉", original: "明天取快递"))
        XCTAssertNil(Brain.parse("[{\"text\":\"邮件 Prof Lee\"}]", original: "buy eggs tomorrow and email Prof Lee"))
    }
}
