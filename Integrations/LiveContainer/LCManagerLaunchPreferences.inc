static NSDictionary *LCMLaunchPreferences(NSDictionary *metadata) {
    int orientation = [metadata[@"LCOrientationLock"] isKindOfClass:NSNumber.class]
        ? [metadata[@"LCOrientationLock"] intValue] : 0;
    int multitask = [metadata[@"MultitaskSpecified"] isKindOfClass:NSNumber.class]
        ? [metadata[@"MultitaskSpecified"] intValue] : 0;
    id helpers = metadata[@"helperProcessesSupport"];
    return @{
        @"orientation": @(orientation >= 0 && orientation <= 2 ? orientation : 0),
        @"multitask": @(multitask >= 0 && multitask <= 2 ? multitask : 0),
        @"helperProcesses": @((BOOL)([helpers isKindOfClass:NSNumber.class] && [helpers boolValue]))
    };
}

static BOOL LCMValidLaunchChoice(id value) {
    return [value isKindOfClass:NSNumber.class] &&
           CFGetTypeID((__bridge CFTypeRef)value) == CFNumberGetTypeID() &&
           ([value isEqual:@0] || [value isEqual:@1] || [value isEqual:@2]);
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
            NSDictionary *current = LCMLaunchPreferences(original);
            id next = request[@"preferences"];
            if (!save) {
                result = current;
            } else if ([next isKindOfClass:NSDictionary.class] && [next count] == 3 &&
                       [current isEqual:request[@"expected"]] && LCMValidLaunchChoice(next[@"orientation"]) &&
                       LCMValidLaunchChoice(next[@"multitask"]) && LCMIsBoolean(next[@"helperProcesses"]) &&
                       (![entry[@"is32bit"] boolValue] || [next[@"helperProcesses"] isEqual:current[@"helperProcesses"]])) {
                NSMutableDictionary *updated = [original mutableCopy];
                if (![next[@"orientation"] isEqual:current[@"orientation"]]) {
                    updated[@"LCOrientationLock"] = next[@"orientation"];
                }
                if (![next[@"multitask"] isEqual:current[@"multitask"]]) {
                    updated[@"MultitaskSpecified"] = next[@"multitask"];
                }
                if (![next[@"helperProcesses"] isEqual:current[@"helperProcesses"]]) {
                    updated[@"helperProcessesSupport"] = next[@"helperProcesses"];
                }
                if (LCMWriteMetadata(descriptor, "LCAppInfo.plist", original, updated)) {
                    result = LCMLaunchPreferences(updated);
                }
            }
        }
        close(descriptor);
        return result ? [NSJSONSerialization dataWithJSONObject:result options:0 error:NULL] : nil;
    }
}
