#!/bin/bash
# 화면 없는 로직 검사를 빌드해 돌리고, 같은 파일들이 iOS 로도 컴파일되는지 확인한다 (AppKit 이 섞이면 여기서 걸린다).
set -euo pipefail
cd "$(dirname "$0")/../.."
CORE="mac/deck.swift omogi/wardrobe_core.swift omogi/letters_core.swift omogi/server.swift"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
cp packs/kmle.txt "$OUT/kmle.txt"        # 앱 번들 대신 실행 파일 옆에 둔다
swiftc -o "$OUT/omogi-logic-test" $CORE tests/logic/main.swift
"$OUT/omogi-logic-test" "$OUT/kmle.txt"
if SDK="$(xcrun --sdk iphonesimulator --show-sdk-path 2>/dev/null)"; then
  swiftc -typecheck -sdk "$SDK" -target arm64-apple-ios16.0-simulator $CORE tests/logic/main.swift
  echo "ios typecheck: ok"
else
  echo "ios typecheck: 건너뜀 (iOS SDK 없음)"
fi
