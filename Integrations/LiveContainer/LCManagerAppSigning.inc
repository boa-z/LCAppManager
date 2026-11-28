static NSDictionary *LCMAppSigningTarget(NSDictionary *request, NSString *home, NSString *group, BOOL primary,
                                         BOOL protectedApp, BOOL (^inUse)(NSString *), NSURL **bundleURL) {
    BOOL shared = [request[@"scope"] isEqual:@"shared"];
    if (shared && !primary) return nil;
    int descriptor = LCMOpenRequestedApp(request, home, group);
    if (descriptor < 0) return nil;
    @try {
        NSDictionary *manifest = nil;
        NSDictionary *metadata = LCMReadPlist(descriptor, "LCAppInfo.plist");
        NSDictionary *entry = LCMAppEntryWithProtection(descriptor, request[@"directory"], request[@"scope"],
                                                       &manifest, protectedApp);
        NSString *identifier = entry[@"bundleIdentifier"];
        if (![identifier isEqual:request[@"bundleIdentifier"]] || [identifier isEqual:@"com.boa-z.LCAppManager"] ||
            (protectedApp && !LCMMatchesProtectedLaunch(entry, request)) ||
            ![metadata isEqual:LCMReadPlist(descriptor, "LCAppInfo.plist")]) return nil;
        NSArray *containers = LCMBoundContainerRecords(metadata, entry);
        NSString *executable = LCMContainerFolder(manifest[@"CFBundleExecutable"]);
        id folder = metadata[@"LCTweakFolder"];
        id unsignedApp = metadata[@"dontSign"];
        if (!containers || !executable || (folder && ![folder isEqual:@""] && !LCMEditableTweakName(LCMTweakName(folder))) ||
            (unsignedApp && !LCMIsBoolean(unsignedApp))) return nil;
        struct stat binary;
        if (fstatat(descriptor, executable.fileSystemRepresentation, &binary, AT_SYMLINK_NOFOLLOW) != 0 ||
            !S_ISREG(binary.st_mode) || binary.st_nlink != 1 || binary.st_size == 0) return nil;
        NSURL *root = LCMApplicationsRoot(shared ? group : home, shared ? @"LiveContainer" : @"Documents");
        NSURL *bundle = [root URLByAppendingPathComponent:request[@"directory"] isDirectory:YES];
        if (!LCMAppBundleMatches(descriptor, bundle)) return nil;
        BOOL busy = NO;
        for (NSDictionary *record in containers) {
            NSString *name = LCMContainerFolder(record[@"folderName"]);
            if (!name) return nil;
            if (inUse(name)) busy = YES;
        }
        if (bundleURL) *bundleURL = bundle;
        return @{@"requiresConfirmation": @((BOOL)[unsignedApp boolValue]), @"busy": @(busy)};
    } @finally {
        close(descriptor);
    }
}
