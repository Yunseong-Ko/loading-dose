import XCTest
@testable import Omogi

final class BirdArtTests: XCTestCase {
    private func bytes(_ pose: BirdPose, wear: [Int]) -> Data? { return BirdArt.image(pose, wear: wear, pixel: 1)?.dataProvider?.data as Data? }

    func testSize() {
        XCTAssertEqual(BirdArt.image(.sit, wear: [], pixel: 3)?.width, 108)
        XCTAssertEqual(BirdArt.image(.sit, wear: [], pixel: 3)?.height, 84)
    }
    func testPosesDiffer() {
        let all = [BirdPose.sit, .blink, .happy, .sad, .sleep, .front, .nest].map { bytes($0, wear: []) }
        XCTAssertFalse(all.contains(nil))
        XCTAssertEqual(Set(all).count, 7)
    }
    func testWearChangesPicture() { XCTAssertNotEqual(bytes(.front, wear: []), bytes(.front, wear: [0])) }
    func testEveryItemDraws() {
        for i in Wardrobe.items + Wardrobe.badges { XCTAssertNotEqual(bytes(.front, wear: [i.row]), bytes(.front, wear: []), i.id) }
    }
    func testUnknownRowIsIgnored() { XCTAssertEqual(bytes(.sit, wear: [999, -1]), bytes(.sit, wear: [])) }

    func testPose() {
        func pose(_ mode: QuizSnapshot.Mode, done: Int = 0) -> BirdPose { return QuizSnapshot(mode: mode, doneToday: done, goal: 20).pose }
        XCTAssertEqual(pose(.needsNotice), .front)
        XCTAssertEqual(pose(.unavailable), .front)
        XCTAssertEqual(pose(.question, done: 19), .sit)
        XCTAssertEqual(pose(.question, done: 20), .nest)
        XCTAssertEqual(pose(.answered(correct: true), done: 20), .happy)
        XCTAssertEqual(pose(.answered(correct: false)), .sad)
    }

    /// 서명을 끄고 빌드하면 App Group 이 없어져 앱과 위젯이 따로 논다
    func testAppGroupIsReal() {
        XCTAssertNotNil(FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: QuizSession.appGroup))
    }
    func testQuestionsAreInTheApp() { XCTAssertGreaterThan(QuizSession(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)).deck.packCount, 2000) }
}
