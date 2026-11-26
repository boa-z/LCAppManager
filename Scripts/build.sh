#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
output="${1:-"$repo/build"}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
staging="$(mktemp -d "$output/.ipa.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT

xcodebuild -project "$repo/LCAppManager.xcodeproj" -scheme LCAppManager \
    -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
    -derivedDataPath "$staging/DerivedData" ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
    CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM= PRODUCT_BUNDLE_IDENTIFIER=com.boa-z.LCAppManager \
    ENABLE_DEBUG_DYLIB=NO build

mkdir "$staging/Payload"
app="$staging/Payload/LCAppManager.app"
ditto "$staging/DerivedData/Build/Products/Release-iphoneos/LCAppManager.app" "$app"

plist="$app/Info.plist"
plist_buddy=/usr/libexec/PlistBuddy
plutil -lint "$plist"
test "$("$plist_buddy" -c 'Print :CFBundlePackageType' "$plist")" = APPL
test "$("$plist_buddy" -c 'Print :CFBundleIdentifier' "$plist")" = com.boa-z.LCAppManager
test "$("$plist_buddy" -c 'Print :CFBundleSupportedPlatforms:0' "$plist")" = iPhoneOS
test "$("$plist_buddy" -c 'Print :MinimumOSVersion' "$plist")" = 15.0
executable="$("$plist_buddy" -c 'Print :CFBundleExecutable' "$plist")"
test "$executable" = LCAppManager
test -x "$app/$executable"
test "$(xcrun lipo -archs "$app/$executable")" = arm64
xcrun vtool -show-build "$app/$executable" | tee "$staging/macho.txt"
grep -Eq '^[[:space:]]*platform IOS$' "$staging/macho.txt"
test ! -e "$app/embedded.mobileprovision"
test ! -e "$app/_CodeSignature"
if codesign -dv "$app/$executable" &>/dev/null; then
    echo "Expected an unsigned device executable." >&2
    exit 1
fi

(cd "$staging" && ditto -c -k --norsrc --keepParent Payload LCAppManager.ipa)
ipa="$staging/LCAppManager.ipa"
unzip -tq "$ipa"
unzip -p "$ipa" Payload/LCAppManager.app/Info.plist | cmp "$plist" -
unzip -p "$ipa" "Payload/LCAppManager.app/$executable" | cmp "$app/$executable" -
mv "$ipa" "$output/LCAppManager.ipa"
echo "Unsigned arm64 device IPA: $output/LCAppManager.ipa"
