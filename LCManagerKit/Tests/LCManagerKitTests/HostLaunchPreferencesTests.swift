import Foundation
@testable import LCManagerKit
import Testing

struct HostLaunchPreferencesTests {
    @Test func preservesNativeMultitaskValues() throws {
        let decoder = JSONDecoder()
        let automatic = Data(#"{"orientation":0,"multitask":0,"helperProcesses":false}"#.utf8)
        let disabled = Data(#"{"orientation":2,"multitask":1,"helperProcesses":false}"#.utf8)
        let enabled = Data(#"{"orientation":1,"multitask":2,"helperProcesses":true}"#.utf8)
        #expect(try decoder.decode(HostLaunchPreferences.self, from: automatic).multitask == .automatic)
        #expect(try decoder.decode(HostLaunchPreferences.self, from: disabled).multitask == .disabled)
        var preferences = try decoder.decode(HostLaunchPreferences.self, from: enabled)
        #expect(preferences.multitask == .enabled)
        #expect(preferences.fixes == nil && preferences.bridgeValues["fixes"] == nil)
        #expect(preferences.classicMode == nil && preferences.bridgeValues["classicMode"] == nil)
        #expect(preferences.availableLanguages == nil && preferences.bridgeValues["selectedLanguage"] == nil)
        #expect(preferences.bridgeValues["multitask"] as? Int == 2)
        preferences.multitask = .disabled
        #expect(preferences.bridgeValues["multitask"] as? Int == 1)
    }

    @Test func sendsLanguageSelectionWithoutSendingTheBundleCatalog() throws {
        let data = Data("""
        {"orientation":0,"multitask":0,"helperProcesses":false,
         "selectedLanguage":"","availableLanguages":["en","zh-Hant"]}
        """.utf8)
        var preferences = try JSONDecoder().decode(HostLaunchPreferences.self, from: data)
        #expect(preferences.availableLanguages == ["en", "zh-Hant"])
        #expect(preferences.selectedLanguage == "")
        preferences.selectedLanguage = "zh-Hant"
        #expect(preferences.bridgeValues["selectedLanguage"] as? String == "zh-Hant")
        #expect(preferences.bridgeValues["availableLanguages"] == nil)
    }

    @Test func editsNativeFixesOnlyWhenAdvertised() throws {
        let data = Data("""
        {"orientation":0,"multitask":0,"helperProcesses":false,"classicMode":false,
         "classicModeProbeUnavailable":true,
         "fixes":{"fixFilePickerNew":false,"fixLocalNotification":false,
                  "fixBackgroundTaskIdentifiers":true,"doSymlinkInbox":true}}
        """.utf8)
        var preferences = try JSONDecoder().decode(HostLaunchPreferences.self, from: data)
        preferences.fixes?.fixLocalNotification = true
        #expect(preferences.classicMode == false)
        #expect(preferences.classicModeProbeUnavailable == true)
        #expect(preferences.bridgeValues["classicModeProbeUnavailable"] == nil)
        preferences.classicMode = true
        #expect(preferences.bridgeValues["classicMode"] as? Bool == true)
        #expect(preferences.bridgeValues["fixes"] as? [String: Bool] == [
            "fixFilePickerNew": false,
            "fixLocalNotification": true,
            "fixBackgroundTaskIdentifiers": true,
            "doSymlinkInbox": true
        ])
    }
}
