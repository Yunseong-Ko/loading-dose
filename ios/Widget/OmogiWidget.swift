import SwiftUI
import WidgetKit

struct OmogiEntry: TimelineEntry { let date: Date }

struct OmogiProvider: TimelineProvider {
    func placeholder(in context: Context) -> OmogiEntry { return OmogiEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (OmogiEntry) -> Void) { completion(OmogiEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<OmogiEntry>) -> Void) {
        completion(Timeline(entries: [OmogiEntry(date: .now)], policy: .never))
    }
}

@main
struct OmogiWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OmogiQuiz", provider: OmogiProvider()) { _ in
            Text("Omogi").containerBackground(.background, for: .widget)
        }
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
