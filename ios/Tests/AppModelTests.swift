import SwiftUI
import XCTest
@testable import Omogi

@MainActor final class AppModelTests: XCTestCase {
    private func folder() -> URL { return FileManager.default.temporaryDirectory.appendingPathComponent("omogi-test-" + UUID().uuidString, isDirectory: true) }
    private func started(_ f: URL) -> AppModel {
        let m = AppModel(session: QuizSession(folder: f))
        m.acceptNotice()
        return m
    }

    func testWidgetAnswerShowsUpOnRefresh() {
        let f = folder(), m = started(f)
        let widget = QuizSession(folder: f)
        let seen = widget.current()
        XCTAssertEqual(seen, m.snap)
        _ = widget.answer(seen.answer, ticket: seen.ticket, place: .widget)
        XCTAssertEqual(m.snap.mode, .question)
        m.refresh()
        XCTAssertEqual(m.snap.mode, .answered(correct: true))
        XCTAssertEqual(m.snap.doneToday, 1)
    }
    func testDoubleTapCountsOnce() {
        let m = started(folder())
        m.answer(true); m.answer(false)
        XCTAssertEqual(m.snap.doneToday, 1)
        XCTAssertEqual(m.session.placeLog(), [Wardrobe.today(): [0, 1]])
        let ticket = m.snap.ticket
        m.next()
        XCTAssertEqual(m.snap.mode, .question)
        XCTAssertNotEqual(m.snap.ticket, ticket)
    }
    func testLinkOpensQuizTab() {
        let m = started(folder())
        m.tab = .wardrobe
        m.open(URL(string: "https://example.com/question")!)
        XCTAssertEqual(m.tab, .wardrobe)
        m.open(URL(string: "omogi://question")!)
        XCTAssertEqual(m.tab, .quiz)
    }
    func testNoticeGate() {
        let m = AppModel(session: QuizSession(folder: folder()))
        XCTAssertEqual(m.snap.mode, .needsNotice)
        XCTAssertTrue(m.welcoming)
        m.acceptNotice()
        XCTAssertEqual(m.snap.mode, .question)
        XCTAssertTrue(m.welcoming, "안내를 확인해도 위젯 놓는 법까지는 보여 준다")
        m.finishWelcome()
        XCTAssertFalse(m.welcoming)
    }
    func testNoWelcomeSecondTime() {
        let f = folder()
        started(f).finishWelcome()
        XCTAssertFalse(AppModel(session: QuizSession(folder: f)).welcoming)
    }
    func testEditRefreshes() {
        let m = started(folder())
        m.edit { d, _ in d.dailyGoal = 50 }
        XCTAssertEqual(m.snap.goal, 50)
    }
    func testEarnedText() {
        var s = QuizSnapshot.sample
        XCTAssertNil(s.earnedText)
        s.mode = .answered(correct: true); s.earned = 11
        XCTAssertEqual(s.earnedText, "꼬마 뱁새 +11")
        s.mode = .answered(correct: false); s.earned = 0
        XCTAssertNil(s.earnedText)
    }

    func testPictures() {
        for page in 0..<3 { XCTAssertTrue(Pictures.screen(WelcomeView(page: page).environmentObject(started(folder())), "app-welcome-\(page + 1)")) }
        let m = started(folder())
        XCTAssertTrue(Pictures.screen(QuizView().environmentObject(m), "app-question"))
        m.answer(!m.snap.answer)
        XCTAssertTrue(Pictures.screen(QuizView().environmentObject(m), "app-answer"))
        XCTAssertTrue(Pictures.screen(QuizView().environmentObject(m).environment(\.dynamicTypeSize, .accessibility3), "app-answer-bigtext"))
    }
}

extension Pictures {
    /// 스크롤이나 탭이 있는 앱 화면은 진짜 창에 띄워 찍는다.
    @MainActor static func screen<V: View>(_ view: V, _ name: String, size: CGSize = CGSize(width: 375, height: 667)) -> Bool {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return false }
        let w = UIWindow(windowScene: scene)
        w.frame = CGRect(origin: .zero, size: size)
        w.rootViewController = UIHostingController(rootView: view)
        w.makeKeyAndVisible()
        w.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let png = UIGraphicsImageRenderer(bounds: w.bounds).pngData { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        w.isHidden = true
        do { try png.write(to: folder.appendingPathComponent(name + ".png")); return true } catch { return false }
    }
}
