import LCManagerKit
import SwiftUI

struct HostInterfaceOptions {
    let dynamicColors: Bool
    let darkAppIcons: Bool?
    let artworkRevision: Int

    init(preferences: [String: Bool]?, artworkRevision: Int = 0) {
        self.artworkRevision = artworkRevision
        dynamicColors = preferences?[HostPreference.dynamicColors.rawValue] ?? false
        if #available(iOS 18.0, *) {
            darkAppIcons = preferences?[HostPreference.darkModeIcon.rawValue]
        } else {
            darkAppIcons = nil
        }
    }
}

private struct HostInterfaceKey: EnvironmentKey {
    static let defaultValue = HostInterfaceOptions(preferences: nil)
}

extension EnvironmentValues {
    var hostInterface: HostInterfaceOptions {
        get { self[HostInterfaceKey.self] }
        set { self[HostInterfaceKey.self] = newValue }
    }
}
