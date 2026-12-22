// 화면 없이 도는 로직 검사: 퀴즈(mac/deck.swift), 보상(omogi/wardrobe_core.swift), 편지(omogi/letters_core.swift).
// 실행: tests/logic/run.sh   (macOS). 실제 기록은 건드리지 않는다 — 저장소 이름이 이 실행 파일의 것이고, 파일은 임시 폴더에 쓴다.
import Foundation
import CryptoKit

// 앱의 main.swift 가 주는 것들의 대역
let supportDir = FileManager.default.temporaryDirectory.appendingPathComponent("omogi-logic-\(UUID().uuidString)", isDirectory: true)
enum Log { static func write(_ s: String) {} }

var failed = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS " : "FAIL ") + name)
    if !ok { failed += 1 }
}

let defaults = UserDefaults.standard
func wipe() { for k in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: k) } }
try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
Deck.dir = supportDir

// ── 퀴즈 ──
wipe()
let parsed = parseCards("# 주석\n## 순환기\n문장 하나 | O | 해설 | 뒤\n잘못된 줄\n문장 둘 | x |\n")
check("문항 읽기: 2개, 과목, 해설에 | 가 있어도 됨", parsed.count == 2 && parsed[0].topic == "순환기" && parsed[0].why == "해설 | 뒤" && !parsed[1].a)
// 예전 판(0.6.0)이 남긴 기록 모양 그대로
let today = Wardrobe.today()
let known = parseCards((try? String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)) ?? "")
check("기본 문항 파일을 읽음 (\(known.count))", known.count > 2000)
defaults.set([known[0].q: [3, 1], known[1].q: [0, 2]], forKey: "stats")
defaults.set(today, forKey: "day"); defaults.set(7, forKey: "dayDone"); defaults.set(3, forKey: "streak")
defaults.set([today: [5, 2], "2026-12-01": [4, 4]], forKey: "dayLog")
defaults.set(["의료법규"], forKey: "packOff")
let deck = Deck()
check("예전 기록: 오늘 7문제 · 연속 3", deck.summary == "오늘 7문제 · 연속 3")
check("예전 기록: 날짜별", deck.dayLog["2026-12-01"] ?? [] == [4, 4])
check("예전 기록: 과목별 (맞힘 3, 틀림 3)", deck.topicStats.reduce(0) { $0 + $1.right } == 3 && deck.topicStats.reduce(0) { $0 + $1.wrong } == 3)
check("끈 과목은 빠짐", deck.packCount == known.filter { $0.topic != "의료법규" }.count && !deck.cards.contains { $0.topic == "의료법규" })
deck.record(known[0], correct: true)
deck.record(known[1], correct: false)
let saved = defaults.dictionary(forKey: "stats") as? [String: [Int]] ?? [:]
check("답하면 같은 모양으로 저장됨", saved[known[0].q] ?? [] == [4, 1] && saved[known[1].q] ?? [] == [0, 3] && defaults.integer(forKey: "dayDone") == 9 && defaults.integer(forKey: "streak") == 0)
check("날짜별 기록에 더해짐", (defaults.dictionary(forKey: "dayLog") as? [String: [Int]] ?? [:])[today] ?? [] == [6, 3])
var last = ""
var repeated = false
for _ in 0..<300 { let c = deck.pick(); if c.q == last { repeated = true }; last = c.q }
check("같은 문제를 바로 다시 내지 않음", !repeated)

// ── 복습 간격 · 틀린 문제 노트 · 목표 ──
check("Loading Dose 처럼 꺼 두면 복습 기록을 만들지 않음", defaults.object(forKey: "review") == nil)
Deck.reviewsOn = true
let n0 = Deck.dayNumber()
func next(_ prev: [Int]?, _ ok: Bool, _ before: Bool = false) -> [Int] { return Deck.nextReview(prev, correct: ok, wrongBefore: before, today: 100) }
check("간격: 틀리면 내일", next(nil, false) == [0, 101] && next([4, 90], false) == [0, 101] && next([4, 200], false) == [0, 101])
check("간격: 맞히면 1→3→7→14→30→60일", next([0, 100], true) == [1, 103] && next([1, 100], true) == [2, 107] && next([2, 99], true) == [3, 114] && next([3, 1], true) == [4, 130] && next([4, 100], true) == [5, 160] && next([5, 100], true) == [5, 160])
check("간격: 때가 되기 전에 맞힌 것은 그대로", next([1, 102], true) == [1, 102])
check("간격: 첫 답", next(nil, true) == [2, 107] && next(nil, true, true) == [1, 103])
// 위에서 만든 기록: known[0] = [4,1], known[1] = [0,3], 둘 다 복습 날짜가 없는 예전 기록
let d2 = Deck()
check("예전 기록만 있어도 노트가 나옴 (맞힌 횟수가 더 많은 것은 빠짐)", d2.wrongNote.map { $0.card.q } == [known[1].q] && d2.wrongNote[0].inDays == nil && d2.wrongNote[0].wrong == 3)
check("예전 기록은 아직 때가 된 문제가 아님", d2.dueCount == 0)
d2.record(known[0], correct: false)
check("틀리면 노트에 들어가고 내일 다시", d2.wrongNote.count == 2 && d2.wrongNote[0].card.q == known[0].q && d2.wrongNote[0].inDays == 1)
check("복습 기록이 저장되고 예전 기록 모양은 그대로", (defaults.dictionary(forKey: "review") as? [String: [Int]] ?? [:]) == [known[0].q: [0, n0 + 1]] && (defaults.dictionary(forKey: "stats") as? [String: [Int]] ?? [:])[known[0].q] ?? [] == [4, 2])
check("때가 안 된 문제는 내지 않음", { for _ in 0..<500 { if d2.pick().q == known[0].q { return false } }; return true }())
defaults.set([known[0].q: [0, n0]], forKey: "review")
let d3 = Deck()
var hits = 0
for _ in 0..<400 { if d3.pick().q == known[0].q { hits += 1 } }
check("때가 된 문제는 자주 나옴 (400번 중 \(hits))", d3.dueCount == 1 && hits > 80 && hits < 200)
d3.record(known[0], correct: true)
check("한 번 맞히면 3일 뒤, 아직 노트에 남음", d3.wrongNote.first { $0.card.q == known[0].q }?.inDays == 3)
defaults.set([known[0].q: [1, n0]], forKey: "review")
let d4 = Deck()
d4.record(known[0], correct: true)
check("간격을 두고 두 번 맞히면 노트에서 빠짐", !d4.wrongNote.contains { $0.card.q == known[0].q })
func ago(_ n: Int) -> String {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)
    return f.string(from: Calendar.current.date(byAdding: .day, value: -n, to: Date())!)
}
check("연속 기록: 오늘 포함 3일", Deck.dayStreak([ago(0): [1, 0], ago(1): [0, 1], ago(2): [2, 2], ago(4): [1, 1]], today: Date()) == 3)
check("연속 기록: 오늘 아직이면 어제까지", Deck.dayStreak([ago(1): [0, 1], ago(2): [2, 2]], today: Date()) == 2)
check("연속 기록: 하루 거르면 0", Deck.dayStreak([ago(2): [1, 0]], today: Date()) == 0 && Deck.dayStreak([:], today: Date()) == 0)
check("목표: 처음에는 20, 바꾸면 저장됨", d4.dailyGoal == 20 && { d4.dailyGoal = 50; return Deck().dailyGoal == 50 }())

// ── 보상 ──
let wd = Wardrobe.shared
for _ in 0..<4 { wd.answered(correct: true, topic: "해부학", selfGraded: false, popped: true) }
check("4문제 정답 → 4마리", wd.minis == 4)
check("하루 상한 150", { _ = wd.earn(1000); return wd.earnedToday == 150 && wd.earn(1) == 0 }())
check("사고 입기 (저장 이름 그대로)", wd.buy("scarf") && { wd.toggleWear("scarf"); return defaults.stringArray(forKey: "wardrobe.owned") ?? [] == ["scarf"] && defaults.dictionary(forKey: "wardrobe.worn") as? [String: String] ?? [:] == ["목": "scarf"] && defaults.integer(forKey: "wardrobe.minis") == 100 }())

// ── 저장소 갈아 끼우기 (iPhone 의 앱과 위젯) ──
check("기본값: 5연속 수를 저장하지 않음", defaults.object(forKey: "wardrobe.streak") == nil)
let other = UserDefaults(suiteName: "omogi.logic.other")!
other.removePersistentDomain(forName: "omogi.logic.other")
let before = defaults.dictionary(forKey: "stats") as? [String: [Int]] ?? [:]
let minisBefore = wd.minis
Deck.store = other
let sa = Deck(), sb = Deck()
sa.record(known[5], correct: true); sb.reloadRecords(); sb.record(known[6], correct: false)
let two = other.dictionary(forKey: "stats") as? [String: [Int]] ?? [:]
check("다른 저장소: 다시 읽고 쓰면 둘 다 남음", two == [known[5].q: [1, 0], known[6].q: [0, 1]] && sb.doneToday == 2)
check("다른 저장소: 원래 기록은 그대로", (defaults.dictionary(forKey: "stats") as? [String: [Int]] ?? [:]) == before)
other.set([known[5].topic], forKey: "packOff")
sa.reloadRecords()
check("다시 읽으면 과목 끄기도 반영됨", !sa.cards.contains { $0.topic == known[5].topic })
let shown = sa.cards[0]
check("문장으로 찾기: 켜 둔 문제만", sa.card(sentence: shown.q)?.why == shown.why && sa.card(sentence: known[5].q) == nil && sa.card(sentence: "없는 문장") == nil)
Wardrobe.store = other
Wardrobe.keepsStreak = true
for _ in 0..<3 { wd.answered(correct: true, topic: "", selfGraded: false, popped: false) }
check("5연속 수를 저장함", other.integer(forKey: "wardrobe.streak") == 3 && wd.minis == 3)
other.set(4, forKey: "wardrobe.streak")             // 다른 프로그램(위젯)이 하나 더 맞힌 것
check("저장된 5연속 수에서 이어짐", wd.answered(correct: true, topic: "", selfGraded: false, popped: false) == 11 && other.integer(forKey: "wardrobe.streak") == 0)
wd.answered(correct: true, topic: "", selfGraded: false, popped: false)
wd.answered(correct: false, topic: "", selfGraded: false, popped: false)
check("틀리면 5연속 수가 0", other.integer(forKey: "wardrobe.streak") == 0)
Wardrobe.keepsStreak = false
Wardrobe.store = UserDefaults.standard
Deck.store = UserDefaults.standard
check("저장소를 되돌리면 원래 옷장", wd.minis == minisBefore && defaults.object(forKey: "wardrobe.streak") == nil)
other.removePersistentDomain(forName: "omogi.logic.other")

// ── 편지 ──
final class FakeCourier: LetterCourier {
    var isHoldingMail = false
    var out = 0, told: [String] = [], lost: [String] = []
    func carryOut() -> Bool { out += 1; return true }
    func bringMail(_ text: String) -> Bool { told.append(text); return true }
    func reportLost(_ text: String) -> Bool { lost.append(text); return true }
}
let old = """
{"inbox":[{"id":"1","fromName":"지우","body":"안녕","at":"2026-12-01T00:00:00Z","read":true}],
 "sent":[{"id":"2","toID":"self","toName":"나에게","body":"옛 편지","at":"2026-12-01T00:00:00Z","lost":false,"lostTold":false}],
 "profile":{"code":"ABCD2345","name":"시험"}}
"""
try? Data(old.utf8).write(to: supportDir.appendingPathComponent("letters.json"))
letterMinMinutes = 0; letterMaxMinutes = 0; letterLossPercent = 0
let courier = FakeCourier()
let box = LetterBox(pet: courier)
check("예전 편지함을 읽음", box.inbox.count == 1 && box.sent.count == 1 && box.profile?.code == "ABCD2345")
var problem: String? = "대답 없음"
box.send("  새 편지  ", to: box.friends[0]) { problem = $0 }
check("보내기: 펫이 물고 나감", problem == nil && courier.out == 1 && box.sent.count == 2)
box.poll()
check("받기: 도착해서 열림", box.inbox.count == 2 && box.inbox[0].body == "새 편지" && box.unreadCount == 1 && courier.told.count == 1)
letterLossPercent = 100
box.send("잃어버릴 편지", to: box.friends[0]) { _ in }
box.markAllRead(); box.poll()
check("누락: 잃어버렸다고 알림", box.inbox.count == 2 && courier.lost.count == 1 && box.sent[0].lost && box.sent[0].lostTold)
check("다시 열어도 남아 있음", { let b = LetterBox(pet: nil); return b.inbox.count == 2 && b.sent.count == 3 && b.profile?.name == "시험" }())
box.send(String(repeating: "가", count: 201), to: box.friends[0]) { problem = $0 }
check("200자 넘으면 거절", problem != nil)

wipe()
try? FileManager.default.removeItem(at: supportDir)
print(failed == 0 ? "logic: all passed" : "logic: \(failed) failed")
exit(failed == 0 ? 0 : 1)
