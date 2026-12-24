// 위젯의 화면과 시간표. 기록은 만지지 않고 QuizSnapshot 을 그리기만 한다.
import AppIntents
import SwiftUI
import WidgetKit

struct QuizEntry: TimelineEntry {
    let date: Date
    let snap: QuizSnapshot
}

enum QuizTimeline {
    /// 지금 화면, 그리고 자정에 "오늘 0문제"로 바뀐 화면
    static func entries(_ snap: QuizSnapshot, now: Date) -> [QuizEntry] {
        let first = QuizEntry(date: now, snap: snap)
        let cal = Calendar.current
        guard snap.mode != .unavailable, let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) else { return [first] }
        return [first, QuizEntry(date: midnight, snap: snap.afterMidnight())]
    }
    /// 기록을 못 읽었으면 언제 다시 읽을지
    static func retry(_ snap: QuizSnapshot, now: Date) -> Date? {
        return snap.mode == .unavailable ? now.addingTimeInterval(15 * 60) : nil
    }
}

extension QuizSnapshot {
    var headline: String {
        switch mode {
        case .needsNotice: return "앱을 열어 안내를 확인해 주세요"
        case .unavailable: return "앱을 열면 이어져요"      // 재부팅 뒤 아직 잠금을 안 풀었거나, 저장하지 못했거나
        case .question: return "\(topic) · \(today)"
        case .answered(let correct): return "\(correct ? "맞았어요" : "틀렸어요") · 정답 \(answer ? "O" : "X")"
        }
    }
    var today: String { return "오늘 \(doneToday)/\(goal)" }
}

enum WidgetLayout {
    static let pad: CGFloat = 12
    static let button: CGFloat = 48        // 중간 위젯 오른쪽 버튼의 폭
    static let header: CGFloat = 28, plainHeader: CGFloat = 16, headerGap: CGFloat = 4
    static let largeHeader: CGFloat = 56, largeButton: CGFloat = 46, largeGap: CGFloat = 8

    /// 중간 위젯에서 글이 들어갈 상자. bird: 새를 그릴 때
    static func mediumText(_ size: CGSize, bird: Bool) -> CGSize {
        return CGSize(width: size.width - pad * 3 - button, height: size.height - pad * 2 - (bird ? header : plainHeader) - headerGap)
    }
    static func largeText(_ size: CGSize) -> CGSize {
        return CGSize(width: size.width - pad * 2, height: size.height - pad * 2 - largeHeader - largeButton - largeGap * 2)
    }
}

struct WidgetCard: View {
    private let s: QuizSnapshot, family: WidgetFamily
    @ScaledMetric(relativeTo: .body) private var mediumSize: CGFloat = 15
    @ScaledMetric(relativeTo: .body) private var largeSize: CGFloat = 17
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ s: QuizSnapshot, family: WidgetFamily) {
        self.s = s
        self.family = family
    }

    var body: some View {
        GeometryReader { g in
            Group {
                switch s.mode {
                case .needsNotice, .unavailable: message
                case .question, .answered: family == .systemLarge ? AnyView(large(g.size)) : AnyView(medium(g.size))
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .foregroundStyle(Look.ink)
        .dynamicTypeSize(...DynamicTypeSize.accessibility5)
    }

    private var message: some View {
        VStack(spacing: 8) {
            BirdPicture(s, pixel: 2)
            Text(s.headline).font(Look.font(15, .semibold)).multilineTextAlignment(.center)
        }
        .padding(WidgetLayout.pad)
    }

    private func medium(_ size: CGSize) -> some View {
        let text = answered ? s.why : s.q
        let withBird = WidgetLayout.mediumText(size, bird: true)
        let fit = typeSize.isAccessibilitySize ? nil : TextFit.size(text, in: withBird, preferred: mediumSize, min: 12)
        let bird = fit != nil              // 자리가 모자라면 새를 먼저 뺀다
        let box = bird ? withBird : WidgetLayout.mediumText(size, bird: false)
        let font = fit ?? TextFit.size(text, in: box, preferred: mediumSize, min: 12) ?? 12
        return HStack(spacing: WidgetLayout.pad) {
            VStack(alignment: .leading, spacing: WidgetLayout.headerGap) {
                HStack(spacing: 6) {
                    if bird { BirdPicture(s, pixel: 1) }
                    head(12)
                }
                .frame(width: box.width, height: bird ? WidgetLayout.header : WidgetLayout.plainHeader, alignment: .leading)
                line(text, font).frame(width: box.width, height: box.height, alignment: .leading)
            }
            VStack(spacing: 8) {
                if answered { NextButton(ticket: s.ticket, title: "다음") } else {
                    AnswerButton(ticket: s.ticket, choice: true)
                    AnswerButton(ticket: s.ticket, choice: false)
                }
            }
            .frame(width: WidgetLayout.button)
        }
        .padding(WidgetLayout.pad)
    }

    private func large(_ size: CGSize) -> some View {
        let texts = answered ? [s.q, s.why] : [s.q]
        let box = WidgetLayout.largeText(size)
        let font = TextFit.size(texts, in: box, preferred: largeSize, min: 14) ?? 14
        return VStack(alignment: .leading, spacing: WidgetLayout.largeGap) {
            HStack(spacing: 10) {
                BirdPicture(s, pixel: 2)
                VStack(alignment: .leading, spacing: 2) {
                    if answered {
                        head(16)
                        Text("\(s.topic) · \(s.today)").font(Look.font(12)).lineLimit(1).minimumScaleFactor(0.7)
                    } else {
                        Text(s.topic).font(Look.font(16, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(s.today).font(Look.font(12))
                    }
                }
            }
            .frame(width: box.width, height: WidgetLayout.largeHeader, alignment: .leading)
            VStack(alignment: .leading, spacing: TextFit.gap) {
                line(s.q, font).opacity(answered ? 0.75 : 1)
                if answered { line(s.why, font) }
            }
            .frame(width: box.width, height: box.height, alignment: .leading)
            HStack(spacing: 10) {
                if answered { NextButton(ticket: s.ticket, title: "다음 문제") } else {
                    AnswerButton(ticket: s.ticket, choice: true)
                    AnswerButton(ticket: s.ticket, choice: false)
                }
            }
            .frame(height: WidgetLayout.largeButton)
        }
        .padding(WidgetLayout.pad)
    }

    private var answered: Bool { if case .answered = s.mode { return true } else { return false } }

    private func head(_ size: CGFloat) -> some View {
        Text(s.headline).font(Look.font(size, .bold)).lineLimit(1).minimumScaleFactor(0.7)
    }
    private func line(_ text: String, _ size: CGFloat) -> some View {
        Text(text).font(Look.font(size)).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
    }
}

/// 새 한 마리. pixel: 그림의 한 점을 몇 포인트로 그릴지
struct BirdPicture: View {
    private let pose: BirdPose, wear: [Int], pixel: Int
    init(_ s: QuizSnapshot, pixel: Int) { self.init(pose: s.pose, wear: s.wear, pixel: pixel) }
    init(pose: BirdPose, wear: [Int], pixel: Int) {
        self.pose = pose
        self.wear = wear
        self.pixel = pixel
    }
    var body: some View {
        if let cg = BirdArt.image(pose, wear: wear, pixel: pixel * 3) {
            picture(Image(decorative: cg, scale: 1).resizable().interpolation(.none))
                .frame(width: CGFloat(BirdArt.width * pixel), height: CGFloat(BirdArt.height * pixel))
        }
    }
    /// 홈 화면을 한 색으로 물들여도 새는 제 색으로 둔다
    @ViewBuilder private func picture(_ image: Image) -> some View {
        if #available(iOS 18.0, *) { image.widgetAccentedRenderingMode(.fullColor) } else { image }
    }
}

struct AnswerButton: View {
    let ticket: String, choice: Bool
    var body: some View {
        Button(intent: AnswerIntent(ticket: ticket, choice: choice)) { WidgetButtonLabel(title: choice ? "O" : "X", size: 22, color: choice ? Look.good : Look.bad) }
            .buttonStyle(.plain)
            .accessibilityLabel(choice ? "맞다" : "틀리다")
    }
}

struct NextButton: View {
    let ticket: String, title: String
    var body: some View {
        Button(intent: NextIntent(ticket: ticket)) { WidgetButtonLabel(title: title, size: 16, color: Look.good) }
            .buttonStyle(.plain)
            .accessibilityLabel("다음 문제")
    }
}

private struct WidgetButtonLabel: View {
    let title: String, size: CGFloat, color: Color
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        // 한 색으로 물들인 홈 화면에서는 색이 모두 흰색이 된다. 바탕을 옅게 해서 글자가 묻히지 않게 한다.
        Text(title).font(Look.font(size, .bold)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(mode == .fullColor ? color : color.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
    }
}
