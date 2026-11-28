typedef NSNumber *(^LCMSDKVersionProbe)(NSURL *executable, BOOL is32Bit);

static NSNumber *LCMProbeGuestSDK(int descriptor, NSDictionary *manifest, BOOL is32Bit, LCMSDKVersionProbe probe) {
    NSString *executable = LCMContainerFolder(manifest[@"CFBundleExecutable"]);
    if (!executable) return nil;
    int binary = openat(descriptor, executable.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (binary < 0) return nil;
    struct stat opened, current;
    char path[PATH_MAX];
    NSNumber *sdk = nil;
    if (fstat(binary, &opened) == 0 && S_ISREG(opened.st_mode) && fcntl(binary, F_GETPATH, path) == 0) {
        NSURL *url = [NSURL fileURLWithFileSystemRepresentation:path isDirectory:NO relativeToURL:nil];
        sdk = probe(url, is32Bit);
        if (fstatat(descriptor, executable.fileSystemRepresentation, &current, AT_SYMLINK_NOFOLLOW) != 0 ||
            opened.st_dev != current.st_dev || opened.st_ino != current.st_ino ||
            ![manifest isEqual:LCMReadPlist(descriptor, "Info.plist")]) sdk = nil;
    }
    close(binary);
    return sdk.unsignedIntValue ? sdk : nil;
}

static NSDictionary *LCMCompatibilitySettings(NSDictionary *metadata, NSString *hostBundleID, LCMSDKVersionProbe probe) {
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    if (hostBundleID.length) {
        id value = metadata[@"doUseLCBundleId"];
        settings[@"useHostBundleID"] = @((BOOL)([value isKindOfClass:NSNumber.class] && [value boolValue]));
    }
    if (probe) {
        id value = metadata[@"spoofSDKVersion"];
        settings[@"spoofSDKVersion"] = @((BOOL)([value isKindOfClass:NSNumber.class] && [value unsignedIntValue] != 0));
    }
    return settings;
}

static BOOL LCMSetCompatibilityBundleID(int descriptor, NSDictionary *original, NSDictionary *manifest,
                                        NSString *hostBundleID, NSString *appBundleID, BOOL enabled) {
    NSString *currentBundleID = LCMString(manifest[@"CFBundleIdentifier"]);
    NSString *originalBundleID = LCMString(original[@"LCOrignalBundleIdentifier"]);
    if (!currentBundleID || (enabled && ![currentBundleID isEqual:appBundleID]) ||
        (!enabled && ![originalBundleID isEqual:appBundleID])) return NO;
    NSMutableDictionary *updatedManifest = [manifest mutableCopy];
    updatedManifest[@"CFBundleIdentifier"] = enabled ? hostBundleID : originalBundleID;
    NSMutableDictionary *updated = [original mutableCopy];
    updated[@"doUseLCBundleId"] = @(enabled);
    updated[@"LCOrignalBundleIdentifier"] = enabled ? appBundleID : nil;
    const char *first = enabled ? "LCAppInfo.plist" : "Info.plist";
    const char *second = enabled ? "Info.plist" : "LCAppInfo.plist";
    NSDictionary *firstOriginal = enabled ? original : manifest;
    NSDictionary *firstUpdate = enabled ? updated : updatedManifest;
    NSDictionary *secondOriginal = enabled ? manifest : original;
    NSDictionary *secondUpdate = enabled ? updatedManifest : updated;
    if (!LCMWriteMetadata(descriptor, first, firstOriginal, firstUpdate)) return NO;
    if (LCMWriteMetadata(descriptor, second, secondOriginal, secondUpdate)) return YES;
    LCMWriteMetadata(descriptor, first, firstUpdate, firstOriginal);
    return NO;
}

static NSDictionary *LCMAppCompatibilityRequest(NSDictionary *request, NSString *home, NSString *group, BOOL primary,
                                                BOOL protectedSession, NSString *hostBundleID, LCMSDKVersionProbe probe) {
    BOOL save = [request[@"operation"] isEqual:@"save"];
    if ((!save && ![request[@"operation"] isEqual:@"read"]) ||
        (save && !primary && [request[@"scope"] isEqual:@"shared"])) return nil;
    @synchronized (NSUserDefaults.class) {
        int descriptor = LCMOpenRequestedApp(request, home, group);
        if (descriptor < 0) return nil;
        @try {
            NSDictionary *metadata = LCMReadPlist(descriptor, "LCAppInfo.plist");
            NSDictionary *manifest = nil;
            NSDictionary *entry = LCMAppEntryWithProtection(descriptor, request[@"directory"], request[@"scope"],
                                                          &manifest, protectedSession);
            NSString *identifier = entry[@"bundleIdentifier"];
            if (![identifier isEqual:request[@"bundleIdentifier"]] || [identifier isEqual:@"com.boa-z.LCAppManager"] ||
                (protectedSession && !LCMMatchesProtectedLaunch(entry, request)) ||
                ![metadata isEqual:LCMReadPlist(descriptor, "LCAppInfo.plist")]) return nil;
            NSDictionary *current = LCMCompatibilitySettings(metadata, hostBundleID, probe);
            if (!save) return current;
            NSString *key = LCMString(request[@"key"]);
            NSNumber *value = request[@"value"];
            if (!key || !LCMIsBoolean(value) || !LCMIsBoolean(request[@"expected"]) ||
                ![current[key] isEqual:request[@"expected"]]) return nil;
            if ([current[key] isEqual:value]) return current;
            if ([key isEqual:@"useHostBundleID"]) {
                if (!LCMSetCompatibilityBundleID(descriptor, metadata, manifest, hostBundleID, identifier, value.boolValue)) {
                    return nil;
                }
            } else if ([key isEqual:@"spoofSDKVersion"]) {
                NSNumber *version = value.boolValue ? LCMProbeGuestSDK(descriptor, manifest, [entry[@"is32bit"] boolValue], probe) : @0;
                if (!version) return nil;
                NSMutableDictionary *updated = [metadata mutableCopy];
                updated[@"spoofSDKVersion"] = version;
                if (!LCMWriteMetadata(descriptor, "LCAppInfo.plist", metadata, updated)) return nil;
            }
            NSDictionary *saved = LCMReadPlist(descriptor, "LCAppInfo.plist");
            return saved ? LCMCompatibilitySettings(saved, hostBundleID, probe) : nil;
        } @finally {
            close(descriptor);
        }
    }
}
