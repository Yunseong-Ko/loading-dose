// Omogi — 화면에 사는 작은 뱁새 (메뉴 막대 앱).
// 펫이 화면 아래에서 돌아다니고(pet.swift), 집중 모드(focus.swift)·습관 알림·일정 알림(calendar.swift)을 맡는다.
// 손쉬운 사용 권한은 집중 모드를 켤 때만, 캘린더 접근은 일정 알림을 켤 때만 요청한다.
// 조정: ~/Library/Application Support/Omogi/config.json   기록: 같은 폴더의 debug.log
import Cocoa
import ApplicationServices
import CryptoKit

let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Omogi", isDirectory: true)

// ───────────────────── 진단 기록 ─────────────────────
// 창 제목이나 일정 내용은 남기지 않는다. 무엇을 했는지만 남긴다.
enum Log {
    static let url = supportDir.appendingPathComponent("debug.log")
    private static let queue = DispatchQueue(label: "omogi.log")
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func write(_ s: String) {
        let line = stamp.string(from: Date()) + " " + s + "\n"
        queue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: supportDir, withIntermediateDirectories: true)
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 300_000 {
                try? fm.removeItem(at: url)   // 너무 커지면 새로 시작
            }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(Data(line.utf8))
                h.closeFile()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}

// ───────────────────── 공통 도우미 (pet.swift·focus.swift 가 쓴다) ─────────────────────
func axAttr(_ e: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}

func axString(_ e: AXUIElement, _ name: String) -> String {
    return axAttr(e, name) as? String ?? ""
}

func reduceMotion() -> Bool {
    return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
}

// config.json 예: {"blockSites": ["youtube", "instagram"], "waterMinutes": 45, "eyeMinutes": 20,
//                  "stretchMinutes": 50, "nestMinutes": 5, "calendarLeadMinutes": 10,
//                  "letterMinMinutes": 30, "letterMaxMinutes": 180, "letterLossPercent": 8}   (편지 값은 연습 배달에만 쓰인다)
func loadTuning() {
    let url = supportDir.appendingPathComponent("config.json")
    guard let data = try? Data(contentsOf: url) else { return }
    guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        Log.write("config.json 을 읽지 못함 (형식 오류)")
        return
    }
    if let v = j["blockSites"] as? [String] { blockSites = v.map { $0.lowercased() } }
    if let v = j["waterMinutes"] as? Double, v > 0 { waterMinutes = v }
    if let v = j["nestMinutes"] as? Double, v > 0 { nestMinutes = v }
    if let v = j["eyeMinutes"] as? Double, v > 0 { eyeMinutes = v }
    if let v = j["stretchMinutes"] as? Double, v > 0 { stretchMinutes = v }
    if let v = j["calendarLeadMinutes"] as? Double, v > 0 { calendarLeadMinutes = v }
    // 퀴즈: 감지 대상 앱과 "중지" 버튼 판단 기준 (Loading Dose 와 같은 키), 물어 오는 간격
    if let v = j["targets"] as? [String], !v.isEmpty { targetBundleIDs = Set(v) }
    if let v = j["stopWords"] as? [String], !v.isEmpty { stopWords = v.map { $0.lowercased() } }
    if let v = j["stopExclude"] as? [String] { stopExclude = v.map { $0.lowercased() } }
    if let v = j["pendingTimeout"] as? Double, v > 0 { pendingTimeout = v }
    if let v = j["endGrace"] as? Double, v > 0 { endGrace = v }
    if let v = j["quizBringMinutes"] as? Double, v > 0 { quizBringMinutes = v }
    if let v = j["letterMinMinutes"] as? Double, v > 0 { letterMinMinutes = v }
    if let v = j["letterMaxMinutes"] as? Double, v > 0 { letterMaxMinutes = v }
    if let v = j["letterLossPercent"] as? Double, v >= 0 { letterLossPercent = v }
    Log.write("config.json 적용")
}

// ───────────────────────── 앱 ─────────────────────────
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let pet = Pet()
    private lazy var focus = FocusGuard(pet: pet)
    private lazy var calendarWatch = CalendarWatch(pet: pet)
    private lazy var quiz = QuizWatcher(pet: pet)
    private lazy var subjects = SubjectsWindow(deck: quiz.deck)
    private let quizEnterItem = NSMenuItem(title: "O/X — AI 답변을 기다리는 동안 문제 띄우기", action: #selector(toggleQuizEnter), keyEquivalent: "")
    private let quizBringItem = NSMenuItem(title: "O/X — 가끔 오모기가 문제 물어 오기", action: #selector(toggleQuizBring), keyEquivalent: "")
    private lazy var letters = LetterBox(pet: pet)
    private lazy var letterWindows = LetterWindows(box: letters)
    private let inboxItem = NSMenuItem(title: "편지함…", action: #selector(openInbox), keyEquivalent: "")

    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let wardrobeItem = NSMenuItem(title: "옷장…", action: #selector(openWardrobe), keyEquivalent: "")
    private let villageItem = NSMenuItem(title: "마을…", action: #selector(openVillage), keyEquivalent: "")
    private let studyItem = NSMenuItem(title: "공부 시작", action: #selector(toggleStudy), keyEquivalent: "")
    private let petItem = NSMenuItem(title: "오모기 보이기", action: #selector(togglePet), keyEquivalent: "")
    private let focusItem = NSMenuItem(title: "집중 모드 — 유튜브·인스타그램을 열면 오모기가 닫음", action: #selector(toggleFocus), keyEquivalent: "")
    private let habitsItem = NSMenuItem(title: "습관 알림 — 물·눈 쉬기·스트레칭", action: #selector(toggleHabits), keyEquivalent: "")
    private let calendarItem = NSMenuItem(title: "일정 알림 — 시작 10분 전에 알려 줌", action: #selector(toggleCalendar), keyEquivalent: "")

    func applicationDidFinishLaunching(_ note: Notification) {
        let args = CommandLine.arguments
        // 동작 확인용: 펫의 자세들을 PNG 로 저장하고 끝낸다.
        if let i = args.firstIndex(of: "--pet-snapshot"), i + 1 < args.count {
            pet.snapshotPoses(to: URL(fileURLWithPath: args[i + 1]))
            NSApp.terminate(nil)
            return
        }
        // 동작 확인용: 편지 잠그기·열기를 키체인 없이 시험한다.
        if args.contains("--letters-selftest") {
            let a = P256.KeyAgreement.PrivateKey(), b = P256.KeyAgreement.PrivateKey()
            let text = "안녕, 오모기 ✉️ 200자 시험"
            let env = LetterCrypto.seal(text, to: a.publicKey.x963Representation)
            var bad = env ?? Data()
            if !bad.isEmpty { bad[bad.count - 1] ^= 1 }
            print("round-trip:", env.flatMap { LetterCrypto.open($0, with: a) } == text,
                  "| wrong key rejected:", env.flatMap { LetterCrypto.open($0, with: b) } == nil,
                  "| tampered rejected:", LetterCrypto.open(bad, with: a) == nil,
                  "| bytes:", env?.count ?? 0)
            // 못 읽는 편지함 파일을 덮어쓰기 전에 옆에 남기는지
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("omogi-letters-selftest.json")
            let kept = LetterBox.keptURL(tmp)
            try? FileManager.default.removeItem(at: kept)
            try? Data("{ 깨진 파일".utf8).write(to: tmp)
            let unread = LetterBox.read([String].self, from: tmp) == nil
            LetterBox.write(["새 내용"], to: tmp)
            let keptOK = (try? String(contentsOf: kept, encoding: .utf8)) == "{ 깨진 파일"
            let newOK = LetterBox.read([String].self, from: tmp) == ["새 내용"]
            print("unreadable kept:", unread && keptOK && newOK)
            try? FileManager.default.removeItem(at: tmp); try? FileManager.default.removeItem(at: kept)
            NSApp.terminate(nil)
            return
        }
        // 동작 확인용: 받은 zip 을 확인하고 이 앱과 바꾸는 과정을 시험한다 (다시 열지는 않는다).
        //   --update-selftest <zip> [틀린해시]   결과는 표준 출력으로.
        if let i = args.firstIndex(of: "--update-selftest"), i + 1 < args.count {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: args[i + 1])) else { print("zip 없음"); NSApp.terminate(nil); return }
            let sha = i + 2 < args.count ? args[i + 2] : SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            switch Updater.unpack(data, sha256: sha) {
            case .failure(let e): print("거절:", e.message)
            case .success(let got): print("확인 통과 → 바꾸기:", Updater.swap(dest: Bundle.main.bundleURL, fresh: got.fresh, work: got.work, reopen: false))
            }
            NSApp.terminate(nil)
            return
        }
        // 동작 확인용: 편지 서버에 로그인해서 함수 하나를 불러 본다 (등록은 하지 않는다).
        if args.contains("--server-selftest") {
            guard let server = Server.shared else { print("server.json 없음"); NSApp.terminate(nil); return }
            server.call("omogi_list_friends") { r in
                switch r {
                case .success(let v): print("server ok:", v ?? "nil")
                case .failure(let e): print("server failed:", e.code)
                }
                NSApp.terminate(nil)
            }
            return
        }
        // 동작 확인용: 문제 카드를 끌어서 옮긴다. 저장된 자리는 끝나고 되돌린다.
        if args.contains("--card-selftest") {
            let key = "quizCardSpot", saved = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
            func check(_ name: String, _ ok: Bool) { print(ok ? "PASS" : "FAIL", name) }
            func stored() -> [Double]? { return UserDefaults.standard.array(forKey: key) as? [Double] }
            func drag(_ ui: QuizUI, _ dx: CGFloat, _ dy: CGFloat) {
                let c = CGPoint(x: ui.panel.frame.midX, y: ui.panel.frame.maxY - 5)
                ui.dragBegan(at: c); ui.dragMoved(to: CGPoint(x: c.x + dx, y: c.y + dy)); ui.dragEnded()
            }
            let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            let ui = QuizUI(deck: Deck())
            ui.showStandalone(title: "점검")
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            let start = ui.panel.frame
            check("처음에는 위쪽 가운데", abs(start.midX - vf.midX) <= 1 && abs(start.maxY - (vf.maxY - 10)) <= 1)
            check("가운데에서는 오모기가 왼쪽", !ui.perch.right)
            check("빈 곳은 끌기, 버튼은 누르기", {
                let v = ui.panel.contentView!
                var buttons = 0, back = 0
                for x in stride(from: CGFloat(4), to: v.bounds.width, by: 6) {
                    for y in stride(from: CGFloat(4), to: v.bounds.height, by: 6) {
                        let h = v.hitTest(NSPoint(x: x, y: y))
                        if h is NSButton { buttons += 1 } else if h === v { back += 1 }
                    }
                }
                return buttons > 20 && back > 20
            }())
            drag(ui, 2, 1)
            check("살짝 누르면 그대로", ui.panel.frame == start && stored() == nil)
            drag(ui, -120, -200)
            check("끈 만큼 옮겨짐", ui.panel.frame == start.offsetBy(dx: -120, dy: -200) && stored() != nil)
            drag(ui, -9000, 0)
            check("화면 밖으로 끌면 안으로 들어옴", NSScreen.screens.contains { $0.visibleFrame.contains(ui.panel.frame) })
            check("왼쪽 끝에서는 오모기가 오른쪽", ui.perch.right && ui.perch.point.x > ui.panel.frame.maxX)
            // 풀이 기록을 남기지 않게, 답하는 대신 접힌 카드를 아래 끝에 두고 펼친다.
            let small = QuizUI(deck: Deck())
            small.show(ask: "")
            drag(small, 0, -9000)
            let low = small.panel.frame
            small.hide()
            ui.hide()
            let wide = QuizUI(deck: Deck())
            wide.showStandalone(title: "점검")
            check("아래 끝에서 문제가 펼쳐져도 화면 안", wide.panel.frame.height > low.height && NSScreen.screens.contains { $0.visibleFrame.contains(wide.panel.frame) })
            drag(wide, 60, 150)
            let last = wide.panel.frame
            let again = QuizUI(deck: Deck())
            again.showStandalone(title: "점검")
            check("다시 켜도 그 자리", abs(again.panel.frame.midX - last.midX) <= 1 && abs(again.panel.frame.maxY - last.maxY) <= 1)
            UserDefaults.standard.set([-99999.0, -99999.0], forKey: key)
            let lost = QuizUI(deck: Deck())
            lost.showStandalone(title: "점검")
            check("그 모니터가 없으면 위쪽 가운데", abs(lost.panel.frame.midX - vf.midX) <= 1 && abs(lost.panel.frame.maxY - (vf.maxY - 10)) <= 1)
            UserDefaults.standard.set(saved, forKey: key)
            NSApp.terminate(nil)
            return
        }
        loadTuning()
        buildMenu()
        buildMainMenu()
        pet.onMailOpen = { [weak self] in _ = self; Hub.shared.open(.letters) }
        // 동작 확인용: 옷장을 빈 저장소로 시험한다 (실제 기록은 건드리지 않는다).
        //   맞히기 → 상한 → 사기 → 입히기를 해 보고, 옷장 창과 입은 자세들을 PNG 로 저장한다.
        if let i = args.firstIndex(of: "--wardrobe-selftest"), i + 1 < args.count {
            let dir = URL(fileURLWithPath: args[i + 1])
            let wd = Wardrobe.shared
            wd.useScratchStore()
            var out: [String] = []
            func check(_ name: String, _ ok: Bool) { out.append((ok ? "PASS " : "FAIL ") + name) }
            for _ in 0..<4 { wd.answered(correct: true, topic: "해부학", selfGraded: false, popped: true) }
            check("4문제 정답 → 4마리 (\(wd.minis))", wd.minis == 4)
            wd.answered(correct: true, topic: "해부학", selfGraded: true, popped: true)
            check("빈칸 카드는 세지 않음 (\(wd.minis))", wd.minis == 4)
            wd.answered(correct: false, topic: "해부학", selfGraded: false, popped: true)
            check("오답은 깎지 않음 (\(wd.minis))", wd.minis == 4)
            for _ in 0..<5 { wd.answered(correct: true, topic: "해부학", selfGraded: false, popped: false) }
            check("터지는 동작이 꺼져 있으면 5연속에 +10 (\(wd.minis))", wd.minis == 19)
            check("살 수 없으면 거절", !wd.buy("straw") && !wd.owned.contains("straw"))
            let got = wd.earn(1000)
            check("하루 상한 \(Wardrobe.dailyCap) (이번에 \(got), 오늘 \(wd.earnedToday))", wd.earnedToday == Wardrobe.dailyCap && wd.earn(1) == 0)
            wd.debugGrant(2000)
            let before = wd.minis
            check("밀짚모자 사기", wd.buy("straw") && wd.minis == before - 100 && !wd.buy("straw"))
            wd.toggleWear("straw")
            check("산 것만 입힘", { wd.toggleWear("crown"); return wd.wornRows == [1] }())
            check("옷값: 싼 것부터 가파르게, 11개를 더하면 5390, 왕관은 살 수 없음",
                  Wardrobe.items.map { $0.price } == [50, 100, 150, 220, 300, 400, 520, 650, 800, 1000, 1200, 0] && !wd.buy("crown"))
            wd.progress = { (2819, 2820) }
            check("한 문항이라도 남으면 왕관 없음", !wd.owns("crown"))
            wd.progress = { (2820, 2820) }
            check("전 문항을 풀면 왕관을 받음", wd.owns("crown"))
            wd.progress = { (0, 2820) }
            _ = wd.buy("gradcap"); wd.toggleWear("gradcap")
            check("같은 자리는 하나만 (머리: 학사모)", wd.wornRows == [5])
            _ = wd.buy("scarf"); wd.toggleWear("scarf"); _ = wd.buy("glasses"); wd.toggleWear("glasses")
            check("목 → 얼굴 → 머리 순서로 겹침", wd.wornRows == [0, 2, 5])
            check("배지는 살 수 없고, 조건을 채우기 전에는 못 닮", !wd.buy("badge4") && !wd.owns("badge4"))
            for _ in 0..<100 { wd.answered(correct: true, topic: "약리학", selfGraded: false, popped: true) }
            check("약리학 100문제 → 약리학 배지만 받음", wd.owns("badge4") && !wd.owns("badge0"))
            check("오늘 맞힌 수 \(wd.correctToday)", wd.correctToday == 109)
            check("옷 그림 줄 수: 옷 8 + 배지 25 + 새 옷 5 = \(pet.wearCount)", pet.wearCount == 8 + Wardrobe.badges.count + 5)
            check("새 옷도 줄 번호가 있음", wd.rows(forNames: "mask,bowtie,phones,shades,santa") == [33, 34, 35, 36, 37])
            check("버전 견주기", Updater.isNewer("0.10.0", than: "0.9.9") && !Updater.isNewer("0.4.0", than: "0.4.0") && !Updater.isNewer("0.3.9", than: "0.4"))
            check("업데이트 안내 파일: 엉뚱한 주소는 버림", Updater.parse(Data("{\"mac\":{\"version\":\"9\",\"url\":\"https://example.com/a.zip\",\"sha256\":\"\(String(repeating: "a", count: 64))\"}}".utf8)) == nil && Updater.parse(Data("{\"mac\":{\"version\":\"9\",\"url\":\"https://github.com/Yunseong-Ko/loading-dose/releases/download/x/Omogi-Mac.zip\",\"sha256\":\"\(String(repeating: "a", count: 64))\"}}".utf8))?.version == "9")
            pet.setWear(wd.wornRows)
            check("펫이 옷을 입음 \(pet.worn)", pet.worn == [0, 2, 5])
            check("서버에 올릴 옷 이름 \(wd.wornNames)", wd.wornNames == "scarf,glasses,gradcap" && wd.rows(forNames: "scarf,xx,badge4,crown") == [0, 12, 6])
            wd.toggleWear("badge4")
            check("배지를 달면 목도리는 벗음", wd.wornRows == [12, 2, 5])
            wd.toggleWear("scarf")
            let studied = Study.shared.secondsToday
            Study.shared.start()
            check("공부 시작 → 공부 중", Study.shared.studying)
            Study.shared.stop()
            check("공부 끝", !Study.shared.studying && Study.shared.secondsToday >= studied)
            quiz.deck.debugFill()
            wireHub()
            Hub.shared.open(.village)
            villageWindow.debugFill([
                Villager(id: "a", name: "지우", handle: "jiwoo", wear: "scarf,glasses,straw", day: Wardrobe.today(), correct: 42, studySecs: 4500, studying: true, seenSecs: 30),
                Villager(id: "b", name: "서연", handle: nil, wear: "badge5,crown", day: Wardrobe.today(), correct: nil, studySecs: 0, studying: false, seenSecs: 7200),
                Villager(id: "c", name: "민재", handle: "mj", wear: "", day: "2000-01-01", correct: 5, studySecs: 600, studying: false, seenSecs: 200000)])
            check("조사: 지우가 / 서연이 / 민재를", josa("지우", "이", "가") == "지우가" && josa("서연", "이", "가") == "서연이" && josa("민재", "을", "를") == "민재를" && josa("Kim", "이", "가") == "Kim가")
            pet.start()
            let came = village.playVisit(now: true)
            check("접속 중인 친구가 놀러 옴 (\(came), 손님 \(pet.visitorCount))", came && pet.visitorCount == 1)
            check("놀러 가면 화면을 떠남", pet.goPlay(seconds: 50, back: "다녀왔어요") && pet.isOut && !pet.goPlay(seconds: 50, back: ""))
            pet.snapshotPoses(to: dir.appendingPathComponent("wardrobe-poses.png"))
            Hub.shared.open(.home)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                for (name, id) in [("home", PageID.home), ("stats", .stats), ("wardrobe", .wardrobe), ("village", .village), ("letters", .letters),
                                   ("compose", .compose), ("friends", .friends), ("settings", .settings), ("subjects", .subjects)] {
                    Hub.shared.snapshot(id, to: dir.appendingPathComponent("page-\(name).png"))
                }
                self.wardrobeWindow.debugTab(1); self.statsWindow.debugTab(1)
                Hub.shared.snapshot(.wardrobe, to: dir.appendingPathComponent("page-wardrobe-badges.png"))
                Hub.shared.snapshot(.stats, to: dir.appendingPathComponent("page-stats-days.png"))
                /// 칸 밖으로 나가거나 서로 겹치거나, 한 줄 글자가 잘린 곳을 찾는다 (없으면 nil).
                func misplaced(_ v: NSView) -> String? {
                    let subs = v.subviews.filter { !$0.isHidden }
                    for (i, a) in subs.enumerated() {
                        if !v.bounds.insetBy(dx: -1, dy: -1).contains(a.frame) { return "칸 밖 \(type(of: a)) \(a.frame) (부모 \(v.bounds.size))" }
                        if let t = a as? NSTextField, t.lineBreakMode != .byTruncatingTail, let c = t.cell {
                            let need = c.cellSize(forBounds: NSRect(x: 0, y: 0, width: t.frame.width, height: 1000))
                            if need.height > t.frame.height + 2 && t.maximumNumberOfLines != 2 { return "글자가 칸보다 큼 \"\(t.stringValue)\" (필요 \(need), 칸 \(t.frame.size))" }
                        }
                        for b in subs[(i + 1)...] where a.frame.insetBy(dx: 1, dy: 1).intersects(b.frame.insetBy(dx: 1, dy: 1)) { return "겹침 \(a.frame) \(b.frame)" }
                        if let bad = a is NSControl ? nil : misplaced(a) { return bad }
                    }
                    return nil
                }
                for t in 0..<3 {
                    self.statsWindow.debugTab(t)
                    Hub.shared.open(.stats)
                    let bad = misplaced(self.statsWindow.pageView(.stats))
                    check("기록 탭 \(t) 자리" + (bad.map { " — " + $0 } ?? ""), bad == nil)
                }
                self.statsWindow.debugTab(2)
                Hub.shared.snapshot(.stats, to: dir.appendingPathComponent("page-stats-wrong.png"))
                check("틀린 문제 노트 \(self.quiz.deck.wrongNote.count)개, 오늘 다시 볼 \(self.quiz.deck.dueCount)개, \(self.goalLine)", self.quiz.deck.wrongNote.count == 7 && self.quiz.deck.dayStreak == 3)
                wd.toggleWear("gradcap")
                check("벗기", wd.wornRows == [0, 2])
                try? out.joined(separator: "\n").write(to: dir.appendingPathComponent("wardrobe-result.txt"), atomically: true, encoding: .utf8)
                UserDefaults.standard.removePersistentDomain(forName: "omogi.wardrobe.selftest")
                NSApp.terminate(nil)
            }
            return
        }
        // 입은 옷을 펫에 입히고, 옷장이 바뀔 때마다 다시 입힌다.
        pet.setWear(Wardrobe.shared.wornRows)
        NotificationCenter.default.addObserver(forName: Wardrobe.changed, object: nil, queue: .main) { [weak self] _ in
            guard let s = self else { return }
            if s.pet.worn != Wardrobe.shared.wornRows { s.pet.setWear(Wardrobe.shared.wornRows) }
            s.refreshWindow()
        }
        // 공부 중에는 오모기가 책을 본다.
        NotificationCenter.default.addObserver(forName: Study.changed, object: nil, queue: .main) { [weak self] _ in
            self?.pet.studying = Study.shared.studying
            self?.refreshWindow()
        }
        wireHub()
        letters.onNewLetter = { [weak self] name in self?.village.letterArrived(from: name) }
        village.start()
        // 처음 켰을 때는 설정 창을 보여 준다 (메뉴 막대 아이콘이 다른 아이콘에 밀려 안 보이는 Mac 이 많다).
        if !UserDefaults.standard.bool(forKey: "welcomed"), !args.contains("--send-test") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.openSettingsWindow() }
        }
        if let i = args.firstIndex(of: "--snapshot-settings"), i + 1 < args.count {
            openSettingsWindow()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                Hub.shared.snapshot(.home, to: URL(fileURLWithPath: args[i + 1]))
                NSApp.terminate(nil)
            }
        }
        letters.start()
        quiz.start()
        Updater.shared.start()
        // 동작 확인용: 실행한 뒤 문제 하나를 바로 펼치고, 정답을 고른다.
        if args.contains("--quiz-test") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.quiz.solveOne() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.quiz.ui.answer(true) }
        }
        // 동작 확인용: 실행한 뒤 연습 편지 한 통을 보낸다.
        if let i = args.firstIndex(of: "--send-test"), i + 1 < args.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                self.letters.send(args[i + 1], to: self.letters.friends[0]) { problem in
                    Log.write("편지: 시험 발송 \(problem ?? "성공")")
                }
            }
        }
        Log.write("──── 실행 v\(Updater.current) trusted=\(AXIsProcessTrusted()) focus=\(FocusGuard.enabled) calendar=\(CalendarWatch.enabled) server=\(Server.shared != nil)")
        pet.setOverFullScreen(FocusGuard.enabled)
        pet.start()
        focus.start()
        calendarWatch.start()
    }

    // 공부 중에 끄면 그때까지의 공부 시간을 적어 두고 끝낸다.
    func applicationWillTerminate(_ notification: Notification) {
        if Study.shared.studying { Study.shared.stop() }
    }

    // 실행 중에 앱 아이콘을 다시 열면(Finder·Launchpad·Spotlight) 설정 창을 보여 준다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettingsWindow()
        return true
    }

    // 창은 하나(Hub)이고, 아래 것들은 그 안에서 갈아 끼우는 화면이다.
    private lazy var homePage = HomePage(app: self)
    private lazy var settingsWindow = SettingsWindow(app: self)
    @objc func openSettingsWindow() { Hub.shared.open(.home) }
    @objc func openSettingsPage() { Hub.shared.open(.settings) }
    private lazy var wardrobeWindow = WardrobeWindow(pet: pet)
    @objc func openWardrobe() { Hub.shared.open(.wardrobe) }
    private lazy var statsWindow = StatsWindow(deck: quiz.deck)
    @objc func openStats() { Hub.shared.open(.stats) }
    private lazy var village = Village(letters: letters, pet: pet)
    private lazy var villageWindow = VillageWindow(village: village, pet: pet)
    @objc func openVillage() { Hub.shared.open(.village) }

    private func page(_ id: PageID) -> HubPage {
        switch id {
        case .home: return homePage
        case .stats: return statsWindow
        case .wardrobe: return wardrobeWindow
        case .village: return villageWindow
        case .letters, .friends, .compose: return letterWindows
        case .settings: return settingsWindow
        case .subjects: return subjects
        }
    }
    /// 창을 쓸 수 있게 화면을 내주는 곳을 이어 둔다. 켤 때 한 번 부른다.
    func wireHub() {
        Hub.shared.provider = { [unowned self] id in self.page(id) }
        quiz.onAnswered = { [weak self] in self?.refreshWindow() }
        Hub.shared.unread = { [unowned self] in self.letters.unreadCount }
        if Wardrobe.shared.progress == nil {
            Wardrobe.shared.progress = { [unowned self] in
                let s = self.quiz.deck.topicStats
                return (s.reduce(0) { $0 + $1.seen }, s.reduce(0) { $0 + $1.total })
            }
        }
        NotificationCenter.default.addObserver(forName: Updater.changed, object: nil, queue: .main) { [weak self] _ in self?.refreshWindow() }
    }
    /// 홈이나 설정 화면이 보이고 있으면 지금 상태로 다시 그린다.
    func refreshWindow() {
        if Hub.shared.isShowing(.home) { homePage.render(); Hub.shared.layout() }
        else if Hub.shared.isShowing(.settings) { settingsWindow.refresh(); Hub.shared.layout() }
    }
    /// 홈의 "오늘" 옆에 붙는 한 줄: 푼 문제 / 하루 목표, 며칠째 이어서 풀었는지
    var goalLine: String {
        let d = quiz.deck, run = d.dayStreak
        return "푼 문제 \(d.doneToday) / \(d.dailyGoal)" + (run > 0 ? " · \(run)일 연속" : "")
    }
    @objc func toggleStudy() { if Study.shared.studying { Study.shared.stop() } else { Study.shared.start() } }

    /// 설정 창이 그릴 지금 상태
    var toggles: [(title: String, note: String, on: Bool, action: Selector)] {
        return [("오모기 보이기", "화면 아래에서 돌아다닙니다. 집어서 옮길 수 있어요.", Pet.enabled, #selector(togglePet)),
                ("습관 알림", "물 마시기, 눈 쉬기, 스트레칭을 때맞춰 알려 줍니다.", Pet.habitsOn, #selector(toggleHabits)),
                ("집중 모드", "유튜브·인스타그램을 열면 날아가 탭을 닫습니다. 손쉬운 사용 권한이 필요해요.", FocusGuard.enabled, #selector(toggleFocus)),
                ("일정 알림", "Mac 캘린더 일정을 시작 10분 전에 알려 줍니다. 캘린더 접근이 필요해요.", CalendarWatch.enabled, #selector(toggleCalendar)),
                ("O/X — AI 답변을 기다리는 동안", "Claude·ChatGPT 앱에서 Enter 누르고 기다릴 때 뜹니다. 손쉬운 사용 권한 필요.", QuizWatcher.enterOn, #selector(toggleQuizEnter)),
                ("O/X — 가끔 물어 오기", "컴퓨터를 쓰는 동안 오모기가 가끔 문제를 물고 옵니다. 누르면 펼쳐져요.", QuizWatcher.bringOn, #selector(toggleQuizBring))]
    }
    var unreadLetters: Int { return letters.unreadCount }

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let face = pet.faceImage(height: 18) { statusItem.button?.image = face }
        else { statusItem.button?.title = "오모기" }
        let menu = NSMenu()
        menu.delegate = self
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        for (item, on) in [(petItem, Pet.enabled), (focusItem, FocusGuard.enabled),
                           (habitsItem, Pet.habitsOn), (calendarItem, CalendarWatch.enabled)] {
            item.target = self
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for (item, on) in [(quizEnterItem, QuizWatcher.enterOn), (quizBringItem, QuizWatcher.bringOn)] {
            item.target = self
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        for (title, sel) in [("지금 한 문제 풀기", #selector(solveNow)), ("O/X 과목 고르기…", #selector(openSubjects))] {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = self
            menu.addItem(it)
        }
        wardrobeItem.target = self
        menu.addItem(wardrobeItem)
        studyItem.target = self
        menu.addItem(studyItem)
        menu.addItem(.separator())
        let writeItem = NSMenuItem(title: "편지 쓰기…", action: #selector(openCompose), keyEquivalent: "")
        writeItem.target = self
        menu.addItem(writeItem)
        inboxItem.target = self
        menu.addItem(inboxItem)
        let friendsItem = NSMenuItem(title: "친구…", action: #selector(openFriends), keyEquivalent: "")
        friendsItem.target = self
        menu.addItem(friendsItem)
        villageItem.target = self
        menu.addItem(villageItem)
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Omogi 창 열기…", action: #selector(openSettingsWindow), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let previewItem = NSMenuItem(title: "동작 보기", action: nil, keyEquivalent: "")
        let previewMenu = NSMenu()
        for (title, key) in [("물 마시기", "drink"), ("둥지 짓고 자기", "nest"), ("꾸벅꾸벅 졸기", "nod"),
                             ("졸다가 구르기", "roll"), ("날아서 옮겨 가기", "fly"), ("앞 보고 기우뚱", "tilt"),
                             ("눈 쉬기", "eyes"), ("기지개 켜기", "stretch"), ("일정 알림 (예시)", "calendar"),
                             ("문제 물어 오기 (예시)", "quizIn"), ("편지 물고 나가기", "mailOut"), ("편지 받아 오기 (예시)", "mailIn"), ("편지 잃어버림 (예시)", "lost")] {
            let it = NSMenuItem(title: title, action: #selector(previewPet(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = key
            previewMenu.addItem(it)
        }
        previewItem.submenu = previewMenu
        menu.addItem(previewItem)
        menu.addItem(.separator())
        for (title, sel) in [("손쉬운 사용 설정 열기…", #selector(openAXSettings)), ("진단 기록 파일 열기", #selector(openLog))] {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = self
            menu.addItem(it)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Omogi 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        pet.menu = menu          // 오모기를 오른쪽 클릭해도 같은 메뉴가 뜬다
    }

    // 메뉴를 열 때마다 맨 윗줄에 지금 상태를 적는다.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let unread = letters.unreadCount
        inboxItem.title = unread > 0 ? "편지함… (새 편지 \(unread)통)" : "편지함…"
        wardrobeItem.title = "옷장… (꼬마 뱁새 \(Wardrobe.shared.minis)마리)"
        let st = Study.shared
        studyItem.title = st.studying ? "공부 끝 (오늘 \(Study.clock(st.secondsToday)))" : "공부 시작"
        if (FocusGuard.enabled || QuizWatcher.enterOn) && !AXIsProcessTrusted() {
            statusLine.title = "권한 필요 — 손쉬운 사용에서 'Omogi'를 허용하세요"
        } else if !Pet.enabled {
            statusLine.title = "오모기가 숨어 있어요"
        } else {
            statusLine.title = "오모기가 화면 아래에 있어요 — 집어서 옮길 수 있어요"
        }
    }

    // 편지 창에서 복사·붙여넣기·창 닫기 단축키가 되도록 (메뉴 막대 전용 앱이라 눈에 보이지는 않는다).
    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu?.addItem(withTitle: "Omogi 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "편집")
        edit.addItem(withTitle: "실행 취소", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "오려두기", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "복사하기", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "붙여넣기", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "모두 선택", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "창 닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    // Enter 감지는 키 입력과 AI 앱의 "중지" 버튼을 읽어야 해서, 켤 때 손쉬운 사용 권한이 없으면 요청 창을 띄운다.
    @objc func toggleQuizEnter() {
        defer { refreshWindow() }
        QuizWatcher.enterOn = !QuizWatcher.enterOn
        quizEnterItem.state = QuizWatcher.enterOn ? .on : .off
        Log.write("퀴즈 Enter 감지 \(QuizWatcher.enterOn ? "켬" : "끔")")
        if QuizWatcher.enterOn && !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
    }

    @objc func toggleQuizBring() {
        defer { refreshWindow() }
        QuizWatcher.bringOn = !QuizWatcher.bringOn
        quizBringItem.state = QuizWatcher.bringOn ? .on : .off
    }

    @objc func solveNow() { quiz.solveOne() }
    @objc func openSubjects() { Hub.shared.open(.subjects) }

    @objc func openCompose() { Hub.shared.open(.compose) }
    @objc func openInbox() { Hub.shared.open(.letters) }
    @objc func openFriends() { Hub.shared.open(.friends) }

    @objc func previewPet(_ sender: NSMenuItem) {
        if let key = sender.representedObject as? String { pet.preview(key) }
    }

    @objc func togglePet() {
        defer { refreshWindow() }
        pet.setEnabled(!Pet.enabled)
        petItem.state = Pet.enabled ? .on : .off
    }

    @objc func toggleHabits() {
        defer { refreshWindow() }
        Pet.habitsOn = !Pet.habitsOn
        habitsItem.state = Pet.habitsOn ? .on : .off
    }

    // 집중 모드는 브라우저 창 제목을 읽어야 해서, 켤 때 손쉬운 사용 권한이 없으면 요청 창을 띄운다.
    @objc func toggleFocus() {
        defer { refreshWindow() }
        FocusGuard.enabled = !FocusGuard.enabled
        focusItem.state = FocusGuard.enabled ? .on : .off
        pet.setOverFullScreen(FocusGuard.enabled)
        Log.write("집중 모드 \(FocusGuard.enabled ? "켬" : "끔")")
        if FocusGuard.enabled && !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
    }

    // 일정 알림을 켤 때 캘린더 접근을 요청한다. 거절되면 켜지 않고 이유를 알려 준다.
    @objc func toggleCalendar() {
        if CalendarWatch.enabled {
            CalendarWatch.enabled = false
            calendarItem.state = .off
            refreshWindow()
            return
        }
        calendarWatch.requestAccess { [weak self] ok in
            guard let s = self else { return }
            CalendarWatch.enabled = ok
            s.calendarItem.state = ok ? .on : .off
            s.refreshWindow()
            Log.write("일정 알림 \(ok ? "켬" : "켜지 못함 (캘린더 접근 거절)")")
            if ok { s.calendarWatch.check() }
            else {
                let alert = NSAlert()
                alert.messageText = "캘린더를 읽을 수 없습니다"
                alert.informativeText = "시스템 설정 → 개인정보 보호 및 보안 → 캘린더에서 Omogi를 허용한 뒤 다시 켜 주세요."
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    @objc func openAXSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func openLog() {
        Log.write("기록 파일을 엶")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSWorkspace.shared.open(Log.url) }
    }
}

// ───────────────────────── O/X 과목 고르기 ─────────────────────────
final class SubjectsWindow: NSObject, HubPage {
    private let deck: Deck
    private let view = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 520))
    private var topics: [String] = []
    private let countLabel = NSTextField(labelWithString: "")
    init(deck: Deck) { self.deck = deck }

    func pageView(_ id: PageID) -> NSView { return view }
    func pageWillShow(_ id: PageID) { render() }

    private func render() {
        let root = view
        root.subviews.forEach { $0.removeFromSuperview() }
        let packs = deck.packTopics
        topics = packs.map { $0.name }
        let rowH: CGFloat = 24
        let doc = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: CGFloat(packs.count) * rowH + 12))
        for (i, t) in packs.enumerated() {
            let box = PxCheck(checkboxWithTitle: "\(t.name)  (\(t.count))", target: self, action: #selector(toggle(_:)))
            box.frame = NSRect(x: 20, y: doc.frame.height - 6 - CGFloat(i + 1) * rowH, width: 320, height: 20)
            box.tag = i
            box.state = deck.packOff.contains(t.name) ? .off : .on
            doc.addSubview(box)
        }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 56, width: 380, height: 420))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = doc
        root.addSubview(scroll)
        doc.scroll(NSPoint(x: 0, y: doc.frame.height))
        countLabel.frame = NSRect(x: 20, y: 486, width: 340, height: 18)
        countLabel.font = .systemFont(ofSize: 12)
        countLabel.textColor = Theme.ink2
        countLabel.stringValue = "국시 대비 기본 문항 — 켜 둔 문항 \(deck.packCount)개"
        root.addSubview(countLabel)
        for (i, (title, sel)) in [("모두 켜기", #selector(allOn)), ("모두 끄기", #selector(allOff))].enumerated() {
            let b = PxButton(title: title, target: self, action: sel)
            b.frame = NSRect(x: 16 + CGFloat(i) * 104, y: 14, width: 100, height: 28)
            b.bezelStyle = .rounded
            b.controlSize = .small
            root.addSubview(b)
        }
    }

    @objc private func toggle(_ sender: NSButton) {
        guard sender.tag < topics.count else { return }
        deck.togglePack(topics[sender.tag])
        countLabel.stringValue = "국시 대비 기본 문항 — 켜 둔 문항 \(deck.packCount)개"
    }
    @objc private func allOn() { deck.setAllPacks(on: true); render() }
    @objc private func allOff() { deck.setAllPacks(on: false); render() }
}

// ───────────────────────── 설정 화면 ─────────────────────────
// 켜고 끄는 것들과 버전·업데이트·종료. (자주 쓰는 버튼은 홈 화면에 있다.)
final class SettingsWindow: NSObject, HubPage {
    private unowned let app: AppController
    private let view = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 400))
    private let W: CGFloat = 520
    init(app: AppController) { self.app = app }

    func pageView(_ id: PageID) -> NSView { return view }
    func pageWillShow(_ id: PageID) { refresh() }

    private func label(_ text: String, _ frame: NSRect, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = Theme.ink) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.frame = frame
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        return l
    }

    private func button(_ title: String, _ target: AnyObject?, _ action: Selector, _ frame: NSRect, primary: Bool = false) -> PxButton {
        let b = PxButton(title: title, target: target, action: action)
        b.frame = frame
        b.primary = primary
        b.controlSize = .small
        return b
    }

    func refresh() {
        let root = view
        let up = Updater.shared
        let toggles = app.toggles
        let H: CGFloat = 20 + 30 + CGFloat(toggles.count) * 46 + 8 + 56
        root.setFrameSize(NSSize(width: W, height: H))
        root.subviews.forEach { $0.removeFromSuperview() }
        var y = H - 20

        root.addSubview(Theme.stamp("켜고 끄기", x: 20, y: y - 18))
        y -= 30
        for t in toggles {
            let box = PxCheck(checkboxWithTitle: t.title, target: app, action: t.action)
            box.frame = NSRect(x: 20, y: y - 22, width: W - 40, height: 22)
            box.font = .systemFont(ofSize: 13, weight: .semibold)
            box.state = t.on ? .on : .off
            root.addSubview(box)
            root.addSubview(label(t.note, NSRect(x: 45, y: y - 40, width: W - 65, height: 16), size: 11, color: Theme.ink2))
            y -= 46
        }

        // 바닥: 버전, 업데이트, 진단 기록, 종료
        root.addSubview(Theme.line(x: 0, y: 54, width: W))
        var status = "v\(Updater.current)  ·  @hi20010205"
        if case .failed(let m) = up.state { status = m }
        let ver = NSTextField(labelWithString: status)
        ver.font = Theme.mono(11)
        ver.textColor = Theme.ink3
        ver.lineBreakMode = .byTruncatingTail
        ver.frame = NSRect(x: 20, y: 20, width: W - 40 - 3 * 104 - 8, height: 16)
        root.addSubview(ver)
        var checkTitle = "업데이트 확인"
        switch up.state {
        case .checking: checkTitle = "확인 중…"
        case .upToDate: checkTitle = "최신 버전"
        case .available: checkTitle = "업데이트"
        case .downloading: checkTitle = "받는 중…"
        default: break
        }
        let chk = button(checkTitle, self, #selector(checkTapped), NSRect(x: W - 20 - 96 - 8 - 96 - 8 - 104, y: 12, width: 104, height: 30), primary: up.state == .available)
        chk.isEnabled = up.state != .checking && up.state != .downloading
        root.addSubview(chk)
        root.addSubview(button("진단 기록", app, #selector(AppController.openLog), NSRect(x: W - 20 - 96 - 8 - 96, y: 12, width: 96, height: 30)))
        root.addSubview(button("Omogi 종료", NSApp, #selector(NSApplication.terminate(_:)), NSRect(x: W - 20 - 96, y: 12, width: 96, height: 30)))
    }

    @objc private func checkTapped() {
        if Updater.shared.state == .available { Updater.shared.install() } else { Updater.shared.check() }
    }
}

let controller = AppController()
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
application.delegate = controller
application.run()
