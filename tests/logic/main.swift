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

// ── 보상 ──
let wd = Wardrobe.shared
for _ in 0..<4 { wd.answered(correct: true, topic: "해부학", selfGraded: false, popped: true) }
check("4문제 정답 → 4마리", wd.minis == 4)
check("하루 상한 150", { _ = wd.earn(1000); return wd.earnedToday == 150 && wd.earn(1) == 0 }())
check("사고 입기 (저장 이름 그대로)", wd.buy("scarf") && { wd.toggleWear("scarf"); return defaults.stringArray(forKey: "wardrobe.owned") ?? [] == ["scarf"] && defaults.dictionary(forKey: "wardrobe.worn") as? [String: String] ?? [:] == ["목": "scarf"] && defaults.integer(forKey: "wardrobe.minis") == 100 }())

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
