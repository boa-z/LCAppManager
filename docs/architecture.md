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
