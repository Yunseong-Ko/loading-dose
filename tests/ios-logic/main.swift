// iPhone 앱과 위젯이 같이 쓰는 것의 검사: 기록 파일(ios/Shared/FileStore.swift), 지금 문제(ios/Shared/QuizSession.swift).
// 실행: tests/ios-logic/run.sh (macOS). 임시 폴더에만 쓴다.
import Foundation

let fm = FileManager.default
let args = CommandLine.arguments

// 두 프로그램이 동시에 쓰는 검사에서 자기 자신을 이 모양으로 띄운다: --hammer <폴더> <번호>
if args.count == 4 && args[1] == "--hammer" {
    let s = QuizSession(folder: URL(fileURLWithPath: args[2], isDirectory: true))
    var missed = 0
    for i in 0..<200 { if !s.edit({ d, _ in d.record(d.cards[(Int(args[3])! * 200 + i) % d.cards.count], correct: i % 2 == 0) }) { missed += 1 } }
    exit(Int32(min(missed, 255)))                    // 저장하지 못했다고 알려 온 횟수
}

// 쉬지 않고 쓰는 프로그램: --hog <폴더>. 20초 동안(검사가 끝나면 멈춘다) 잠그고 20ms 있다가 풀기를 되풀이한다
if args.count == 3 && args[1] == "--hog" {
    let s = FileStore(file: URL(fileURLWithPath: args[2], isDirectory: true).appendingPathComponent("records.plist")), end = Date().addingTimeInterval(20)
    while Date() < end { try? s.transaction { usleep(20_000) } }
    exit(0)
}

var failed = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS " : "FAIL ") + name)
    if !ok { failed += 1 }
}
let root = URL(fileURLWithPath: args[1], isDirectory: true)
func folder(_ name: String) -> URL { return root.appendingPathComponent("data-" + name, isDirectory: true) }
func records(_ name: String) -> URL { return folder(name).appendingPathComponent("records.plist") }
func started(_ name: String) -> QuizSession { let s = QuizSession(folder: folder(name)); _ = s.acceptNotice(); return s }
/// 지금 문제에 답하고 다음 문제로 넘어간다.
@discardableResult func solve(_ s: QuizSession, right: Bool = true, place: Place = .app) -> QuizSnapshot {
    let q = s.current()
    let a = s.answer(right ? q.answer : !q.answer, ticket: q.ticket, place: place)
    _ = s.next(ticket: a.ticket)
    return a
}

// ── 지금 문제 ──
let s = QuizSession(folder: folder("a"))
check("안내 전에는 문제가 안 나옴", s.current().mode == .needsNotice && s.answer(true, ticket: "", place: .app).mode == .needsNotice)
let q1 = s.acceptNotice()
check("같은 문제가 계속 보임", s.current() == q1 && q1.mode == .question && !q1.q.isEmpty && !q1.topic.isEmpty)
let r1 = s.answer(q1.answer, ticket: q1.ticket, place: .widget)
check("맞힘", r1.mode == .answered(correct: true) && r1.earned == 1 && r1.doneToday == 1 && r1.q == q1.q)
check("두 번 눌러도 한 번", s.answer(!q1.answer, ticket: q1.ticket, place: .app) == r1)
let q2 = s.next(ticket: r1.ticket)
check("답하면 다음 문제로", q2.mode == .question && q2.ticket != r1.ticket && q2.q != r1.q)
check("답하기 전에는 못 넘김", s.next(ticket: q2.ticket) == q2)
check("옛 화면의 버튼은 무시", s.answer(true, ticket: r1.ticket, place: .widget) == q2 && s.next(ticket: r1.ticket) == q2)
check("위젯과 앱을 나눠 셈", s.placeLog() == [Wardrobe.today(): [1, 0]])
let reopened = QuizSession(folder: folder("a"))
check("껐다 켜도 같은 문제", reopened.current() == q2)
let r2 = reopened.answer(!q2.answer, ticket: q2.ticket, place: .app)
check("틀림", r2.mode == .answered(correct: false) && r2.earned == 0 && s.current() == r2 && s.placeLog() == [Wardrobe.today(): [1, 1]])
check("자정이 지나면 오늘 푼 수만 0", { var m = r2; m.doneToday = 0; return r2.doneToday == 2 && r2.afterMidnight() == m }())
check("고르기 화면의 예시", QuizSnapshot.sample.mode == .question && QuizSnapshot.sample.q == defaultCards[1].q && QuizSnapshot.sample.doneToday == 7 && QuizSnapshot.sample.goal == 20)

// ── 5연속 ──
var five = started("five")
for _ in 0..<3 { solve(five, place: .widget) }
five = QuizSession(folder: folder("five"))
solve(five)
let fifth = solve(five)
check("5연속은 바로 10마리 (중간에 새로 열어도)", fifth.earned == 11 && Wardrobe.shared.minis == 15)

// ── 떠 있던 문제가 없어짐 ──
let old = five.current()
_ = five.edit { d, _ in d.togglePack(old.topic) }
let changed = five.current()
check("과목을 끄면 새 문제, 기록은 그대로", changed.mode == .question && changed.q != old.q && changed.topic != old.topic && changed.doneToday == 5 && old.doneToday == 5)
let raw = FileStore(file: records("five"))
try! raw.transaction { raw.set(["t", "예전 판에만 있던 문장", "O", "1", old.topic], forKey: "now") }
let gone = five.current()
check("문장이 앱에서 빠졌으면 새 문제, 기록은 그대로", gone.mode == .question && gone.ticket != "t" && gone.doneToday == 5)

// ── 두 과목에 똑같은 문장이 있을 때 ──
do {
    let t = started("twin"), twin = "고칼슘혈증의 심전도에서는 QT 간격이 연장된다."
    let both = t.deck.cards.filter { $0.q == twin }.map { $0.topic }
    check("같은 문장이 내분비와 종양에 있음", both == ["내분비", "종양"])
    _ = t.edit { d, _ in for p in d.packTopics where p.name != "종양" { d.togglePack(p.name) } }
    for _ in 0..<300 where t.current().q != twin { solve(t) }
    let q = t.current()
    _ = t.edit { d, _ in d.togglePack("내분비") }
    check("종양에서 낸 문제는 계속 종양 문제", q.q == twin && q.topic == "종양" && t.current() == q)
    let had = (Wardrobe.shared.topicCorrect["종양"] ?? 0), other = (Wardrobe.shared.topicCorrect["내분비"] ?? 0)
    let a = t.answer(q.answer, ticket: q.ticket, place: .app)
    check("배지도 종양에 쌓임", a.topic == "종양" && a.why == q.why && (Wardrobe.shared.topicCorrect["종양"] ?? 0) == had + 1 && (Wardrobe.shared.topicCorrect["내분비"] ?? 0) == other)
    _ = t.edit { d, _ in d.togglePack("종양") }
    check("그 과목을 끄면 새 문제", t.current().ticket != q.ticket && t.current().topic == "내분비")
}

// ── 이상하다고 표시한 문항 ──
do {
    let f = started("flag"), one = f.deck.packTopics[0].name
    _ = f.edit { d, _ in for p in d.packTopics where p.name != one { d.togglePack(p.name) } }
    let q = f.current(), a = f.answer(!q.answer, ticket: q.ticket, place: .app)
    check("표시하기 전", !a.flagged && f.deck.flaggedCards.isEmpty && f.deck.wrongNote.map { $0.card.q } == [q.q])
    _ = f.edit { d, _ in d.flag(d.card(sentence: q.q, topic: q.topic)!, true) }
    let marked = f.current()
    check("표시해도 넘기기 전까지는 그대로 보임", marked.flagged && marked.ticket == a.ticket && marked.q == a.q && marked.mode == a.mode && marked.why == a.why)
    check("표시한 문항은 틀린 문제에서 빠지고 목록에 모임", f.deck.wrongNote.isEmpty && f.deck.flaggedCards.map { $0.q } == [q.q] && f.deck.flaggedCards.map { $0.topic } == [one])
    check("위젯에서도 표시가 보임", QuizSession(folder: folder("flag")).current() == marked)

    // 두 문제만 남기고 모두 표시하면 그 둘만 나온다
    let cards = f.deck.cards, keep = Set(cards.filter { $0.q != q.q }.suffix(2).map { $0.q })
    _ = f.edit { d, _ in for c in cards where !keep.contains(c.q) { d.flag(c, true) } }
    _ = f.next(ticket: a.ticket)
    var seen: Set<String> = []
    for _ in 0..<40 { seen.insert(f.current().q); solve(f) }
    check("표시한 문항은 다시 안 나옴", seen == keep)
    check("표시한 순서대로 모임", f.deck.flaggedCards.count == cards.count - 2 && f.deck.flaggedCards.first?.q == q.q)

    _ = f.edit { d, _ in if let c = d.flaggedCards.first { d.flag(c, false) } }
    seen = []
    for _ in 0..<200 where !seen.contains(q.q) { seen.insert(f.current().q); solve(f) }
    check("표시를 풀면 다시 나옴", seen.contains(q.q) && !f.deck.isFlagged(q.q))
    _ = f.edit { d, _ in for c in cards { d.flag(c, true) } }
    solve(f)
    check("모두 표시해도 문제가 나옴", f.current().mode == .question && f.current().topic == one)

    let raw = FileStore(file: records("flag"))
    try! raw.transaction { raw.set([[one, "예전 판에만 있던 문장"], [one, q.q]], forKey: "flagged") }
    _ = f.current()
    check("앱에서 빠진 문항은 목록에 안 보임", f.deck.flaggedCards.map { $0.q } == [q.q])
    check("모두 지우기: 표시도 지움", f.eraseAll() && f.deck.flaggedCards.isEmpty && !f.deck.isFlagged(q.q))

    let twin = "고칼슘혈증의 심전도에서는 QT 간격이 연장된다."
    _ = f.edit { d, _ in
        for p in d.packTopics where d.packOff.contains(p.name) != !["내분비", "종양"].contains(p.name) { d.togglePack(p.name) }
        for c in d.cards where c.q != twin { d.flag(c, true) }
        d.flag(d.card(sentence: twin, topic: "종양")!, true)
        d.flag(d.cards.last { $0.q != twin }!, false)
    }
    seen = []
    solve(f); for _ in 0..<20 { seen.insert(f.current().q); solve(f) }
    check("같은 문장은 두 과목 모두에서 안 나옴", !seen.contains(twin) && seen.count == 1)
}

// ── 못 읽는 파일 · 깨진 파일 ──
let locked = started("locked")
solve(locked)
let bytes = try! Data(contentsOf: records("locked"))
let shown = locked.current()
chmod(records("locked").path, 0)
check("못 읽으면 문제를 내지 않음", locked.current().mode == .unavailable && locked.answer(true, ticket: shown.ticket, place: .widget).mode == .unavailable && !locked.edit { d, _ in d.dailyGoal = 50 })
chmod(records("locked").path, 0o600)
check("못 읽는 파일은 덮어쓰지 않음", (try? Data(contentsOf: records("locked"))) == bytes && locked.current() == shown)

let broken = started("broken")
solve(broken); solve(broken)
try! Data("깨짐".utf8).write(to: records("broken"))
let recovered = broken.current()
check("깨진 파일은 백업으로", recovered.mode != .needsNotice && recovered.doneToday == 2)
check("되살린 뒤 계속 쌓임", solve(broken).doneToday >= 2 && QuizSession(folder: folder("broken")).current().doneToday >= 2)
try! Data("깨짐".utf8).write(to: records("broken"))
try! Data("깨짐".utf8).write(to: folder("broken").appendingPathComponent("records.plist.bak"))
check("백업도 깨졌으면 옮겨 두고 새로", broken.current().mode == .needsNotice && fm.fileExists(atPath: folder("broken").appendingPathComponent("records.broken.plist").path))

// ── 모두 지우기 ──
let e = started("erase")
for _ in 0..<3 { solve(e, right: false) }
let offTopic = e.deck.packTopics[0].name
_ = e.edit { d, w in w.debugGrant(60); _ = w.buy("scarf"); w.toggleWear("scarf"); d.dailyGoal = 50; if !d.packOff.contains(offTopic) { d.togglePack(offTopic) } }
check("옷이 지금 문제에 보임", e.current().wear == [0])
let beforeErase = e.current()
check("모두 지우기가 됨", e.eraseAll())
let erased = e.current()
check("모두 지우기: 기록·꼬마 뱁새·옷", erased.doneToday == 0 && erased.wear.isEmpty && Wardrobe.shared.minis == 0 && Wardrobe.shared.owned.isEmpty && e.deck.dayLog.isEmpty && e.deck.wrongNote.isEmpty && e.placeLog().isEmpty && erased.mode == .question && erased.ticket != beforeErase.ticket)
check("모두 지우기: 목표와 과목은 남음", erased.goal == 50 && e.deck.packOff == [offTopic])
let left = FileStore(file: folder("erase").appendingPathComponent("records.plist.bak"))
check("모두 지우기: 백업에도 안 남음", (try? left.transaction { left.object(forKey: "wardrobe.owned") == nil && left.object(forKey: "stats") == nil }) == true)

// ── 다른 프로그램이 쉬지 않고 쓸 때도 차례가 와야 한다 ──
do {
    let me = started("hog"), p = Process()
    p.executableURL = URL(fileURLWithPath: args[0])
    p.arguments = ["--hog", folder("hog").path]
    try! p.run()
    usleep(500_000)
    var waits: [Double] = [], refused = 0
    for _ in 0..<12 where p.isRunning {
        usleep(60_000)                               // 상대가 다시 잡을 틈을 준다 (바로 이어 쓰면 상대가 굶는다)
        let t = Date()
        if !me.edit({ d, _ in d.record(d.cards[0], correct: true) }) { refused += 1 }
        waits.append(Date().timeIntervalSince(t))
    }
    p.terminate(); p.waitUntilExit()
    print("  기다린 시간(초) \(waits.map { String(format: "%.2f", $0) }), 저장 못 한 답 \(refused)")
    check("다른 쪽이 쉬지 않고 써도 1초 안에 저장됨", waits.count == 12 && refused == 0 && (waits.max() ?? 9) < 1)
}

// ── 두 프로그램이 동시에 ── 한 번은 우연히 될 수 있어서 다섯 번 한다
for round in 1...5 {
    let name = "both\(round)", start = Date()
    _ = started(name)
    let two = (0..<2).map { n -> Process in
        let p = Process()
        p.executableURL = URL(fileURLWithPath: args[0])
        p.arguments = ["--hammer", folder(name).path, "\(n)"]
        try! p.run()
        return p
    }
    two.forEach { $0.waitUntilExit() }
    let both = QuizSession(folder: folder(name))
    _ = both.current()
    let sum = both.deck.dayLog.values.joined().reduce(0, +), missed = two.map { Int($0.terminationStatus) }
    print("  저장된 답 \(sum)/400, 저장 못 했다고 알려 온 답 \(missed), \(String(format: "%.1f", Date().timeIntervalSince(start)))초")
    check("앱과 위젯이 동시에 써도 하나도 안 사라짐 (\(round)번째)", sum == 400 && both.deck.doneToday == 400 && missed == [0, 0])
}

print(failed == 0 ? "ios-logic: all passed" : "ios-logic: \(failed) failed")
exit(failed == 0 ? 0 : 1)
