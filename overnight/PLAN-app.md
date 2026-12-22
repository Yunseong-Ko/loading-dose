# 휴대폰 앱 준비 PLAN

- 시작: 2026-12-22 11:53 KST (Asia/Seoul)
- 끝: 시작에서 90분. 75분 뒤에는 새 항목을 시작하지 않고 REPORT-app.md를 씁니다.
- 브랜치: claude/omogi-app-prep (claude/omogi-overnight에서 갈라짐, PR #1과 별개)

## 할 일
- [x] A1. 출시 체크리스트 → docs/app-launch.md
- [x] A2. 문항 재검수 → docs/quiz-review.md (시작 후 40분까지, kmle.txt는 고치지 않음)
- [x] A3. Mac: 퀴즈·보상·편지 로직을 화면 코드와 분리 + 자체 검사 (동작·저장 형식 그대로)
- [x] A4. 복습 간격, 틀린 문제 노트, 오늘 목표·연속 기록 (Mac·Windows)
- [x] REPORT-app.md

## 하지 않는 것
main Push, PR 합치기, 릴리스, update.json, Supabase 실행, 기존 게임 수치·디자인 변경, 게시·업로드. 비밀 정보는 문서에 옮기지 않음.

## 로그
- 11:55 · A1. Apple 심사 지침(2026-10-16판) 등 원문 직접 확인, docs/app-launch.md 작성
- 11:59 · A3. 로직을 mac/deck.swift, omogi/wardrobe_core.swift, omogi/letters_core.swift로 분리. tests/logic(예전 기록 읽기 포함)와 iOS 컴파일 확인을 Mac CI에 추가 · 7600814 · CI 통과
- 12:05 · A2. 25과목 2,820문항 모두 읽음, 의심 32개 → docs/quiz-review.md. 정답을 가리고 다시 풀어 견줌 (kmle.txt는 그대로)
- 12:26 · A4. 복습 간격·틀린 문제 노트·하루 목표·며칠 연속 (Mac cc076f7, Windows bbbc763, 마무리 1490752) · 두 CI 통과
- 12:26 · REPORT-app.md 작성
