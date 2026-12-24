// 위젯의 버튼이 하는 일. 앱을 열지 않고 위젯 프로그램 안에서 돈다.
import AppIntents
import WidgetKit

struct AnswerIntent: AppIntent {
    static var title: LocalizedStringResource = "답하기"
    static var isDiscoverable: Bool = false          // 단축어 앱에는 보이지 않는다
    @Parameter(title: "문제") var ticket: String
    @Parameter(title: "답") var choice: Bool

    init() {}
    init(ticket: String, choice: Bool) {
        self.ticket = ticket
        self.choice = choice
    }
    func perform() async throws -> some IntentResult {
        _ = QuizSession.shared.answer(choice, ticket: ticket, place: .widget)
        await Reminder.sync(QuizSession.shared)      // 방금 목표를 채웠으면 오늘 알림을 뺀다
        WidgetCenter.shared.reloadAllTimelines()     // 중간·큰 위젯을 둘 다 놓은 사람은 둘 다 바뀌어야 한다
        return .result()
    }
}

struct NextIntent: AppIntent {
    static var title: LocalizedStringResource = "다음 문제"
    static var isDiscoverable: Bool = false
    @Parameter(title: "문제") var ticket: String

    init() {}
    init(ticket: String) { self.ticket = ticket }
    func perform() async throws -> some IntentResult {
        _ = QuizSession.shared.next(ticket: ticket)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
