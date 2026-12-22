#!/bin/bash
# GitHub Actions 용: 설치된 iPhone 시뮬레이터 하나에서 검사를 돌린다. 쓰는 법: ios/ci-test.sh
set -euo pipefail
cd "$(dirname "$0")"
bash gen.sh
ID=$(xcrun simctl list devices available -j | python3 -c "
import json, sys
all = json.load(sys.stdin)['devices']
print(next(d['udid'] for os in sorted(all, reverse=True) if 'iOS' in os for d in all[os] if d['name'].startswith('iPhone')))")
xcrun simctl list devices available | grep "$ID"
# 서명을 끄면 App Group 이 빠진다. 시뮬레이터용 임시 서명(-)을 쓴다.
xcodebuild test -project Omogi.xcodeproj -scheme Omogi -destination "platform=iOS Simulator,id=$ID" -derivedDataPath build \
  -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- COMPILER_INDEX_STORE_ENABLE=NO > build.log 2>&1 && rc=0 || rc=$?
grep -E "error:|warning: |Test Case .*(passed|failed)|Executed|\*\* TEST|OMOGI:" build.log | grep -v "appintentsmetadataprocessor" | sort -u || true
[ $rc = 0 ] || tail -40 build.log
exit $rc
