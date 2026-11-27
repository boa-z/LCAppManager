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

In demo mode, open **Sort by → Custom**. Move one Atlas Reader copy above the other, save and relaunch. Check that their versions remain in the chosen order. Open **Rearrange**, tap **Reset**, then **Cancel** to keep the saved order. Repeat and tap **Done** to save the alphabetical order. On a matching Host, compare **Last Opened** and **Installation Date** to the native App Info dates. Apps with missing dates follow dated entries.

For a source smoke test, add `https://apps.altstore.io` in **Sources**, open the AltStore catalog, search for `com.rileytestut.Delta`, and expand a version. Check that refresh works, the source remains after relaunch, and removing it requires confirmation. On iOS 16 and later, open the share sheet for an HTTPS download URL and dismiss it. The automated tests exercise modern and legacy catalogs, invalid input, and rejection of an HTTP subscription in the Simulator. The public-feed smoke test is separate from CI.

To run the opt-in public-feed UI test, set `TEST_RUNNER_LCM_PUBLIC_SOURCE_SMOKE=1` before the `xcodebuild … test` command. Use a disposable simulator with no saved sources. The test adds the public feed, relaunches the app, inspects a catalog entry, and removes the subscription.

To test portable subscriptions, open **Sources → Manage Sources → Import Sources**, paste a valid HTTPS URL, a repeated URL and an HTTP URL on separate lines, and tap **Review**. Confirm that only new HTTPS URLs appear, then save. Export from the same menu into Files and re-import the exported `.txt` file. Review should report duplicates for subscriptions already saved. Package tests cover BOM, mixed line endings, order, duplicate filtering, malformed input and file round-trip.

Run `bash Integrations/LiveContainer/test.sh` to check the Host catalog, queue, switch route, container lifecycle, Tweaks and preferences against disposable roots. Pass a Simulator UUID to load the same producers in a test-only library. The UI tests exercise the card's Run button, reject an ambiguous directory, create, unbind and rebind a container from app details, save App Group and generated IDFV settings, cancel and confirm data clearing and removal, select a container for a unique target, enable and disable a tweak folder, and write and restore the switch confirmation setting. The fixture verifies that a cleared container retains its binding and launch route. It does not run LiveContainer's device switch handler or apply settings in a real Guest.

The isolated native Host also builds for the iOS 27.2 arm64 Simulator. The first startup aborted in `LCSharedUtils.appGroupID` when team detection returned nil. The integration patch skips constructing store group names in that case and continues with the existing entitlement lookup. After rebuilding, the unsigned Host reached its native **My Apps** screen and displayed the existing development-certificate requirement.

The shared installer was exercised through the rebuilt native Host’s `livecontainer://install` route on a fresh iOS 27.2 Simulator. A disposable IPA appeared in the native list with patch revision 7 and an installation date. The native duplicate-app dialog replaced the fixture with version 2.0 and preserved a previously saved orientation setting. Cancelling a replacement and submitting an archive without an app bundle left the installed copy intact. Each completed or cancelled request removed its Inbox copy and staging directory. Dismiss the unsigned Simulator Host’s startup certificate alert before requesting a replacement. An overlapping startup alert blocked the replacement prompt in one run. Device-certificate signing and launching the installed Guest were outside this Simulator check.

## Device IPA and CI

Run `bash Scripts/build.sh` to build an unsigned IPA. The script follows the archive-to-`Payload` layout used by [LiveContainer's build script](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/.github/build_github.sh). It checks the plist, iOS deployment target, executable name, arm64 slice, Mach-O platform, signing state, and the archived plist and executable. It also checks for an unencrypted device executable with `LC_MAIN` and at least 256 bytes of available header space for LiveContainer's import-time patching. The host handles patching and signing during import under its existing configuration.

The workflow runs on GitHub's `macos-26` arm64 image with Xcode 26.6. CI follows LiveContainer's archive-and-artifact approach, with a fast Swift package test and a Simulator compile check. UI tests run locally with the shared scheme. CI uploads `LCAppManager-unsigned-arm64` and `build-and-test-logs` to the workflow run.

Local validation used Xcode 27.2 and Apple Swift 6.4.2. The package tests and the iOS 27.2 iPhone 17 and iPad (A16) simulator suites cover the standalone app. The device archive produced a verified arm64 IPA with an iOS 15.0 minimum deployment version and 11,648 bytes of Mach-O header space.

## Physical device procedure

1. Prepare a disposable LiveContainer installation using the host's documented setup and a test device or test host profile. Use only sample apps and disposable data. Keep the host's existing signing and security configuration.
2. In LiveContainer, import `LCAppManager.ipa` through its IPA picker. Record the host version, iOS version, launch mode and any import or startup error.
3. Start LCAppManager without demo mode. Open **Host diagnostics**. Record only selector-presence and directory-status labels. A stock Host should indicate that the catalog is unavailable and show no app entries.
4. Return using the host's Guest exit control if present, or close the Guest and reopen LiveContainer. Confirm the existing LiveContainer UI and sample apps remain available.
5. On a compatible Host, compare the private and shared entries with the visible, unlocked apps in LiveContainer. Record Guest execution, diagnostic observations, and catalog results separately.
6. In the disposable Guest, repeat the source smoke test to verify HTTPS, subscription persistence across Guest relaunch, and the system share sheet. Treat these as separate from direct Simulator verification.

Physical-device import and Guest execution were confirmed by the project owner on November 26, 2026. The Guest detected all runtime hints and found both directory candidates. Actual catalog access and the return-to-host smoke check were not confirmed. See [the host integration findings](host-bridge.md#phase-0-poc-result).

For the updated Bridge, install the matching Host and Guest builds. Run LCAppManager in classic mode with TweakLoader enabled. On **My Apps**, tap the play button of a visible app with a unique install folder. Verify the native switch prompt when **Switch App Without Asking** is off. Cancel once to confirm the Manager remains active, then accept and check the target app and its default container. Repeat with the setting on and with a shared app. An old Host can still show the catalog, but it does not enable the Run buttons.

On the primary development Host, open LCAppManager, choose **Add → Install IPA File**, select a disposable archive in Files and tap **Install**. Confirm that the app appears in LCAppManager after installation and that the original file remains in Files. Select a different version with the same Bundle ID. LCAppManager offers **Install as New App** and any idle visible copies that can be replaced. **Abort Installation** preserves the original. Protected copies and LCAppManager self-replacement still use **Review in LiveContainer**.

In the iOS 27.2 Simulator, the native Host installed the Simulator build of LCAppManager. The Simulator rejected the patched Guest executable with `CODESIGNING / Invalid Page` until the test harness applied an ad hoc signature to the patched copy. The actual Host then booted the Guest. A test probe observed `installing` followed by `installed` through the production selectors. A separate UI test began at **Add → Install IPA File**, selected an archive in Files, confirmed in LCAppManager, and verified the app count updated in the same Guest process. Validation on disk confirmed patch revision 7, an installation date, and cleanup of the staged copy. Device certificate signing still requires testing on a disposable device installation. The provider fixture separately covers staging bytes, source symlink rejection, a busy slot, expiry and a malformed archive header.

The replacement UI test selects a different version in Files, chooses the existing private directory, and checks that the version updates without changing the app count. For a local rerun, leave LCAppManager open as a Guest on an isolated Simulator. Place the replacement IPA in Files and run `GuestInstallerSmokeTests` with the `TEST_RUNNER_LCM_REPLACEMENT_HOST`, `TEST_RUNNER_LCM_REPLACEMENT_ARCHIVE`, `TEST_RUNNER_LCM_REPLACEMENT_DIRECTORY`, and `TEST_RUNNER_LCM_REPLACEMENT_VERSION` environment variables set to the Host Bundle ID, archive name without extension, installed `.app` directory name, and incoming version. The suite skips the test without the Host variable.

The iOS 27.2 runtime check replaced a private test app with version 2.0 and preserved its remark, orientation lock, container bindings, default container, and a file in that container. Cancellation and a concurrent metadata edit left the original app bundle intact. A hidden matching copy returned the native-review fallback without a replacement list. A side-by-side installation created a second app directory and kept the original. Shared replacement and developer-certificate signing still need separate device checks.

For URL installation, use a disposable HTTPS endpoint with a direct archive and an `itms-services` link to a manifest on the same server. On the iOS 27.2 Simulator, the actual Host ran LCAppManager as a Guest and installed the archive delivered by the manifest, replacing a private fixture with version 2.0. A release in a fixture Sources catalog opened the form with its URL prefilled and installed a separate copy. Cancelling a slow download returned to the form without a review prompt. An HTTPS-to-HTTP redirect was refused. The fixture used a test root trusted only by the disposable Simulator. Physical-device downloads, patching and certificate signing remain to be verified with the matching Host.

On the iOS 27.2 Simulator, long-pressing a fixture in the running LCAppManager Guest and choosing **Add to Home Screen → Copy Launch URL** produced a native `livecontainer-launch` URL with both the fixture's app directory and the selected container in the Simulator pasteboard. The provider fixture also checks that a first container is not created during copy and that ambiguous and locked targets are refused.

In an isolated Host Simulator, place a canonical `LCManager-<UUID>.ipa` in its `Documents/Inbox`, age its modification time by more than ten minutes, and restart the primary Host. The runtime smoke test verified removal of that orphan and preservation of a fresh Manager archive and an unrelated IPA. The provider fixture additionally verifies live and expired pending requests, directories, and symlinks.

In the running LCAppManager Guest on iOS 27.2 Simulator, long-press a private test copy and choose **Uninstall**. The runtime test cancelled once, then uninstalled two fixture copies with **Keep Data** and **Delete Data**. Both targeted bundles disappeared. The keep path preserved the fixture payload and the delete path removed its container. A separate installed copy remained intact. The Host's Security calls returned `-34018` in this Simulator, and the Guest reported incomplete cleanup. The provider fixture confirms that the delete path calls the cleanup routine with the intended label and refuses stale, busy, or shared-reference requests. Successful Keychain item deletion still requires a signed device test.

For **Open Data Folder**, select a nondefault local container in the app card menu and open it. Repeat from that container's details. Check the destination against a marker file in the selected folder. The provider fixture rejects a wrong app identity, shared scope, hidden app, unbound folder, external bookmark, symlink, and traversal. In the iOS 27.2 Simulator, Files launched and SpringBoard logged the exact selected folder, including its percent-encoded `#`. The Files UI stayed at **On My iPhone** in that check. Verify direct navigation on a signed device separately.
