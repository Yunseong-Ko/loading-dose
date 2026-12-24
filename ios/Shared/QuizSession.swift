// 지금 떠 있는 문제와 답. 앱과 위젯은 이 파일로만 기록을 바꾸고, 화면은 돌려받은 QuizSnapshot 을 그리기만 한다.
import Foundation

/// 어디서 풀었는지
enum Place: Int { case widget = 0, app = 1 }

/// 화면에 그릴 것 전부
struct QuizSnapshot: Equatable {
    enum Mode: Equatable {
        case needsNotice                 // 공부용 안내를 아직 확인하지 않음
        case question
        case answered(correct: Bool)
        case unavailable                 // 기록 파일을 못 읽음
    }
    var mode: Mode
    var ticket = ""                      // 낸 문제마다 다른 표. 옛 화면에서 누른 버튼을 가려낸다
    var topic = ""
    var q = ""
    var why = ""
    var answer = false
    var earned = 0                       // 이 답으로 받은 꼬마 뱁새
    var flagged = false                  // 이상하다고 표시한 문항인지
    var doneToday = 0
    var goal = 20
    var wear: [Int] = []                 // 입은 옷의 줄 번호 (겹치는 순서)

    /// 위젯을 고르는 화면에 보이는 예시
    static let sample = QuizSnapshot(mode: .question, topic: "순환기", q: defaultCards[1].q, why: defaultCards[1].why, answer: defaultCards[1].a, doneToday: 7)

    func afterMidnight() -> QuizSnapshot {
        var s = self
        s.doneToday = 0
        return s
    }
}

final class QuizSession {
    static let appGroup = "group.com.omogi.ios"
    static let shared: QuizSession = {
        let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
        assert(group != nil, "App Group 이 없으면 앱과 위젯이 기록을 같이 볼 수 없다")
        return QuizSession(folder: group ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
    }()

    let deck: Deck
    private let store: FileStore

    init(folder: URL) {
        store = FileStore(file: folder.appendingPathComponent("records.plist"))
        Deck.dir = folder                // 내 문제·Anki 파일은 iPhone 에 없다. 빈 폴더를 보게 한다
        Deck.reviewsOn = true
        Deck.store = store
        Wardrobe.store = store
        Wardrobe.keepsStreak = true
        deck = Deck()
    }

    /// 기록을 새로 읽고 body 를 한 뒤 저장한다. 기록을 만지는 일은 모두 여기를 지난다.
    private func run<T>(_ body: () throws -> T) throws -> T {
        return try store.transaction {
            Deck.store = store
            Wardrobe.store = store
            deck.reloadRecords()
            deck.lastQ = now?.sentence
            Wardrobe.shared.progress = { [deck] in
                deck.topicStats.reduce((seen: 0, total: 0)) { (seen: $0.seen + $1.seen, total: $0.total + $1.total) }
            }
            return try body()
        }
    }

    private func show(_ body: () -> Void) -> QuizSnapshot {
        return (try? run { body(); return snapshot() }) ?? QuizSnapshot(mode: .unavailable)
    }

    // ── 지금 문제 ── 저장 모양: [표, 문장, 고른 답("" · "O" · "X"), 받은 수, 과목]
    private struct Now { var ticket: String; var sentence: String; var choice: String; var earned: Int; var topic: String }
    private var now: Now? {
        get {
            guard let v = store.stringArray(forKey: "now"), v.count == 5 else { return nil }
            return Now(ticket: v[0], sentence: v[1], choice: v[2], earned: Int(v[3]) ?? 0, topic: v[4])
        }
        set { store.set(newValue.map { [$0.ticket, $0.sentence, $0.choice, String($0.earned), $0.topic] }, forKey: "now") }
    }

    private func deal() -> (Now, Card) {
        let c = deck.pick()
        let n = Now(ticket: UUID().uuidString, sentence: c.q, choice: "", earned: 0, topic: c.topic)
        now = n
        return (n, c)
    }

    private func snapshot() -> QuizSnapshot {
        var s = QuizSnapshot(mode: .needsNotice, doneToday: deck.doneToday, goal: deck.dailyGoal, wear: Wardrobe.shared.wornRows)
        guard store.bool(forKey: "notice") else { return s }
        // 떠 있던 문장이 없어졌으면(과목을 껐거나 앱이 바뀌었으면) 새 문제를 낸다
        let (n, c) = now.flatMap { n in deck.card(sentence: n.sentence, topic: n.topic).map { (n, $0) } } ?? deal()
        s.mode = n.choice.isEmpty ? .question : .answered(correct: (n.choice == "O") == c.a)
        s.ticket = n.ticket
        s.topic = c.topic
        s.q = c.q
        s.why = c.why
        s.answer = c.a
        s.earned = n.earned
        s.flagged = deck.isFlagged(c.q)
        return s
    }

    func current() -> QuizSnapshot { return show {} }

    /// 답한다. 지금 떠 있는 문제가 아니거나 이미 답했으면 아무것도 바꾸지 않는다.
    func answer(_ choice: Bool, ticket: String, place: Place) -> QuizSnapshot {
        return show {
            guard store.bool(forKey: "notice"), var n = now, n.ticket == ticket, n.choice.isEmpty,
                  let c = deck.card(sentence: n.sentence, topic: n.topic) else { return }
            let correct = choice == c.a
            deck.record(c, correct: correct)
            n.choice = choice ? "O" : "X"
            n.earned = Wardrobe.shared.answered(correct: correct, topic: c.topic, selfGraded: false, popped: false)
            now = n
            var log = places
            log[Wardrobe.today(), default: [0, 0]][place.rawValue] += 1
            if log.count > 400, let oldest = log.keys.min() { log[oldest] = nil }
            store.set(log, forKey: "placeLog")
        }
    }

    func next(ticket: String) -> QuizSnapshot {
        return show {
            guard let n = now, n.ticket == ticket, !n.choice.isEmpty else { return }
            _ = deal()
        }
    }

    func acceptNotice() -> QuizSnapshot { return show { store.set(true, forKey: "notice") } }

    /// 옷·과목·목표를 바꾼다. 저장하지 못했으면 false
    func edit(_ body: (Deck, Wardrobe) -> Void) -> Bool {
        return (try? run { body(deck, Wardrobe.shared); return true }) ?? false
    }

    /// 날짜별로 어디서 풀었는지: "yyyy-MM-dd" → [위젯, 앱]. 마지막으로 읽은 기록에서 꺼낸다.
    func placeLog() -> [String: [Int]] { return places }
    private var places: [String: [Int]] {
        return (store.dictionary(forKey: "placeLog") as? [String: [Int]] ?? [:]).filter { $0.value.count == 2 }
    }

    /// 푼 기록·복습·꼬마 뱁새·옷·배지·이상하다고 표시한 문항을 모두 지운다. 과목·목표·알림·안내 확인은 남긴다.
    func eraseAll() -> Bool {
        let done: Void? = try? run {
            for k in ["stats", "review", "day", "dayDone", "dayLog", "streak", "now", "placeLog", "flagged"] + store.keys.filter({ $0.hasPrefix("wardrobe.") }) {
                store.removeObject(forKey: k)
            }
            deck.reloadRecords()
        }
        guard done != nil else { return false }
        store.removeBackups()
        return true
    }
}
