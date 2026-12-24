import SwiftUI

/// 언제 다시 나오는지. nil 은 이 기능 전의 기록이라 날짜가 없는 것
func dueText(_ inDays: Int?) -> String {
    guard let n = inDays else { return "곧 다시" }
    return n == 0 ? "오늘 다시" : "\(n)일 뒤"
}

struct WrongView: View {
    @EnvironmentObject private var model: AppModel
    @State private var opened: Set<String> = []

    var body: some View {
        let items = model.session.deck.wrongNote
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                PageTitle("틀린 문제")
                if items.isEmpty {
                    BirdView(pose: .sit, wear: model.snap.wear).frame(maxWidth: .infinity).padding(.top, 40)
                    Text("아직 틀린 문제가 없어요.").font(Look.text(.body)).frame(maxWidth: .infinity)
                }
                ForEach(items, id: \.card.q) { row($0) }
            }
            .padding(20)
        }
        .background(Look.bg.ignoresSafeArea())
    }

    private func row(_ item: Deck.WrongItem) -> some View {
        let open = opened.contains(item.card.q)
        return Button {
            if open { opened.remove(item.card.q) } else { opened.insert(item.card.q) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(item.card.topic).font(Look.text(.footnote, .bold))
                    Spacer()
                    Text(dueText(item.inDays)).font(Look.text(.footnote))
                }
                Text(item.card.q).font(Look.text(.body))
                if open {
                    Divider().overlay(Look.rule)
                    Text("정답 \(item.card.a ? "O" : "X")").font(Look.text(.subheadline, .bold)).foregroundStyle(Look.good)
                    Text(item.card.why).font(Look.text(.subheadline))
                }
            }
            .multilineTextAlignment(.leading)
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityHint(open ? "해설 접기" : "해설 펼치기")
    }
}

struct PageTitle: View {
    private let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(Look.text(.title2, .bold)).accessibilityAddTraits(.isHeader) }
}
