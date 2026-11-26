# Testing

## Package and Simulator

```sh
swift test --package-path LCManagerKit
xcrun simctl list devices available
xcodebuild -project LCAppManager.xcodeproj -scheme LCAppManager \
  -destination 'platform=iOS Simulator,id=<device UUID>' \
  -derivedDataPath build/Simulator -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO test
```

The UI test runner targets iOS 17 or later. The simulator suite covers explicit demo mode, UI search, details, refresh, diagnostics, default disconnection and an environment-only host hint. The package suite covers name/identifier filtering and uses disposable temporary directories for filesystem checks. Malformed app metadata in a fixture is left opaque to the diagnostics probe.

For a manual Simulator run, enable `--demo` in the shared scheme's Run arguments or install the built simulator app and launch it with `xcrun simctl launch booted com.boa-z.LCAppManager --demo`. Search for `example.atlas`, open the private and shared sample copies and compare their versions. Use Refresh and Host diagnostics. Relaunch without `--demo` and verify the screen shows **Disconnected** with no sample entries.

## Device IPA and CI

Run `bash Scripts/build.sh` to build an unsigned IPA. The script checks the plist, iOS deployment target, executable name, arm64 slice, iOS Mach-O platform, signing state, and the archived plist and executable. The workflow runs on GitHub's `macos-15` arm64 image with Xcode 26.2 and uses the iOS 26.2 iPhone 17 simulator. It uploads `LCAppManager-unsigned-arm64` and `build-and-test-logs` to the workflow run.

## Physical device procedure

1. Prepare a disposable LiveContainer installation using the host's documented setup and a test device or test host profile. Use only sample apps and disposable data. Keep the host's existing signing and security configuration.
2. In LiveContainer, import `LCAppManager.ipa` through its IPA picker. Record the host version, iOS version, launch mode and any import or startup error.
3. Start LCAppManager without demo mode. Open **Host diagnostics**. Record only selector-presence and directory-status labels. If the runtime is detected, verify the catalog says it is unavailable and shows no app entries.
4. Return using the host's Guest exit control if present, or close the Guest and reopen LiveContainer. Confirm the existing LiveContainer UI and sample apps remain available.
5. Actual private/shared catalog comparison is deferred until the host exposes a filtered list capability. Record Guest execution, diagnostic observations, and catalog capability separately.

Physical-device import and Guest execution are currently unverified. A successful Simulator run and a valid device IPA cover the build and standalone behavior.
