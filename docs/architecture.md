# Architecture

| Location | Responsibility |
| --- | --- |
| `App/` | SwiftUI composition, Apps list, search, details, refresh, and a host diagnostics sheet |
| `LCManagerKit/Sources/LCManagerKit/` | App identity and metadata, host capabilities and typed errors, repository and filtering, demo client, and isolated LiveContainer diagnostics |
| `LCManagerKit/Tests/` | In-memory catalog and temporary filesystem fixtures |
| `UITests/` | Standalone iOS Simulator behavior through the shared scheme |
| `Scripts/build.sh` | Unsigned arm64 iPhoneOS build and IPA validation |
| `.github/workflows/build.yml` | Package tests, Simulator compilation, device archive, and artifacts |

The application composition root selects `MockHostClient` through an explicit in-app demo action or the `--demo` launch argument. Switching mode creates a fresh Apps view and repository so the previous catalog, search, and navigation state are cleared. `AppRepository.refresh()` reads host capabilities before requesting a catalog. It returns one snapshot containing the connection state, entries, and any typed error. A failed request returns an empty catalog so the UI has no stale or substituted entries to display. Search matches display name and bundle identifier using locale-aware comparison.

`LCAppID` combines storage scope and a single relative `.app` directory component. Two differently named bundle directories can have the same CFBundleIdentifier and are still distinct. A shared and private app with the same directory name also have distinct IDs. A future Host Bridge would canonicalize its roots before assigning identities so aliases of one directory do not manufacture duplicate apps.

`LiveContainerHostClient` delegates runtime inspection to `LiveContainerProbe`. A separate adapter checks for the versioned `lcVisibleAppCatalogV1` provider and validates its response before enabling `.listApps`. Outside a compatible runtime the client returns `.disconnected`. Runtime hints without valid catalog data yield `.unsupported` and `.visibilityUnavailable`. `HostActionClient` independently discovers `lcQueueManagerRequestV1:`. An accepted request is pending Host approval. The app does not report it as executed.

SwiftUI uses `NavigationStack` starting on iOS 16 and `NavigationView` on iOS 15. Swift 6 language mode is used with the tools bundled in Xcode. The package has no external dependencies.

`App/Sources` contains subscription management and catalog browsing. It stores the user-entered URL and source name in an LCAppManager-specific preference, so use public feeds without credentials in query parameters. Catalogs stay in memory while browsing. `SourceClient` uses an ephemeral HTTPS session, checks redirects and transport status, and bounds the response body at 5 MB. `SourceCatalog` decodes the app and version metadata subset of the [AltStore source format](https://faq.altstore.io/distribute-your-apps/make-a-source), including legacy app-level version fields. The Sources tab operates independently of `LCHostClient` and the installed-app catalog.

`SourceURLList` handles the portable subscription format, a UTF-8 text file with one URL per line. It normalizes HTTPS URLs, removes duplicates while retaining input order, and limits files to 1 MB. The import preview completes before a single preference write merges the accepted subscriptions. Imported rows acquire the publisher's name on their first successful catalog fetch.

## LiveContainer interface coverage

LCAppManager owns its SwiftUI screens. Host operations use explicit, versioned selectors. The production Host's SwiftUI screens are excluded from the Guest IPA.

| Area | Implemented in LCAppManager | Remaining |
| --- | --- | --- |
| Apps | Cards, search, default, alphabetical, date and custom sort modes, app details, real icons where available, editable remarks, JIT and 32-bit badges, launch-container selection, native launch URL copying, icon export and Web Clip profile creation, open bound private folders in Files, persistent default selection, create and unbind local containers, edit local container name, App Group isolation and IDFV, clear data or remove owned local containers, recover compatible unused private containers, first-launch container creation, direct classic-mode switching, LiveProcess virtual and iPad system windows, in-Manager IPA/TIPA installation from Files or HTTPS, manifest links, additional copy and replacement of idle visible copies, native installer handoff for protected copies, uninstall a visible private copy with optional owned local data cleanup, authenticated hide, unhide, lock and unlock | Remaining per-app settings, cross-app and legacy container migration, external storage, app preferences, signed-device Web Clip installation, standalone Keychain cleanup, app list and launch parity for protected copies, JIT multitask launch |
| Sources | HTTPS catalogs, version details, import and export of subscriptions, installed-version match, prefilled in-Manager installer | Native source-management parity and signed-device download and installation checks |
| Tweaks | Primary Host list, nested browsing, folder creation, rename, enable and disable | Import, signing, deletion, and per-app tweak folder selection |
| Settings | Host-backed shortcut framing, confirmation preferences, diagnostics, multitask launch defaults, iPad window mode, virtual window and dock preferences, dynamic app card colors, dark app icons | Certificate and JIT tools, multi-instance options, terminated-app relaunch, URL redirection, storage and data management, and developer settings |

The `lcManagerWorkspaceV1:` bridge accepts a bounded JSON request. It maps known preference names to fixed Host defaults keys and writes the two interface preferences to the same shared defaults as LiveContainer. Dynamic colors tint the Guest app cards using the displayed icon. Dark app icons request the dark variant on iOS 18 and later. Tweak operations are scoped to the primary Host’s `Documents/Tweaks` tree. Paths consist of relative components, symlinks are excluded from navigation, and rename and enable operations cannot overwrite an existing entry.

The app artwork bridge uses the exact requested cache variant when available. On a cache miss, it invokes the Host’s native app icon generator with the stock mask and border, then falls back to bundled artwork if generation yields no icon. It verifies that the target copy and its protection state remain unchanged after rendering and returns PNG bytes without populating files in the app bundle. Hidden copies require an active protection session, and locked-only cards can load artwork while locked.

The primary Host exposes `lcManagerProtectedAppsV1:completion:` through a separate protection session. It uses system device-owner authentication and follows LiveContainer’s behavior on devices without a passcode. The Guest closes the session when the user conceals the protected section, leaves the Apps tab, or backgrounds the app. Refreshes use `listActive` so an expired session cannot trigger a new authentication prompt. Normal catalog, launch and install lookups retain their existing visibility filter. The protection bridge updates the native `isHidden` and `isLocked` flags with an expected-state check and updates the Host’s Guest URL scheme index when visibility changes. Hidden copies can be unhidden while staying locked, and unlocking clears both flags.

Run on an authenticated app card uses that same session. The Host checks the app identity, protection flags and requested data container, then calls the same classic relaunch or multitask machinery used by the Manager’s normal Run action. Protected first launch creates a data container if needed and preserves the protection flags. The Host rechecks the session and target before completing a deferred multitask launch.

An authenticated app card opens Launch Settings for the selected copy. `lcManagerProtectedLaunchPreferencesV1:` checks the active session for each read and write. It uses the same orientation, helper-process and multitask fields and the same stale-settings check as the ordinary editor. Saving preserves the copy’s protection flags. Other protected app settings remain open.

Strict Hiding reads and writes the same shared `LCStrictHiding` preference as LiveContainer. The primary Host supplies only an anonymous hidden-copy count when strict hiding is off. The Guest uses it for placeholders that request authentication. With strict hiding enabled the Host omits the count and the section disappears. Triple-tapping the app count and its VoiceOver action still request authentication. Hidden cards revealed by that action follow the current search and sort. Locked-only copies always appear in the main list with a lock badge, while the Host withholds their data container details. Running a locked card authenticates and opens that copy without revealing the hidden section.

The primary Host exposes `lcManagerMultitaskSettingsV1:` on iOS 16 and later. Auto Launch and Launch Maximized use Host defaults. The window mode, virtual window behavior and dock settings use the same shared defaults as LiveContainer. The Manager shows the system window picker on devices that support its native window scene. An app’s explicit launch override still takes precedence over Auto Launch.

The app detail screen edits the native orientation lock, helper-process option and multitask override through a separate launch-settings bridge. Run uses the same preferences as the stock launcher. It opens LiveProcess virtual windows through the primary Host or presents a dedicated LCAppManager scene when the Host is configured for system windows on iPad. The classic switching route still handles device targets that require JIT or 32-bit execution.

App sorting preserves catalog order in Default mode and sorts the Host’s App Info dates newest first when available. The Manager saves its selected mode and manual order in its own preferences. Manual order keys distinguish storage scope, directory and bundle identifier. New apps follow the ranked entries in alphabetical order.

`IPAInstallRequest` resolves direct archive addresses and manifest links. `IPAArchiveDownload` checks HTTPS across redirects, caps manifest bodies at 1 MB, and downloads archives to disk. The URL form owns cancellation and progress. On completion, Apps stages the file through the same Host path used after the Files picker dismisses. The Manager removes its temporary copy after staging, and the Host manages the copy in its Inbox.
