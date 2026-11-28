import LCManagerKit
import SwiftUI
import UIKit

struct AppRuntimeSettingsRows<Protection: View>: View {
    let app: LCManagedApp
    let canEdit: Bool
    @Binding var failed: Bool
    @ViewBuilder let protection: () -> Protection
    @State private var preferences: HostLaunchPreferences?
    @State private var emulator: HostEmulatorPreference?
    @State private var compatibility: [HostActionClient.AppCompatibilitySetting: Bool] = [:]
    @State private var jitScript: HostActionClient.JITScriptState?

    var body: some View {
        Group {
            if let preferences {
                Section {
                    Toggle("Helper Process Support", isOn: setting(\.helperProcesses, in: preferences))
                        .disabled(app.is32Bit)
                    if preferences.runtime != nil {
                        Toggle("Launch with JIT", isOn: runtime(\.isJITNeeded, in: preferences))
                            .disabled(app.is32Bit)
                    }
                    if #available(iOS 26, *), preferences.runtime?.isJITNeeded == true, !app.is32Bit {
                        AppJITScriptRow(app: app, failed: $failed, status: $jitScript)
                    }
                    if app.is32Bit {
                        EmulatorPickerSection(app: app, canEdit: canEdit, setting: $emulator, includesSection: false)
                    }
                } footer: {
                    if #available(iOS 26, *), preferences.runtime?.isJITNeeded == true {
                        Text("LiveContainer will try to acquire JIT permission before launching the app.\nAn JavaScript file passed to StikDebug when JIT launching the app.")
                    } else {
                        Text("LiveContainer will try to acquire JIT permission before launching the app.")
                    }
                }
                .disabled(!canEdit)
            }

            protection()

            if let preferences {
                if #available(iOS 16, *) {
                    Section {
                        Picker("Multitask", selection: setting(\.multitask, in: preferences)) {
                            Text("Default").tag(HostLaunchPreferences.Multitask.automatic)
                            Text("No").tag(HostLaunchPreferences.Multitask.disabled)
                            Text("Yes").tag(HostLaunchPreferences.Multitask.enabled)
                        }
                        .accessibilityIdentifier("app-multitask")
                    }
                    .disabled(!canEdit)
                }
                if let language = preferences.selectedLanguage {
                    languageSection(language)
                        .disabled(!canEdit)
                }
            }
            if preferences?.fixes != nil || compatibility[.useHostBundleID] != nil {
                Section {
                    if let preferences, preferences.fixes != nil {
                        Toggle("Fix File Picker", isOn: fix(\.fixFilePickerNew, in: preferences))
                        Toggle("Fix Local Notifications", isOn: fix(\.fixLocalNotification, in: preferences))
                        if #available(iOS 26, *) {
                            Toggle("Fix Background Processing Tasks", isOn: fix(\.fixBackgroundTaskIdentifiers, in: preferences))
                        }
                    }
                    if let enabled = compatibility[.useHostBundleID] {
                        Toggle("Use LiveContainer's Bundle ID", isOn: compatibilitySetting(.useHostBundleID, enabled: enabled))
                    }
                } header: {
                    Text("Fixes")
                } footer: {
                    if compatibility[.useHostBundleID] != nil {
                        Text("Fixes these issues by using LiveContainer’s bundle identifier when overwriting main bundle.")
                    }
                }
                .disabled(!canEdit)
            }
            if let preferences {
                if UIDevice.current.userInterfaceIdiom == .phone {
                    Section {
                        Picker("Orientation Lock", selection: setting(\.orientation, in: preferences)) {
                            Text("Disabled").tag(HostLaunchPreferences.Orientation.disabled)
                            Text("Landscape").tag(HostLaunchPreferences.Orientation.landscape)
                            Text("Portrait").tag(HostLaunchPreferences.Orientation.portrait)
                        }
                        .accessibilityIdentifier("app-orientation-lock")
                    }
                    .disabled(!canEdit)
                }
                if let options = preferences.runtime {
                    Section {
                        Toggle("Hide LiveContainer from dyld API", isOn: runtime(\.hideLiveContainer, in: preferences))
                        Toggle("Don’t Inject TweakLoader", isOn: runtime(\.dontInjectTweakLoader, in: preferences))
                            .disabled(preferences.tweakLoaderInjectionFailed == true)
                        if options.dontInjectTweakLoader {
                            Toggle("Don’t Load TweakLoader", isOn: runtime(\.dontLoadTweakLoader, in: preferences))
                        }
                    } footer: {
                        Text("Might help bypass some app’s injection detection.")
                    }
                    .disabled(!canEdit)
                }
                if #available(iOS 16, *) {
                    Section {
                        if preferences.classicMode != nil {
                            Toggle("(Experimental) Compatibility Mode", isOn: setting(\.classicMode, in: preferences, fallback: false))
                                .accessibilityIdentifier("app-compatibility-mode")
                                .disabled(preferences.classicModeProbeUnavailable == true && preferences.classicMode == false)
                        } else {
                            LabeledContent("(Experimental) Compatibility Mode") {
                                Text("Unavailable")
                            }
                            .accessibilityIdentifier("app-compatibility-mode")
                        }
                    } footer: {
                        Text("(Experimental) Guides the system to display the app at the appropriate resolution. On iPad OS, the app will be displayed in iPhone mode if it does not natively support iPad.")
                        if preferences.classicModeProbeUnavailable == true {
                            Text("Enabling this setting requires LiveContainer’s compatibility probe.")
                        }
                    }
                    .disabled(!canEdit)
                }
            }
            if let enabled = compatibility[.spoofSDKVersion] {
                Section {
                    Toggle("Spoof SDK Version", isOn: compatibilitySetting(.spoofSDKVersion, enabled: enabled))
                } footer: {
                    Text("Spoofing SDK version forces system libraries to operate in the SDK version the app is built with.")
                }
                .disabled(!canEdit)
            }
            if let preferences, preferences.fixes != nil {
                Section {
                    Toggle("(Legacy) Fix File Picker", isOn: fix(\.doSymlinkInbox, in: preferences))
                } footer: {
                    Text("Fixes the issue of File Picker not responding when hitting 'open' by forcing this app to copy selected files to its inbox. You may view imported files in the 'Inbox' folder in app's data folder.")
                }
                .disabled(!canEdit)
            }
        }
        .task(id: app) { load() }
    }

    private func languageSection(_ current: String) -> some View {
        Section {
            NavigationLink {
                AppLanguageView(app: app) { updated in
                    preferences = updated
                }
            } label: {
                HStack {
                    Text("Language")
                    Spacer()
                    (current.isEmpty ? Text("Auto") : Text(verbatim: Locale.current.localizedString(forIdentifier: current) ?? current))
                        .foregroundStyle(.gray)
                }
            }
            .accessibilityIdentifier("app-language-picker")
        }
    }

    private func setting<Value>(_ key: WritableKeyPath<HostLaunchPreferences, Value>,
                                in fallback: HostLaunchPreferences) -> Binding<Value> {
        Binding(get: { (preferences ?? fallback)[keyPath: key] }, set: { value in
            save { $0[keyPath: key] = value }
        })
    }

    private func setting<Value>(_ key: WritableKeyPath<HostLaunchPreferences, Value?>,
                                in snapshot: HostLaunchPreferences, fallback: Value) -> Binding<Value> {
        Binding(get: { (preferences ?? snapshot)[keyPath: key] ?? fallback }, set: { value in
            save { $0[keyPath: key] = value }
        })
    }

    private func fix(_ key: WritableKeyPath<HostLaunchPreferences.Fixes, Bool>,
                     in snapshot: HostLaunchPreferences) -> Binding<Bool> {
        Binding(get: { (preferences ?? snapshot).fixes?[keyPath: key] ?? false }, set: { value in
            save { $0.fixes?[keyPath: key] = value }
        })
    }

    private func runtime(_ key: WritableKeyPath<HostLaunchPreferences.Runtime, Bool>,
                         in snapshot: HostLaunchPreferences) -> Binding<Bool> {
        Binding(get: { (preferences ?? snapshot).runtime?[keyPath: key] ?? false }, set: { value in
            save { $0.runtime?[keyPath: key] = value }
        })
    }

    private func load() {
        let host = HostActionClient()
        let isProtected = app.isLocked || app.isHidden
        let summary = isProtected
            ? host.protectedLaunchPreferences(for: app, includeLanguages: false, includeSelectedLanguage: true)
            : host.launchPreferences(for: app, includeLanguages: false, includeSelectedLanguage: true)
        if let summary, summary.selectedLanguage == nil {
            preferences = (isProtected ? host.protectedLaunchPreferences(for: app) : host.launchPreferences(for: app)) ?? summary
        } else {
            preferences = summary
        }
        emulator = app.is32Bit ? host.emulatorPreference(for: app) : nil
        compatibility = host.appCompatibility(for: app)
        if #available(iOS 26, *), !app.is32Bit {
            jitScript = host.jitScriptState(for: app)
        }
    }

    private func compatibilitySetting(_ setting: HostActionClient.AppCompatibilitySetting, enabled: Bool) -> Binding<Bool> {
        Binding(get: { compatibility[setting] ?? enabled }, set: { value in
            guard canEdit, let expected = compatibility[setting], value != expected else { return }
            let host = HostActionClient()
            if let updated = host.saveAppCompatibility(setting, enabled: value, expected: expected, for: app) {
                compatibility = updated
            } else {
                compatibility = host.appCompatibility(for: app)
                failed = true
            }
        })
    }

    private func save(_ edit: (inout HostLaunchPreferences) -> Void) {
        guard canEdit, var current = preferences else { return }
        let selectedLanguage = current.selectedLanguage
        current.selectedLanguage = nil
        var updated = current
        edit(&updated)
        guard updated != current else { return }
        let host = HostActionClient()
        let result = app.isLocked || app.isHidden
            ? host.protectedLaunchPreferences(for: app, preferences: updated, expected: current)
            : host.saveLaunchPreferences(updated, expected: current, for: app)
        if var result {
            result.selectedLanguage = selectedLanguage
            preferences = result
        } else {
            load()
            failed = true
        }
    }
}
