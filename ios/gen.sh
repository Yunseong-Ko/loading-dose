#!/bin/bash
# ios/Omogi.xcodeproj 를 만든다. 만든 뒤 열기: open ios/Omogi.xcodeproj
set -euo pipefail
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || { echo "xcodegen 이 없습니다. 먼저 설치하세요: brew install xcodegen"; exit 1; }
xcodegen generate
