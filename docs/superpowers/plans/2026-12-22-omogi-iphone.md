# Omogi iPhone 첫 버전 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 홈 화면 위젯에서 O/X를 풀고 새를 키우는, 서버 없는 iPhone 앱을 TestFlight에 올릴 수 있는 상태까지 만든다.

**Architecture:** 퀴즈와 보상 규칙은 `mac/deck.swift`·`omogi/wardrobe_core.swift`를 그대로 쓰고, 저장소만 갈아 끼울 수 있게 한다. 앱과 위젯은 App Group 폴더의 파일 하나(`FileStore`)를 잠금과 함께 읽고 쓴다. 지금 문제와 답은 `QuizSession` 한 곳에서만 바뀌고, 화면은 그 결과(`QuizSnapshot`)를 그리기만 한다.

**Tech Stack:** Swift, SwiftUI, WidgetKit, App Intents, XCTest, XcodeGen(프로젝트 파일 생성용), GitHub Actions macOS

**Spec:** `docs/superpowers/specs/2026-12-22-omogi-iphone-design.md` (먼저 읽을 것)

## Global Constraints
- iOS 17.0 이상, iPhone만, 밝은 화면만. 외부 라이브러리와 네트워크 접속 없음(처리방침 링크만 브라우저로).
- 번들 ID `com.omogi.ios`, 위젯 `com.omogi.ios.widget`, App Group `group.com.omogi.ios`. 앱 이름 `Omogi`.
- Loading Dose·Omogi Mac의 동작, 저장 키, 기존 기록은 바뀌지 않는다. `mac/`·`omogi/`의 폴더와 번들 ID도 그대로.
- 옷값·보상·복습 간격은 새로 만들지 않고 기존 코드의 값을 쓴다. 5연속은 `popped: false`(바로 10마리).
- `packs/kmle.txt`는 이 계획에서 고치지 않는다.
- 사용자에게 보이는 이름은 Omogi. 키·토큰·개인 데이터는 저장소에 넣지 않는다.
- main Push, PR 합치기, 릴리스, App Store·TestFlight 업로드는 하지 않는다. 작업 브랜치는 `claude/omogi-app-prep`.
- 이 환경은 Linux라 Swift 검사는 GitHub Actions에서 돈다. 아래 "Run"의 명령은 CI가 실행하며, Push한 커밋의 실행 결과로 확인한다.

## Review Focus
1. 재부팅 직후 잠금을 풀기 전이라 파일을 못 읽음 → 빈 기록으로 덮어쓰지 않고, 위젯은 "잠금을 풀면 이어져요"를 보여 준다. (Task 2)
2. 앱에서 이미 답했는데 위젯의 옛 화면에서 또 누름 → 아무것도 더해지지 않고 지금 상태가 보인다. (Task 2)
3. 앱 업데이트나 과목 끄기로 떠 있던 문장이 없어짐 → 기록은 그대로 두고 새 문제가 나온다. (Task 2)
4. 앱을 열지 않은 채 자정이 지남 → 위젯의 "오늘 7/20"이 "오늘 0/20"으로 바뀐다. (Task 4)
5. 마지막 남은 과목까지 끄려고 함 → 끌 수 없다. 기존 코드는 모두 끄면 예시 10문제를 내므로 막아야 한다. (Task 7)

## 파일 구조
| 파일 | 맡는 일 |
|---|---|
| `mac/deck.swift`, `omogi/wardrobe_core.swift` (수정) | 저장소를 갈아 끼우는 자리만 추가 |
| `ios/Shared/FileStore.swift` | 잠금, 읽기, 한꺼번에 저장, 백업 |
| `ios/Shared/QuizSession.swift` | 지금 문제, 답하기, 다음, 안내 확인, 모두 지우기 |
| `ios/Shared/BirdArt.swift` | 그림 파일에서 새 한 장을 옷 입혀 꺼내기 |
| `ios/Shared/Look.swift` | 색, 글자 크기 맞추기 |
| `ios/Shared/Reminder.swift` | 하루 한 번 알림 계획 |
| `ios/Widget/*.swift` | 위젯 화면, 버튼 동작 |
| `ios/App/*.swift` | 앱 화면. 탭마다 파일 하나 |
| `ios/project.yml`, `ios/gen.sh` | 프로젝트 만들기 (`.xcodeproj`는 저장소에 안 넣음) |
| `tests/ios-logic/{main.swift,run.sh}` | 화면 없는 검사. macOS에서 `swiftc`로 바로 돈다 |
| `ios/Tests/*.swift` | 시뮬레이터 검사 |
| `.github/workflows/omogi-ios.yml` | 위 두 검사와 화면 그림 |

---

### Task 1: 저장소를 갈아 끼울 수 있게 하기

**Files:** Modify `mac/deck.swift`, `omogi/wardrobe_core.swift` · Test `tests/logic/main.swift`

**Interfaces — Produces:**
```swift
protocol RecordStore: AnyObject {            // mac/deck.swift. UserDefaults 가 그대로 따른다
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
Deck.store: RecordStore                      // static var, 기본값 UserDefaults.standard
deck.reloadRecords()                         // stats·review·dayLog·day·dayDone·streak·packOff 를 다시 읽고 cards 를 맞춘다
deck.lastQ: String?                          // private 를 뗀다
deck.card(sentence: String) -> Card?         // 켜 둔 문제(cards) 중에서 찾는다
Wardrobe.store: RecordStore                  // static var, 기본값 UserDefaults.standard. 바꾸면 shared 도 바로 새 저장소를 본다
Wardrobe.keepsStreak: Bool                   // static var, 기본값 false. true 면 5연속 수를 "wardrobe.streak" 에 저장한다
```

- [ ] **Step 1: 실패하는 검사 쓰기** — `tests/logic/main.swift`의 보상 검사 뒤에:
```swift
check("기본값: 5연속 수를 저장하지 않음", defaults.object(forKey: "wardrobe.streak") == nil)
let other = UserDefaults(suiteName: "omogi.logic.other")!
other.removePersistentDomain(forName: "omogi.logic.other")
let before = defaults.dictionary(forKey: "stats") as? [String: [Int]] ?? [:]
Deck.store = other
let a = Deck(), b = Deck()
a.record(known[5], correct: true); b.reloadRecords(); b.record(known[6], correct: false)
let two = other.dictionary(forKey: "stats") as? [String: [Int]] ?? [:]
check("다른 저장소: 다시 읽고 쓰면 둘 다 남음", two == [known[5].q: [1, 0], known[6].q: [0, 1]] && b.doneToday == 2)
check("다른 저장소: 원래 기록은 그대로", (defaults.dictionary(forKey: "stats") as? [String: [Int]] ?? [:]) == before)
check("문장으로 찾기", a.card(sentence: known[5].q)?.why == known[5].why && a.card(sentence: "없는 문장") == nil)
Deck.store = UserDefaults.standard
```
- [ ] **Step 2: 실패 확인** — Run: `bash tests/logic/run.sh` · Expected: `Deck.store`가 없다는 컴파일 오류
- [ ] **Step 3: 구현** — `Deck` 안의 `UserDefaults.standard`를 모두 `Deck.store`로 바꾸고, `init`의 읽기를 `reloadRecords()`로 옮긴다. `Wardrobe`의 `d`는 `scratch ?? Wardrobe.store`를 돌려주는 계산 속성으로 바꾸고, `useScratchStore()`는 `scratch`를 채운다(동작은 그대로).
- [ ] **Step 4: 통과 확인** — Run: `bash tests/logic/run.sh && bash omogi/build.sh && bash mac/build.sh` · Expected: `logic: all passed`, `ios typecheck: ok`, 두 앱 모두 `빌드 완료`
- [ ] **Step 5: 커밋** — `Quiz core: let the record store be swapped (Mac unchanged)`

### Task 2: 공용 기록 파일과 지금 문제

**Files:** Create `ios/Shared/FileStore.swift`, `ios/Shared/QuizSession.swift`, `tests/ios-logic/main.swift`, `tests/ios-logic/run.sh`, `.github/workflows/omogi-ios.yml`(이 검사만)

**Interfaces**
- Consumes: Task 1 전부
- Produces:
```swift
final class FileStore: RecordStore {
    enum Failure: Error { case unreadable, busy }
    init(file: URL)                                              // 잠금 파일은 file 이름 + ".lock", 백업은 + ".bak"
    func transaction<T>(_ body: () throws -> T) throws -> T
}
enum Place: Int { case widget = 0, app = 1 }
struct QuizSnapshot: Equatable {
    enum Mode: Equatable { case needsNotice, question, answered(correct: Bool), unavailable }
    var mode: Mode; var ticket: String; var topic: String; var q: String; var why: String
    var answer: Bool; var earned: Int; var doneToday: Int; var goal: Int; var wear: [Int]
    static let sample: QuizSnapshot                              // 위젯 고르기 화면용. defaultCards[1], 7/20
    func afterMidnight() -> QuizSnapshot                         // doneToday 만 0
}
final class QuizSession {
    init(folder: URL)                                            // Deck.store·Wardrobe.store 를 folder/records.plist 로 바꾼다
    static let shared: QuizSession                               // App Group 폴더
    let deck: Deck
    func current() -> QuizSnapshot
    func answer(_ choice: Bool, ticket: String, place: Place) -> QuizSnapshot
    func next(ticket: String) -> QuizSnapshot
    func acceptNotice() -> QuizSnapshot
    func edit(_ body: (Deck, Wardrobe) -> Void) -> Bool          // 옷 사기·입기, 과목, 목표는 모두 이것으로. 실패하면 false
    func placeLog() -> [String: [Int]]                           // "yyyy-MM-dd" → [위젯, 앱], 최대 400일
    func eraseAll() -> Bool
}
```

**정한 것**
- `transaction`: `flock`으로 잠근다(최대 2초 기다리고 `.busy`) → 파일을 읽는다 → `body` → 바뀐 것이 있으면 한 번에 바꿔 쓴다. 파일 보호는 `completeUntilFirstUserAuthentication`.
- 파일이 **없으면** 빈 기록. **있는데 못 읽으면** `.unreadable`을 던지고 아무것도 쓰지 않는다. 읽었는데 내용이 깨졌으면 `.bak`을 쓰고, 그것도 깨졌으면 `records.broken.plist`로 옮긴 뒤 새로 시작한다. `.bak`은 그날 처음 쓸 때 갱신한다.
- `ticket`은 문제를 낼 때마다 새로 만드는 UUID. `answer`는 ticket이 같고 아직 답하지 않았을 때만, `next`는 ticket이 같고 답했을 때만 움직인다. 아니면 지금 상태를 돌려준다.
- 지금 문제는 키 `now`에 `[ticket, 문장, "" 또는 "O"/"X"(고른 답), 받은 수]`로 저장한다. 문장이 `deck.card(sentence:)`에 없으면 새 문제를 낸다. 안내를 확인했는지는 키 `notice`.
- `QuizSession`의 모든 공개 함수는 `transaction` 하나 안에서 돈다. 시작하면 `Deck.store`·`Wardrobe.store`를 자기 저장소로 맞추고 `deck.reloadRecords()`를 부른다. 한 프로그램 안에서 여러 스레드가 부를 수 있으므로(위젯의 시간표와 버튼) 프로그램 전체에서 하나인 `NSLock`도 함께 잡는다. `transaction`을 겹쳐 부르지 않는다.
- 시작할 때 `Deck.reviewsOn = true`, `Wardrobe.keepsStreak = true`, `Wardrobe.shared.progress`는 `deck.topicStats`의 푼 수와 전체 수의 합.
- `eraseAll`이 지우는 것: `stats review day dayDone dayLog streak now placeLog`와 `wardrobe.`으로 시작하는 키. 과목·목표·알림·안내 확인은 남긴다.

- [ ] **Step 1: 실패하는 검사 쓰기** — `tests/ios-logic/main.swift`. `check`와 임시 폴더는 `tests/logic`과 같은 방식. 검사 이름과 조건:
```swift
check("안내 전에는 문제가 안 나옴", s.current().mode == .needsNotice)
let q1 = s.acceptNotice()
check("같은 문제가 계속 보임", s.current() == q1 && q1.mode == .question)
let r1 = s.answer(q1.answer, ticket: q1.ticket, place: .widget)
check("맞힘", r1.mode == .answered(correct: true) && r1.earned == 1 && r1.doneToday == 1)
check("두 번 눌러도 한 번", s.answer(!q1.answer, ticket: q1.ticket, place: .app) == r1)
check("답하기 전에는 못 넘김", { let n = s.next(ticket: r1.ticket); return n.ticket != r1.ticket && s.next(ticket: n.ticket) == n }())
check("옛 화면의 버튼은 무시", s.answer(true, ticket: r1.ticket, place: .widget).doneToday == 1)
check("위젯과 앱을 나눠 셈", s.placeLog().values.first == [1, 0])
// 새 QuizSession 을 같은 폴더로 열어서:
check("껐다 켜도 같은 문제", reopened.current() == s.current())
check("5연속은 바로 10마리", minisAfterFiveCorrect == 15)          // 중간에 새로 열어도 이어짐
check("과목을 끄면 새 문제, 기록은 그대로", changed.q != old.q && changed.doneToday == old.doneToday)
check("못 읽는 파일은 덮어쓰지 않음", locked.current().mode == .unavailable && bytesAfter == bytesBefore)   // chmod 000
check("깨진 파일은 백업으로", recovered.doneToday == doneBeforeBreaking)
check("모두 지우기", erased.doneToday == 0 && erased.wear.isEmpty && goalAfter == 50 && erased.mode == .question)
```
  그리고 두 프로그램이 동시에 쓰는 검사: 실행 파일이 자기 자신을 `--hammer <폴더> <번호>`로 두 개 띄우고, 각각 200번 답한다(`edit { d, _ in d.record(...) }`). 끝난 뒤 `dayLog` 합이 정확히 **400**이어야 한다.
- [ ] **Step 2: 실패 확인** — `run.sh`는 Task 1의 두 파일과 새 두 파일을 `swiftc`로 묶고 `packs/kmle.txt`를 실행 파일 옆에 둔다. Run: `bash tests/ios-logic/run.sh` · Expected: 컴파일 오류
- [ ] **Step 3: 구현**
- [ ] **Step 4: 통과 확인** — Expected: `ios-logic: all passed`. 400이 안 나오면 검사 숫자를 낮추지 말고 잠금을 고친다.
- [ ] **Step 5: 커밋** — `iPhone core: shared record file and current question`

### Task 3: 빈 앱, 새 그림, CI

**Files:** Create `ios/project.yml`, `ios/gen.sh`, `ios/App/OmogiApp.swift`, `ios/Shared/{BirdArt,Look}.swift`, `ios/Tests/BirdArtTests.swift`, `ios/{App,Widget}/*.entitlements` · Modify `.github/workflows/omogi-ios.yml`, `.gitignore`

**Interfaces — Produces:**
```swift
enum BirdPose: Int { case sit = 0, blink = 2, happy = 9, sad = 11, sleep = 12, front = 14, nest = 24 }   // sprites.png 의 칸 번호
enum BirdArt { static func image(_ pose: BirdPose, wear: [Int], pixel: Int) -> CGImage? }                  // 36×28 의 pixel 배, 보간 없음
extension QuizSnapshot { var pose: BirdPose }
enum Look { static let bg, panel, ink, ink2, rule, accent, tag, good, bad: Color }                         // omogi/theme.swift 와 같은 값
```
`pose`: 안내 전·못 읽음 → `front`, 문제 → 목표를 채웠으면 `nest` 아니면 `sit`, 맞힘 → `happy`, 틀림 → `sad`.

- [ ] **Step 1: 프로젝트** — 대상 세 개: `Omogi`(앱), `OmogiWidget`, `OmogiTests`(앱에 얹어 실행). 공용 Swift 파일, `packs/kmle.txt`, `omogi/pet/sprites.png`·`wear.png`는 앱과 위젯 **양쪽**에 넣는다. `gen.sh`는 `xcodegen generate`를 부르고 없으면 설치 방법을 알려 준다.
- [ ] **Step 2: 실패하는 검사 쓰기**
```swift
func testSize()  { XCTAssertEqual(BirdArt.image(.sit, wear: [], pixel: 3)?.width, 108) }
func testWearChangesPicture() { XCTAssertNotEqual(bytes(.front, wear: []), bytes(.front, wear: [0])) }
func testEveryItemDraws() { for i in Wardrobe.items + Wardrobe.badges { XCTAssertNotNil(BirdArt.image(.front, wear: [i.row], pixel: 1), i.id) } }
func testUnknownRowIsIgnored() { XCTAssertEqual(bytes(.sit, wear: [999]), bytes(.sit, wear: [])) }
```
- [ ] **Step 3: CI** — `ios/**`, 공용 파일, `packs/kmle.txt`가 바뀌면 실행. `brew install xcodegen` → `gen.sh` → 설치된 iPhone 시뮬레이터 하나를 골라 `xcodebuild test`. **서명을 끄지 말고 `CODE_SIGN_IDENTITY=-`로** 한다. 끄면 App Group 폴더가 없어 검사가 뜻이 없어진다. `QuizSession.shared`의 폴더가 진짜 App Group인지 확인하는 검사도 하나 둔다.
- [ ] **Step 4: 구현하고 통과 확인** — Expected: `** TEST SUCCEEDED **`
- [ ] **Step 5: 커밋** — `iPhone app skeleton, bird art and CI`

### Task 4: 위젯

**Files:** Create `ios/Widget/{OmogiWidget,WidgetViews}.swift`, `ios/Shared/QuizIntents.swift`, `ios/Tests/WidgetTests.swift` · Modify `ios/Shared/Look.swift`

**Interfaces — Produces:**
```swift
struct AnswerIntent: AppIntent { init(ticket: String, choice: Bool) }     // place: .widget
struct NextIntent: AppIntent { init(ticket: String) }
struct WidgetCard: View { init(_ s: QuizSnapshot, family: WidgetFamily) }
enum TextFit { static func size(_ text: String, in box: CGSize, preferred: CGFloat, min: CGFloat) -> CGFloat? }   // 안 들어가면 nil
```

**정한 것**
- 크기 `.systemMedium`, `.systemLarge`만. `contentMarginsDisabled()`를 쓰고 안쪽 여백은 12.
- 중간: 머리줄 28(새 36×28 + 과목 · 오늘 n/목표), 오른쪽에 폭 48 버튼을 세로로 두 개, 사이 12. 글자 15에서 시작해 최소 12. 답한 뒤 머리줄은 `맞았어요 · 정답 X` / `틀렸어요 · 정답 X`, 문장 자리에 해설, 오른쪽에 `다음`.
- 큰 것: 새 72×56, 글자 17에서 시작해 최소 14, 문장 아래 버튼. 답한 뒤에는 문장과 해설을 함께.
- 사용자가 글자를 키웠으면 `preferred`를 키우되 들어가는 가장 큰 크기를 쓴다. 중간에서 최소 크기로도 안 들어가면 새를 빼고 다시 잰다. 말줄임표는 쓰지 않는다.
- 안내 전 `앱을 열어 안내를 확인해 주세요`, 못 읽음 `잠금을 풀면 이어져요`.
- 새 그림에는 iOS 18부터 `widgetAccentedRenderingMode(.fullColor)`. 바탕은 `containerBackground`로 넣어 시스템이 뺄 수 있게 한다.
- 시간표: 지금 것과 다음 자정의 `afterMidnight()` 두 개, 정책 `.atEnd`. 못 읽음 상태일 때만 15분 뒤에 다시 읽는다. 고르기 화면은 `QuizSnapshot.sample`(파일을 읽지 않음).
- 버튼 밖을 누르면 `omogi://question`.

- [ ] **Step 1: 실패하는 검사 쓰기**
```swift
let medium = [CGSize(width: 292, height: 141), CGSize(width: 321, height: 148), CGSize(width: 364, height: 170)]
func testEveryQuestionFitsMedium()    // 세 크기 × 2,820문항: 문장과 해설 모두 TextFit.size(..., preferred: 15, min: 12) != nil
func testEveryQuestionFitsLarge()     // 292×311: 문장+해설 모두 min 14 에서 들어감
func testBigTextStillFits()           // preferred 28, 가장 긴 문장 20개: 중간에서 nil 이 아님
func testTimelineResetsAtMidnight()   // 둘째 항목의 날짜 == 다음 날 0시, doneToday == 0, q 는 같음
func testStaleTicketDoesNothing()     // AnswerIntent 를 옛 ticket 으로 perform → doneToday 그대로
```
- [ ] **Step 2: 실패 확인**
- [ ] **Step 3: 구현**
- [ ] **Step 4: 화면 그림** — `ImageRenderer`로 문제·맞힘·틀림·안내 전·가장 긴 문장 × 중간/큰 크기를 PNG로 저장해 산출물 `ios-pages`에 넣는다. 만드는 쪽은 산출물을 내려받지 못할 수 있으므로 **윤성 님이 Actions에서 보고 확인한다.**
- [ ] **Step 5: 통과 확인 후 커밋** — `iPhone widget: answer on the Home Screen`

### Task 5: 첫 실행과 문제 탭

**Files:** Create `ios/App/{AppModel,RootView,WelcomeView,QuizView,BirdView}.swift`, `ios/Tests/AppModelTests.swift` · Modify `ios/App/OmogiApp.swift`

**Interfaces — Produces:**
```swift
@MainActor final class AppModel: ObservableObject {
    init(session: QuizSession = .shared)
    enum Tab { case quiz, wrong, stats, wardrobe }
    @Published var tab: Tab; @Published private(set) var snap: QuizSnapshot
    func refresh(); func answer(_ choice: Bool); func next(); func acceptNotice()
    func edit(_ body: (Deck, Wardrobe) -> Void)          // 끝나면 refresh 하고 위젯을 새로 그린다
    func open(_ url: URL)                                // omogi://question → .quiz
}
```

**정한 것**
- 앱이 앞으로 나올 때마다 `refresh()`. 답하거나 바꾼 뒤에는 `WidgetCenter.shared.reloadAllTimelines()`.
- 첫 실행 3장. 문구:
  1. `저는 오모기예요. 하루에 몇 문제씩 물어 올게요.`
  2. `시험 공부용입니다. 진단과 치료에 쓰지 마세요. 문항은 AI의 도움으로 만들었고 틀릴 수 있어요.` 버튼 `확인했어요`(누르면 `acceptNotice`, 건너뛸 수 없음)
  3. `홈 화면을 길게 눌러 오모기 위젯을 놓아 보세요. PC의 오모기와는 따로 자라요.` 버튼 `시작하기`, `나중에 할게요`
- 새는 앉기 ↔ 깜빡임을 오가고 답하면 `pose`를 따른다. "동작 줄이기"가 켜져 있으면 멈춘 그림.
- 글자를 크게 키우면 카드가 세로로 스크롤되고 O/X 버튼은 늘 화면 아래에 보인다.
- O/X 버튼의 VoiceOver 이름은 `맞다`, `틀리다`. 위젯도 같다.
- 5연속으로 10마리를 받으면 `꼬마 뱁새 +11`(1 + 10)을 보여 준다.

- [ ] **Step 1: 실패하는 검사 쓰기**
```swift
func testWidgetAnswerShowsUpOnRefresh()   // 같은 폴더의 다른 세션이 답함 → refresh → snap.mode == .answered
func testDoubleTapCountsOnce()            // answer 두 번 → doneToday == 1
func testLinkOpensQuizTab()               // tab = .wardrobe, open(omogi://question) → .quiz
func testNoticeGate()                     // 새 폴더 → .needsNotice, acceptNotice → .question
```
- [ ] **Step 2: 실패 확인 → Step 3: 구현 → Step 4: 통과 확인, 새 화면도 `ios-pages`에 추가**
- [ ] **Step 5: 커밋** — `iPhone app: first run and question tab`

### Task 6: 틀린 문제, 기록, 옷장

**Files:** Create `ios/App/{WrongView,StatsView,WardrobeView}.swift`, `ios/Tests/TabsTests.swift`

**정한 것**
- 틀린 문제: `deck.wrongNote` 순서 그대로. 누르면 펼쳐져 해설. 오른쪽 글은 `inDays`가 nil `곧 다시`, 0 `오늘 다시`, n `n일 뒤`. 비었으면 `아직 틀린 문제가 없어요.` 풀이 버튼은 없다.
- 기록: 날짜별 칸(최근 18주, `dayLog`), 칸을 누르면 `12월 22일 · 14문제 (위젯 9 · 앱 5)`. `dayStreak`일 연속. 과목별 푼 수와 맞힌 비율(`topicStats`).
- 옷장: 위에 입은 모습(`front`), 꼬마 수, `오늘 받은 수 n / 150`. 물건을 누르면 입어 본 모습(`rowsTrying`)과 `사기`/`입기`/`벗기`. 모자라면 버튼을 끄고 `n마리 더 모으면 살 수 있어요`. 왕관과 배지는 받는 조건을 보여 준다. 바꾸는 것은 모두 `AppModel.edit`로.

**Interfaces — Produces:** `func dueText(_ inDays: Int?) -> String`, `func dayText(_ key: String, log: [Int], places: [Int]) -> String`

- [ ] **Step 1: 실패하는 검사 쓰기**
```swift
XCTAssertEqual([nil, 0, 3].map(dueText), ["곧 다시", "오늘 다시", "3일 뒤"])
XCTAssertEqual(dayText("2026-12-22", log: [10, 4], places: [9, 5]), "12월 22일 · 14문제 (위젯 9 · 앱 5)")
func testBuyAndWearReachesWidget()        // 50마리 넣고 scarf 사서 입기 → 다른 세션의 current().wear == [0]
func testCannotBuyWithTooFew()            // 49마리 → 안 사지고 49마리 그대로
```
- [ ] **Step 2: 실패 확인 → Step 3: 구현 → Step 4: 통과 확인, 그림 추가 → Step 5: 커밋** — `iPhone app: wrong answers, records, wardrobe`

### Task 7: 설정, 알림, 개인정보 매니페스트

**Files:** Create `ios/App/SettingsView.swift`, `ios/Shared/Reminder.swift`, `ios/{App,Widget}/PrivacyInfo.xcprivacy`, `ios/Tests/{Settings,Reminder}Tests.swift` · Modify `ios/Shared/QuizIntents.swift`, `ios/App/AppModel.swift`

**Interfaces — Produces:**
```swift
enum Reminder {
    static func dates(now: Date, hour: Int, minute: Int, metToday: Bool) -> [Date]   // 앞으로 7일, 하루 하나
    static func sync(_ session: QuizSession) async                                    // 걸린 알림을 지우고 dates 대로 다시 건다
}
```

**정한 것**
- 저장 키 `remind`(Bool, 기본 꺼짐), `remindAt`(하루의 몇 분째인지, 처음 21:00). 권한은 켤 때 묻고, 거절하면 스위치를 끄고 `설정에서 알림을 허용해 주세요`.
- iOS는 "목표를 못 채웠을 때만" 되풀이하는 알림을 만들 수 없다. 그래서 하루치씩 7개를 걸어 두고, 앱을 열거나 문제를 풀 때마다 다시 맞춘다. **7일 동안 아무것도 안 하면 알림도 멈춘다.**
- 문구: `오모기가 오늘 문제를 물고 기다려요.` 위젯에서 목표를 채운 뒤에도 올 가능성이 있어 "목표를 못 채웠어요"라고 쓰지 않는다. 위젯에서 부른 `sync`가 실제로 알림을 지우는지는 **실제 기기에서 확인**하고(Task 8), 안 되면 `docs/ios-testflight.md`의 알려진 한계에 적는다.
- 설정에는 첫 실행 2번의 공부용 안내와 `PC의 오모기와는 따로 자라요`도 다시 보여 준다.
- 과목: 켠 것이 하나뿐이면 그 스위치를 끌 수 없다. 목표는 `Deck.goals`.
- `모두 지우고 처음부터`: `푼 기록, 복습 날짜, 꼬마 뱁새, 옷, 배지가 모두 지워지고 되돌릴 수 없어요.` 확인 버튼 `모두 지우기`.
- 처리방침 주소와 이메일은 `project.yml`의 `OMOGI_PRIVACY_URL`, `OMOGI_CONTACT`로 받는다. 비어 있으면 그 줄을 숨기고, 보관용(Release) 빌드는 실패하게 한다.
- 매니페스트: 추적 없음, 모으는 데이터 없음. 사유가 필요한 API는 실제로 쓰는 것만 Apple 문서와 견주어 적는다.

- [ ] **Step 1: 실패하는 검사 쓰기**
```swift
// 20:00 에 21:00 알림: 목표 전 → 오늘부터 7개 / 목표 채움 → 내일부터 7개. 22:00 이면 내일부터.
func testDatesBeforeGoal(); func testDatesAfterGoal(); func testDatesWhenTimePassed()
func testLastTopicCannotBeTurnedOff()      // 24개를 끈 뒤 마지막은 거절, packCount > 0
func testEraseKeepsSettings()              // 목표 50, 과목 하나 끔 → 지운 뒤에도 그대로, minis == 0
```
- [ ] **Step 2: 실패 확인 → Step 3: 구현 → Step 4: 통과 확인, 그림 추가 → Step 5: 커밋** — `iPhone app: settings, daily reminder, privacy manifest`

### Task 8: TestFlight 준비물

**Files:** Create `ios/App/Assets.xcassets`(아이콘), `docs/ios-testflight.md`, `docs/privacy-ios.md` · Modify `docs/app-launch.md`, `docs/cardnews-notes.md`, `README.md`

- [ ] **Step 1: 아이콘** — `mac/AppIcon.icns`의 가장 큰 그림을 1024×1024, 투명한 곳 없이. Run: `sips -g pixelWidth -g hasAlpha <파일>` · Expected: `1024`, `no`
- [ ] **Step 2: Release 빌드가 되는지** — CI에서 `xcodebuild build -configuration Release -sdk iphonesimulator`에 시험용 주소를 넣어 성공하고, 주소를 비우면 실패하는 것을 확인
- [ ] **Step 3: `docs/ios-testflight.md`** — 윤성 님이 Mac에서 할 일을 순서대로: 개발자 등록, 번들 ID와 App Group 만들기, 앱 이름을 쓸 수 있는지 확인, `gen.sh`, Archive, 업로드, 초대. 실제 기기 확인표: 위젯에서 답하기, 앱과 오가기, 재부팅 뒤 첫 잠금 해제 전후, 자정, 색조·투명 홈 화면, 큰 글자, VoiceOver, 위젯으로 목표를 채운 날의 알림. 2주 시험의 기준(설계 8번)과 설문 5문항.
- [ ] **Step 4: `docs/privacy-ios.md`** — 처리방침 초안: 기록은 기기 안에만, 서버로 보내지 않음, 지우는 방법, 연락처 자리. "검토 전 초안"이라고 적는다.
- [ ] **Step 5: 나머지 문서** — `app-launch.md`에서 끝난 칸 갱신, `cardnews-notes.md`에 "공개 전" 항목 하나, README에 `ios/` 한 줄
- [ ] **Step 6: 커밋** — `iPhone: TestFlight checklist, privacy draft, icon`

## 이 계획 밖 (윤성 님)
Apple 개발자 등록, 처리방침 주소와 이메일, 남은 문항 15개 결정(시험 전에 문항 고정), 옮겨 적은 카드가 없는지 확인, 실제 기기 확인과 업로드, 동기 초대.
