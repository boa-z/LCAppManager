# LCAppManager

Independent SwiftUI Guest IPA for LiveContainer. **My Apps** uses LiveContainer-style app cards with separate details and Run controls, search, sorting, and refresh. The tab bar opens **Sources**, **Apps**, **Tweaks**, and **Settings**. LCAppManager owns these screens and a compatible Host supplies catalog, switch, and workspace operations.

Tap **Run** on an app card to switch Guests from LCAppManager. With a compatible Host Bridge, an idle classic launch uses LiveContainer’s signing and restart flow directly on both primary and secondary instances. The classic launch entry supports iOS 15.0 and later. The first launch of a shared Guest creates its default data container in the shared App Group, including when started from a secondary instance. LiveContainer still asks before a classic launch would close active multitask windows. A switch requested by a Guest link follows LiveContainer’s **Switch App Without Asking** preference. To return from a classic Guest using a shortcut, copy the Manager card’s **Add to Home Screen → Copy Launch URL** and open that link from Shortcuts.

The Host must have the updated Bridge and load TweakLoader. Apps with the same install folder in both storage scopes remain visible, but direct switching rejects them because the native route identifies the folder by name alone.

On a compatible Host, **Open Link** is a separate button in the Apps toolbar. Primary and secondary instances can resolve links for local and shared Guests visible to that instance. On LiveContainer+SideStore, the adjacent leading control opens the bundled SideStore using LiveContainer’s classic launch. Other Hosts show **Help**, which opens the LiveContainer FAQ in a Safari sheet. Pull down to refresh the app list. **Host Diagnostics** is available from Settings.

On a primary Host with in-place installation, choose **Add → Install IPA File** to select an `.ipa` or `.tipa` from Files and confirm in LCAppManager. LiveContainer’s installer handles duplicate copies and signing and refreshes My Apps when it finishes. The original file stays in Files. Cases that require native review use **Review in LiveContainer**.

Long-press an app card and choose **Settings** to open the app’s settings. **Lock App** is in that form, and turning it on reveals **Hide App** and the Strict Hiding help text. Changing visibility returns to My Apps. Turning off **Lock App** uses the Host’s device-owner authentication.

On a compatible primary Host, **Tweaks** browses folders and lets you create, rename, enable, or disable entries. **Settings** writes the Host’s shortcut framing, Guest switch confirmation, and webpage confirmation preferences. Host diagnostics and the sample-data mode remain accessible from Settings. See [the interface coverage table](docs/architecture.md#livecontainer-interface-coverage) for remaining gaps.

## Software sources

Open **Sources → Add Source** and enter an HTTPS AltStore source URL or a hostname and path. The sheet lists current subscriptions and supports swipe removal. On the Sources tab, expand a catalog or search across subscriptions, inspect version details, and share release URLs on iOS 16 and later. Catalog browsing skips individual malformed records and the quick Install button uses the first release with a valid HTTPS download. Relative icons and download paths resolve against the catalog’s final HTTPS address after redirects. The Manager preserves that address in its cache. Catalog browsing works in standalone mode.

With a compatible development Host, Sources uses LiveContainer’s subscription list. Existing Manager subscriptions are merged into that list once. Standalone mode and older Hosts use the Manager’s local subscriptions.

Use **Add Source → Transfer Sources** to import a pasted list or a UTF-8 text file with one HTTPS URL per line, or to export your subscriptions. Review the new URLs before confirming the import. The Manager fetches catalogs after the subscriptions are saved. Exports include the original source URLs and their query parameters.

With a compatible Host Bridge, source app details show matching installed copies and flag newer dotted numeric versions. On Hosts that support in-place installation, a source release’s **Install** button starts its download immediately and hands the finished archive to LiveContainer for validation, installation choices, and signing. **Apps → Add → Install from URL** also accepts manually entered HTTPS IPA and TIPA downloads, HTTPS `.plist` manifests, and `itms-services` links to HTTPS manifests. Hosts with only the queued request interface offer review through the LiveContainer launcher.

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

The project is licensed under [AGPL-3.0-only](LICENSE). The About section reuses the GitHub and Twitter image sets from `Resources/Assets.xcassets` in LiveContainer revision `b0f53e8934df325970e9b6ff52932a43b585c424`. The GNU license text is identical to the license in that reference commit.
