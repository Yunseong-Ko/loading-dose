#!/bin/bash
# GitHub Actions 용: 출시용(Release) 빌드가 되는지, 처리방침·연락처가 비면 막히는지, 아이콘이 들어갔는지 본다.
set -euo pipefail
cd "$(dirname "$0")"
ICON=App/Assets.xcassets/AppIcon.appiconset/icon1024.png
sips -g pixelWidth -g pixelHeight -g hasAlpha "$ICON" | tail -3
[ "$(sips -g pixelWidth -g hasAlpha "$ICON" | awk '/pixelWidth|hasAlpha/{printf "%s ", $2}')" = "1024 no " ]
bash gen.sh
build() { xcodebuild build -project Omogi.xcodeproj -scheme Omogi -configuration Release -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build-release CODE_SIGN_IDENTITY=- ONLY_ACTIVE_ARCH=YES ARCHS=arm64 COMPILER_INDEX_STORE_ENABLE=NO "$@" > release.log 2>&1; }
if build; then echo "FAIL 주소가 비었는데 출시용 빌드가 됨"; exit 1; fi
grep -q "OMOGI_PRIVACY_URL 과 OMOGI_CONTACT" release.log && echo "PASS 주소가 비면 출시용 빌드가 막힘" || { tail -40 release.log; exit 1; }
build OMOGI_PRIVACY_URL=https://example.com/privacy OMOGI_CONTACT=test@example.com || { grep "error:" release.log | sort -u; tail -40 release.log; exit 1; }
echo "PASS 출시용 빌드"
grep -E "warning: " release.log | grep -v appintentsmetadataprocessor | sort -u || true
APP=build-release/Build/Products/Release-iphonesimulator/Omogi.app
[ "$(plutil -extract OmogiPrivacyURL raw "$APP/Info.plist")" = "https://example.com/privacy" ] && echo "PASS 처리방침 주소가 앱에 들어감"
plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$APP/Info.plist" | grep -q AppIcon && echo "PASS 아이콘이 앱에 들어감"
[ -d "$APP/PlugIns/OmogiWidget.appex" ] && echo "PASS 위젯이 앱에 들어감"
du -sh "$APP"
