#!/bin/bash
set -euo pipefail

if [ "$#" -ne 2 ] && [ "$#" -ne 3 ]; then
    printf 'Usage: bash %s <LiveContainer.xcarchive> <output directory> [matching upstream LiveContainer+SideStore.ipa]\n' "$0" >&2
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
packaged="$staging/Payload/LiveContainer.app"
name=LiveContainer-Bridge.ipa
if [ "$#" -eq 3 ]; then
    test -f "$packaged/Frameworks/SideStoreSupport.framework/SideStoreSupport"
    source_version=$(/usr/libexec/PlistBuddy -c 'Print :LCVersionInfo' "$app/Info.plist")
    upstream=$(sed -nE 's/.*upstream\/([0-9a-f]{12}), bridge\/[0-9a-f]+.*/\1/p' <<< "$source_version")
    donor_root=Payload/LiveContainer.app
    donor="$staging/upstream/$donor_root"
    components=(
        Frameworks/SideStoreApp.framework
        PlugIns/LiveWidgetExtension.appex
        Intents.intentdefinition
        ViewApp.intentdefinition
        Metadata.appintents
        Settings.bundle/Root.plist
    )
    ditto -x -k "$3" "$staging/upstream"
    donor_version=$(/usr/libexec/PlistBuddy -c 'Print :LCVersionInfo' "$donor/Info.plist")
    if [[ -z "$upstream" || "$donor_version" != *"/${upstream:0:7})" ]]; then
        printf 'Use a SideStore IPA from the same upstream LiveContainer revision as the bridge archive.\n' >&2
        exit 1
    fi
    for component in "${components[@]}"; do
        ditto "$donor/$component" "$packaged/$component"
    done
    test -x "$packaged/Frameworks/SideStoreApp.framework/SideStore"
    test -x "$packaged/PlugIns/LiveWidgetExtension.appex/LiveWidgetExtension"
    for key in ALTAppGroups CFBundleURLTypes INIntentsSupported NSUserActivityTypes; do
        value=$(plutil -extract "$key" xml1 -o - "$donor/Info.plist")
        plutil -replace "$key" -xml "$value" "$packaged/Info.plist"
    done
    plutil -lint "$packaged/Info.plist" "$packaged/Frameworks/SideStoreApp.framework/LCAppInfo.plist"
    name=LiveContainer-Bridge+SideStore.ipa
else
    mv "$packaged/Frameworks/SideStoreSupport.framework" "$staging/"
fi

(cd "$staging" && zip -qry "$name" Payload -x '._*' '*/._*' '.DS_Store' '*/.DS_Store' '__MACOSX/*')
ipa="$staging/$name"
unzip -tq "$ipa"
unzip -p "$ipa" Payload/LiveContainer.app/Info.plist | cmp "$packaged/Info.plist" -
unzip -p "$ipa" Payload/LiveContainer.app/LiveContainer | cmp "$app/LiveContainer" -
mv "$ipa" "$output/$name"
printf 'Unsigned arm64 Host IPA: %s\n' "$output/$name"
