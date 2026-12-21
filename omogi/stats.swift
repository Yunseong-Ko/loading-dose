import Cocoa

// 기록 창: 과목별로 얼마나 풀었는지(히트맵)와 날짜별로 푼 수. 전부 이 Mac 에 있는 기록으로 그린다.

/// 색 단계 0~4. 비어 있으면 0, 다 차면 4.
private func heatLevel(_ part: Int, of whole: Int) -> Int {
    guard whole > 0, part > 0 else { return 0 }
    let r = Double(part) / Double(whole)
    return r >= 0.9 ? 4 : r >= 0.6 ? 3 : r >= 0.3 ? 2 : 1
}
private let heatColors: [NSColor] = [Theme.panel, Theme.rgb(0xdff1d6), Theme.rgb(0xb4e0bb), Theme.rgb(0x7fcda2), Theme.accentLo]

private func shortTopic(_ t: String) -> String {
    return t.replacingOccurrences(of: "소아청소년과", with: "소아").replacingOccurrences(of: "정신건강의학과", with: "정신건강")
}

/// 과목 25칸. 색은 그 과목 문항 중 한 번이라도 풀어 본 비율이다.
final class TopicHeatView: NSView {
    var stats: [Deck.TopicStat] = [] { didSet { layoutTips(); needsDisplay = true } }
    let cols = 5
    let gap: CGFloat = 6
    override var isFlipped: Bool { return true }

    private func cell(_ i: Int) -> NSRect {
        let w = (bounds.width - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let rows = max(1, (stats.count + cols - 1) / cols)
        let h = (bounds.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
        return NSRect(x: CGFloat(i % cols) * (w + gap), y: CGFloat(i / cols) * (h + gap), width: w, height: h).integral
    }

    private func layoutTips() {
        removeAllToolTips()
        for (i, s) in stats.enumerated() {
            let n = s.right + s.wrong
            let acc = n > 0 ? "정답률 \(Int((Double(s.right) / Double(n) * 100).rounded()))% (\(s.right)번 맞힘, \(s.wrong)번 틀림)" : "아직 안 풀었어요"
            addToolTip(cell(i), owner: "\(s.name): \(s.total)문항 중 \(s.seen)문항 풀어 봄 · \(acc)" as NSString, userData: nil)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        for (i, s) in stats.enumerated() {
            let r = cell(i), lv = heatLevel(s.seen, of: s.total)
            let path = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
            heatColors[lv].setFill()
            path.fill()
            if lv == 0 { Theme.rule.setStroke(); path.lineWidth = 2; path.stroke() }
            let ink: NSColor = lv >= 4 ? Theme.onAccent : Theme.ink
            let sub: NSColor = lv >= 4 ? Theme.onAccent : Theme.ink2
            let name = NSAttributedString(string: shortTopic(s.name), attributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .semibold), .foregroundColor: ink])
            name.draw(at: NSPoint(x: r.minX + 7, y: r.minY + 6))
            let count = NSAttributedString(string: "\(s.seen)/\(s.total)", attributes: [.font: Theme.mono(11, .medium), .foregroundColor: sub])
            count.draw(at: NSPoint(x: r.minX + 7, y: r.maxY - 20))
            let n = s.right + s.wrong
            if n > 0 {
                let pct = NSAttributedString(string: "\(Int((Double(s.right) / Double(n) * 100).rounded()))%", attributes: [.font: Theme.mono(11, .bold), .foregroundColor: ink])
                pct.draw(at: NSPoint(x: r.maxX - 7 - pct.size().width, y: r.maxY - 20))
            }
        }
    }
}

/// 날짜별 히트맵: 한 열이 한 주(위가 일요일), 오른쪽 끝이 이번 주.
final class DayHeatView: NSView {
    var log: [String: [Int]] = [:] { didSet { needsDisplay = true } }
    let weeks = 20
    let side: CGFloat = 13, gap: CGFloat = 3
    override var isFlipped: Bool { return true }
    var fittingWidth: CGFloat { return CGFloat(weeks) * (side + gap) - gap }
    var fittingHeight: CGFloat { return 7 * (side + gap) - gap }

    override func draw(_ dirtyRect: NSRect) {
        removeAllToolTips()
        let cal = Calendar.current
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")      // 사용자 달력(불기·일본력 등)과 상관없이 서기 날짜로
        f.calendar = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: Date())
        let weekday = cal.component(.weekday, from: today) - 1          // 일요일 = 0
        for w in 0..<weeks {
            for d in 0..<7 {
                let back = (weeks - 1 - w) * 7 + (weekday - d)
                if back < 0 { continue }                                 // 아직 오지 않은 날
                guard let date = cal.date(byAdding: .day, value: -back, to: today) else { continue }
                let key = f.string(from: date)
                let v = log[key] ?? [0, 0]
                let n = (v.first ?? 0) + (v.count > 1 ? v[1] : 0)
                let lv = n == 0 ? 0 : n >= 60 ? 4 : n >= 30 ? 3 : n >= 10 ? 2 : 1
                let r = NSRect(x: CGFloat(w) * (side + gap), y: CGFloat(d) * (side + gap), width: side, height: side)
                let dot = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
                (lv == 0 ? Theme.rule.withAlphaComponent(0.6) : heatColors[lv]).setFill()
                dot.fill()
                if back == 0 { Theme.ink.setStroke(); dot.lineWidth = 2; NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).stroke() }
                addToolTip(r, owner: (n == 0 ? "\(key): 안 풀었어요" : "\(key): \(n)문제 (맞힘 \(v[0]))") as NSString, userData: nil)
            }
        }
    }
}

final class StatsWindow: NSObject, HubPage {
    private let deck: Deck
    private let view = NSView(frame: NSRect(x: 0, y: 0, width: 580, height: 480))
    private let W: CGFloat = 580
    private var tab = 0                    // 0 과목별, 1 날짜별
    private let heat = TopicHeatView()
    private let days = DayHeatView()
    init(deck: Deck) { self.deck = deck }

    func pageView(_ id: PageID) -> NSView { return view }
    func pageWillShow(_ id: PageID) { render() }
    func debugTab(_ t: Int) { tab = t }

    private func label(_ text: String, _ frame: NSRect, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = Theme.ink) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.frame = frame
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        return l
    }

    private func legend(x: CGFloat, y: CGFloat, into root: NSView) {
        root.addSubview(label("적게", NSRect(x: x, y: y - 2, width: 30, height: 16), size: 11, color: Theme.ink3))
        for (i, c) in heatColors.enumerated() {
            let v = NSView(frame: NSRect(x: x + 32 + CGFloat(i) * 16, y: y, width: 13, height: 13))
            v.wantsLayer = true
            v.layer?.backgroundColor = c.cgColor
            v.layer?.cornerRadius = 4
            v.layer?.borderColor = Theme.rule.cgColor
            v.layer?.borderWidth = i == 0 ? 1.5 : 0
            root.addSubview(v)
        }
        root.addSubview(label("많이", NSRect(x: x + 32 + 5 * 16 + 4, y: y - 2, width: 30, height: 16), size: 11, color: Theme.ink3))
    }

    @objc private func pick(_ sender: NSButton) {
        tab = sender.tag
        render()
        Hub.shared.layout()
    }

    func render() {
        let root = view
        let body: CGFloat = tab == 0 ? 26 + 290 : 26 + days.fittingHeight + 10
        let H: CGFloat = 20 + 72 + 16 + 28 + 12 + body + 40
        root.setFrameSize(NSSize(width: W, height: H))
        root.subviews.forEach { $0.removeFromSuperview() }
        let stats = deck.topicStats
        let total = stats.reduce(0) { $0 + $1.total }, seen = stats.reduce(0) { $0 + $1.seen }
        let right = stats.reduce(0) { $0 + $1.right }, wrong = stats.reduce(0) { $0 + $1.wrong }
        let pct = total > 0 ? Int((Double(seen) / Double(total) * 100).rounded()) : 0

        // 위: 큰 숫자 셋
        let nums: [(String, String)] = [("\(seen)", "풀어 본 문항 / \(total)"), ("\(pct)%", "전체 진도"),
                                        (right + wrong > 0 ? "\(Int((Double(right) / Double(right + wrong) * 100).rounded()))%" : "–", "정답률")]
        let bw = (W - 40 - 16) / 3
        for (i, (big, small)) in nums.enumerated() {
            let b = Theme.box(NSRect(x: 20 + CGFloat(i) * (bw + 8), y: H - 92, width: bw, height: 72))
            let n = NSTextField(labelWithString: big)
            n.font = Theme.mono(26, .bold)
            n.textColor = i == 0 ? Theme.accentLo : Theme.ink
            n.frame = NSRect(x: 12, y: 26, width: bw - 24, height: 34)
            b.addSubview(n)
            let s = NSTextField(labelWithString: small)
            s.font = .systemFont(ofSize: 11)
            s.textColor = Theme.ink2
            s.frame = NSRect(x: 12, y: 8, width: bw - 24, height: 16)
            b.addSubview(s)
            root.addSubview(b)
        }

        // 과목별 | 날짜별 가운데 하나만 보여 준다.
        var y = H - 92 - 16 - 28
        Hub.tabs(["과목별", "날짜별"], selected: tab, x: 20, y: y, target: self, action: #selector(pick(_:))).forEach { root.addSubview($0) }
        y -= 12
        if tab == 0 {
            root.addSubview(label("색이 진할수록 많이 풀어 본 과목 · 오른쪽 숫자는 정답률", NSRect(x: 20, y: y - 18, width: 360, height: 16), size: 11, color: Theme.ink2))
            legend(x: W - 20 - 150, y: y - 16, into: root)
            heat.frame = NSRect(x: 20, y: y - 26 - 290, width: W - 40, height: 290)
            heat.stats = stats
            root.addSubview(heat)
        } else {
            root.addSubview(label("최근 \(days.weeks)주 · 하루에 푼 문제 수", NSRect(x: 20, y: y - 18, width: 300, height: 16), size: 11, color: Theme.ink2))
            let top = y - 26
            days.frame = NSRect(x: 20, y: top - days.fittingHeight, width: days.fittingWidth, height: days.fittingHeight)
            days.log = deck.dayLog
            root.addSubview(days)
            let dx = 20 + days.fittingWidth + 20
            let recent = deck.dayLog.filter { $0.key >= dayKey(-6) }.values.reduce(0) { $0 + ($1.first ?? 0) + ($1.count > 1 ? $1[1] : 0) }
            root.addSubview(label("이번 7일", NSRect(x: dx, y: top - 20, width: 200, height: 16), size: 11, color: Theme.ink2))
            let big = NSTextField(labelWithString: "\(recent)문제")
            big.font = Theme.mono(20, .bold)
            big.textColor = Theme.ink
            big.frame = NSRect(x: dx, y: top - 50, width: 200, height: 28)
            root.addSubview(big)
            root.addSubview(label("날짜별 기록은 0.5.0 부터 쌓여요.", NSRect(x: dx, y: top - 74, width: W - dx - 20, height: 16), size: 11, color: Theme.ink3))
        }
        root.addSubview(label("기본 제공 문항만 셉니다. 기록은 이 Mac 에만 저장돼요.", NSRect(x: 20, y: 14, width: W - 40, height: 16), size: 11, color: Theme.ink3))
    }

    private func dayKey(_ offset: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")      // 사용자 달력(불기·일본력 등)과 상관없이 서기 날짜로
        f.calendar = Calendar(identifier: .gregorian)
        return f.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date())
    }
}
