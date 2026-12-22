# Omogi iPhone 앱: TestFlight까지

코드는 `ios/`에 있습니다. 자동 검사는 시뮬레이터에서만 돌았고, **실제 iPhone에서는 아직 한 번도 돌려 보지 않았습니다.**
아래는 Mac과 Apple 개발자 계정이 있어야 하는 일이라 윤성 님이 직접 해야 합니다.

## 1. 내 iPhone에서 먼저 보기
1. Mac에 Xcode와 XcodeGen을 설치합니다: `brew install xcodegen`
2. 프로젝트를 만듭니다: `OMOGI_TEAM=팀ID bash ios/gen.sh` (팀 ID는 저장소에 적지 않습니다)
3. `open ios/Omogi.xcodeproj` → iPhone을 연결하고 실행합니다.

App Group을 쓰므로 무료 계정으로는 막힐 수 있습니다. 막히면 2번의 개발자 등록을 먼저 합니다.

## 2. 올릴 준비
- [ ] [Apple Developer Program](https://developer.apple.com/programs/) 등록 (연 $99, 개인 등록은 본명이 판매자로 보임)
- [ ] 번들 ID `com.omogi.ios`와 `com.omogi.ios.widget`, App Group `group.com.omogi.ios` 만들기. 이미 다른 사람이 쓰고 있으면 `ios/project.yml`, `ios/App/Omogi.entitlements`, `ios/Widget/OmogiWidget.entitlements`, `ios/Shared/QuizSession.swift`의 이름을 함께 바꿉니다. **올린 뒤에는 바꿀 수 없습니다.**
- [ ] App Store Connect에서 앱을 만들며 이름 "Omogi"를 쓸 수 있는지 확인
- [ ] `docs/privacy-ios.md`를 검토해 웹에 올리고, `ios/project.yml`의 `OMOGI_PRIVACY_URL`과 `OMOGI_CONTACT`를 채우기. 비어 있으면 출시용 빌드가 일부러 실패합니다.
- [ ] 시험에 쓸 문항 고정: `docs/quiz-fixes.md`에 남은 15개를 정하고, 교재나 기출을 그대로 옮긴 카드가 없는지 훑어보기

## 3. 실제 iPhone 확인표
| 볼 것 | 이렇게 되어야 함 | 결과 |
|---|---|---|
| 위젯에서 O/X → 다음 | 앱이 열리지 않고 해설이 나온 뒤 새 문제로 바뀜 | |
| 위젯에서 답하고 앱 열기 | 같은 문제의 해설이 보이고 푼 수가 같음 | |
| 앱에서 답하고 홈 화면으로 | 위젯도 바뀌어 있음 | |
| 재부팅하고 잠금을 풀기 전, 푼 뒤 | 풀기 전에 위젯을 볼 수 있다면 "잠금을 풀면 이어져요". 푼 뒤 15분 안에 원래 문제로 돌아오고 기록이 그대로 | |
| 자정을 넘기기 | 위젯이 "오늘 0/20"으로 바뀜 | |
| 홈 화면 색조·투명 | O/X 글자가 읽히고 새가 제 색으로 보임 | |
| 글자를 가장 크게 | 위젯 문장이 잘리지 않음 | |
| VoiceOver | "맞다", "틀리다"로 읽고 답한 뒤 해설을 읽음 | |
| 위젯만으로 목표를 채운 날 | 그날 알림이 오지 않음. 오면 4번의 알려진 한계에 적기 | |
| "모두 지우고 처음부터" | 기록과 옷이 사라지고 과목·목표는 남음 | |

## 4. 알려진 한계
- 7일 동안 앱도 위젯도 쓰지 않으면 알림이 멈춥니다. iOS에는 "목표를 못 채운 날만" 되풀이하는 알림이 없어 7일치씩 걸어 두기 때문입니다.
- PC의 Omogi와 기록을 맞추지 않습니다.
- 개인정보 매니페스트의 사유 코드는 Apple의 전체 목록으로 확인하지 못했습니다. 처음 업로드한 뒤 Apple이 보낸 메일을 확인하세요.

## 5. 올리기
1. Xcode에서 Product → Archive → Distribute App → App Store Connect
2. App Store Connect → TestFlight에서 외부 테스터 그룹을 만들고 첫 빌드의 베타 심사를 받습니다.
3. 초대 링크를 보냅니다. 빌드는 90일 뒤 만료됩니다.
4. 다시 올릴 때는 `ios/project.yml`의 `CURRENT_PROJECT_VERSION`을 하나 올립니다.

## 6. 2주 시험 (3월 개강 무렵, 약 20명)
**통과 기준**
- 8명 이상이 두 주 모두 주 4일 이상 풂
- 그중 5명 이상이 절반 넘게 위젯에서 풂
- 기록이 사라졌다는 신고 0건

기준에 못 미치면 출시하지 않고 위젯부터 고쳐 한 번 더 시험합니다. 앱이 통계를 모으지 않으므로 기록 탭 화면을 캡처해 받습니다.

**설문 5문항**
1. 지난 2주 동안 언제 가장 많이 풀었나요? (예: 이동 중, 자기 전)
2. 위젯과 앱 중 어디서 더 많이 풀었고, 왜 그랬나요?
3. 위젯을 지웠거나 안 놓았다면 이유는 무엇인가요?
4. 기록이나 꼬마 뱁새가 사라지거나 이상하게 바뀐 적이 있나요?
5. 틀렸거나 이상하다고 느낀 문제가 있었나요? 있었다면 어떤 문제였나요?
