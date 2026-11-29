import LCManagerKit
import SwiftUI

struct AppLanguageView: View {
    let app: LCManagedApp
    let didUpdate: (HostLaunchPreferences) -> Void
    @State private var preferences: HostLaunchPreferences?
    @State private var isLoading = true
    @State private var saveFailed = false
    private let host = HostActionClient()

    private var isProtected: Bool { app.isLocked || app.isHidden }

    var body: some View {
        Group {
            if let preferences, let selected = preferences.selectedLanguage, let languages = preferences.availableLanguages {
                Form {
                    Picker("Language", selection: Binding<String>(
                        get: { self.preferences?.selectedLanguage ?? selected },
                        set: { language in save(language) }
                    )) {
                        Text("Auto").tag("")
                        ForEach(languages.filter { $0 != "Base" }, id: \.self) { language in
                            languageRow(language).tag(language)
                        }
                        if !selected.isEmpty && !languages.contains(selected) {
                            languageRow(selected).tag(selected)
                        }
                    }
                    .pickerStyle(.inline)
                }
            } else if isLoading {
                Text("Loading…")
            } else {
                Text("LiveContainer couldn’t load this app’s languages.")
            }
        }
        .task { load() }
        .alert("Error", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("LiveContainer declined the change. Check the current settings and try again.")
        }
    }

    private func languageRow(_ language: String) -> some View {
        VStack(alignment: .leading) {
            Text(Locale(identifier: language).localizedString(forIdentifier: language) ?? language)
            Text("\(Locale.current.localizedString(forIdentifier: language) ?? "") - \(language)")
                .font(.footnote)
                .foregroundStyle(.gray)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("app-language-\(language)")
    }

    private func load() {
        preferences = isProtected ? host.protectedLaunchPreferences(for: app) : host.launchPreferences(for: app)
        if let preferences { didUpdate(preferences) }
        isLoading = false
    }

    private func save(_ language: String) {
        guard let current = preferences, current.selectedLanguage != language else { return }
        var updated = current
        updated.selectedLanguage = language
        let result = isProtected
            ? host.protectedLaunchPreferences(for: app, preferences: updated, expected: current)
            : host.saveLaunchPreferences(updated, expected: current, for: app)
        if let result {
            preferences = result
            didUpdate(result)
        } else {
            load()
            saveFailed = true
        }
    }
}
