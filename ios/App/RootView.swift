import SwiftUI

struct RootView: View {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if model.welcoming { WelcomeView() } else {
                TabView(selection: $model.tab) {
                    QuizView().tabItem { Label("문제", systemImage: "checkmark.circle") }.tag(AppModel.Tab.quiz)
                    WrongView().tabItem { Label("틀린 문제", systemImage: "arrow.counterclockwise") }.tag(AppModel.Tab.wrong)
                    StatsView().tabItem { Label("기록", systemImage: "calendar") }.tag(AppModel.Tab.stats)
                    WardrobeView().tabItem { Label("옷장", systemImage: "tshirt") }.tag(AppModel.Tab.wardrobe)
                }
            }
        }
        .tint(Look.good)
        .foregroundStyle(Look.ink)
        .environmentObject(model)
        .onOpenURL { model.open($0) }
        // 앱이 뒤에 있는 동안 위젯에서 푼 것을 읽는다
        .onChange(of: phase) { _, now in if now == .active { model.refresh() } }
    }
}

struct BigButton: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Look.text(.title3, .bold))
            .foregroundStyle(.white)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(color, in: RoundedRectangle(cornerRadius: 18))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

extension View {
    /// 둥근 카드
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.panel, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Look.rule))
    }
}
