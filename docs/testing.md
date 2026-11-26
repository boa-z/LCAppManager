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

The UI test runner targets iOS 17 or later. The simulator suite covers explicit demo mode, switching back to host mode, UI search, details, refresh, diagnostics, default disconnection and an environment-only host hint. The package suite covers name/identifier filtering and uses disposable temporary directories for filesystem checks. Malformed app metadata in a fixture is left opaque to the diagnostics probe.

For a manual Simulator run, open **Host diagnostics → Browse Sample Apps**, or enable `--demo` in the shared scheme's Run arguments. Search for `example.atlas`, open the private and shared sample copies and compare their versions. Use Refresh and Host diagnostics. Select **Exit Demo Mode** to verify the screen shows **Disconnected** with no sample entries in a standalone simulator.

## Device IPA and CI

Run `bash Scripts/build.sh` to build an unsigned IPA. The script follows the archive-to-`Payload` layout used by [LiveContainer's build script](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/.github/build_github.sh). It checks the plist, iOS deployment target, executable name, arm64 slice, Mach-O platform, signing state, and the archived plist and executable. It also checks for an unencrypted device executable with `LC_MAIN` and at least 256 bytes of available header space for LiveContainer's import-time patching. The host handles patching and signing during import under its existing configuration.

The workflow runs on GitHub's `macos-26` arm64 image with Xcode 26.6. CI follows LiveContainer's archive-and-artifact approach, with a fast Swift package test and a Simulator compile check. UI tests run locally with the shared scheme. CI uploads `LCAppManager-unsigned-arm64` and `build-and-test-logs` to the workflow run.

Local validation used Xcode 27.2 and Apple Swift 6.4.2. The package tests and the iOS 27.2 iPhone 17 and iPad (A16) simulator suites cover the standalone app. The device archive produced a verified arm64 IPA with an iOS 15.0 minimum deployment version and 11,648 bytes of Mach-O header space.

## Physical device procedure

1. Prepare a disposable LiveContainer installation using the host's documented setup and a test device or test host profile. Use only sample apps and disposable data. Keep the host's existing signing and security configuration.
2. In LiveContainer, import `LCAppManager.ipa` through its IPA picker. Record the host version, iOS version, launch mode and any import or startup error.
3. Start LCAppManager without demo mode. Open **Host diagnostics**. Record only selector-presence and directory-status labels. If the runtime is detected, verify the catalog says it is unavailable and shows no app entries.
4. Return using the host's Guest exit control if present, or close the Guest and reopen LiveContainer. Confirm the existing LiveContainer UI and sample apps remain available.
5. Actual private/shared catalog comparison is deferred until the host exposes a filtered list capability. Record Guest execution, diagnostic observations, and catalog capability separately.

Physical-device import and Guest execution were confirmed by the project owner on November 26, 2026. The Guest detected all runtime hints and found both directory candidates. Actual catalog access and the return-to-host smoke check were not confirmed. See [the host integration findings](host-bridge.md#phase-0-poc-result).
