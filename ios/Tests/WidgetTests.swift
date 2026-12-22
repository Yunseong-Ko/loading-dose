import SwiftUI
import WidgetKit
import XCTest
@testable import Omogi

func tempSession() -> QuizSession {
    return QuizSession(folder: FileManager.default.temporaryDirectory.appendingPathComponent("omogi-test-" + UUID().uuidString, isDirectory: true))
}

final class WidgetTests: XCTestCase {
    /// iPhone 크기별 위젯. 가장 작은 것이 292
    private let medium = [CGSize(width: 292, height: 141), CGSize(width: 321, height: 148), CGSize(width: 364, height: 170)]
    private let large = CGSize(width: 292, height: 311)
    private lazy var cards = parseCards(try! String(contentsOf: Bundle.main.url(forResource: "kmle", withExtension: "txt")!, encoding: .utf8))

    func testEveryQuestionFitsMedium() {
        XCTAssertGreaterThan(cards.count, 2000)
        for size in medium {
            let box = WidgetLayout.mediumText(size, bird: true)
            var small = 0
            for c in cards {
                let q = TextFit.size(c.q, in: box, preferred: 15, min: 12)
                XCTAssertNotNil(q, "\(size.width): \(c.q)")
                XCTAssertNotNil(TextFit.size(c.why, in: box, preferred: 15, min: 12), "\(size.width): \(c.why)")
                if (q ?? 0) < 15 { small += 1 }
            }
            print("OMOGI: medium \(Int(size.width)) 글자 상자 \(Int(box.width))x\(Int(box.height)), 15보다 작게 나오는 문장 \(small)")
        }
    }
    func testEveryQuestionFitsLarge() {
        let box = WidgetLayout.largeText(large)
        for c in cards { XCTAssertNotNil(TextFit.size([c.q, c.why], in: box, preferred: 17, min: 14), c.q) }
    }
    func testBigTextStillFits() {
        for c in longest(20) {
            for size in medium { XCTAssertNotNil(TextFit.size(c.q, in: WidgetLayout.mediumText(size, bird: false), preferred: 28, min: 12), c.q) }
        }
    }
    func testBiggerTextSettingMakesTextBigger() {
        let box = WidgetLayout.mediumText(medium[2], bird: false)
        XCTAssertGreaterThan(TextFit.size("짧은 문장", in: box, preferred: 28, min: 12)!, 20)
        XCTAssertNil(TextFit.size(String(repeating: "긴 문장 ", count: 200), in: box, preferred: 15, min: 12))
    }
    /// 잰 크기로 실제 SwiftUI 글자를 그렸을 때도 상자를 넘지 않는지 (넘으면 말줄임표가 생긴다)
    @MainActor func testRealTextStaysInTheBox() {
        for size in medium {
            let box = WidgetLayout.mediumText(size, bird: true)
            for c in longest(120) {
                for t in [c.q, c.why] {
                    let s = TextFit.size(t, in: box, preferred: 15, min: 12) ?? 12
                    let h = UIHostingController(rootView: Text(t).font(Look.font(s))).sizeThatFits(in: CGSize(width: box.width, height: 5000)).height
                    XCTAssertLessThanOrEqual(h, box.height + 0.5, "\(size.width) \(s)pt: \(t)")
                }
            }
        }
    }
    private func longest(_ n: Int) -> [Card] { return Array(cards.sorted { $0.q.count > $1.q.count }.prefix(n)) }

    func testTimelineResetsAtMidnight() {
        var s = QuizSnapshot.sample
        s.doneToday = 20
        let now = Date()
        let e = QuizTimeline.entries(s, now: now)
        XCTAssertEqual(e.count, 2)
        XCTAssertEqual(e[0].snap, s)
        XCTAssertEqual(e[1].date, Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)))
        XCTAssertEqual(e[1].snap.doneToday, 0)
        XCTAssertEqual(e[1].snap.q, s.q)
        XCTAssertNil(QuizTimeline.retry(s, now: now))
    }
    func testUnreadableRecordsRetrySoon() {
        let now = Date(), s = QuizSnapshot(mode: .unavailable)
        XCTAssertEqual(QuizTimeline.entries(s, now: now).count, 1)
        XCTAssertEqual(QuizTimeline.retry(s, now: now), now.addingTimeInterval(15 * 60))
    }

    func testStaleTicketDoesNothing() async throws {
        let s = QuizSession.shared
        XCTAssertTrue(s.eraseAll())
        let q = s.acceptNotice()
        _ = try await AnswerIntent(ticket: q.ticket, choice: q.answer).perform()
        XCTAssertEqual(s.current().mode, .answered(correct: true))
        XCTAssertEqual(s.placeLog(), [Wardrobe.today(): [1, 0]])
        _ = try await NextIntent(ticket: q.ticket).perform()
        let q2 = s.current()
        XCTAssertNotEqual(q2.ticket, q.ticket)
        _ = try await AnswerIntent(ticket: q.ticket, choice: true).perform()
        _ = try await NextIntent(ticket: q.ticket).perform()
        XCTAssertEqual(s.current(), q2)
        XCTAssertEqual(q2.doneToday, 1)
    }

    func testHeadlines() {
        var s = QuizSnapshot.sample
        XCTAssertEqual(s.headline, "순환기 · 오늘 7/20")
        s.mode = .answered(correct: true)
        XCTAssertEqual(s.headline, "맞았어요 · 정답 X")
        s.mode = .answered(correct: false)
        XCTAssertEqual(s.headline, "틀렸어요 · 정답 X")
        XCTAssertEqual(QuizSnapshot(mode: .needsNotice).headline, "앱을 열어 안내를 확인해 주세요")
        XCTAssertEqual(QuizSnapshot(mode: .unavailable).headline, "앱을 열면 이어져요", "잠긴 때도, 저장하지 못한 때도 맞는 말이어야 한다")
    }

    /// 눈으로 볼 그림. GitHub Actions 의 ios-pages 에 담긴다.
    @MainActor func testPictures() {
        let long = longest(1)[0]
        var q = QuizSnapshot.sample, right = q, wrong = q, longQ = q
        q.wear = [4, 1]
        right.mode = .answered(correct: true); right.doneToday = 8
        wrong.mode = .answered(correct: false); wrong.doneToday = 8
        longQ.q = long.q; longQ.why = long.why; longQ.topic = "소아청소년과 각론"; longQ.doneToday = 20
        var longA = longQ
        longA.mode = .answered(correct: true)
        let all = [("question", q), ("right", right), ("wrong", wrong), ("notice", QuizSnapshot(mode: .needsNotice)), ("locked", QuizSnapshot(mode: .unavailable)), ("long", longQ), ("long-answer", longA)]
        for (name, s) in all {
            for (family, size) in [(WidgetFamily.systemMedium, medium[0]), (.systemLarge, large)] {
                let view = WidgetCard(s, family: family).frame(width: size.width, height: size.height).background(Look.bg)
                XCTAssertTrue(Pictures.save(view, "widget-\(name)-\(family == .systemMedium ? "medium" : "large")"))
            }
        }
        let big = WidgetCard(longQ, family: .systemMedium).frame(width: 364, height: 170).background(Look.bg).environment(\.dynamicTypeSize, .accessibility3)
        XCTAssertTrue(Pictures.save(big, "widget-long-medium-bigtext"))
    }
}

/// 화면을 PNG 로 남긴다. OMOGI_SHOTS 가 없으면(내 Mac 에서 그냥 돌릴 때) 임시 폴더에.
enum Pictures {
    static var folder: URL { return URL(fileURLWithPath: ProcessInfo.processInfo.environment["OMOGI_SHOTS"] ?? NSTemporaryDirectory(), isDirectory: true) }
    @MainActor static func save<V: View>(_ view: V, _ name: String) -> Bool {
        let r = ImageRenderer(content: view)
        r.scale = 3
        guard let png = r.uiImage?.pngData() else { return false }
        do { try png.write(to: folder.appendingPathComponent(name + ".png")); return true } catch { return false }
    }
}
