import SwiftUI
import WidgetKit

/// 첫 실행 3장. 두 번째 장(공부용 안내)은 건너뛸 수 없다.
struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var page: Int
    init(page: Int = 0) { _page = State(initialValue: page) }

    static let notice = "시험 공부용입니다. 진단과 치료에 쓰지 마세요. 문항은 AI의 도움으로 만들었고 틀릴 수 있어요."
    static let apart = "PC의 오모기와는 따로 자라요."

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                switch page {
                case 0:
                    BirdView(pose: .sit, wear: [], pixel: 5)
                    Text("저는 오모기예요. 하루에 몇 문제씩 물어 올게요.").font(Look.text(.title2, .bold))
                case 1:
                    BirdView(pose: .front, wear: [], pixel: 5)
                    Text(WelcomeView.notice).font(Look.text(.title3, .medium))
                default:
                    WidgetCard(.sample, family: .systemMedium)
                        .frame(width: 321, height: 148)
                        .background(Look.panel, in: RoundedRectangle(cornerRadius: 22))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Look.rule))
                        .dynamicTypeSize(.large)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    Text("홈 화면을 길게 눌러 오모기 위젯을 놓아 보세요. " + WelcomeView.apart).font(Look.text(.title3, .medium))
                }
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .padding(.top, 48)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            Button(page == 0 ? "다음" : page == 1 ? "확인했어요" : "시작하기") {
                switch page {
                case 0: page = 1
                case 1:
                    model.acceptNotice()
                    if model.snap.mode != .needsNotice && model.snap.mode != .unavailable { page = 2 }
                default: model.finishWelcome()
                }
            }
            .buttonStyle(BigButton(color: Look.good))
            .padding(20)
            .background(Look.bg)
        }
        .foregroundStyle(Look.ink)
        .background(Look.bg.ignoresSafeArea())
    }
}
