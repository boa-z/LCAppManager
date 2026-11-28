public enum HostDeveloperPreference: String, CaseIterable, Sendable {
    case loadTweaksToSelf
    case ignoreJITOnLaunch
    case keepSelectedWhenQuit
    case waitForDebugger
    case sharePrivateDataWithLiveProcess
    case disableLiveProcessWatchdog
}
