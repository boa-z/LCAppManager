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
        #expect(preferences.bridgeValues["multitask"] as? Int == 2)
        preferences.multitask = .disabled
        #expect(preferences.bridgeValues["multitask"] as? Int == 1)
    }
}
