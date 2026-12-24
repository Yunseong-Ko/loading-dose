import Foundation
// 실행: mobile/ios/check.sh
let qs = parseQuestions(try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8))
precondition(qs.count > 2700 && Set(qs.map(\.topic)).count == 25 && Set(qs).count == qs.count)
precondition(qs.allSatisfy { !$0.why.isEmpty && !$0.topic.isEmpty })
precondition(parseQuestions("## 가\n문장 | X | 해|설\n틀린 줄\n | O | 빈 문장") == [Question(q: "문장", a: false, why: "해 | 설", topic: "가")])

var p = Progress()
let now = Date.now, yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
for q in qs.prefix(5) { p.answer(q, correct: false, now: yesterday) }
precondition(p.streak(now: now) == 1 && p.wrongOnes(qs).count == 5)
let round = p.pick(10, from: qs)
precondition(round.count == 10 && Set(round).count == 10 && round.filter { p.records[$0.id] != nil }.count == 3)
p.answer(qs[0], correct: true, now: now)
precondition(p.streak(now: now) == 2 && p.wrongOnes(qs).count == 4)

// 끈 과목과 표시한 문항은 나오지 않는다. 문항이 모자라면 있는 만큼만 준다.
p.topicsOff = Set(qs.map(\.topic)).subtracting(["종양"])
let onco = qs.filter { $0.topic == "종양" }
p.flagged = Set(onco.dropFirst(4).map(\.id))
precondition(Set(p.pick(10, from: qs)) == Set(onco.prefix(4)))
for q in onco.prefix(4) { p.answer(q, correct: true) }
precondition(p.pick(10, from: qs).count == 4)
p.topicsOff = Set(qs.map(\.topic))
precondition(p.pick(10, from: qs).isEmpty)

let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), f = dir.appendingPathComponent("p.json")
try! p.save(f)
precondition(Progress.load(f).records.count == p.records.count)
try! Data("깨짐".utf8).write(to: f)
precondition(Progress.load(f).records.isEmpty)
precondition(try! FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.contains("broken") })
print("점검 통과: \(qs.count)문항")
