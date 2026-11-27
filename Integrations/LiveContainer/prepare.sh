#!/bin/bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
    printf 'Usage: bash %s <LiveContainer checkout> <new output directory>\n' "$0" >&2
    exit 2
fi

integration="$(cd "$(dirname "$0")" && pwd)"
source_checkout="$(cd "$1" && pwd)"
revision=b0f53e8934df325970e9b6ff52932a43b585c424
litehook_revision="$(git -C "$source_checkout" rev-parse "$revision:litehook")"
git -C "$source_checkout/litehook" cat-file -e "$litehook_revision^{commit}"
test -d "$source_checkout/Dependencies/OpenSSL.xcframework"
mkdir "$2"
output="$(cd "$2" && pwd)"
git -C "$source_checkout" archive "$revision" | tar -x -C "$output"
git -C "$source_checkout/litehook" archive "$litehook_revision" | tar -x -C "$output/litehook"
ditto "$source_checkout/Dependencies/OpenSSL.xcframework" "$output/Dependencies/OpenSSL.xcframework"
cp "$integration/LCManagerHostBridge.inc" "$output/LiveContainer/"
cp "$integration/LCManagerHomeScreen.inc" "$output/LiveContainer/"
cp "$integration/LCManagerLaunchPreferences.inc" "$output/LiveContainer/"
cp "$integration/LCManagerUninstall.inc" "$output/LiveContainer/"
cp "$integration/LCManagerWorkspace.inc" "$output/LiveContainer/"
cp "$integration/LCManagerTweakImport.inc" "$output/LiveContainer/"
cp "$integration/LCManagerProtection.inc" "$output/LiveContainer/"
cp "$integration/LCManagerApproval.swift" "$output/LiveContainerSwiftUI/Views/"
cp "$integration/LCIPAInstaller.swift" "$output/LiveContainerSwiftUI/Utilities/"
(
    cd "$output"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/bridge.patch" "$integration/installer.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/in-place-install.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/replace-install.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/inbox-recovery.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/copy-launch-url.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/uninstall.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/data-folder.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/home-screen.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/launch-preferences.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/multitask-bookmarks.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/manager-multitask.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/manager-native-window.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/multitask-settings.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/app-artwork.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/protected-apps.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/protected-launch.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/protected-launch-preferences.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/strict-hiding.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/inline-protection.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/locked-previews.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/app-list-presentation.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply --unidiff-zero "$integration/classic-mode.patch"
    GIT_CEILING_DIRECTORIES="$(dirname "$output")" git apply "$integration/tweak-signing.patch"
)
grep -Fq 'lcVisibleAppCatalogV1' "$output/LiveContainer/LCBootstrap.m"
grep -Fq 'lcManagerAppListV1' "$output/LiveContainer/LCBootstrap.m"
grep -Fq 'LCManagerApproval(' "$output/LiveContainerSwiftUI/Views/LCTabView.swift"
grep -Fq 'lcManagerInPlaceInstallV1:' "$output/LiveContainer/LCBootstrap.m"
printf 'Prepared isolated LiveContainer PoC at %s\n' "$output"
