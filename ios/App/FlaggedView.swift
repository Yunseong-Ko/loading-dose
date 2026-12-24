import SwiftUI

/// 이상하다고 표시한 문항을 글로 만든 것. 사용자가 고른 앱으로만 보낸다.
enum FlaggedList {
    static func text(_ cards: [Card], version: String) -> String {
        let items = cards.enumerated().map { i, c in "\(i + 1). [\(c.topic)] \(c.q)\n앱의 답: \(c.a ? "O" : "X") · \(c.why)" }
        return (["Omogi \(version) · 이상하다고 표시한 문항 \(cards.count)개"] + items).joined(separator: "\n\n")
    }
}

struct FlaggedView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let cards = model.session.deck.flaggedCards
        List {
            if cards.isEmpty {
                Text("표시한 문항이 없어요. 문제에 답한 뒤 \"이 문항이 이상해요\"를 누르면 여기에 모여요.")
            } else {
                Section {
                    ShareLink(item: FlaggedList.text(cards, version: AppLinks.info("CFBundleShortVersionString"))) { Label("목록 보내기", systemImage: "square.and.arrow.up") }
                } footer: { Text("고른 앱으로 문항과 해설만 보내요. 푼 기록은 들어가지 않아요.") }
                Section {
                    ForEach(cards, id: \.q) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(c.topic).font(Look.text(.footnote, .bold))
                            Text(c.q)
                            Text("앱의 답: \(c.a ? "O" : "X") · \(c.why)").font(Look.text(.footnote))
                            Button("표시 풀기") { model.edit { d, _ in d.flag(c, false) } }.buttonStyle(.borderless).frame(minHeight: 44)
                        }
                    }
                } footer: { Text("표시를 풀면 문제로 다시 나와요.") }
            }
        }
        .font(Look.text(.body))
        .scrollContentBackground(.hidden)
        .background(Look.bg.ignoresSafeArea())
        .navigationTitle("표시한 문항")
        .navigationBarTitleDisplayMode(.inline)
    }
}
