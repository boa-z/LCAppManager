static NSString *const LCMStartupSelectionKey = @"LCManagerStartupSelectionV1";
static NSString *const LCMStartupPendingKey = @"LCManagerStartupPendingV1";

static NSDictionary *LCMStartupTarget(id selection, NSString *home, NSString *group) {
    if (![selection isKindOfClass:NSDictionary.class]) return nil;
    NSString *directory = LCMContainerFolder(selection[@"directory"]);
    NSString *container = LCMContainerFolder(selection[@"container"]);
    if (!LCMIsAppDirectory(directory) || !container) return nil;
    NSDictionary *target = @{@"scope": @"private", @"directory": directory, @"container": container,
                             @"bundleIdentifier": @"com.boa-z.LCAppManager"};
    NSData *request = [NSJSONSerialization dataWithJSONObject:target options:0 error:NULL];
    if (!LCMGuestLaunchURL(request, home, group, @"livecontainer", NO)) return nil;
    int appDescriptor = LCMOpenRequestedApp(target, home, group);
    if (appDescriptor < 0) return nil;
    NSDictionary *metadata = LCMReadPlist(appDescriptor, "LCAppInfo.plist");
    NSDictionary *entry = LCMAppEntry(appDescriptor, directory, @"private", NULL);
    close(appDescriptor);
    id skipTweaks = metadata[@"dontInjectTweakLoader"];
    id classic = metadata[@"classicMode"];
    if (![entry[@"bundleIdentifier"] isEqual:target[@"bundleIdentifier"]] ||
        [entry[@"is32bit"] boolValue] || [entry[@"isJITNeeded"] boolValue] ||
        (skipTweaks && (![skipTweaks isKindOfClass:NSNumber.class] || [skipTweaks boolValue])) ||
        (classic && (![classic isKindOfClass:NSNumber.class] || [classic boolValue]))) return nil;
    BOOL local = NO;
    for (NSDictionary *record in entry[@"containers"]) {
        if ([record[@"id"] isEqual:container] && ![record[@"isExternal"] boolValue]) {
            local = YES;
            break;
        }
    }
    if (!local) return nil;
    int dataRoot = LCMOpenDataRoot(home, nil, @"private", NO);
    if (dataRoot < 0) return nil;
    int data = openat(dataRoot, container.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    close(dataRoot);
    if (data < 0) return nil;
    close(data);
    return @{@"directory": directory, @"container": container};
}

static void LCMClearStartup(NSUserDefaults *host) {
    [host removeObjectForKey:LCMStartupSelectionKey];
    [host removeObjectForKey:LCMStartupPendingKey];
}

static NSDictionary *LCMTakeStartupTarget(NSUserDefaults *host, NSString *home, NSString *group) {
    if ([host boolForKey:LCMStartupPendingKey]) {
        LCMClearStartup(host);
        if (![host stringForKey:@"error"]) {
            [host setObject:@"LCAppManager did not finish opening. LiveContainer’s original launcher was restored."
                     forKey:@"error"];
        }
        return nil;
    }
    if ([host stringForKey:@"error"] || LCMPendingRequestIsCurrent([host dictionaryForKey:LCMPendingRequestKey])) {
        return nil;
    }
    NSDictionary *selection = [host dictionaryForKey:LCMStartupSelectionKey];
    if (!selection) return nil;
    NSDictionary *target = LCMStartupTarget(selection, home, group);
    if (!target) LCMClearStartup(host);
    return target;
}
