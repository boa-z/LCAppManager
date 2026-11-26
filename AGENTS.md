# LCAppManager development

- Keep the app independently buildable with the checked-in project, shared scheme, and local `LCManagerKit` package. Preserve the iOS/iPadOS 15.0 deployment target.
- Keep domain and host logic in `LCManagerKit`. Inject `LCHostClient` through `AppRepository` so SwiftUI views can render state with either client.
- Select mock data explicitly. Runtime diagnostics should omit absolute paths, preference values, and app metadata. Keep catalog capabilities disabled when visibility cannot be established.
- Run `swift test --package-path LCManagerKit`, the shared scheme's simulator tests, and `bash Scripts/build.sh` when changes affect those paths.
- Keep build products, provisioning material, signing identities and private device data out of the repository. Record source review, simulator results, and physical-device results separately.
