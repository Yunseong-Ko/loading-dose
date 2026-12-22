import SwiftUI
import WidgetKit

struct OmogiProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuizEntry { return QuizEntry(date: .now, snap: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (QuizEntry) -> Void) {
        completion(QuizEntry(date: .now, snap: context.isPreview ? .sample : QuizSession.shared.current()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuizEntry>) -> Void) {
        let now = Date(), snap = QuizSession.shared.current()
        let retry = QuizTimeline.retry(snap, now: now)
        completion(Timeline(entries: QuizTimeline.entries(snap, now: now), policy: retry.map { .after($0) } ?? .atEnd))
    }
}

private struct OmogiWidgetView: View {
    let snap: QuizSnapshot
    @Environment(\.widgetFamily) private var family
    var body: some View {
        WidgetCard(snap, family: family)
            .containerBackground(Look.bg, for: .widget)
            .widgetURL(URL(string: "omogi://question"))
    }
}

@main
struct OmogiWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OmogiQuiz", provider: OmogiProvider()) { OmogiWidgetView(snap: $0.snap) }
            .configurationDisplayName("오늘의 O/X")
            .description("오모기가 물어 온 문제를 홈 화면에서 바로 풀어요.")
            .supportedFamilies([.systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}
