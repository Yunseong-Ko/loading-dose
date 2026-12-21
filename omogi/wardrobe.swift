import Cocoa

// 꼬마 뱁새(문제를 맞히면 모이는 것)와 옷장.
// 전부 내 컴퓨터(UserDefaults)에만 저장한다. 서버로는 아무것도 보내지 않는다.

/// 옷 한 가지. row 는 pet/wear.png 의 줄 번호 (tools/make_pet_sprites.py 의 ITEMS 순서).
struct WearItem {
    enum Slot: String { case head = "머리", face = "얼굴", neck = "목" }
    let id: String
    let row: Int
    let name: String
    let slot: Slot
    let price: Int            // 0 이면 살 수 없고 조건을 채우면 받는다
    let note: String
}

final class Wardrobe {
    static let shared = Wardrobe()
    static let dailyCap = 150                 // 하루에 받을 수 있는 꼬마 뱁새
    static let medalGoal = 100                // 한 과목에서 이만큼 맞히면 메달
    static let changed = Notification.Name("OmogiWardrobeChanged")

    // 값은 싼 것부터 가파르게 오른다 (처음 몇 개는 금방, 뒤로 갈수록 오래). 살 수 있는 11개의 값을 더하면 5,390 으로 기본 문항 수(2,820)의 두 배쯤이다.
    // 마지막 왕관은 살 수 없고, 기본 문항을 전부 한 번씩 풀어 보면 받는다. row 는 wear.png 의 줄 번호라 순서와 상관없다.
    static let items: [WearItem] = [
        WearItem(id: "scarf", row: 0, name: "빨간 목도리", slot: .neck, price: 50, note: ""),
        WearItem(id: "straw", row: 1, name: "밀짚모자", slot: .head, price: 100, note: ""),
        WearItem(id: "glasses", row: 2, name: "동그란 안경", slot: .face, price: 150, note: ""),
        WearItem(id: "mask", row: 33, name: "수술 마스크", slot: .face, price: 220, note: ""),
        WearItem(id: "scrubcap", row: 3, name: "수술모", slot: .head, price: 300, note: ""),
        WearItem(id: "bowtie", row: 34, name: "나비넥타이", slot: .neck, price: 400, note: ""),
        WearItem(id: "steth", row: 4, name: "청진기", slot: .neck, price: 520, note: ""),
        WearItem(id: "phones", row: 35, name: "헤드폰", slot: .head, price: 650, note: ""),
        WearItem(id: "shades", row: 36, name: "선글라스", slot: .face, price: 800, note: ""),
        WearItem(id: "gradcap", row: 5, name: "학사모", slot: .head, price: 1000, note: ""),
        WearItem(id: "santa", row: 37, name: "산타 모자", slot: .head, price: 1200, note: ""),
        WearItem(id: "crown", row: 6, name: "왕관", slot: .head, price: 0, note: "all"),       // 살 수 없다. 기본 문항을 전부 풀어 보면 받는다,
    ]
    /// 과목별 배지: 그 과목에서 medalGoal 문제를 맞히면 받는다. 순서는 packs/kmle.txt 의 과목 순서이고 wear.png 의 8번째 줄부터다.
    static let topics = ["해부학", "생화학", "생리학", "병리학", "약리학", "순환기", "호흡기", "소화기", "신장", "내분비", "혈액", "종양", "감염",
                         "알레르기", "류마티스", "외과 총론", "외과 각론", "산과", "부인과", "소아청소년과 총론", "소아청소년과 각론",
                         "정신건강의학과", "마이너", "예방의학", "의료법규"]
    static let badges: [WearItem] = topics.enumerated().map { i, t in
        WearItem(id: "badge\(i)", row: 8 + i, name: "\(t) 배지", slot: .neck, price: 0, note: t)
    }

    private var d = UserDefaults.standard
    private var streak = 0
    /// 기본 문항을 얼마나 풀어 봤는지 (푼 문항 수, 전체 문항 수). 왕관의 조건이다. 앱이 켜질 때 이어 준다.
    var progress: (() -> (seen: Int, total: Int))?
    var solvedAll: Bool {
        guard let p = progress?() else { return false }
        return p.total > 0 && p.seen >= p.total
    }

    /// 동작 확인용: 실제 기록을 건드리지 않게 빈 저장소로 바꾼다.
    func useScratchStore() {
        let name = "omogi.wardrobe.selftest"
        UserDefaults.standard.removePersistentDomain(forName: name)
        if let s = UserDefaults(suiteName: name) { d = s }
    }

    private(set) var minis: Int {
        get { return d.integer(forKey: "wardrobe.minis") }
        set { d.set(newValue, forKey: "wardrobe.minis") }
    }
    private(set) var owned: Set<String> {
        get { return Set(d.stringArray(forKey: "wardrobe.owned") ?? []) }
        set { d.set(Array(newValue).sorted(), forKey: "wardrobe.owned") }
    }
    /// 자리(머리·얼굴·목)마다 입은 물건의 id
    private(set) var wornIDs: [String: String] {
        get { return d.dictionary(forKey: "wardrobe.worn") as? [String: String] ?? [:] }
        set { d.set(newValue, forKey: "wardrobe.worn") }
    }
    private(set) var topicCorrect: [String: Int] {
        get { return d.dictionary(forKey: "wardrobe.topicCorrect") as? [String: Int] ?? [:] }
        set { d.set(newValue, forKey: "wardrobe.topicCorrect") }
    }

    /// 오늘 받은 수
    var earnedToday: Int {
        return d.string(forKey: "wardrobe.day") == Wardrobe.today() ? d.integer(forKey: "wardrobe.dayCount") : 0
    }

    /// 꼬마 뱁새를 n 마리 받는다. 하루 상한을 넘는 만큼은 버린다. 실제로 받은 수를 돌려준다.
    @discardableResult
    func earn(_ n: Int) -> Int {
        let got = max(0, min(n, Wardrobe.dailyCap - earnedToday))
        guard got > 0 else { return 0 }
        d.set(Wardrobe.today(), forKey: "wardrobe.day")
        d.set(earnedToday + got, forKey: "wardrobe.dayCount")
        minis += got
        notify()
        return got
    }

    /// 문제에 답했을 때. 스스로 채점하는 빈칸 카드는 세지 않는다.
    /// popped: 5연속에 펑 터지는 동작이 켜져 있는지 (꺼져 있으면 5연속 보너스를 바로 준다).
    /// 돌려주는 값: 이번 답으로 받은 꼬마 뱁새 수
    @discardableResult
    func answered(correct: Bool, topic: String, selfGraded: Bool, popped: Bool) -> Int {
        guard !selfGraded else { return 0 }
        guard correct else { streak = 0; return 0 }
        d.set(correctToday + 1, forKey: "wardrobe.ccount")
        d.set(Wardrobe.today(), forKey: "wardrobe.cday")
        streak += 1
        var got = earn(1)
        if streak >= 5 {
            streak = 0
            if !popped { got += earn(10) }
        }
        if !topic.isEmpty {
            var t = topicCorrect
            t[topic, default: 0] += 1
            topicCorrect = t
            if t[topic]! == Wardrobe.medalGoal { notify() }          // 방금 그 과목 배지를 받았다
        }
        return got
    }

    func item(_ id: String) -> WearItem? { return Wardrobe.items.first { $0.id == id } ?? Wardrobe.badges.first { $0.id == id } }

    /// 가진 물건인지: 산 것, 또는 조건을 채운 과목 배지
    func owns(_ id: String) -> Bool {
        if owned.contains(id) { return true }          // 예전에 꼬마 뱁새로 산 왕관도 그대로 가진 것이다
        if id == "crown" { return solvedAll }
        guard let b = Wardrobe.badges.first(where: { $0.id == id }) else { return false }
        return (topicCorrect[b.note] ?? 0) >= Wardrobe.medalGoal
    }

    /// 오늘 맞힌 문제 수 (마을에서 친구에게 보인다)
    var correctToday: Int {
        return d.string(forKey: "wardrobe.cday") == Wardrobe.today() ? d.integer(forKey: "wardrobe.ccount") : 0
    }

    /// 입은 옷의 이름들을 겹치는 순서대로 (서버에 올리는 값, 예: "scarf,glasses,straw")
    var wornNames: String {
        return [WearItem.Slot.neck, .face, .head].compactMap { wornIDs[$0.rawValue] }.joined(separator: ",")
    }

    /// 친구가 올린 옷 이름들을 줄 번호로 바꾼다 (모르는 이름은 건너뛴다).
    func rows(forNames names: String) -> [Int] {
        return names.split(separator: ",").compactMap { item(String($0))?.row }
    }

    func buy(_ id: String) -> Bool {
        guard let it = item(id), it.price > 0, !owned.contains(id), minis >= it.price else { return false }
        minis -= it.price
        owned.insert(id)
        notify()
        return true
    }

    /// 입히거나(같은 자리의 다른 물건은 벗는다), 이미 입고 있으면 벗긴다.
    func toggleWear(_ id: String) {
        guard let it = item(id), owns(id) else { return }
        var w = wornIDs
        if w[it.slot.rawValue] == id { w[it.slot.rawValue] = nil } else { w[it.slot.rawValue] = id }
        wornIDs = w
        notify()
    }

    func isWorn(_ id: String) -> Bool { return wornIDs.values.contains(id) }

    /// 입은 물건의 줄 번호: 목 → 얼굴 → 머리 순서로 겹친다.
    var wornRows: [Int] { return rows(for: wornIDs) }

    func rows(for worn: [String: String]) -> [Int] {
        return [WearItem.Slot.neck, .face, .head].compactMap { worn[$0.rawValue] }.compactMap { item($0)?.row }
    }

    /// 이 물건을 입혀 본 모습 (지금 입은 것에서 같은 자리만 바꾼다)
    func rowsTrying(_ id: String) -> [Int] {
        guard let it = item(id) else { return wornRows }
        var w = wornIDs
        w[it.slot.rawValue] = id
        return rows(for: w)
    }

    static func today() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")      // 사용자 달력(불기·일본력 등)과 상관없이 서기 날짜로
        f.calendar = Calendar(identifier: .gregorian)
        return f.string(from: Date())
    }

    private func notify() { NotificationCenter.default.post(name: Wardrobe.changed, object: nil) }

    // 동작 확인용
    func debugGrant(_ n: Int) { minis += n; notify() }
}

/// 옷장 창: 가진 꼬마 뱁새 수, 입은 모습, 물건 목록.
final class WardrobeWindow: NSObject, HubPage {
    private let pet: Pet
    private let view = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 480))
    private var tab = 0                    // 0 옷, 1 과목 배지
    private let W: CGFloat = 600, rowH: CGFloat = 50, cellH: CGFloat = 40
    private var itemRows: Int { return (Wardrobe.items.count + 1) / 2 }       // 옷은 두 줄로 늘어놓는다

    init(pet: Pet) {
        self.pet = pet
        super.init()
        NotificationCenter.default.addObserver(forName: Wardrobe.changed, object: nil, queue: .main) { [weak self] _ in
            if Hub.shared.isShowing(.wardrobe) { self?.render() }
        }
    }

    func pageView(_ id: PageID) -> NSView { return view }
    func pageWillShow(_ id: PageID) { render() }
    func debugTab(_ t: Int) { tab = t }

    @objc private func pick(_ sender: NSButton) {
        tab = sender.tag
        render()
        Hub.shared.layout()
    }

    private func label(_ text: String, _ frame: NSRect, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.frame = frame
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.lineBreakMode = .byTruncatingTail
        return l
    }

    private func picture(_ rows: [Int], _ frame: NSRect, scale: CGFloat) -> NSImageView {
        let v = NSImageView(frame: frame)
        v.image = pet.previewImage(wear: rows, scale: scale)
        v.imageScaling = .scaleNone
        v.wantsLayer = true
        v.layer?.magnificationFilter = .nearest
        return v
    }

    private func render() {
        let root = view
        let wd = Wardrobe.shared
        let H: CGFloat = 150 + 44 + (tab == 0 ? rowH * CGFloat(itemRows) + 8 : 24 + cellH * 5) + 40
        root.setFrameSize(NSSize(width: W, height: H))
        root.subviews.forEach { $0.removeFromSuperview() }

        // 위: 지금 모습과 가진 수
        root.addSubview(picture(wd.wornRows, NSRect(x: 20, y: H - 132, width: 144, height: 112), scale: 4))
        root.addSubview(label("꼬마 뱁새 \(wd.minis)마리", NSRect(x: 180, y: H - 62, width: 300, height: 26), size: 20, weight: .semibold, color: Theme.ink))
        root.addSubview(label("오늘 받은 수 \(wd.earnedToday) / \(Wardrobe.dailyCap)", NSRect(x: 180, y: H - 84, width: 300, height: 16), size: 12, color: Theme.ink2))
        let how = NSTextField(wrappingLabelWithString: "문제를 맞히면 1마리. 다섯 번 연속으로 맞혀 펑 터지면, 흩어지는 꼬마들을 눌러서 잡으세요.")
        how.frame = NSRect(x: 180, y: H - 128, width: 340, height: 36)
        how.font = .systemFont(ofSize: 11)
        how.textColor = Theme.ink2
        root.addSubview(how)
        root.addSubview(Theme.line(x: 20, y: H - 146, width: W - 40))

        // 옷 | 과목 배지 가운데 하나만 보여 준다.
        let have = Wardrobe.items.filter { wd.owns($0.id) }.count
        let got = Wardrobe.badges.filter { wd.owns($0.id) }.count
        let tabY = H - 150 - 36
        let tabViews = Hub.tabs(["옷 \(have)/\(Wardrobe.items.count)", "과목 배지 \(got)/\(Wardrobe.badges.count)"], selected: tab, x: 20, y: tabY, target: self, action: #selector(pick(_:)))
        tabViews.forEach { root.addSubview($0) }
        let listTop = tabY - 8

        if tab == 0 {
            let colW = (W - 40 - 16) / 2
            for (i, it) in Wardrobe.items.enumerated() {
                let x = 20 + CGFloat(i % 2) * (colW + 16), y = listTop - CGFloat(i / 2 + 1) * rowH
                let have = wd.owns(it.id)
                root.addSubview(picture(have ? wd.rowsTrying(it.id) : [it.row], NSRect(x: x, y: y - 3, width: 72, height: 50), scale: 2))
                root.addSubview(label(it.name, NSRect(x: x + 76, y: y + 24, width: colW - 76 - 80, height: 18), size: 13, weight: .medium, color: Theme.ink))
                let locked = !have && it.price == 0                 // 왕관: 살 수 없고 전 문항을 풀어야 받는다
                let can = have || (!locked && wd.minis >= it.price)
                var sub = it.slot.rawValue
                if locked {
                    let p = wd.progress?() ?? (0, 0)
                    sub = "전 문항 풀기 · \(p.0)/\(p.1)"
                } else if !have { sub += " · \(it.price)마리" } else if wd.isWorn(it.id) { sub += " · 입고 있어요" }
                root.addSubview(label(sub, NSRect(x: x + 76, y: y + 7, width: colW - 76 - 80, height: 16), size: 11, color: can ? Theme.ink2 : Theme.ink3))
                let b = PxButton(title: have ? (wd.isWorn(it.id) ? "벗기" : "입히기") : locked ? "잠김" : "사기", target: self, action: have ? #selector(wear(_:)) : #selector(buy(_:)))
                b.frame = NSRect(x: x + colW - 76, y: y + 9, width: 76, height: 30)
                b.identifier = NSUserInterfaceItemIdentifier(it.id)
                b.isEnabled = can
                b.primary = !have && can
                root.addSubview(b)
            }
        } else {
            // 과목 배지: 한 과목에서 100문제를 맞히면 받는다. 받은 것은 누르면 달고, 다시 누르면 뗀다.
            root.addSubview(label("한 과목에서 \(Wardrobe.medalGoal)문제를 맞히면 받아요. 받은 배지를 누르면 목에 답니다.", NSRect(x: 20, y: listTop - 20, width: W - 40, height: 16), size: 11, color: Theme.ink2))
            let top = listTop - 24 - cellH
            let cw = (W - 40) / 5
            for (i, it) in Wardrobe.badges.enumerated() {
                let have = wd.owns(it.id), n = wd.topicCorrect[it.note] ?? 0
                let b = PxButton(title: "", target: self, action: #selector(wear(_:)))
                b.frame = NSRect(x: 20 + CGFloat(i % 5) * cw, y: top - CGFloat(i / 5) * cellH, width: cw - 4, height: cellH - 4)
                b.identifier = NSUserInterfaceItemIdentifier(it.id)
                b.isEnabled = have
                let short = it.note.replacingOccurrences(of: "소아청소년과", with: "소아").replacingOccurrences(of: "정신건강의학과", with: "정신")
                let mark = wd.isWorn(it.id) ? "● " : ""
                let text = NSMutableAttributedString(string: mark + short + "\n", attributes: [.font: NSFont.systemFont(ofSize: 11, weight: have ? .semibold : .regular),
                                                                                           .foregroundColor: have ? Theme.ink : Theme.ink3])
                text.append(NSAttributedString(string: have ? "받음" : "\(n)/\(Wardrobe.medalGoal)", attributes: [.font: NSFont.systemFont(ofSize: 10),
                                                                                                             .foregroundColor: Theme.ink2]))
                let para = NSMutableParagraphStyle()
                para.alignment = .center
                text.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: text.length))
                b.attributedTitle = text
                root.addSubview(b)
            }
        }
        root.addSubview(label("이 Mac 에 저장됩니다. 입은 옷은 마을에서 친구에게 보여요.", NSRect(x: 20, y: 14, width: W - 40, height: 16), size: 11, color: Theme.ink3))
    }

    @objc private func buy(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue, Wardrobe.shared.buy(id) else { return }
        Wardrobe.shared.toggleWear(id)          // 사자마자 입혀 본다
    }

    @objc private func wear(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        Wardrobe.shared.toggleWear(id)
    }
}
