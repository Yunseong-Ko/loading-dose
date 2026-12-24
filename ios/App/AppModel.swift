// 앱 화면들이 같이 보는 상태. 기록은 QuizSession 으로만 바꾸고, 바꾼 뒤에는 위젯도 새로 그린다.
import Combine
import SwiftUI
import WidgetKit

@MainActor final class AppModel: ObservableObject {
    enum Tab { case quiz, wrong, stats, wardrobe }

    let session: QuizSession
    @Published var tab = Tab.quiz
    /// 설정 창이 떠 있는지
    @Published var settings = false
    @Published private(set) var snap: QuizSnapshot
    /// 첫 실행 안내를 보여 주는 중인지
    @Published private(set) var welcoming: Bool

    private let redrawWidgets: () -> Void

    init(session: QuizSession = .shared, redrawWidgets: @escaping () -> Void = { WidgetCenter.shared.reloadAllTimelines() }) {
        self.session = session
        self.redrawWidgets = redrawWidgets
        let s = session.current()
        snap = s
        welcoming = s.mode == .needsNotice
        // 앱을 켜 둔 채 자정을 넘긴 때. 앱이 뒤에 있었으면 다시 열 때 refresh 가 불린다
        newDay = NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main).sink { [weak self] _ in self?.refresh() }
    }
    private var newDay: AnyCancellable?

    private func show(_ s: QuizSnapshot) {
        snap = s                          // 같은 값이어도 화면은 다시 그린다 (기록·옷장 탭이 새로 읽은 기록을 본다)
        if s.mode == .needsNotice { welcoming = true }
    }
    private func changed(_ s: QuizSnapshot) {
        show(s)
        redrawWidgets()
        syncReminder()
    }
    /// 화면들이 기록을 바로 읽으므로, 앱에서는 기록을 이 스레드에서만 만진다. 뒤로 넘기는 것은 다 계산한 날짜뿐이다.
    private func syncReminder() {
        guard snap.mode != .unavailable else { return }                  // 못 읽었으면 걸어 둔 알림을 그대로 둔다
        let dates = Reminder.plan(session.deck, now: Date()), before = reminding
        reminding = Task.detached {
            await before?.value                                          // 먼저 정한 것이 나중에 걸리지 않게 차례로
            await Reminder.schedule(dates)
        }
    }
    private var reminding: Task<Void, Never>?

    func refresh() { changed(session.current()) }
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
    /// 화면에 보이는 문항을 이상하다고 표시하거나 푼다. 답한 뒤에만 된다 (해설을 보아야 이상한지 알 수 있다).
    func toggleFlag() {
        guard case .answered = snap.mode else { return }
        let s = snap
        edit { d, _ in if let c = d.card(sentence: s.q, topic: s.topic) { d.flag(c, !s.flagged) } }
    }
    @discardableResult func buyAndWear(_ id: String) -> Bool {
        var bought = false
        let saved = edit { _, w in
            bought = w.buy(id)
            if bought && !w.isWorn(id) { w.toggleWear(id) }
        }
        return saved && bought
    }
    /// 과목을 켜고 끈다. 마지막 남은 과목은 끌 수 없다 (모두 끄면 예시 문제만 나온다).
    @discardableResult func toggleTopic(_ name: String) -> Bool {
        var done = false
        let saved = edit { d, _ in
            let last = !d.packOff.contains(name) && d.packTopics.filter { !d.packOff.contains($0.name) }.count <= 1
            if !last { d.togglePack(name); done = true }
        }
        return saved && done
    }
    func eraseAll() -> Bool {
        let done = session.eraseAll()
        changed(session.current())
        return done
    }
    /// 알림을 켜고 끈다. 켤 때 권한을 묻고, 거절했으면 꺼 두고 false
    func setReminder(_ on: Bool) async -> Bool {
        let allowed = on ? await Reminder.ask() : true
        edit { _, _ in Reminder.set(on: on && allowed, minutes: Reminder.minutes) }
        return allowed
    }
    /// 위젯에서 버튼이 아닌 곳을 누르면 omogi://question 으로 들어온다.
    func open(_ url: URL) {
        guard url.scheme == "omogi", url.host == "question" else { return }
        settings = false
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
