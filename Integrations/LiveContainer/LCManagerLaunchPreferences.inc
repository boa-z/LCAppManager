static NSArray<NSString *> *LCMLaunchFixKeys(void) {
    return @[@"fixFilePickerNew", @"fixLocalNotification", @"fixBackgroundTaskIdentifiers", @"doSymlinkInbox"];
}

static NSDictionary *LCMLaunchPreferences(NSDictionary *metadata, BOOL includeFixes) {
    int orientation = [metadata[@"LCOrientationLock"] isKindOfClass:NSNumber.class]
        ? [metadata[@"LCOrientationLock"] intValue] : 0;
    int multitask = [metadata[@"MultitaskSpecified"] isKindOfClass:NSNumber.class]
        ? [metadata[@"MultitaskSpecified"] intValue] : 0;
    id helpers = metadata[@"helperProcessesSupport"];
    NSMutableDictionary *preferences = [@{
        @"orientation": @(orientation >= 0 && orientation <= 2 ? orientation : 0),
        @"multitask": @(multitask >= 0 && multitask <= 2 ? multitask : 0),
        @"helperProcesses": @((BOOL)([helpers isKindOfClass:NSNumber.class] && [helpers boolValue]))
    } mutableCopy];
    if (includeFixes) {
        NSMutableDictionary *fixes = [NSMutableDictionary dictionary];
        for (NSString *key in LCMLaunchFixKeys()) {
            id value = metadata[key];
            fixes[key] = @((BOOL)([value isKindOfClass:NSNumber.class] && [value boolValue]));
        }
        preferences[@"fixes"] = fixes;
    }
    return preferences;
}

static BOOL LCMValidLaunchChoice(id value) {
    return [value isKindOfClass:NSNumber.class] &&
           CFGetTypeID((__bridge CFTypeRef)value) == CFNumberGetTypeID() &&
           ([value isEqual:@0] || [value isEqual:@1] || [value isEqual:@2]);
}

static BOOL LCMValidLaunchFixes(id fixes) {
    NSArray<NSString *> *keys = LCMLaunchFixKeys();
    if (![fixes isKindOfClass:NSDictionary.class] || [fixes count] != keys.count) {
        return NO;
    }
    for (NSString *key in keys) {
        if (!LCMIsBoolean(fixes[key])) {
            return NO;
        }
    }
    return YES;
}

static NSData *LCMLaunchPreferencesRequest(NSData *data, NSString *home, NSString *group, BOOL primary,
                                           BOOL protectedSession) {
    if (![data isKindOfClass:NSData.class] || data.length > 8192) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    BOOL save = [request[@"operation"] isEqual:@"save"];
    if ((save && !primary && [request[@"scope"] isEqual:@"shared"]) ||
        (!save && ![request[@"operation"] isEqual:@"read"])) {
        return nil;
    }
    @synchronized (NSUserDefaults.class) {
        int descriptor = LCMOpenRequestedApp(request, home, group);
        if (descriptor < 0) {
            return nil;
        }
        NSDictionary *original = LCMReadPlist(descriptor, "LCAppInfo.plist");
        NSDictionary *entry = LCMAppEntryWithProtection(descriptor, request[@"directory"], request[@"scope"], NULL,
                                                        protectedSession);
        NSDictionary *result = nil;
        if ([entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] &&
            (!protectedSession || LCMMatchesProtectedLaunch(entry, request)) &&
            [original isEqual:LCMReadPlist(descriptor, "LCAppInfo.plist")]) {
            if (!save) {
                result = LCMLaunchPreferences(original, YES);
            } else if ([request[@"preferences"] isKindOfClass:NSDictionary.class]) {
                NSDictionary *next = request[@"preferences"];
                id fixes = next[@"fixes"];
                NSDictionary *current = LCMLaunchPreferences(original, fixes != nil);
                if (next.count == (fixes ? 4 : 3) && (!fixes || LCMValidLaunchFixes(fixes)) &&
                    [current isEqual:request[@"expected"]] && LCMValidLaunchChoice(next[@"orientation"]) &&
                    LCMValidLaunchChoice(next[@"multitask"]) && LCMIsBoolean(next[@"helperProcesses"]) &&
                    (![entry[@"is32bit"] boolValue] || [next[@"helperProcesses"] isEqual:current[@"helperProcesses"]])) {
                    NSMutableDictionary *updated = [original mutableCopy];
                    NSDictionary *keyMap = @{@"orientation": @"LCOrientationLock", @"multitask": @"MultitaskSpecified",
                                             @"helperProcesses": @"helperProcessesSupport"};
                    for (NSString *key in keyMap) {
                        if (![next[key] isEqual:current[key]]) {
                            updated[keyMap[key]] = next[key];
                        }
                    }
                    if (fixes) {
                        for (NSString *key in LCMLaunchFixKeys()) {
                            if (![fixes[key] isEqual:current[@"fixes"][key]]) {
                                updated[key] = fixes[key];
                            }
                        }
                    }
                    if (LCMWriteMetadata(descriptor, "LCAppInfo.plist", original, updated)) {
                        result = LCMLaunchPreferences(updated, fixes != nil);
                    }
                }
            }
        }
        close(descriptor);
        return result ? [NSJSONSerialization dataWithJSONObject:result options:0 error:NULL] : nil;
    }
}
