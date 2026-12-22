import SwiftUI

struct QuizView: View {
    @EnvironmentObject private var model: AppModel
    @State private var settings = false
    private var s: QuizSnapshot { return model.snap }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                BirdView(pose: s.pose, wear: s.wear)
                if s.mode == .unavailable {
                    Text("기록을 읽지 못했어요. 푼 기록은 그대로 있어요.").font(Look.text(.body)).multilineTextAlignment(.center)
                } else {
                    progress
                    question
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) { buttons.padding(.horizontal, 20).padding(.vertical, 12).background(Look.bg) }
        .overlay(alignment: .topTrailing) {
            Button { settings = true } label: { Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44) }
                .padding(.trailing, 8)
                .accessibilityLabel("설정")
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .foregroundStyle(Look.ink)
        .background(Look.bg.ignoresSafeArea())
        .onChange(of: s) { _, now in
            guard case .answered = now.mode else { return }
            AccessibilityNotification.Announcement("\(now.headline). \(now.why)").post()
        }
    }

    private var progress: some View {
        VStack(spacing: 6) {
            ProgressView(value: Double(min(s.doneToday, s.goal)), total: Double(s.goal)).tint(Look.accent)
            Text(s.today).font(Look.text(.footnote))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("오늘 목표 \(s.goal)문제 중 \(s.doneToday)문제")
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(s.topic).font(Look.text(.footnote, .bold))
            Text(s.q).font(Look.text(.title3)).fixedSize(horizontal: false, vertical: true)
            if case .answered(let correct) = s.mode {
                Divider().overlay(Look.rule)
                Text(s.headline).font(Look.text(.headline, .bold)).foregroundStyle(correct ? Look.good : Look.bad)
                Text(s.why).font(Look.text(.body)).fixedSize(horizontal: false, vertical: true)
                if let got = s.earnedText { Text(got).font(Look.text(.footnote, .bold)) }
            }
        }
        .card()
    }

    @ViewBuilder private var buttons: some View {
        switch s.mode {
        case .question:
            HStack(spacing: 12) {
                Button("O") { model.answer(true) }.buttonStyle(BigButton(color: Look.good)).accessibilityLabel("맞다")
                Button("X") { model.answer(false) }.buttonStyle(BigButton(color: Look.bad)).accessibilityLabel("틀리다")
            }
        case .answered: Button("다음 문제") { model.next() }.buttonStyle(BigButton(color: Look.good))
        case .unavailable: Button("다시 읽기") { model.refresh() }.buttonStyle(BigButton(color: Look.good))
        case .needsNotice: EmptyView()
        }
    }
}
