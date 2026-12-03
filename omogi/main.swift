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
        loadTuning()
        buildMenu()
        buildMainMenu()
        pet.onMailOpen = { [weak self] in self?.letterWindows.showInbox() }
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
            let got = wd.earn(100)
            check("하루 상한 \(Wardrobe.dailyCap) (이번에 \(got), 오늘 \(wd.earnedToday))", wd.earnedToday == Wardrobe.dailyCap && wd.earn(1) == 0)
            wd.debugGrant(1000)
            let before = wd.minis
            check("밀짚모자 사기", wd.buy("straw") && wd.minis == before - 80 && !wd.buy("straw"))
            wd.toggleWear("straw")
            check("산 것만 입힘", { wd.toggleWear("crown"); return wd.wornRows == [1] }())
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
            villageWindow.show()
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
            wardrobeWindow.show()
            statsWindow.show()
            settingsWindow.show()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                self.wardrobeWindow.snapshot(to: dir.appendingPathComponent("wardrobe-window.png"))
                self.villageWindow.snapshot(to: dir.appendingPathComponent("village-window.png"))
                self.statsWindow.snapshot(to: dir.appendingPathComponent("stats-window.png"))
                self.letterWindows.snapshotAll(to: dir)
                self.settingsWindow.snapshot(to: dir.appendingPathComponent("settings-window.png"))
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
            s.settingsWindow.refresh()
        }
        // 공부 중에는 오모기가 책을 본다.
        NotificationCenter.default.addObserver(forName: Study.changed, object: nil, queue: .main) { [weak self] _ in
            self?.pet.studying = Study.shared.studying
            self?.settingsWindow.refresh()
        }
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
                self.settingsWindow.snapshot(to: URL(fileURLWithPath: args[i + 1]))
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

    private lazy var settingsWindow = SettingsWindow(app: self)
    @objc func openSettingsWindow() { settingsWindow.show() }
    private lazy var wardrobeWindow = WardrobeWindow(pet: pet)
    @objc func openWardrobe() { wardrobeWindow.show() }
    private lazy var statsWindow = StatsWindow(deck: quiz.deck)
    @objc func openStats() { statsWindow.show() }
    private lazy var village = Village(letters: letters, pet: pet)
    private lazy var villageWindow = VillageWindow(village: village, pet: pet)
    @objc func openVillage() { villageWindow.show() }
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
        let settingsItem = NSMenuItem(title: "설정 창 열기…", action: #selector(openSettingsWindow), keyEquivalent: "")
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
        defer { settingsWindow.refresh() }
        QuizWatcher.enterOn = !QuizWatcher.enterOn
        quizEnterItem.state = QuizWatcher.enterOn ? .on : .off
        Log.write("퀴즈 Enter 감지 \(QuizWatcher.enterOn ? "켬" : "끔")")
        if QuizWatcher.enterOn && !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
    }

    @objc func toggleQuizBring() {
        defer { settingsWindow.refresh() }
        QuizWatcher.bringOn = !QuizWatcher.bringOn
        quizBringItem.state = QuizWatcher.bringOn ? .on : .off
    }

    @objc func solveNow() { quiz.solveOne() }
    @objc func openSubjects() { subjects.show() }

    @objc func openCompose() { letterWindows.showCompose() }
    @objc func openInbox() { letterWindows.showInbox() }
    @objc func openFriends() { letterWindows.showFriends() }

    @objc func previewPet(_ sender: NSMenuItem) {
        if let key = sender.representedObject as? String { pet.preview(key) }
    }

    @objc func togglePet() {
        defer { settingsWindow.refresh() }
        pet.setEnabled(!Pet.enabled)
        petItem.state = Pet.enabled ? .on : .off
    }

    @objc func toggleHabits() {
        defer { settingsWindow.refresh() }
        Pet.habitsOn = !Pet.habitsOn
        habitsItem.state = Pet.habitsOn ? .on : .off
    }

    // 집중 모드는 브라우저 창 제목을 읽어야 해서, 켤 때 손쉬운 사용 권한이 없으면 요청 창을 띄운다.
    @objc func toggleFocus() {
        defer { settingsWindow.refresh() }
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
            settingsWindow.refresh()
            return
        }
        calendarWatch.requestAccess { [weak self] ok in
            guard let s = self else { return }
            CalendarWatch.enabled = ok
            s.calendarItem.state = ok ? .on : .off
            s.settingsWindow.refresh()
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
final class SubjectsWindow: NSObject {
    private let deck: Deck
    private var window: NSWindow?
    private var topics: [String] = []
    private let countLabel = NSTextField(labelWithString: "")
    init(deck: Deck) { self.deck = deck }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 520), styleMask: [.titled, .closable],
                             backing: .buffered, defer: false)
            w.title = "O/X 과목 고르기"
            w.isReleasedWhenClosed = false
            Theme.dress(w)
            w.center()
            window = w
        }
        render()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func render() {
        guard let root = window?.contentView else { return }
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
        countLabel.textColor = .secondaryLabelColor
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

// ───────────────────────── 설정 창 ─────────────────────────
// 메뉴 막대 아이콘과 같은 일을 하는 창. 앱을 처음 켰을 때와, 켜져 있는 앱을 다시 열었을 때 뜬다.
final class SettingsWindow: NSObject {
    private unowned let app: AppController
    private var window: NSWindow?
    private let W: CGFloat = 440
    init(app: AppController) {
        self.app = app
        super.init()
        NotificationCenter.default.addObserver(forName: Updater.changed, object: nil, queue: .main) { [weak self] _ in
            if self?.window?.isVisible == true { self?.refresh() }
        }
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: 640), styleMask: [.titled, .closable],
                             backing: .buffered, defer: false)
            w.title = "Omogi"
            w.isReleasedWhenClosed = false
            Theme.dress(w)
            w.center()
            window = w
        }
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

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
        return b
    }

    func refresh() {
        guard let w = window, let root = w.contentView else { return }
        let up = Updater.shared
        let banner: Bool = { switch up.state { case .available, .downloading, .failed: return true; default: return false } }()
        let toggles = app.toggles
        // 위에서부터 쌓아 내려가며 높이를 센다.
        let H: CGFloat = 170 + (banner ? 62 : 0) + 30 + CGFloat(toggles.count) * 46 + 12 + 30 + 40 + 16 + 30 + 40 + 74 + 50
        if abs(root.bounds.height - H) > 0.5 {
            var f = w.frame
            let dh = H - root.bounds.height
            f.origin.y -= dh
            f.size.height += dh
            w.setFrame(f, display: true)
        }
        root.subviews.forEach { $0.removeFromSuperview() }

        // 머리: 동화책풍 언덕 그림 위에 이름, 언덕에 앉은 오모기
        if let art = Theme.picture("header") {
            let v = NSImageView(frame: NSRect(x: 0, y: H - 150, width: W, height: 150))
            v.image = art
            v.imageScaling = .scaleAxesIndependently
            root.addSubview(v)
        }
        if let bird = app.pet.previewImage(wear: Wardrobe.shared.wornRows, scale: 2) {
            let v = NSImageView(frame: NSRect(x: 30, y: H - 144, width: bird.size.width, height: bird.size.height))
            v.image = bird
            v.imageScaling = .scaleNone
            root.addSubview(v)
        }
        let title = label("Omogi", NSRect(x: 26, y: H - 52, width: 220, height: 34), size: 26, weight: .heavy)
        title.font = Theme.round(26, .heavy)
        root.addSubview(title)
        root.addSubview(label("화면에 사는 작은 뱁새", NSRect(x: 28, y: H - 72, width: 220, height: 18), size: 12, weight: .medium, color: Theme.ink2))
        let studying = Study.shared.studying
        var y = H - 158
        root.addSubview(button(studying ? "공부 끝" : "공부 시작", app, #selector(AppController.toggleStudy),
                               NSRect(x: W - 24 - 112, y: y - (banner ? 62 : 0) - 26, width: 112, height: 34), primary: !studying))

        // 새 버전 알림
        if banner {
            let box = Theme.box(NSRect(x: 24, y: y - 52, width: W - 48, height: 48))
            box.layer?.borderColor = Theme.accent.cgColor
            box.layer?.backgroundColor = Theme.rgb(0xe9f6e6).cgColor
            var text = "", action = ""
            switch up.state {
            case .available: text = "새 버전 \(up.release?.version ?? "")이 나왔어요" + ((up.release?.notes.isEmpty ?? true) ? "" : " — \(up.release!.notes)"); action = "업데이트"
            case .downloading: text = "새 버전을 받는 중이에요… 끝나면 Omogi 가 다시 열립니다."
            case .failed(let m): text = m; action = up.release == nil ? "다시 확인" : "다시 시도"
            default: break
            }
            let l = label(text, NSRect(x: 12, y: 8, width: W - 48 - 24 - (action.isEmpty ? 0 : 104), height: 32), size: 12, weight: .medium)
            l.maximumNumberOfLines = 2
            box.addSubview(l)
            if !action.isEmpty {
                box.addSubview(button(action, self, #selector(updateTapped), NSRect(x: W - 48 - 104, y: 9, width: 94, height: 30), primary: true))
            }
            root.addSubview(box)
            y -= 62
        }

        // 켜고 끄기
        root.addSubview(Theme.stamp("켜고 끄기", x: 24, y: y - 18))
        y -= 30
        for t in toggles {
            let box = PxCheck(checkboxWithTitle: t.title, target: app, action: t.action)
            box.frame = NSRect(x: 24, y: y - 22, width: W - 48, height: 22)
            box.font = .systemFont(ofSize: 13, weight: .semibold)
            box.state = t.on ? .on : .off
            root.addSubview(box)
            root.addSubview(label(t.note, NSRect(x: 49, y: y - 40, width: W - 73, height: 16), size: 11, color: Theme.ink2))
            y -= 46
        }
        y -= 12

        // 친구
        let bw = (W - 48 - 24) / 4
        root.addSubview(Theme.stamp("친구", x: 24, y: y - 18))
        y -= 30
        let unread = app.unreadLetters
        for (i, (title, sel)) in [("편지 쓰기", #selector(AppController.openCompose)),
                                  (unread > 0 ? "편지함 (\(unread))" : "편지함", #selector(AppController.openInbox)),
                                  ("친구", #selector(AppController.openFriends)),
                                  ("마을", #selector(AppController.openVillage))].enumerated() {
            root.addSubview(button(title, app, sel, NSRect(x: 24 + CGFloat(i) * (bw + 8), y: y - 34, width: bw, height: 34)))
        }
        y -= 40 + 16

        // 문제
        root.addSubview(Theme.stamp("문제", x: 24, y: y - 18))
        y -= 30
        for (i, (title, sel)) in [("문제 풀기", #selector(AppController.solveNow)),
                                  ("과목", #selector(AppController.openSubjects)),
                                  ("기록", #selector(AppController.openStats)),
                                  ("옷장 · \(Wardrobe.shared.minis)", #selector(AppController.openWardrobe))].enumerated() {
            root.addSubview(button(title, app, sel, NSRect(x: 24 + CGFloat(i) * (bw + 8), y: y - 34, width: bw, height: 34)))
        }
        y -= 40

        root.addSubview(label("이 창은 Omogi 앱을 다시 열면 언제든 뜹니다. 화면의 오모기를 오른쪽 클릭하거나, 화면 맨 위 메뉴 막대의 새 얼굴 아이콘을 눌러도 같은 메뉴가 나와요.",
                              NSRect(x: 24, y: y - 62, width: W - 48, height: 48), size: 11, color: Theme.ink3))

        // 바닥: 버전, 업데이트 확인, 종료
        root.addSubview(Theme.line(x: 0, y: 50, width: W))
        let ver = NSTextField(labelWithString: "v\(Updater.current)  ·  @hi20010205")
        ver.font = Theme.mono(11)
        ver.textColor = Theme.ink3
        ver.frame = NSRect(x: 24, y: 17, width: 190, height: 16)
        root.addSubview(ver)
        let checkTitle: String = { switch up.state { case .checking: return "확인 중…"; case .upToDate: return "최신 버전"; default: return "업데이트 확인" } }()
        let chk = button(checkTitle, self, #selector(checkTapped), NSRect(x: W - 24 - 96 - 8 - 104, y: 10, width: 104, height: 30))
        chk.controlSize = .small
        chk.isEnabled = up.state != .checking && up.state != .downloading
        root.addSubview(chk)
        let quit = button("Omogi 종료", NSApp, #selector(NSApplication.terminate(_:)), NSRect(x: W - 24 - 96, y: 10, width: 96, height: 30))
        quit.controlSize = .small
        root.addSubview(quit)
    }

    @objc private func checkTapped() { Updater.shared.check() }
    @objc private func updateTapped() {
        if Updater.shared.state == .available { Updater.shared.install() } else { Updater.shared.check() }
    }

    // 동작 확인용: 창을 PNG 로 저장한다.
    func snapshot(to url: URL) {
        guard let v = window?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

let controller = AppController()
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
application.delegate = controller
application.run()
