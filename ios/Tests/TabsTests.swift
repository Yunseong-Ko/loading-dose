import SwiftUI
import XCTest
@testable import Omogi

@MainActor final class TabsTests: XCTestCase {
    private func folder() -> URL { return FileManager.default.temporaryDirectory.appendingPathComponent("omogi-test-" + UUID().uuidString, isDirectory: true) }
    private func started(_ f: URL) -> AppModel {
        let m = AppModel(session: QuizSession(folder: f))
        m.acceptNotice()
        return m
    }

    func testTexts() {
        XCTAssertEqual([nil, 0, 3].map(dueText), ["곧 다시", "오늘 다시", "3일 뒤"])
        XCTAssertEqual(dayText("2026-12-22", log: [10, 4], places: [9, 5]), "12월 22일 · 14문제 (위젯 9 · 앱 5)")
        XCTAssertEqual(dayText("2026-01-03", log: [], places: []), "1월 3일 · 0문제")
    }
    func testCalendarEndsThisWeek() {
        let now = ISO8601DateFormatter().date(from: "2026-12-22T12:00:00+09:00")!      // 화요일
        let weeks = calendarWeeks(18, now: now)
        XCTAssertEqual(weeks.count, 18)
        XCTAssertTrue(weeks.allSatisfy { $0.count == 7 })
        XCTAssertEqual(weeks[17].compactMap { $0 }, ["2026-12-20", "2026-12-21", "2026-12-22"], "이번 주는 일요일부터 오늘까지")
        XCTAssertEqual(weeks[0][0], "2026-08-23")
    }
    func testBuyAndWearReachesWidget() {
        let f = folder(), m = started(f)
        m.edit { _, w in w.debugGrant(50) }
        XCTAssertTrue(m.buyAndWear("scarf"))
        XCTAssertEqual(m.snap.wear, [0])
        XCTAssertEqual(QuizSession(folder: f).current().wear, [0])
        XCTAssertEqual(Wardrobe.shared.minis, 0)
    }
    func testCannotBuyWithTooFew() {
        let m = started(folder())
        m.edit { _, w in w.debugGrant(49) }
        XCTAssertFalse(m.buyAndWear("scarf"))
        XCTAssertEqual(Wardrobe.shared.minis, 49)
        XCTAssertEqual(m.snap.wear, [])
        XCTAssertEqual(itemState(Wardrobe.items[0], in: Wardrobe.shared), .short(1))
    }
    func testItemStates() {
        let m = started(folder()), w = Wardrobe.shared
        m.edit { _, w in w.debugGrant(60) }
        XCTAssertEqual(itemState(Wardrobe.items[0], in: w), .canBuy)
        XCTAssertTrue(m.buyAndWear("scarf"))
        XCTAssertEqual(itemState(Wardrobe.items[0], in: w), .worn)
        m.edit { _, w in w.toggleWear("scarf") }
        XCTAssertEqual(itemState(Wardrobe.items[0], in: w), .owned)
        XCTAssertEqual(itemState(w.item("crown")!, in: w), .locked("문제 2,820개를 모두 한 번씩 풀면 받아요 (지금 0개)"))
        XCTAssertEqual(itemState(Wardrobe.badges[0], in: w), .locked("해부학에서 100문제를 맞히면 받아요 (지금 0문제)"))
    }

    func testPictures() {
        let m = started(folder())
        XCTAssertTrue(Pictures.screen(WrongView().environmentObject(m), "app-wrong-empty"))
        m.edit { d, w in
            for (i, c) in d.cards.prefix(40).enumerated() { d.record(c, correct: i % 3 != 0) }
            w.debugGrant(400)
        }
        XCTAssertTrue(m.buyAndWear("scarf"))
        XCTAssertTrue(m.buyAndWear("straw"))
        XCTAssertTrue(Pictures.screen(WrongView().environmentObject(m), "app-wrong"))
        XCTAssertTrue(Pictures.screen(StatsView().environmentObject(m), "app-stats", size: CGSize(width: 375, height: 1100)))
        XCTAssertTrue(Pictures.screen(WardrobeView().environmentObject(m), "app-wardrobe", size: CGSize(width: 375, height: 1100)))
    }
}
