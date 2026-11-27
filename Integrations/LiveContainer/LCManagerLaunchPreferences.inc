static NSArray<NSString *> *LCMLaunchFixKeys(void) {
    return @[@"fixFilePickerNew", @"fixLocalNotification", @"fixBackgroundTaskIdentifiers", @"doSymlinkInbox"];
}

typedef NSNumber * (^LCMClassicModeProbe)(NSURL *bundle);

static NSString *LCMAppLanguage(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 64) {
        return nil;
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"];
    return [value rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound ? value : nil;
}

static NSArray<NSString *> *LCMAppLanguages(int descriptor) {
    NSArray *names = LCMDirectoryNames(descriptor);
    if (!names) {
        return nil;
    }
    NSMutableArray *languages = [NSMutableArray array];
    for (NSString *name in names) {
        if (![name hasSuffix:@".lproj"] || [name isEqualToString:@"Base.lproj"]) {
            continue;
        }
        NSString *language = LCMAppLanguage(name.stringByDeletingPathExtension);
        struct stat attributes;
        if (language.length && fstatat(descriptor, name.fileSystemRepresentation, &attributes, AT_SYMLINK_NOFOLLOW) == 0 &&
            S_ISDIR(attributes.st_mode)) {
            [languages addObject:language];
        }
    }
    return languages.count <= 128 ? [languages sortedArrayUsingSelector:@selector(localizedStandardCompare:)] : nil;
}

static NSMutableDictionary *LCMLaunchPreferences(NSDictionary *metadata, BOOL includeFixes, BOOL includeClassicMode) {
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
    if (includeClassicMode) {
        id value = metadata[@"classicMode"];
        preferences[@"classicMode"] = @((BOOL)([value isKindOfClass:NSNumber.class] && [value boolValue]));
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

static BOOL LCMSetClassicMode(int descriptor, NSDictionary *manifest, NSMutableDictionary *metadata,
                              BOOL enabled, LCMClassicModeProbe probe) {
    if (enabled) {
        NSString *executable = LCMContainerFolder(manifest[@"CFBundleExecutable"]);
        struct stat binary;
        char path[PATH_MAX];
        if (!executable || fstatat(descriptor, executable.fileSystemRepresentation, &binary, AT_SYMLINK_NOFOLLOW) != 0 ||
            !S_ISREG(binary.st_mode) || fcntl(descriptor, F_GETPATH, path) != 0) {
            return NO;
        }
        NSURL *bundle = [NSURL fileURLWithFileSystemRepresentation:path isDirectory:YES relativeToURL:nil];
        NSNumber *mode = probe(bundle);
        struct stat opened, current;
        if (![mode isKindOfClass:NSNumber.class] || mode.longLongValue < 0 ||
            fstat(descriptor, &opened) != 0 || lstat(path, &current) != 0 ||
            opened.st_dev != current.st_dev || opened.st_ino != current.st_ino ||
            ![manifest isEqual:LCMReadPlist(descriptor, "Info.plist")]) {
            return NO;
        }
        metadata[@"LCClassicModeCache"] = @{@"defaultClassicMode": mode,
            @"systemMajorVersion": @(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion)};
    } else {
        [metadata removeObjectForKey:@"LCClassicModeCache"];
    }
    metadata[@"classicMode"] = @(enabled);
    return YES;
}

static NSData *LCMLaunchPreferencesRequest(NSData *data, NSString *home, NSString *group, BOOL primary,
                                           BOOL protectedSession, LCMClassicModeProbe probe) {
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
        NSDictionary *manifest = nil;
        NSDictionary *entry = LCMAppEntryWithProtection(descriptor, request[@"directory"], request[@"scope"], &manifest,
                                                        protectedSession);
        NSDictionary *result = nil;
        if ([entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] &&
            (!protectedSession || LCMMatchesProtectedLaunch(entry, request)) &&
            [original isEqual:LCMReadPlist(descriptor, "LCAppInfo.plist")]) {
            NSString *currentLanguage = LCMAppLanguage(original[@"LCSelectedLanguage"]) ?: @"";
            if (!save) {
                NSMutableDictionary *values = LCMLaunchPreferences(original, YES, probe != nil);
                if (LCMIsBoolean(request[@"includeLanguages"]) && [request[@"includeLanguages"] boolValue]) {
                    NSArray *languages = LCMAppLanguages(descriptor);
                    if (languages) {
                        values[@"availableLanguages"] = languages;
                        values[@"selectedLanguage"] = currentLanguage;
                    }
                }
                result = values;
            } else if ([request[@"preferences"] isKindOfClass:NSDictionary.class]) {
                NSDictionary *next = request[@"preferences"];
                id fixes = next[@"fixes"];
                id classicMode = next[@"classicMode"];
                id requestedLanguage = next[@"selectedLanguage"];
                NSArray *languages = requestedLanguage ? LCMAppLanguages(descriptor) : nil;
                NSString *language = LCMAppLanguage(requestedLanguage);
                NSMutableDictionary *current = LCMLaunchPreferences(original, fixes != nil, classicMode != nil);
                if (requestedLanguage) {
                    current[@"selectedLanguage"] = currentLanguage;
                }
                NSUInteger fieldCount = 3 + (fixes != nil) + (classicMode != nil) + (requestedLanguage != nil);
                if (next.count == fieldCount && (!fixes || LCMValidLaunchFixes(fixes)) &&
                    (!classicMode || (probe && LCMIsBoolean(classicMode))) &&
                    (!requestedLanguage || (languages && language && (!language.length ||
                        [language isEqualToString:currentLanguage] || [languages containsObject:language]))) &&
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
                    if (language && ![language isEqualToString:currentLanguage]) {
                        updated[@"LCSelectedLanguage"] = language.length ? language : nil;
                    }
                    BOOL classicModeChanged = classicMode && ![classicMode isEqual:current[@"classicMode"]];
                    if ((!classicModeChanged || LCMSetClassicMode(descriptor, manifest, updated, [classicMode boolValue], probe)) &&
                        LCMWriteMetadata(descriptor, "LCAppInfo.plist", original, updated)) {
                        NSMutableDictionary *values = LCMLaunchPreferences(updated, fixes != nil, classicMode != nil);
                        if (language) {
                            values[@"selectedLanguage"] = language;
                            values[@"availableLanguages"] = languages;
                        }
                        result = values;
                    }
                }
            }
        }
        close(descriptor);
        return result ? [NSJSONSerialization dataWithJSONObject:result options:0 error:NULL] : nil;
    }
}
