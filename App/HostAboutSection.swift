import SwiftUI

struct HostAboutSection: View {
    let version: String?
    let showDeveloperSettings: () -> Void

    var body: some View {
        Section {
            profile("LiveContainer/LiveContainer", icon: "GitHub", address: "https://github.com/LiveContainer/LiveContainer")
            profile("khanhduytran0", icon: "Twitter", address: "https://twitter.com/khanhduytran0")
            profile("Huge_Black", icon: "GitHub", address: "https://github.com/hugeBlack")
        } header: {
            Text("About Me")
        } footer: {
            Text("Please don't use LiveContainer for piracy.")
        }

        if let version {
            Text(verbatim: "Version \(version)")
                .foregroundStyle(.gray)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color(uiColor: .systemGroupedBackground))
                .listRowInsets(EdgeInsets())
                .contentShape(Rectangle())
                .onTapGesture(count: 5) { showDeveloperSettings() }
                .accessibilityAction(named: Text("Developer Settings")) { showDeveloperSettings() }
                .accessibilityIdentifier("host-version")
        }
    }

    @ViewBuilder
    private func profile(_ title: String, icon: String, address: String) -> some View {
        if let url = URL(string: address) {
            HStack {
                Image(icon).accessibilityHidden(true)
                Link(title, destination: url)
            }
        }
    }
}
