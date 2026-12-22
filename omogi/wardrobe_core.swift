import Foundation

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

    /// 기록을 두는 곳. 바꾸면 shared 도 바로 새 저장소를 본다.
    static var store: RecordStore = UserDefaults.standard
    /// 5연속 수도 저장할지. iPhone 은 앱과 위젯을 오가도 이어지게 켠다. Mac 은 예전처럼 켜져 있는 동안만 센다.
    static var keepsStreak = false
    private var scratch: RecordStore?
    private var d: RecordStore { return scratch ?? Wardrobe.store }
    private var liveStreak = 0
    private var streak: Int {
        get { return Wardrobe.keepsStreak ? d.integer(forKey: "wardrobe.streak") : liveStreak }
        set { if Wardrobe.keepsStreak { d.set(newValue, forKey: "wardrobe.streak") } else { liveStreak = newValue } }
    }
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
        if let s = UserDefaults(suiteName: name) { scratch = s }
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
