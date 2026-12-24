import XCTest
@testable import Omogi

final class ReminderTests: XCTestCase {
    private let cal = Calendar.current
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 22) -> Date { return cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }
    private func days(_ from: Int) -> [Date] { return (0..<7).map { at(21, day: from + $0) } }

    func testDatesBeforeGoal() { XCTAssertEqual(Reminder.dates(now: at(20), hour: 21, minute: 0, metToday: false), days(22)) }
    func testDatesAfterGoal() { XCTAssertEqual(Reminder.dates(now: at(20), hour: 21, minute: 0, metToday: true), days(23)) }
    func testDatesWhenTimePassed() {
        XCTAssertEqual(Reminder.dates(now: at(22), hour: 21, minute: 0, metToday: false), days(23))
        XCTAssertEqual(Reminder.dates(now: at(21), hour: 21, minute: 0, metToday: false), days(23))
    }
    func testPlanFollowsRecords() {
        let s = tempSession()
        XCTAssertEqual(Reminder.plan(s, now: at(20)), [], "처음에는 꺼져 있다")
        XCTAssertTrue(s.edit { _, _ in Reminder.set(on: true, minutes: 7 * 60 + 30) })
        let p = Reminder.plan(s, now: at(6))
        XCTAssertEqual(p?.first, at(7, 30))
        XCTAssertEqual(p?.count, 7)
        XCTAssertTrue(s.edit { d, _ in d.dailyGoal = 10; for c in d.cards.prefix(10) { d.record(c, correct: true) } })
        XCTAssertEqual(Reminder.plan(s, now: at(6))?.first, at(7, 30, day: 23), "목표를 채운 날은 알리지 않는다")
    }
    func testSettingsRead() {
        let s = tempSession()
        _ = s.current()
        XCTAssertFalse(Reminder.isOn)
        XCTAssertEqual(Reminder.minutes, 21 * 60)
        XCTAssertTrue(s.edit { _, _ in Reminder.set(on: true, minutes: 0) })
        XCTAssertTrue(Reminder.isOn)
        XCTAssertEqual(Reminder.minutes, 0, "자정도 고를 수 있다")
    }
}
