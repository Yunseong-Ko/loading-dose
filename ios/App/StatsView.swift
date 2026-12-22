import SwiftUI

private let gregorian = Calendar(identifier: .gregorian)      // 사용자 달력(불기·일본력 등)과 상관없이 서기 날짜로

/// 날짜별 칸: 한 줄이 한 주(일요일부터), 마지막이 이번 주. 아직 오지 않은 날은 nil. 값은 "yyyy-MM-dd"
func calendarWeeks(_ count: Int, now: Date) -> [[String?]] {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = gregorian
    let today = gregorian.startOfDay(for: now), weekday = gregorian.component(.weekday, from: today) - 1
    return (0..<count).map { w in
        (0..<7).map { d in
            let back = (count - 1 - w) * 7 + weekday - d
            return back < 0 ? nil : gregorian.date(byAdding: .day, value: -back, to: today).map(f.string)
        }
    }
}

/// log: [맞힘, 틀림], places: [위젯, 앱]
func dayText(_ key: String, log: [Int], places: [Int]) -> String {
    let p = key.split(separator: "-").compactMap { Int($0) }
    let day = p.count == 3 ? "\(p[1])월 \(p[2])일" : key
    let where_ = places.count == 2 ? " (위젯 \(places[0]) · 앱 \(places[1]))" : ""
    return "\(day) · \(log.reduce(0, +))문제\(where_)"
}

/// 최근 7일과 그 전 7일: 며칠 풀었고 어디서 풀었는지
func weekLines(_ log: [String: [Int]], _ places: [String: [Int]], now: Date) -> [String] {
    let days = calendarWeeks(3, now: now).joined().compactMap { $0 }.suffix(14)
    return [("최근 7일", days.suffix(7)), ("그 전 7일", days.prefix(7))].map { name, week in
        let solved = week.filter { (log[$0] ?? []).reduce(0, +) > 0 }.count
        func count(_ i: Int) -> Int { return week.reduce(0) { sum, day in places[day].map { $0.count == 2 ? sum + $0[i] : sum } ?? sum } }
        return "\(name) · \(solved)일 풀었어요 (위젯 \(count(0)) · 앱 \(count(1)))"
    }
}

struct StatsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var picked: String?

    var body: some View {
        let deck = model.session.deck, places = model.session.placeLog()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle("기록")
                HStack(spacing: 12) {
                    number("\(deck.dayStreak)일", "연속으로 풀었어요")
                    number("\(model.snap.doneToday)/\(model.snap.goal)", "오늘 푼 문제")
                }
                days(deck.dayLog, places)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(weekLines(deck.dayLog, places, now: Date()), id: \.self) { Text($0).font(Look.text(.subheadline)) }
                }
                .card()
                VStack(alignment: .leading, spacing: 14) {
                    Text("과목별").font(Look.text(.headline, .bold))
                    ForEach(deck.topicStats, id: \.name) { topic($0) }
                }
                .card()
            }
            .padding(20)
        }
        .background(Look.bg.ignoresSafeArea())
    }

    private func number(_ big: String, _ small: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(big).font(Look.text(.title2, .bold))
            Text(small).font(Look.text(.footnote))
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func days(_ log: [String: [Int]], _ places: [String: [Int]]) -> some View {
        let weeks = calendarWeeks(18, now: Date()), all = weeks.joined().compactMap { $0 }
        let shown = picked.flatMap { all.contains($0) ? $0 : nil } ?? all.last ?? ""
        let text = dayText(shown, log: log[shown] ?? [], places: places[shown] ?? [])
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                ForEach(weeks.indices, id: \.self) { w in
                    VStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { d in cell(weeks[w][d], log, shown) }
                    }
                }
            }
            Text(text).font(Look.text(.subheadline, .bold))
        }
        .card()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("날짜별 기록")
        .accessibilityValue(text)
        .accessibilityAdjustableAction { way in
            guard let i = all.firstIndex(of: shown) else { return }
            let j = way == .increment ? i + 1 : i - 1
            if all.indices.contains(j) { picked = all[j] }
        }
    }

    private func cell(_ key: String?, _ log: [String: [Int]], _ shown: String) -> some View {
        let n = key.flatMap { log[$0] }?.reduce(0, +) ?? 0
        return RoundedRectangle(cornerRadius: 4)
            .fill(key == nil ? Color.clear : n == 0 ? Look.rule.opacity(0.6) : Look.accent.opacity(n >= 60 ? 1 : n >= 30 ? 0.75 : n >= 10 ? 0.5 : 0.3))
            .overlay { if key != nil && key == shown { RoundedRectangle(cornerRadius: 4).stroke(Look.ink, lineWidth: 2) } }
            .aspectRatio(1, contentMode: .fit)
            .padding(1.5)
            .contentShape(Rectangle())
            .onTapGesture { if let key = key { picked = key } }
    }

    private func topic(_ t: Deck.TopicStat) -> some View {
        let tries = t.right + t.wrong
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(t.name).font(Look.text(.subheadline, .bold))
                Spacer()
                Text("\(t.seen)/\(t.total)" + (tries > 0 ? " · 맞힌 비율 \(t.right * 100 / tries)%" : "")).font(Look.text(.footnote))
            }
            ProgressView(value: Double(t.seen), total: Double(max(1, t.total))).tint(Look.accent)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(t.name), \(t.total)문제 중 \(t.seen)문제 풂" + (tries > 0 ? ", 맞힌 비율 \(t.right * 100 / tries)%" : ""))
    }
}
