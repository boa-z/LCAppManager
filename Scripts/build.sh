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
    -derivedDataPath "$staging/DerivedData" -archivePath "$staging/LCAppManager.xcarchive" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
    CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM= PRODUCT_BUNDLE_IDENTIFIER=com.boa-z.LCAppManager \
    ENABLE_DEBUG_DYLIB=NO archive

mkdir "$staging/Payload"
app="$staging/Payload/LCAppManager.app"
ditto "$staging/LCAppManager.xcarchive/Products/Applications/LCAppManager.app" "$app"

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
xcrun otool -hv "$app/$executable" > "$staging/header.txt"
xcrun otool -l "$app/$executable" > "$staging/load-commands.txt"
command_size=$(awk '$1 == "MH_MAGIC_64" && $5 == "EXECUTE" {print $7}' "$staging/header.txt")
test -n "$command_size"
awk -v header_end="$((32 + command_size))" '
    $1 == "cmd" && $2 == "LC_MAIN" { entry = 1 }
    $1 == "cryptid" && $2 != 0 { encrypted = 1 }
    $1 == "sectname" { in_text = ($2 == "__text") }
    in_text && $1 == "offset" { padding = $2 - header_end; in_text = 0 }
    END {
        if (!entry || encrypted || padding < 256) {
            print "Expected an unencrypted Mach-O entry point and at least 256 bytes of header padding." > "/dev/stderr"
            exit 1
        }
        print "Guest Mach-O preflight passed; header padding: " padding " bytes"
    }
' "$staging/load-commands.txt"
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
