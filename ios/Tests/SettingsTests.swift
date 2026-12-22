import SwiftUI
import XCTest
@testable import Omogi

@MainActor final class SettingsTests: XCTestCase {
    private func started() -> AppModel {
        let m = AppModel(session: tempSession())
        m.acceptNotice()
        return m
    }
    func testLastTopicCannotBeTurnedOff() {
        let m = started(), topics = m.session.deck.packTopics.map { $0.name }
        for t in topics.dropLast() { XCTAssertTrue(m.toggleTopic(t), t) }
        XCTAssertEqual(m.session.deck.packOff.count, topics.count - 1)
        XCTAssertFalse(m.toggleTopic(topics.last!))
        XCTAssertFalse(m.session.deck.packOff.contains(topics.last!))
        XCTAssertGreaterThan(m.session.deck.packCount, 0)
        XCTAssertEqual(m.snap.topic, topics.last!)
        XCTAssertTrue(m.toggleTopic(topics[0]), "끈 과목은 다시 켤 수 있다")
        XCTAssertTrue(m.toggleTopic(topics.last!), "다른 과목이 켜져 있으면 끌 수 있다")
    }
    func testEraseKeepsSettings() {
        let m = started(), topic = m.session.deck.packTopics[0].name
        m.edit { d, w in w.debugGrant(60); d.dailyGoal = 50; Reminder.set(on: true, minutes: 600) }
        XCTAssertTrue(m.toggleTopic(topic))
        m.answer(true)
        XCTAssertTrue(m.eraseAll())
        XCTAssertEqual(m.snap.goal, 50)
        XCTAssertEqual(m.session.deck.packOff, [topic])
        XCTAssertTrue(Reminder.isOn)
        XCTAssertEqual(Wardrobe.shared.minis, 0)
        XCTAssertEqual(m.snap.doneToday, 0)
        XCTAssertEqual(m.snap.mode, .question)
    }
    func testLinksHiddenWhenEmpty() {
        XCTAssertNil(AppLinks.privacy(""))
        XCTAssertNil(AppLinks.contact(""))
        XCTAssertEqual(AppLinks.privacy("https://example.com/p")?.absoluteString, "https://example.com/p")
        XCTAssertEqual(AppLinks.contact("hi@example.com")?.absoluteString, "mailto:hi@example.com")
    }
    /// 앱과 위젯 양쪽에 개인정보 매니페스트가 들어 있는지
    func testPrivacyManifests() throws {
        let widget = Bundle.main.builtInPlugInsURL!.appendingPathComponent("OmogiWidget.appex")
        for b in [Bundle.main, try XCTUnwrap(Bundle(url: widget))] {
            let url = try XCTUnwrap(b.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"), b.bundlePath)
            let d = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
            XCTAssertEqual(d["NSPrivacyTracking"] as? Bool, false)
            XCTAssertEqual((d["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)
        }
    }
    func testPictures() {
        XCTAssertTrue(Pictures.screen(SettingsView().environmentObject(started()), "app-settings", size: CGSize(width: 375, height: 1800)))
    }
}
