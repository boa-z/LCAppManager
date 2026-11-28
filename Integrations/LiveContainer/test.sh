#!/bin/bash
set -euo pipefail

integration="$(cd "$(dirname "$0")" && pwd)"
manager="$(cd "$integration/../.." && pwd)"
mkdir -p "$manager/build"
scratch="$(mktemp -d "$manager/build/test-bridge.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT

xcrun clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation -framework Security \
    "$integration/test-provider.m" -o "$scratch/test-provider"
"$scratch/test-provider" "$scratch/fixtures" > "$scratch/catalog.json"
printf 'Host provider fixture passed\n'
xcrun swiftc "$integration/LCStandaloneJITDebugger.swift" "$integration/test-jit-request.swift" -o "$scratch/test-jit-request"
"$scratch/test-jit-request"
printf 'Standalone debugger route fixture passed\n'

if [ "$#" -eq 0 ]; then
    exit 0
fi

sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
xcrun --sdk iphonesimulator clang -target "$(uname -m)-apple-ios15.0-simulator" -isysroot "$sdk" \
    -dynamiclib -fobjc-arc -Wall -Wextra -Werror -Wno-unused-function -framework Foundation -framework Security \
    "$integration/simulator-provider.m" -o "$scratch/LCManagerCatalogFixture.dylib"

TEST_RUNNER_LCM_BRIDGE_DYLIB="$scratch/LCManagerCatalogFixture.dylib" \
TEST_RUNNER_LCM_BRIDGE_FIXTURE="$scratch/fixtures" \
xcodebuild -project "$manager/LCAppManager.xcodeproj" -scheme LCAppManager \
    -destination "platform=iOS Simulator,id=$1" -parallel-testing-enabled NO \
    -only-testing:LCAppManagerUITests/HostBridgeSmokeTests CODE_SIGNING_ALLOWED=NO test
