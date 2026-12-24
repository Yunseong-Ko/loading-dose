// 퀴즈의 알맹이: 문항(Card), 문항 읽기, 고르기와 기록(Deck). 화면 코드(AppKit)를 쓰지 않는다.
// Loading Dose(mac/)와 Omogi(omogi/)가 같이 쓰고, 나중에 iPhone 판도 이 파일을 그대로 쓴다.
// 화면은 quiz.swift 에 있다. 여기에 import Cocoa 를 넣지 말 것 (CI 가 iOS 로도 컴파일해 확인한다).
// 저장: UserDefaults 의 stats, day, dayDone, dayLog, streak, scope, packOff, ownOff, mixOX — 이름과 모양을 바꾸면 기록이 끊긴다.
import Foundation

/// 기록을 두는 곳. Mac 은 UserDefaults 그대로이고, iPhone 은 앱과 위젯이 같이 보는 파일(ios/Shared/FileStore.swift)이다.
protocol RecordStore: AnyObject {
    func object(forKey: String) -> Any?
    func dictionary(forKey: String) -> [String: Any]?
    func stringArray(forKey: String) -> [String]?
    func string(forKey: String) -> String?
    func integer(forKey: String) -> Int
    func bool(forKey: String) -> Bool
    func set(_ value: Any?, forKey: String)
    func removeObject(forKey: String)
}
extension UserDefaults: RecordStore {}

struct Card {
    let q: String
    let a: Bool
    let why: String
    var key: String = ""                                 // 기록용 (비우면 문장 자체)
    var cloze: [(text: String, blank: Bool)]? = nil      // 빈칸 카드일 때의 조각들. blank 인 조각이 가려진다
    var hint: String = ""
    var topic: String = ""                               // 단원명
    var statKey: String { return key.isEmpty ? q : key }
}

let defaultCards: [Card] = [
    Card(q: "제1형 당뇨병은 췌장 β세포의 자가면역성 파괴로 발생한다.", a: true, why: "β세포 파괴로 인슐린이 절대적으로 부족해진다."),
    Card(q: "심전도의 P파는 심실의 탈분극을 나타낸다.", a: false, why: "P파는 심방 탈분극, 심실 탈분극은 QRS파다."),
    Card(q: "와파린은 비타민 K 의존성 응고인자(II, VII, IX, X)의 합성을 억제한다.", a: true, why: "비타민 K 환원효소(VKORC1)를 억제한다."),
    Card(q: "좌심실에서 나온 혈액은 폐동맥으로 박출된다.", a: false, why: "좌심실 → 대동맥, 우심실 → 폐동맥."),
    Card(q: "그레이브스병에서는 혈중 TSH가 증가한다.", a: false, why: "갑상샘호르몬 과다에 의한 음성 되먹임으로 TSH는 감소한다."),
    Card(q: "헤파린의 해독제는 프로타민 황산염이다.", a: true, why: "와파린의 해독제는 비타민 K다."),
    Card(q: "부교감신경이 흥분하면 심박수가 증가한다.", a: false, why: "미주신경(부교감) 자극은 심박수를 낮춘다."),
    Card(q: "알도스테론은 집합관에서 Na⁺ 재흡수와 K⁺ 분비를 촉진한다.", a: true, why: "그래서 과다하면 고혈압·저칼륨혈증이 생긴다."),
    Card(q: "페니실린은 세균의 단백질 합성을 억제한다.", a: false, why: "펩티도글리칸 교차결합을 막아 세포벽 합성을 억제한다."),
    Card(q: "대사성 산증에서는 보상으로 과호흡이 나타날 수 있다.", a: true, why: "CO₂를 내보내 pH를 올리려는 호흡성 보상(쿠스마울 호흡)."),
]

// "문장 | O | 해설" 형식. 크롬 확장 프로그램과 같은 형식이다.
func parseCards(_ text: String) -> [Card] {
    var out: [Card] = []
    var topic = ""   // "## 과목" 줄 아래의 문제는 그 과목으로 묶인다
    for line in text.components(separatedBy: .newlines) {
        let raw = line.trimmingCharacters(in: .whitespaces)
        if raw.hasPrefix("##") {
            topic = String(raw.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            continue
        }
        if raw.isEmpty || raw.hasPrefix("#") { continue }
        let parts = raw.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2, !parts[0].isEmpty else { continue }
        let ans = parts[1].uppercased()
        guard ans == "O" || ans == "X" else { continue }
        out.append(Card(q: parts[0], a: ans == "O", why: parts.dropFirst(2).joined(separator: " | "), topic: topic))
    }
    return out
}

// Anki 에서 가져온 빈칸(Cloze) 노트 하나. text 에는 {{c1::정답::힌트}} 표시가 그대로 들어 있다.
struct AnkiNote {
    let id: String
    let group: String   // 덱 경로의 앞 두 단계. 예: "Allen Cloze::순환기"
    let title: String
    let text: String
    let extra: String
}

let clozePattern = try! NSRegularExpression(pattern: "\\{\\{c(\\d+)::(.*?)\\}\\}", options: [.dotMatchesLineSeparators])

// 노트에서 빈칸 번호 하나를 골라 카드로 만든다. 나머지 빈칸은 정답을 채워서 보여 준다.
func makeClozeCard(_ n: AnkiNote) -> Card {
    let ns = n.text as NSString
    let matches = clozePattern.matches(in: n.text, range: NSRange(location: 0, length: ns.length))
    let indices = Array(Set(matches.map { ns.substring(with: $0.range(at: 1)) }))
    let chosen = indices.randomElement() ?? "1"
    var segs: [(text: String, blank: Bool)] = []
    var hint = ""
    var pos = 0
    for m in matches {
        if m.range.location > pos {
            segs.append((ns.substring(with: NSRange(location: pos, length: m.range.location - pos)), false))
        }
        let inner = ns.substring(with: m.range(at: 2)).components(separatedBy: "::")
        let isBlank = ns.substring(with: m.range(at: 1)) == chosen
        if isBlank && inner.count > 1 { hint = inner[1] }
        segs.append((inner[0], isBlank))
        pos = m.range.location + m.range.length
    }
    if pos < ns.length { segs.append((ns.substring(from: pos), false)) }
    let plain = segs.map { $0.blank ? "[ ? ]" : $0.text }.joined()
    return Card(q: plain, a: true, why: n.extra, key: "a:" + n.id, cloze: segs, hint: hint, topic: n.title)
}

final class Deck {
    /// 기록을 두는 곳. 바꾼 뒤에는 reloadRecords() 를 부른다.
    static var store: RecordStore = UserDefaults.standard

    /// 내 문제(cards.txt)와 가져온 Anki 카드(anki.tsv)를 두는 폴더. Loading Dose 는 예전 이름 Enter 를 그대로 쓰고,
    /// Omogi 는 시작할 때 자기 폴더로 바꾼다 (Deck 을 만들기 전에).
    static var dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Enter", isDirectory: true)
    static var file: URL { return dir.appendingPathComponent("cards.txt") }
    static var ankiFile: URL { return dir.appendingPathComponent("anki.tsv") }

    private(set) var cards = defaultCards
    private(set) var groups: [(name: String, count: Int)] = []   // 가져온 Anki 범위 목록
    private(set) var scope: Set<String> = []                     // 고른 시험범위
    private var ankiNotes: [AnkiNote] = []
    private var pool: [AnkiNote] = []                            // 시험범위에 드는 노트
    private var stats: [String: [Int]] = [:]  // 문장 → [맞힌 횟수, 틀린 횟수]
    var lastQ: String?                        // 방금 낸 문장. 바로 다시 내지 않는다
    private var hasOwnCards = false   // cards.txt 에 직접 넣은(또는 AI 로 만든) 문제가 있는지
    private var own: [Card] = []      // cards.txt 의 문제 중 켜 둔 덱의 것
    private var ownAll: [Card] = []   // cards.txt 의 문제 전부
    private(set) var ownOff: Set<String> = []   // 끈 내 덱 ("## 이름" 단위)
    // 앱에 들어 있는 기본 제공 퀴즈 (packs/kmle.txt)
    private let builtin: [Card] = Bundle.main.url(forResource: "kmle", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map(parseCards) ?? []
    private(set) var packOff: Set<String> = []   // 끈 기본 제공 과목

    // 기본 제공 과목 목록 (파일에 나온 순서)
    var packTopics: [(name: String, count: Int)] {
        var order: [String] = []
        var counts: [String: Int] = [:]
        for c in builtin {
            if counts[c.topic] == nil { order.append(c.topic) }
            counts[c.topic, default: 0] += 1
        }
        return order.map { (name: $0, count: counts[$0]!) }
    }

    func togglePack(_ topic: String) {
        if packOff.contains(topic) { packOff.remove(topic) } else { packOff.insert(topic) }
        Deck.store.set(Array(packOff).sorted(), forKey: "packOff")
        reload()
    }

    func setAllPacks(on: Bool) {
        packOff = on ? [] : Set(packTopics.map { $0.name })
        Deck.store.set(Array(packOff).sorted(), forKey: "packOff")
        reload()
    }

    // 내 덱 목록: cards.txt 의 "## 이름" 단위 (파일에 나온 순서). 이름 없는 문제는 "" 로 묶인다.
    var ownTopics: [(name: String, count: Int)] {
        var order: [String] = []
        var counts: [String: Int] = [:]
        for c in ownAll {
            if counts[c.topic] == nil { order.append(c.topic) }
            counts[c.topic, default: 0] += 1
        }
        return order.map { (name: $0, count: counts[$0]!) }
    }

    func toggleOwn(_ topic: String) {
        if ownOff.contains(topic) { ownOff.remove(topic) } else { ownOff.insert(topic) }
        Deck.store.set(Array(ownOff).sorted(), forKey: "ownOff")
        reload()
    }

    var ownCount: Int { return own.count }                                            // 켜 둔 내 덱의 문항 수
    var packCount: Int { return builtin.filter { !packOff.contains($0.topic) }.count }   // 켜 둔 기본 제공 문항 수
    /// 과목별 기록: 문항 수, 한 번이라도 푼 문항 수, 맞힌 횟수, 틀린 횟수 (기본 제공 문항만, 파일에 나온 순서)
    struct TopicStat { let name: String; let total: Int; let seen: Int; let right: Int; let wrong: Int }
    var topicStats: [TopicStat] {
        var order: [String] = []
        var acc: [String: [Int]] = [:]
        for c in builtin {
            if acc[c.topic] == nil { order.append(c.topic); acc[c.topic] = [0, 0, 0, 0] }
            acc[c.topic]![0] += 1
            if let s = stats[c.statKey], s.count >= 2, s[0] + s[1] > 0 {
                acc[c.topic]![1] += 1
                acc[c.topic]![2] += s[0]
                acc[c.topic]![3] += s[1]
            }
        }
        return order.map { TopicStat(name: $0, total: acc[$0]![0], seen: acc[$0]![1], right: acc[$0]![2], wrong: acc[$0]![3]) }
    }
    /// 날짜별로 푼 수: "yyyy-MM-dd" → [맞힘, 틀림]. 이 기록은 이 기능이 생긴 뒤부터 쌓인다.
    private(set) var dayLog: [String: [Int]] = [:]

    // ── 복습 간격 · 틀린 문제 노트 · 오늘 목표 (Omogi 만 켠다. Loading Dose 는 예전 그대로 뽑는다) ──
    static var reviewsOn = false
    /// 단계별로 며칠 뒤에 다시 낼지. 틀리면 0단계(내일), 때가 되어 맞히면 한 단계씩 늘어난다.
    static let reviewDays = [1, 3, 7, 14, 30, 60]
    static let goals = [10, 20, 30, 50]
    /// 문장 → [단계, 다시 낼 날]. 날은 2001-01-01 부터 센 날수다. 이 기능 전의 기록에는 없고, 없으면 아직 정해지지 않은 것이다.
    private var review: [String: [Int]] = [:]

    static func dayNumber(_ date: Date = Date()) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let start = cal.date(from: DateComponents(year: 2001, month: 1, day: 1)) ?? Date(timeIntervalSinceReferenceDate: 0)
        return cal.dateComponents([.day], from: start, to: cal.startOfDay(for: date)).day ?? 0
    }

    /// 답한 뒤의 [단계, 다시 낼 날]. wrongBefore 는 예전에 틀린 적이 있는지 (기록이 없던 문제의 첫 단계를 정한다).
    static func nextReview(_ prev: [Int]?, correct: Bool, wrongBefore: Bool, today: Int) -> [Int] {
        if !correct { return [0, today + reviewDays[0]] }
        if let p = prev, p.count == 2 {
            if p[1] > today { return p }                       // 때가 되기 전에 맞힌 것은 간격을 늘리지 않는다
            let step = min(max(p[0], 0) + 1, reviewDays.count - 1)
            return [step, today + reviewDays[step]]
        }
        let step = wrongBefore ? 1 : 2                         // 처음부터 맞힌 문제는 일주일 뒤에
        return [step, today + reviewDays[step]]
    }

    /// 틀린 문제 노트: 틀린 적이 있고, 아직 두 번 이어서(간격을 두고) 맞히지 못한 문제. 다시 볼 날이 가까운 순서.
    struct WrongItem { let card: Card; let wrong: Int; let inDays: Int? }     // inDays: nil 이면 아직 날짜가 없음, 0 이면 오늘
    var wrongNote: [WrongItem] {
        let today = Deck.dayNumber()
        var out: [WrongItem] = [], seen: Set<String> = []
        for c in ownAll + builtin where !isFlagged(c.q) {
            guard let s = stats[c.statKey], s.count >= 2, s[1] > 0, seen.insert(c.statKey).inserted else { continue }
            if let r = review[c.statKey], r.count == 2 {
                if r[0] < 2 { out.append(WrongItem(card: c, wrong: s[1], inDays: max(0, r[1] - today))) }
            } else if s[0] <= s[1] {                           // 예전 기록: 순서를 모르니 맞힌 횟수가 더 많으면 뺀다
                out.append(WrongItem(card: c, wrong: s[1], inDays: nil))
            }
        }
        return out.enumerated().sorted { ($0.element.inDays ?? 9999, $0.offset) < ($1.element.inDays ?? 9999, $1.offset) }.map { $0.element }
    }
    /// 오늘 다시 볼 때가 된 문제 수 (켜 둔 문제 중)
    var dueCount: Int {
        let today = Deck.dayNumber()
        return cards.filter { isDue($0, today) && !isFlagged($0.q) }.count
    }
    private func isDue(_ c: Card, _ today: Int) -> Bool {
        guard let r = review[c.statKey], r.count == 2 else { return false }
        return r[1] <= today
    }

    // ── 이상하다고 표시한 문항 (iPhone 앱만 쓴다) ──
    /// [과목, 문장], 표시한 순서. 표시한 문장은 어느 과목에서도 새로 내지 않고 틀린 문제 노트에서도 뺀다.
    private var flags: [[String]] = [] { didSet { flaggedQ = Set(flags.map { $0[1] }) } }
    private var flaggedQ: Set<String> = []
    func isFlagged(_ q: String) -> Bool { return flaggedQ.contains(q) }
    func flag(_ c: Card, _ on: Bool) {
        guard isFlagged(c.q) != on else { return }
        if on { flags.append([c.topic, c.q]) } else { flags.removeAll { $0[1] == c.q } }
        Deck.store.set(flags, forKey: "flagged")
    }
    /// 표시한 문항들. 앱이 바뀌어 없어진 문장은 뺀다.
    var flaggedCards: [Card] {
        guard !flags.isEmpty else { return [] }
        let known = Dictionary(grouping: builtin.filter { isFlagged($0.q) }, by: { $0.q })
        return flags.compactMap { f in known[f[1]].flatMap { same in same.first { $0.topic == f[0] } ?? same.first } }
    }

    /// 하루에 풀 문제 수 (표시만 한다)
    var dailyGoal: Int {
        get { let g = Deck.store.integer(forKey: "dailyGoal"); return Deck.goals.contains(g) ? g : 20 }
        set { Deck.store.set(newValue, forKey: "dailyGoal") }
    }
    /// 화면 확인용: 메모리에만 보기 기록을 채운다 (저장하지 않는다).
    func debugFill() {
        stats = [:]; review = [:]; dayLog = [:]
        let today = Deck.dayNumber()
        for (i, c) in builtin.prefix(12).enumerated() {
            stats[c.statKey] = i < 7 ? [i % 2, 1 + i % 3] : [2, 0]
            if i < 6 { review[c.statKey] = [i % 2, today + i] }
        }
        stats[builtin[6].statKey] = [0, 1]                     // 예전 기록처럼 날짜가 없는 것
        for back in 0..<3 { dayLog[Deck.key(Date().addingTimeInterval(Double(-back) * 86400))] = [8, 4] }
        day = Deck.today(); dayDone = 12
    }
    var doneToday: Int { rollDay(); return dayDone }
    /// 하루도 거르지 않고 푼 날수. 오늘 아직 안 풀었으면 어제까지로 센다.
    var dayStreak: Int { return Deck.dayStreak(dayLog, today: Date()) }
    static func dayStreak(_ log: [String: [Int]], today: Date) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        func solved(_ back: Int) -> Bool {
            guard let d = cal.date(byAdding: .day, value: -back, to: today) else { return false }
            return (log[key(d)] ?? []).reduce(0, +) > 0
        }
        var n = 0, back = solved(0) ? 0 : 1
        while solved(back) { n += 1; back += 1 }
        return n
    }

    private var day = ""        // 오늘 날짜 (yyyy-MM-dd)
    private var dayDone = 0     // 오늘 푼 문제 수
    private var streak = 0      // 연속 정답

    private static func today() -> String { return key(Date()) }
    private static func key(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")      // 사용자 달력(불기·일본력 등)과 상관없이 서기 날짜로
        f.calendar = Calendar(identifier: .gregorian)
        return f.string(from: date)
    }

    private func rollDay() {
        let t = Deck.today()
        if day != t { day = t; dayDone = 0 }
    }

    var poolCount: Int { return pool.count }
    var hasProgress: Bool { rollDay(); return dayDone > 0 }
    var summary: String {
        rollDay()
        if dayDone == 0 { return "문제 \(pool.isEmpty ? cards.count : pool.count)개 준비됨" }
        return "오늘 \(dayDone)문제" + (streak >= 2 ? " · 연속 \(streak)" : "")
    }

    init() {
        reloadRecords()
        loadAnki()
    }

    /// 저장된 기록을 다시 읽는다 (다른 프로그램이 같은 저장소에 쓴 것까지).
    func reloadRecords() {
        let d = Deck.store
        stats = (d.dictionary(forKey: "stats") as? [String: [Int]]) ?? [:]
        day = d.string(forKey: "day") ?? ""
        dayLog = (d.dictionary(forKey: "dayLog") as? [String: [Int]]) ?? [:]
        review = (d.dictionary(forKey: "review") as? [String: [Int]]) ?? [:]
        dayDone = d.integer(forKey: "dayDone")
        streak = d.integer(forKey: "streak")
        scope = Set(d.stringArray(forKey: "scope") ?? [])
        packOff = Set(d.stringArray(forKey: "packOff") ?? [])
        flags = (d.object(forKey: "flagged") as? [[String]] ?? []).filter { $0.count == 2 }
        ownOff = Set(d.stringArray(forKey: "ownOff") ?? [])
        reload()
    }

    /// 켜 둔 문제 중에서 문장이 같은 것. 두 과목에 같은 문장이 있을 수 있어 과목을 알면 과목도 맞춘다
    func card(sentence: String, topic: String? = nil) -> Card? { return cards.first { $0.q == sentence && (topic == nil || $0.topic == topic) } }

    func reload() {
        let parsed = (try? String(contentsOf: Deck.file, encoding: .utf8)).map(parseCards) ?? []
        // 예전 판이 파일에 써 넣던 예시 10문제는 내 문제로 치지 않는다.
        ownAll = parsed.filter { c in !defaultCards.contains { $0.q == c.q } }
        own = ownAll.filter { !ownOff.contains($0.topic) }
        hasOwnCards = !own.isEmpty
        cards = own + builtin.filter { !packOff.contains($0.topic) }
        if cards.isEmpty { cards = defaultCards }
    }

    // 시험범위(Anki)를 골랐을 때도 내 O/X 문제를 3문제에 1문제꼴로 섞을지
    var mixOX: Bool {
        get { return Deck.store.object(forKey: "mixOX") as? Bool ?? true }
        set { Deck.store.set(newValue, forKey: "mixOX") }
    }

    // 가져오기로 만들어 둔 anki.tsv 를 읽는다. 한 줄: id, 범위, 단원, 문장, 해설 (탭 구분)
    func loadAnki() {
        var notes: [AnkiNote] = []
        var counts: [String: Int] = [:]
        if let text = try? String(contentsOf: Deck.ankiFile, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard f.count >= 5 else { continue }
                notes.append(AnkiNote(id: f[0], group: f[1], title: f[2], text: f[3], extra: f[4]))
                counts[f[1], default: 0] += 1
            }
        }
        ankiNotes = notes
        groups = counts.map { (name: $0.key, count: $0.value) }.sorted { $0.name < $1.name }
        rebuildPool()
    }

    func setScope(_ s: Set<String>, save: Bool = true) {
        scope = s
        if save { Deck.store.set(Array(s).sorted(), forKey: "scope") }
        rebuildPool()
    }

    private func rebuildPool() {
        pool = scope.isEmpty ? [] : ankiNotes.filter { scope.contains($0.group) }
    }

    // 편집용 파일이 없으면 기본 예시로 만들어 둔다.
    func ensureFile() {
        let fm = FileManager.default
        if fm.fileExists(atPath: Deck.file.path) { return }
        try? fm.createDirectory(at: Deck.dir, withIntermediateDirectories: true)
        let text = "# 내 O/X 문제. 한 줄에 문제 하나: 문장 | O 또는 X | 해설\n# \"## 과목\" 줄을 넣으면 그 아래 문제가 그 과목으로 묶입니다. '#' 하나로 시작하는 줄은 무시됩니다.\n# 저장하면 다음 카드부터 반영됩니다. 기본 제공 퀴즈는 ⏎ 메뉴 → 시험범위에서 켜고 끕니다.\n\n## 내 문제\n"
        try? text.write(to: Deck.file, atomically: true, encoding: .utf8)
    }

    func pick() -> Card {
        if !pool.isEmpty && !(mixOX && hasOwnCards && Int.random(in: 0..<3) == 0) { return pickCloze() }
        // 틀린 문제일수록 자주, 많이 맞힌 문제일수록 드물게.
        // 시험범위(Anki)에 섞어 낼 때는 내 문제에서만, 아니면 내 문제 + 기본 제공 퀴즈에서 뽑는다.
        let all = pool.isEmpty ? cards : own, open = all.filter { !isFlagged($0.q) }
        let source = open.isEmpty ? all : open               // 켜 둔 문제를 모두 이상하다고 표시했으면 어쩔 수 없이 다시 낸다
        var candidates = source.count > 1 ? source.filter { $0.q != lastQ } : source
        if Deck.reviewsOn {
            // 다시 볼 때가 된 문제가 있으면 두 번에 한 번은 그중에서 낸다. 때가 안 된 문제는 다른 문제가 남아 있는 한 내지 않는다.
            let today = Deck.dayNumber()
            let due = candidates.filter { isDue($0, today) }
            if !due.isEmpty && Bool.random() { candidates = due }
            else {
                let free = candidates.filter { review[$0.statKey] == nil || isDue($0, today) }
                if !free.isEmpty { candidates = free }
            }
        }
        let weights = candidates.map { c -> Double in
            let s = stats[c.statKey] ?? [0, 0]
            return max(0.25, 1 + 2 * Double(s[1]) - 0.5 * Double(s[0]))
        }
        var r = Double.random(in: 0..<weights.reduce(0, +))
        var chosen = candidates[candidates.count - 1]
        for (i, w) in weights.enumerated() {
            r -= w
            if r <= 0 { chosen = candidates[i]; break }
        }
        lastQ = chosen.q
        return chosen
    }

    // 세 번에 한 번은 "몰랐음"이 더 많은 카드에서, 나머지는 범위 전체에서 무작위로 뽑는다.
    private func pickCloze() -> Card {
        var from = pool
        if Int.random(in: 0..<3) == 0 {
            let missed = pool.filter { n in
                guard let s = stats["a:" + n.id] else { return false }
                return s[1] > s[0]
            }
            if !missed.isEmpty { from = missed }
        }
        var n = from.randomElement()!
        if n.id == lastQ, let other = pool.randomElement() { n = other }
        lastQ = n.id
        return makeClozeCard(n)
    }

    func record(_ c: Card, correct: Bool) {
        var s = stats[c.statKey] ?? [0, 0]
        if Deck.reviewsOn && c.cloze == nil {
            review[c.statKey] = Deck.nextReview(review[c.statKey], correct: correct, wrongBefore: s[1] > 0, today: Deck.dayNumber())
            Deck.store.set(review, forKey: "review")
        }
        s[correct ? 0 : 1] += 1
        stats[c.statKey] = s
        rollDay()
        dayDone += 1
        streak = correct ? streak + 1 : 0
        var today = dayLog[day] ?? [0, 0]
        today[correct ? 0 : 1] += 1
        dayLog[day] = today
        if dayLog.count > 400, let oldest = dayLog.keys.min() { dayLog[oldest] = nil }
        let d = Deck.store
        d.set(dayLog, forKey: "dayLog")
        d.set(stats, forKey: "stats")
        d.set(day, forKey: "day")
        d.set(dayDone, forKey: "dayDone")
        d.set(streak, forKey: "streak")
    }
}
