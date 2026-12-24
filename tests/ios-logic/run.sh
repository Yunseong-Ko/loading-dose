#!/bin/bash
# iPhone 앱과 위젯이 같이 쓰는 기록 파일·지금 문제를 화면 없이 검사한다 (macOS).
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="$(mktemp -d)"
trap 'chmod -R u+rwx "$OUT"; rm -rf "$OUT"' EXIT
cp packs/kmle.txt "$OUT/kmle.txt"        # 앱 번들 대신 실행 파일 옆에 둔다
swiftc -o "$OUT/omogi-ios-logic-test" mac/deck.swift omogi/wardrobe_core.swift \
  ios/Shared/FileStore.swift ios/Shared/QuizSession.swift tests/ios-logic/main.swift
"$OUT/omogi-ios-logic-test" "$OUT"
