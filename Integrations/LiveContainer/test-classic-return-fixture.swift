import SwiftUI

@main
struct ClassicReturnFixture: App {
    @Environment(\.openURL) private var openURL

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 16) {
                Text("Classic Guest Ready")
                if let route = Bundle.main.object(forInfoDictionaryKey: "LCMReturnURL") as? String,
                   let url = URL(string: route) {
                    Button("Return to LCAppManager") { openURL(url) }
                }
            }
        }
    }
}
