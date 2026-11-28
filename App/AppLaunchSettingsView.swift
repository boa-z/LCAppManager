import LCManagerKit
import SwiftUI
import UIKit

struct AppLaunchSettingsView: View {
    let app: LCManagedApp
    let canEdit: Bool
    @State private var saved: HostLaunchPreferences?
    @State private var draft: HostLaunchPreferences?
    @State private var busy = true
    @State private var saveFailed = false
    @State private var tweakFolder: HostAppTweakFolder?
    @State private var emulator: HostEmulatorPreference?

    var body: some View {
        Form {
            if let preferences = Binding($draft) {
                if app.is32Bit {
                    EmulatorPickerSection(app: app, canEdit: canEdit && !busy, setting: $emulator)
                }
                if tweakFolder != nil {
                    Section {
                        AppTweakFolderRow(app: app, canEdit: canEdit, setting: $tweakFolder)
                    }
                }
                Section {
                    Toggle("Allow Helper Processes", isOn: preferences.helperProcesses)
                        .disabled(app.is32Bit)
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        Picker("Orientation Lock", selection: preferences.orientation) {
                            Text("Disabled").tag(HostLaunchPreferences.Orientation.disabled)
                            Text("Landscape").tag(HostLaunchPreferences.Orientation.landscape)
                            Text("Portrait").tag(HostLaunchPreferences.Orientation.portrait)
                        }
                    }
                }
                .disabled(!canEdit || busy)
                if #available(iOS 16, *) {
                    Section {
                        Picker("Multitask", selection: preferences.multitask) {
                            Text("Default").tag(HostLaunchPreferences.Multitask.automatic)
                            Text("No").tag(HostLaunchPreferences.Multitask.disabled)
                            Text("Yes").tag(HostLaunchPreferences.Multitask.enabled)
                        }
                        .disabled(!canEdit || busy)
                    } footer: {
                        Text("LiveContainer uses this choice to select the launch mode in its launcher.")
                    }
                }
                if let fixes = Binding(preferences.fixes) {
                    Section("Fixes") {
                        Toggle("Fix File Picker", isOn: fixes.fixFilePickerNew)
                        Toggle("Fix Local Notifications", isOn: fixes.fixLocalNotification)
                        if #available(iOS 26, *) {
                            Toggle("Fix Background Processing Tasks", isOn: fixes.fixBackgroundTaskIdentifiers)
                        }
                    }
                    .disabled(!canEdit || busy)
                    Section {
                        Toggle("(Legacy) Fix File Picker", isOn: fixes.doSymlinkInbox)
                    } footer: {
                        Text("Copy selected files to the app’s Inbox folder when the file picker opens them.")
                    }
                    .disabled(!canEdit || busy)
                }
                if let language = Binding(preferences.selectedLanguage), let languages = draft?.availableLanguages {
                    appLanguage(language, options: languages)
                        .disabled(!canEdit || busy)
                }
                if #available(iOS 16, *), let classicMode = Binding(preferences.classicMode) {
                    Section {
                        Toggle("(Experimental) Compatibility Mode", isOn: classicMode)
                    } footer: {
                        Text("Use the system’s compatibility resolution. On iPad, apps without native iPad support may open in iPhone mode.")
                    }
                    .disabled(!canEdit || busy)
                }
                if canEdit {
                    Button("Save Launch Settings", action: save)
                        .disabled(busy || draft == saved)
                }
            } else if busy {
                ProgressView()
            } else {
                Text("Launch settings are unavailable for this app.")
            }
        }
        .navigationTitle("Launch Settings")
        .task {
            if busy && draft == nil {
                await load()
            }
        }
        .alert("Couldn’t Save Launch Settings", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("LiveContainer declined the change. Review the current settings and try again.")
        }
    }

    private func appLanguage(_ selection: Binding<String>, options: [String]) -> some View {
        let current = selection.wrappedValue
        let languages = options.contains(current) || current.isEmpty ? options : options + [current]
        return Section {
            NavigationLink {
                Form {
                    Picker("Language", selection: selection) {
                        Text("Automatic").tag("")
                        ForEach(languages, id: \.self) { language in
                            VStack(alignment: .leading) {
                                Text(Locale(identifier: language).localizedString(forIdentifier: language) ?? language)
                                Text(Locale.current.localizedString(forIdentifier: language) ?? language)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("app-language-\(language)")
                            .tag(language)
                        }
                    }
                    .pickerStyle(.inline)
                }
                .navigationTitle("Language")
            } label: {
                HStack {
                    Text("Language")
                    Spacer()
                    if current.isEmpty {
                        Text("Automatic").foregroundStyle(.secondary)
                    } else {
                        Text(Locale.current.localizedString(forIdentifier: current) ?? current)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityIdentifier("app-language-picker")
        }
    }

    @MainActor
    private func load() async {
        let app = app
        let preferences = if app.isLocked || app.isHidden {
            HostActionClient().protectedLaunchPreferences(for: app)
        } else {
            await Task.detached { HostActionClient().launchPreferences(for: app) }.value
        }
        saved = preferences
        draft = preferences
        if app.is32Bit {
            emulator = HostActionClient().emulatorPreference(for: app)
        }
        if app.isLocked || app.isHidden {
            tweakFolder = HostActionClient().appTweakFolder(for: app)
        }
        busy = false
    }

    @MainActor
    private func save() {
        guard let draft, let saved else { return }
        busy = true
        let app = app
        Task {
            let result = if app.isLocked || app.isHidden {
                HostActionClient().protectedLaunchPreferences(for: app, preferences: draft, expected: saved)
            } else {
                HostActionClient().saveLaunchPreferences(draft, expected: saved, for: app)
            }
            if let result {
                self.saved = result
                self.draft = result
                busy = false
            } else {
                await load()
                saveFailed = true
            }
        }
    }
}
