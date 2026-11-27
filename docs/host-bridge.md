# LiveContainer integration

Source reference is [LiveContainer `b0f53e8934df325970e9b6ff52932a43b585c424`](https://github.com/LiveContainer/LiveContainer/tree/b0f53e8934df325970e9b6ff52932a43b585c424). The local checkout had the same HEAD and local changes to project and entitlement files. Analysis uses the committed source. The official [LCAppManager repository](https://github.com/LiveContainer/LCAppManager) had no refs when checked.

## What the runtime exposes

| Source | Relevant behavior |
| --- | --- |
| [`LiveContainer/LCBootstrap.m`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainer/LCBootstrap.m), [`utils.h`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainer/utils.h) | Bootstrap retains the host bundle and defaults, sets `LC_HOME_PATH`, and supplies `lcUserDefaults`, `lcSharedDefaults`, and `lcAppGroupPath`. Guest bootstrap changes `HOME`, `CFFIXED_USER_HOME`, and the main bundle. Extension bootstrap takes paths from its request, with access depending on scoped bookmarks. |
| [`LiveContainer/LCSharedUtils.h`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainer/LCSharedUtils.h), [`LCSharedUtils.m`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainer/LCSharedUtils.m) | Group lookup depends on the host's signing/store configuration. It can choose among several groups and caches its result. Its bundle lookup takes a known directory and does not export a filtered catalog. |
| [`LiveContainer/Tweaks/NSFileManager+GuestHooks.m`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainer/Tweaks/NSFileManager%2BGuestHooks.m) | The hook returns the retained host path for the host group. Other lookups can return simulated or isolated Guest group paths and create `Library/Caches` as a side effect. |
| [`LiveContainerSwiftUI/Utilities/Shared.swift`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainerSwiftUI/Utilities/Shared.swift), [`App/LiveContainerSwiftUIApp.swift`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainerSwiftUI/App/LiveContainerSwiftUIApp.swift) | Private bundles are under host `Documents/Applications`. A real group uses `LiveContainer/Applications`. The UI also tries a store-specific fallback and may alias shared storage to private storage. Its loader creates directories, enumerates both scopes, builds app models and updates preferences. |
| [`LiveContainerSwiftUI/Models/LCAppInfo.h`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainerSwiftUI/Models/LCAppInfo.h), [`LCAppInfo.m`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainerSwiftUI/Models/LCAppInfo.m) | Display metadata is in `Info.plist`. Visibility flags are ordinarily in `LCAppInfo.plist`, with a legacy migration from `Info.plist`. The object initializer can write both files for migration or repair. Missing or unreadable data can otherwise become an empty dictionary, with flag getters defaulting to false. |
| [`LiveContainerSwiftUI/Views/AppList/LCAppListView.swift`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainerSwiftUI/Views/AppList/LCAppListView.swift) | The host applies strict hiding and uses an in-memory authentication state for hidden and locked apps. The preference controlling strict hiding does not identify which individual entries are safe to export. |

## Phase 0 PoC result

The source establishes plausible paths for Guest discovery. It does not provide a read-only interface that returns only visible, unlocked entries. A raw directory scan would encounter hidden or locked bundle names before it could evaluate their flags. Missing, legacy, or malformed visibility records and concurrent host changes would require additional policy. Instantiating `LCAppInfo` is unsuitable because it can write migrations during initialization. The shipped adapter therefore holds the catalog capability closed.

On iOS the probe checks `LC_HOME_PATH` and the three host-specific defaults selectors. It never invokes the two defaults getters. When the defaults selector and an object-returning `lcAppGroupPath` class method are present, it reads the group path through that getter. It checks only directory attributes at the two derived `Applications` roots, rejects relative/traversal paths and resolved escapes, and detects shared/private aliases by canonical directory URL. Missing hosts, groups, and roots are represented explicitly. Diagnostic output contains no path values or app names. The probe performs no directory listing, app metadata reads, group lookups through hooked FileManager, or preference writes. Presence of a selector or directory is a compatibility hint.

Temporary filesystem fixtures verify missing roots, relative paths, symlink escapes and aliases. Standalone Simulator tests exercise the disconnected state and a synthetic `LC_HOME_PATH` hint with no capability.

On November 26, 2026, the project owner reported importing and launching the Guest IPA in LiveContainer. The Guest displayed **LiveContainer runtime hints detected** and **The host cannot supply a filtered app list**. All four runtime hints were **Present** and both storage candidates were **Directory found**. This verifies Guest execution and directory-level diagnostics for that installation. The exact host version, iOS version and launch mode were not reported. App bundle listing and metadata reads remained disabled.

## Phase 1 proposal

1. Add one versioned, read-only host operation, `visibleAppCatalogV1`, and advertise `listApps` only when the operation is supported and ready. Keep the existing LiveContainer launcher.
2. Generate the catalog from a host-owned snapshot after the host applies its migration and visibility policy. Exclude hidden and locked apps even when the host UI is temporarily unlocked. Omit entries whose visibility is unknown. Canonicalize and deduplicate roots before assigning private/shared scope.
3. Return one versioned response containing scope, relative bundle directory, display name, bundle identifier, and version. Return explicit version/availability errors and keep absolute paths, credentials, app data, and hidden or locked counts out of the response.
4. Use an explicit host-provided catalog entry point for a Guest running in-process. For LiveProcess, pass a sanitized snapshot over its existing host request path and define when it expires and how it can be refreshed before advertising the same capability there. Fail closed if the Guest cannot obtain a current response. These interfaces are proposed, with no upstream patch in this milestone.
5. Verify on a disposable host with distinct private/shared roots, aliases, duplicate bundle IDs, missing or legacy visibility metadata, locked/hidden entries, and visibility changes during refresh. Keep launch as a later capability with its own host verification.

The in-process bridge is a data minimization contract. LiveContainer's existing sandbox and Guest runtime determine what the process itself can access.

## Implemented classic-mode experiment

`Integrations/LiveContainer` contains an isolated patch for the pinned source revision. The Manager calls `+[NSUserDefaults lcVisibleAppCatalogV1]` and validates a bounded UTF-8 JSON response with schema `version: 1`. The method returns `nil` outside the PoC Guest bundle identifier `com.boa-z.LCAppManager` or inside LiveProcess.

The host derives roots from its bootstrap context. It opens app directories and bounded plist files without following entry symlinks. It exports only bundles with a managed `LCAppInfo.plist` revision and excludes true or malformed visibility flags, unknown records, and legacy unmigrated manifests. Absent flags within a valid modern record use the pinned host's visible/unlocked defaults. The result covers the classic host's private root and a validated app-group root when present. The experiment does not cover store-specific fallback roots.

The Manager's Run button invokes `+[NSUserDefaults lcSwitchManagerGuestV1:]` in TweakLoader on the main thread. Bootstrap checks the classic-mode Manager identity, then revalidates the exact scope, directory and Bundle ID against the filtered catalog. It rejects a target if the other scope contains the same directory name because the native route cannot encode scope. TweakLoader submits a `livecontainer-launch` control URL to its existing Guest switch handler. LiveContainer owns default-container lookup, routing to other instances, switch confirmation and relaunch. A positive result reports that the handler took the request. It does not report that the target Guest ran.

The separate `+[NSUserDefaults lcQueueManagerRequestV1:]` still queues a single HTTPS install request for up to 10 minutes. Returning to the launcher presents a review sheet for installation. The Host also retains compatibility with queued launch requests from older Manager builds. The updated Manager's Run button uses the direct switch interface.

`+[NSUserDefaults lcManagerAppSettingsV1:]` supports edits to the remark and the default data container. The bridge checks the same scope, directory, Bundle ID and visibility as the catalog and restricts shared-app edits to the primary instance. It uses the original `remark` and `LCDataUUID` keys in `LCAppInfo.plist`. Setting the default requires a container already bound to the app. Writes replace the binary plist atomically and preserve unrelated metadata. Requests carry the displayed field value so the bridge can reject stale edits. The bridge serializes its own writes in-process and rechecks the original plist before replacement. It does not share a transaction lock with the stock UI or other processes.

The same bridge can create and unbind local data containers. It places a UUID directory and native `LCContainerInfo.plist` under `Data/Application` in the app’s storage scope. It selects a free group from LiveContainer’s 128 Keychain groups by reading the app’s existing local container metadata. Creation is limited to apps whose bindings can be evaluated locally. If an app has no bindings, the direct switch path prepares its first container before submitting the native launch URL. Unbind checks the current Guest’s container and uses `LCSharedUtils.getContainerUsingLCSchemeWithFolderName:` to reject containers in use by another instance. It keeps the data directory and updates `LCDataUUID` to the first remaining container when needed. Creation writes the container before publishing the binding and rolls back a newly created directory on a reported write failure. A process interruption between writes can leave an unbound directory.

The private-app picker returns only unused local containers with native metadata for the target app’s original Bundle ID and a compatible Keychain group. The Host checks binding references across private and shared apps, including hidden apps, and omits occupied containers without exposing who holds them. Binding rechecks the chosen folders, occupied groups, and expected app bindings, then commits the complete selection in one native app plist write. Existing container metadata and files are kept. Cross-app reassignment and adoption of folders without native owner and group metadata still require the stock UI.

Prepare an isolated source copy with the pinned `litehook` object and the upstream build's `Dependencies/OpenSSL.xcframework` already available in the reference checkout:

```sh
bash Integrations/LiveContainer/prepare.sh /path/to/LiveContainer build/LiveContainer-bridge
xcodebuild -project build/LiveContainer-bridge/LiveContainer.xcodeproj \
  -scheme LiveContainer -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$PWD/build/LiveContainer-bridge.xcarchive" \
  CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM= archive
bash Integrations/LiveContainer/package.sh build/LiveContainer-bridge.xcarchive build
```

The packaging command follows the regular LiveContainer IPA layout and produces an unsigned `LiveContainer-Bridge.ipa` for re-signing. It packages the Host separately from `LCAppManager.ipa`. The provider fixture and Swift consumer tests cover the file filtering and response contract separately. End-to-end invocation from a Guest on an isolated device remains a separate verification step.

## Source catalog and installation handoff

LCAppManager can fetch and display a software source with ordinary HTTPS in standalone mode. In the pinned LiveContainer source, Guest bootstrap replaces the standard defaults with a Guest-identifier domain in [`NSUserDefaults.m`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainer/Tweaks/NSUserDefaults.m). Guest subscription persistence still needs a device check.

The host's [`LCAppListView.handleURL`](https://github.com/LiveContainer/LiveContainer/blob/b0f53e8934df325970e9b6ff52932a43b585c424/LiveContainerSwiftUI/Views/AppList/LCAppListView.swift#L1164) handles an `install` route with a `url` query argument. The route starts the host install flow and exposes no completion result to the caller. The Sources tab also exposes shareable HTTPS download URLs for a manual handoff on stock hosts.
