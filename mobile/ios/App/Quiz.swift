import Foundation

// 문항 읽기, 고르기, 기록. 화면과 무관해서 check/main.swift 로 따로 점검한다.

struct Question: Hashable, Identifiable {
    let q: String
    let a: Bool
    let why: String
    let topic: String
    var id: String { q }
}

/// "문장 | O | 해설" 형식. "## 과목" 줄 아래는 그 과목이다 (packs/parts 와 같은 형식).
func parseQuestions(_ text: String) -> [Question] {
    var out: [Question] = [], topic = ""
    for line in text.split(whereSeparator: \.isNewline) {
        if line.hasPrefix("##") { topic = line.dropFirst(2).trimmingCharacters(in: .whitespaces); continue }
        let p = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard p.count >= 2, !p[0].isEmpty, p[1] == "O" || p[1] == "X" else { continue }
        out.append(Question(q: p[0], a: p[1] == "O", why: p.dropFirst(2).joined(separator: " | "), topic: topic))
    }
    return out
}

struct Record: Codable {
    var right = 0, wrong = 0
    var lastWrong = false
    var last = Date.distantPast
}

struct Progress: Codable {
    var records: [String: Record] = [:]
    var days: [String: Int] = [:]          // "2026-12-23" → 푼 수
    var topicsOff: Set<String> = []
    var flagged: Set<String> = []          // "이상해요"로 표시한 문장

    static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    mutating func answer(_ q: Question, correct: Bool, now: Date = .now) {
        var r = records[q.id] ?? Record()
        if correct { r.right += 1 } else { r.wrong += 1 }
        r.lastWrong = !correct
        r.last = now
        records[q.id] = r
        days[Self.day(now), default: 0] += 1
    }

    /// 이어서 푼 날 수. 오늘 아직 안 풀었으면 어제까지 센다.
    func streak(now: Date = .now) -> Int {
        var d = now, n = 0
        if days[Self.day(d)] == nil { d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        while days[Self.day(d)] != nil { n += 1; d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        return n
    }

    func wrongOnes(_ all: [Question]) -> [Question] { all.filter { records[$0.id]?.lastWrong == true } }

    /// 한 판: 틀렸던 문제 최대 3개, 안 푼 문제, 오래된 문제 순으로 채우고 섞는다. 표시한 문항과 끈 과목은 뺀다.
    func pick(_ n: Int, from all: [Question]) -> [Question] {
        let pool = all.filter { !topicsOff.contains($0.topic) && !flagged.contains($0.id) }.shuffled()
        let wrong = pool.filter { records[$0.id]?.lastWrong == true }.prefix(3)
        let fresh = pool.filter { records[$0.id] == nil }.prefix(n - wrong.count)
        var out = Array(wrong) + fresh
        if out.count < n {
            let have = Set(out)
            let old = pool.filter { !have.contains($0) }.sorted { records[$0.id]!.last < records[$1.id]!.last }
            out += old.prefix(n - out.count)
        }
        return out.shuffled()
    }

    static func load(_ url: URL) -> Progress {
        guard let data = try? Data(contentsOf: url) else { return Progress() }
        if let p = try? JSONDecoder().decode(Progress.self, from: data) { return p }
        // 읽지 못한 기록은 덮어쓰지 않고 옆에 남긴다
        try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("broken-\(Int(Date.now.timeIntervalSince1970))"))
        return Progress()
    }

    func save(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
