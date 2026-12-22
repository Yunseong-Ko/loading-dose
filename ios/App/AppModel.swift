// 앱 화면들이 같이 보는 상태. 기록은 QuizSession 으로만 바꾸고, 바꾼 뒤에는 위젯도 새로 그린다.
import SwiftUI
import WidgetKit

@MainActor final class AppModel: ObservableObject {
    enum Tab { case quiz, wrong, stats, wardrobe }

    let session: QuizSession
    @Published var tab = Tab.quiz
    @Published private(set) var snap: QuizSnapshot
    /// 첫 실행 안내를 보여 주는 중인지
    @Published private(set) var welcoming: Bool

    init(session: QuizSession = .shared) {
        self.session = session
        let s = session.current()
        snap = s
        welcoming = s.mode == .needsNotice
    }

    private func show(_ s: QuizSnapshot) {
        snap = s                          // 같은 값이어도 화면은 다시 그린다 (기록·옷장 탭이 새로 읽은 기록을 본다)
        if s.mode == .needsNotice { welcoming = true }
    }
    private func changed(_ s: QuizSnapshot) {
        show(s)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func refresh() { show(session.current()) }
    func answer(_ choice: Bool) { changed(session.answer(choice, ticket: snap.ticket, place: .app)) }
    func next() { changed(session.next(ticket: snap.ticket)) }
    func acceptNotice() { changed(session.acceptNotice()) }
    func finishWelcome() { welcoming = false }
    /// 옷·과목·목표를 바꾼다. 저장하지 못했으면 false 이고, 바뀌기 전 모습이 다시 보인다.
    @discardableResult func edit(_ body: (Deck, Wardrobe) -> Void) -> Bool {
        let saved = session.edit(body)
        changed(session.current())
        return saved
    }
    @discardableResult func buyAndWear(_ id: String) -> Bool {
        var bought = false
        let saved = edit { _, w in
            bought = w.buy(id)
            if bought && !w.isWorn(id) { w.toggleWear(id) }
        }
        return saved && bought
    }
    /// 위젯에서 버튼이 아닌 곳을 누르면 omogi://question 으로 들어온다.
    func open(_ url: URL) {
        guard url.scheme == "omogi", url.host == "question" else { return }
        tab = .quiz
        refresh()
    }
}

extension QuizSnapshot {
    var earnedText: String? {
        guard case .answered(true) = mode, earned > 0 else { return nil }
        return "꼬마 뱁새 +\(earned)"
    }
}
