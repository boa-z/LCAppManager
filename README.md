# LCAppManager

Independent SwiftUI Guest IPA for LiveContainer. The Apps tab supports search, details, refresh, and host diagnostics. The experimental Host Bridge adds a read-only catalog for a compatible LiveContainer build. Stock hosts still show connection diagnostics. Demo mode displays sample apps, including copies with the same bundle identifier in different storage scopes.

## Software sources

Open **Sources → Add Source** and enter an HTTPS AltStore source URL. Select a saved source to refresh and search its catalog, inspect version details, or share a release's download URL on iOS 16 and later. Swipe a source row or open its context menu to remove the subscription. Catalog browsing works in standalone mode. The source feature reads publisher-provided metadata and leaves installation to the existing LiveContainer UI.

Use **Manage Sources** to import a pasted list or a UTF-8 text file with one HTTPS URL per line, or to export your current subscriptions as a text file. Review the new URLs before saving. Import contacts a publisher only after you open its catalog. Exports include the original source URLs, including query parameters, so review the file before sharing it.

With a compatible Host Bridge, source app details show installed copies with the same bundle identifier and flag newer dotted numeric versions. The experimental Host can receive a launch or HTTPS install request from the Manager and present it for approval after returning to LiveContainer. The existing Host handles signing, installation, and launch.

## Build

Use macOS and Xcode 26.2 or later with the iOS SDK. Simulator tests also require an installed iOS Simulator runtime. The app deployment target is iOS/iPadOS 15.0.

```sh
xcodebuild -list -project LCAppManager.xcodeproj
swift test --package-path LCManagerKit
bash Scripts/build.sh
```

The script verifies and writes `build/LCAppManager.ipa`, an unsigned arm64 iPhoneOS build intended for import into a disposable LiveContainer installation. It uses the provisional `com.boa-z.LCAppManager` ID.

Open `LCAppManager.xcodeproj` and run the shared `LCAppManager` scheme on an iPhone or iPad simulator. Open **Host diagnostics → Browse Sample Apps** to enter demo mode for the current session, including when running as a Guest. **Exit Demo Mode** restores normal host detection. Use the optional `--demo` argument under **Edit Scheme → Run → Arguments** to start in demo mode.

## Local developer account

Like [LiveContainer's source build](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/README.md#building), a local signed build uses the developer's Xcode account and `DEVELOPMENT_TEAM` in an xcconfig. Sign in under **Xcode → Settings → Accounts**, then add an ignored `Config/LocalSigning.xcconfig` containing your team ID and an optional unique bundle identifier.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
PRODUCT_BUNDLE_IDENTIFIER = com.example.LCAppManager
```

Xcode manages signing for a direct device build with the selected team. CI and `Scripts/build.sh` produce unsigned Guest IPA artifacts independently of your developer account. For Guest testing, use LiveContainer's existing import and signing configuration.

- [Architecture](docs/architecture.md)
- [Host integration findings and Phase 1 proposal](docs/host-bridge.md)
- [Simulator, CI, and disposable-device test procedures](docs/testing.md)

The project is licensed under [AGPL-3.0-only](LICENSE). Application and test code are original. The GNU license text is identical to the license in the LiveContainer reference commit recorded in the host integration notes.
