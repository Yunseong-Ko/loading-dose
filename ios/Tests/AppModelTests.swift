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
    /// 화면이 읽는 기록은 화면과 같은 스레드에서만 바뀌어야 한다. 뒤에서 몰래 다시 읽으면 앱이 죽을 수 있다.
    func testRecordsNeverChangeBehindTheScreen() {
        let f = folder(), m = started(f), widget = QuizSession(folder: f)
        for round in 0..<30 {
            m.refresh()
            let shown = m.session.deck.dayLog
            let q = widget.current()
            _ = widget.answer(true, ticket: q.ticket, place: .widget)
            _ = widget.next(ticket: q.ticket)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            guard m.session.deck.dayLog == shown else { return XCTFail("\(round)번째: 화면이 부르지 않았는데 기록이 바뀜") }
        }
    }
    /// "앱을 열면 이어져요"에 멈춰 있던 위젯은 앱을 열면 바로 다시 그려져야 한다.
    func testOpeningAppRedrawsWidget() {
        var redraws = 0
        let m = AppModel(session: QuizSession(folder: folder()), redrawWidgets: { redraws += 1 })
        m.refresh()
        XCTAssertEqual(redraws, 1)
        m.acceptNotice()
        XCTAssertEqual(redraws, 2)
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
    func testLinkClosesSettings() {
        let m = started(folder())
        m.settings = true
        m.open(URL(string: "https://example.com/question")!)
        XCTAssertTrue(m.settings)
        m.open(URL(string: "omogi://question")!)
        XCTAssertFalse(m.settings, "위젯을 누르면 설정 창이 문제를 가리지 않는다")
    }
    /// 앱을 켜 둔 채 자정을 넘기면 "오늘 푼 문제"가 바로 바뀌어야 한다.
    func testNewDayRefreshes() {
        let f = folder(), m = started(f), widget = QuizSession(folder: f)
        let q = widget.current()
        _ = widget.answer(true, ticket: q.ticket, place: .widget)
        XCTAssertEqual(m.snap.doneToday, 0)
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(m.snap.doneToday, 1, "날짜가 바뀌었다는 알림에 기록을 새로 읽는다")
    }
    func testFlagAndUnflag() {
        var redraws = 0
        let m = AppModel(session: QuizSession(folder: folder()), redrawWidgets: { redraws += 1 })
        m.acceptNotice()
        m.toggleFlag()
        XCTAssertFalse(m.snap.flagged, "답하기 전에는 표시할 수 없다")
        m.answer(true)
        let shown = m.snap
        m.toggleFlag()
        XCTAssertTrue(m.snap.flagged)
        XCTAssertEqual(m.snap.ticket, shown.ticket)
        XCTAssertEqual(m.session.deck.flaggedCards.map { $0.q }, [shown.q])
        m.toggleFlag()
        XCTAssertEqual(m.snap, shown)
        XCTAssertTrue(m.session.deck.flaggedCards.isEmpty)
    }
    /// 위젯에서 이미 다음 문제로 넘어갔어도, 표시는 화면에 보이던 문항에 붙어야 한다.
    func testFlagGoesToTheQuestionOnScreen() {
        let f = folder(), m = started(f), widget = QuizSession(folder: f)
        m.answer(true)
        let shown = m.snap
        _ = widget.next(ticket: shown.ticket)
        m.toggleFlag()
        XCTAssertEqual(m.session.deck.flaggedCards.map { $0.q }, [shown.q])
        XCTAssertNotEqual(m.snap.ticket, shown.ticket)
    }
    func testFlaggedListText() {
        let d = started(folder()).session.deck, two = Array(d.cards.prefix(2))
        XCTAssertEqual(FlaggedList.text(two, version: "1.2"), """
        Omogi 1.2 · 이상하다고 표시한 문항 2개

        1. [\(two[0].topic)] \(two[0].q)
        앱의 답: \(two[0].a ? "O" : "X") · \(two[0].why)

        2. [\(two[1].topic)] \(two[1].q)
        앱의 답: \(two[1].a ? "O" : "X") · \(two[1].why)
        """)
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
        m.toggleFlag()
        XCTAssertTrue(Pictures.screen(QuizView().environmentObject(m), "app-answer-flagged"))
        XCTAssertTrue(Pictures.screen(NavigationStack { FlaggedView() }.environmentObject(m), "app-flagged"))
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
