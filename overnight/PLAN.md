# Omogi 밤샘 작업 (2026-12-22 06:00 KST까지)

작업 브랜치: `claude/omogi-overnight` (main에는 Push하지 않음)
Windows 검사: 이 브랜치에 Push하면 `omogi-windows` 워크플로가 돕니다.
결과 확인: `curl -s "https://api.github.com/repos/Yunseong-Ko/loading-dose/actions/runs?branch=claude/omogi-overnight&per_page=3"`

## 규칙
- 06:00 KST가 넘으면 새 작업을 시작하지 않고 `overnight/REPORT.md`를 쓰고 끝냅니다.
- 하지 않는 것: main Push, 릴리스·태그, `omogi/update.json` 수정, Supabase 실행·변경, 옷값·상한 같은 게임 수치 변경, 문항 추가, 디자인 변경.
- Mac(Swift)은 이 컨테이너에서 빌드할 수 없습니다. Swift 수정은 아주 확실한 버그만 하고, REPORT에 "빌드 미확인"이라고 적습니다.
- Windows 수정은 CI 검사가 통과해야 완료로 칩니다. 실패하면 고치거나 되돌립니다.
- 커밋 하나에 한 가지 일. 매 반복 끝에 이 파일의 체크와 `로그`를 갱신하고 Push합니다.

## 할 일 (위에서부터)
- [ ] 1. Windows 편지 쓰기: 키 입력이 막히는 경로가 있는지 코드 검토 (Letters.cs, 키 후킹 Core/Quiz). 자체 검사에 편지 입력 시험 추가.
- [ ] 2. Windows 긴 화면 휠 스크롤: 창 하나 구조의 각 화면에서 휠이 먹는지 검토하고 자체 검사 추가.
- [ ] 3. Windows 업데이트 버튼: Update.cs 흐름(다운로드·교체·재시작) 검토, 가짜 update.json으로 버튼 누름까지 시험하는 자체 검사 추가.
- [ ] 4. Windows 설정 창 쪼개짐: DPI·글꼴 배율(125%, 150%)에서 배치가 깨질 곳을 찾고, 가능하면 배율을 바꿔 스크린숏을 남기는 검사 추가.
- [ ] 5. Mac·Windows 기능 차이표: 0.6.0 Mac에 있고 Windows에 없는(또는 다르게 동작하는) 것 목록을 `overnight/REPORT.md`에 정리.
- [ ] 6. 버그 사냥: Windows C# 전체를 읽고 실제 버그(널, 경합, 저장 손실, 날짜 경계, 하루 상한 150 계산)를 찾아 고칩니다. 근거 없는 리팩터링 금지.
- [ ] 7. 버그 사냥: Mac Swift 같은 기준. 고치지 말고 REPORT에 위치와 이유만 적되, 한두 줄로 확실한 것만 수정.
- [ ] 8. 서버 `omogi/server/schema.sql` 보안 검토: RLS, 남이 남의 데이터를 쓰거나 지울 수 있는지, 콕 스팸 제한. 수정안은 파일로만 제안(실행 안 함).
- [ ] 9. 남은 시간: 자체 검사 보강(하루 상한, 왕관 조건, 옷값 합 5,390 검증).

## 로그
(반복마다 한 줄: 시각 · 한 일 · 커밋 · CI 결과)
