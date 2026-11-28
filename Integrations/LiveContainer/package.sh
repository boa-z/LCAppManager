#!/bin/bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
    printf 'Usage: bash %s <LiveContainer.xcarchive> <output directory>\n' "$0" >&2
    exit 2
fi

applications="$(cd "$1/Products/Applications" && pwd)"
app="$applications/LiveContainer.app"
mkdir -p "$2"
output="$(cd "$2" && pwd)"
staging="$(mktemp -d "$output/.host-ipa.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT

plutil -lint "$app/Info.plist"
test "$(xcrun lipo -archs "$app/LiveContainer")" = arm64
test -f "$app/Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI"
test -f "$app/Frameworks/TweakLoader.dylib"
test -f "$app/Frameworks/OpenSSL.framework/OpenSSL"
test -f "$app/Frameworks/ZSign.dylib"
xcrun otool -l "$app/Frameworks/ZSign.dylib" | awk '
    $1 == "cmd" { runpath = ($2 == "LC_RPATH") }
    runpath && $1 == "path" && $2 == "@loader_path" { found = 1 }
    END {
        if (!found) {
            print "ZSign must resolve its sibling OpenSSL framework from @loader_path." > "/dev/stderr"
            exit 1
        }
    }
'
test ! -e "$app/embedded.mobileprovision"
if codesign -dv "$app/LiveContainer" &>/dev/null; then
    printf 'Expected an unsigned Host archive.\n' >&2
    exit 1
fi

ditto "$applications" "$staging/Payload"
mv "$staging/Payload/LiveContainer.app/Frameworks/SideStoreSupport.framework" "$staging/"
(cd "$staging" && zip -qry LiveContainer-Bridge.ipa Payload -x '._*' '*/._*' '.DS_Store' '*/.DS_Store' '__MACOSX/*')
ipa="$staging/LiveContainer-Bridge.ipa"
unzip -tq "$ipa"
unzip -p "$ipa" Payload/LiveContainer.app/Info.plist | cmp "$app/Info.plist" -
mv "$ipa" "$output/LiveContainer-Bridge.ipa"
printf 'Unsigned arm64 Host IPA: %s\n' "$output/LiveContainer-Bridge.ipa"
