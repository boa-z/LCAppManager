static BOOL LCMPreferenceScalar(id value) {
    return [value isKindOfClass:NSString.class] ||
        ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]));
}

static BOOL LCMPreferenceEqual(id first, id second) {
    return [first isKindOfClass:NSNumber.class] && [second isKindOfClass:NSNumber.class]
        ? (CFGetTypeID((__bridge CFTypeRef)first) == CFGetTypeID((__bridge CFTypeRef)second) && [first isEqual:second])
        : [first isEqual:second];
}

static NSString *LCMLocalizedPreference(NSBundle *bundle, NSString *table, id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    if (!table) return value;
    NSString *text = [bundle localizedStringForKey:value value:nil table:table];
    if (![text isEqual:value]) return text;
    NSString *english = [bundle pathForResource:@"en" ofType:@"lproj"];
    return [[NSBundle bundleWithPath:english ?: @""] localizedStringForKey:value value:nil table:table] ?: value;
}

static BOOL LCMAllowedPreferenceValue(NSDictionary *item, id value) {
    if (!LCMPreferenceScalar(value)) return NO;
    NSString *type = item[@"type"];
    if ([type isEqual:@"PSTextFieldSpecifier"]) return [value isKindOfClass:NSString.class];
    if ([type isEqual:@"PSSliderSpecifier"]) {
        return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFNumberGetTypeID() &&
            [value doubleValue] >= [item[@"minimum"] doubleValue] && [value doubleValue] <= [item[@"maximum"] doubleValue];
    }
    NSArray *options = [type isEqual:@"PSToggleSwitchSpecifier"]
        ? @[item[@"trueValue"], item[@"falseValue"]] : item[@"values"];
    if ([type isEqual:@"PSTitleValueSpecifier"]) return NO;
    for (id option in options) {
        if (LCMPreferenceEqual(value, option)) return YES;
    }
    return NO;
}

static NSDictionary *LCMPreferenceRow(NSDictionary *item, NSBundle *bundle, NSString *table) {
    id type = item[@"Type"];
    if (![type isKindOfClass:NSString.class]) return nil;
    NSMutableDictionary *row = [@{@"type": type, @"title": LCMLocalizedPreference(bundle, table, item[@"Title"])} mutableCopy];
    if ([type isEqual:@"PSGroupSpecifier"]) {
        row[@"footer"] = LCMLocalizedPreference(bundle, table, item[@"FooterText"]);
        return row;
    }
    if ([type isEqual:@"PSChildPaneSpecifier"]) {
        row[@"file"] = LCMContainerFolder(item[@"File"]);
        return row[@"file"] ? row : nil;
    }
    if (![item[@"Key"] isKindOfClass:NSString.class] || ![item[@"Key"] length]) return nil;
    row[@"key"] = item[@"Key"];
    id fallback = item[@"DefaultValue"];
    if ([type isEqual:@"PSTextFieldSpecifier"]) {
        row[@"fallback"] = [fallback isKindOfClass:NSString.class] ? fallback : @"";
        return row;
    }
    if (!LCMPreferenceScalar(fallback)) return nil;
    row[@"fallback"] = fallback;
    if ([type isEqual:@"PSToggleSwitchSpecifier"]) {
        row[@"trueValue"] = LCMPreferenceScalar(item[@"TrueValue"]) ? item[@"TrueValue"] : @YES;
        row[@"falseValue"] = LCMPreferenceScalar(item[@"FalseValue"]) ? item[@"FalseValue"] : @NO;
        return row;
    }
    if ([type isEqual:@"PSSliderSpecifier"]) {
        id minimum = item[@"MinimumValue"], maximum = item[@"MaximumValue"];
        if (![minimum isKindOfClass:NSNumber.class] || ![maximum isKindOfClass:NSNumber.class] ||
            !LCMPreferenceScalar(minimum) || !LCMPreferenceScalar(maximum) ||
            [minimum doubleValue] >= [maximum doubleValue] || ![fallback isKindOfClass:NSNumber.class]) return nil;
        row[@"minimum"] = minimum;
        row[@"maximum"] = maximum;
        return row;
    }
    BOOL readOnly = [type isEqual:@"PSTitleValueSpecifier"];
    if (!readOnly && ![type isEqual:@"PSMultiValueSpecifier"] && ![type isEqual:@"PSRadioGroupSpecifier"]) return nil;
    NSArray *values = item[@"Values"], *titles = item[@"Titles"];
    if (![values isKindOfClass:NSArray.class] || ![titles isKindOfClass:NSArray.class] ||
        !values.count || values.count != titles.count) return readOnly ? row : nil;
    NSMutableArray *labels = [NSMutableArray array];
    for (NSUInteger index = 0; index < values.count; index++) {
        if (!LCMPreferenceScalar(values[index]) || ![titles[index] isKindOfClass:NSString.class]) return readOnly ? row : nil;
        [labels addObject:LCMLocalizedPreference(bundle, table, titles[index])];
    }
    row[@"values"] = values;
    row[@"titles"] = labels;
    return row;
}

static NSDictionary *LCMPreferencePage(NSDictionary *request, int settings) {
    NSArray *path = request[@"panes"];
    if (![path isKindOfClass:NSArray.class] || path.count > 16) return nil;
    NSDictionary *page = LCMReadPlist(settings, "Root.plist");
    for (NSString *requestedPane in path) {
        NSString *pane = LCMContainerFolder(requestedPane);
        NSArray *items = page[@"PreferenceSpecifiers"];
        if (!pane || ![items isKindOfClass:NSArray.class]) return nil;
        BOOL linked = NO;
        for (id item in items) {
            if ([item isKindOfClass:NSDictionary.class] && [item[@"Type"] isEqual:@"PSChildPaneSpecifier"] &&
                [item[@"File"] isEqual:pane]) {
                linked = YES;
                break;
            }
        }
        if (!linked) return nil;
        page = LCMReadPlist(settings, [pane stringByAppendingPathExtension:@"plist"].fileSystemRepresentation);
    }
    return page;
}

static int LCMOpenPreferenceDirectory(int container, BOOL writing, BOOL *missing) {
    int preferences = dup(container);
    if (preferences < 0) return -1;
    for (NSString *component in @[@"Library", @"Preferences"]) {
        const char *name = component.fileSystemRepresentation;
        if (writing && mkdirat(preferences, name, 0700) != 0 && errno != EEXIST) {
            close(preferences);
            return -1;
        }
        int child = openat(preferences, name, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        int error = errno;
        close(preferences);
        preferences = child;
        if (preferences < 0) {
            *missing = !writing && error == ENOENT;
            break;
        }
    }
    return preferences;
}

static NSData *LCMPreferenceResponse(NSDictionary *request, NSArray *items, NSBundle *bundle, NSString *table,
                                     int preferences, NSString *filename) {
    NSDictionary *defaults = nil;
    if (preferences >= 0) {
        const char *name = filename.fileSystemRepresentation;
        defaults = LCMReadPlist(preferences, name);
        struct stat attributes;
        if (!defaults && (fstatat(preferences, name, &attributes, AT_SYMLINK_NOFOLLOW) == 0 || errno != ENOENT)) return nil;
    }
    NSMutableArray *rows = [NSMutableArray array];
    id index = request[@"row"], updated = request[@"preference"];
    if ((index || updated) && (![index isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)index) != CFNumberGetTypeID() ||
        [index doubleValue] != [index unsignedIntegerValue] || [index unsignedIntegerValue] >= items.count || !updated)) return nil;
    NSMutableDictionary *changedRow = nil;
    for (NSUInteger offset = 0; offset < items.count; offset++) {
        id item = items[offset];
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *row = [LCMPreferenceRow(item, bundle, table) mutableCopy];
        if (!row) continue;
        row[@"id"] = @(offset);
        NSString *key = row[@"key"];
        if (index && [index unsignedIntegerValue] == offset) {
            if (!key || ![key isEqual:request[@"key"]] || !LCMAllowedPreferenceValue(row, updated)) return nil;
            changedRow = row;
        }
        id value = key ? defaults[key] : nil;
        if (LCMPreferenceScalar(value)) {
            row[@"current"] = value;
            if ([row[@"type"] isEqual:@"PSTitleValueSpecifier"] && [value isKindOfClass:NSString.class])
                row[@"display"] = LCMLocalizedPreference(bundle, table, value);
        }
        if ([row[@"type"] isEqual:@"PSTitleValueSpecifier"] && !row[@"display"] && [row[@"fallback"] isKindOfClass:NSString.class])
            row[@"display"] = LCMLocalizedPreference(bundle, table, row[@"fallback"]);
        [rows addObject:row];
    }
    if (index && !changedRow) return nil;
    if (changedRow) {
        for (NSMutableDictionary *row in rows) {
            if ([row[@"key"] isEqual:changedRow[@"key"]]) {
                row[@"current"] = updated;
                if ([row[@"type"] isEqual:@"PSTitleValueSpecifier"] && [updated isKindOfClass:NSString.class])
                    row[@"display"] = LCMLocalizedPreference(bundle, table, updated);
            }
        }
    }
    NSData *reply = [NSJSONSerialization dataWithJSONObject:rows options:0 error:NULL];
    if (!reply || reply.length > 1000000) return nil;
    if (changedRow) {
        NSMutableDictionary *saved = defaults ? [defaults mutableCopy] : [NSMutableDictionary dictionary];
        saved[changedRow[@"key"]] = updated;
        if (!LCMWriteMetadata(preferences, filename.fileSystemRepresentation, defaults, saved)) return nil;
    }
    return reply;
}

static NSData *LCMReadOrWritePreferencePage(NSDictionary *request, int settings, NSBundle *bundle, int container,
                                            NSString *bundleID) {
    NSDictionary *page = LCMPreferencePage(request, settings);
    NSArray *items = page[@"PreferenceSpecifiers"];
    NSString *suite = LCMContainerFolder(page[@"ApplicationGroupContainerIdentifier"] ?: bundleID);
    NSString *table = LCMContainerFolder(page[@"StringsTable"]);
    if (!suite || ![items isKindOfClass:NSArray.class] || items.count > 1024) return nil;
    if ([request[@"operation"] isEqual:@"hasContainerDefaults"]) return [NSData data];
    BOOL missing = NO;
    int preferences = LCMOpenPreferenceDirectory(container, request[@"row"] != nil, &missing);
    if (preferences < 0 && !missing) return nil;
    @try {
        return LCMPreferenceResponse(request, items, bundle, table, preferences, [suite stringByAppendingPathExtension:@"plist"]);
    } @finally {
        if (preferences >= 0) close(preferences);
    }
}

static NSData *LCMContainerDefaultsRequest(NSDictionary *request, NSString *home, NSString *group, BOOL protectedApp,
                                          BOOL (^inUse)(NSString *)) {
    NSString *folder = LCMContainerFolder(request[@"value"]);
    if (!folder || [LCMContainerReferenceKey(folder) hasPrefix:LCMRemovedContainerPrefix]) return nil;
    @synchronized (NSUserDefaults.class) {
        int app = LCMOpenRequestedApp(request, home, group);
        if (app < 0) return nil;
        int settings = -1, directory = -1;
        NSURL *external = nil;
        BOOL accessed = NO;
        @try {
            NSDictionary *metadata = LCMReadPlist(app, "LCAppInfo.plist");
            NSDictionary *entry = LCMAppEntryWithProtection(app, request[@"directory"], request[@"scope"], NULL, protectedApp);
            NSArray *records = LCMBoundContainerRecords(metadata, entry);
            if (![entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
                (protectedApp && !LCMMatchesProtectedLaunch(entry, request)) ||
                ![[records valueForKey:@"folderName"] isEqual:request[@"expectedContainers"]]) return nil;
            NSDictionary *binding = nil;
            for (NSDictionary *record in records) {
                if ([LCMContainerReferenceKey(record[@"folderName"]) isEqual:LCMContainerReferenceKey(folder)]) {
                    if (binding || ![record[@"folderName"] isEqual:folder]) return nil;
                    binding = record;
                }
            }
            if (!binding || (request[@"row"] && inUse(folder))) return nil;
            int flags = O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC;
            settings = openat(app, "Settings.bundle", flags);
            char settingsPath[PATH_MAX];
            if (settings < 0 || fcntl(settings, F_GETPATH, settingsPath) != 0) return nil;
            if (binding[@"bookmarkData"]) {
                external = LCMResolveContainerBookmark(binding[@"bookmarkData"]);
                accessed = [external startAccessingSecurityScopedResource];
                if (!accessed) return nil;
                directory = open(external.fileSystemRepresentation, flags);
            } else {
                int root = LCMOpenDataRoot(home, group, request[@"scope"], NO);
                if (root < 0) return nil;
                directory = openat(root, folder.fileSystemRepresentation, flags);
                close(root);
            }
            if (directory < 0 || ![metadata isEqual:LCMReadPlist(app, "LCAppInfo.plist")]) return nil;
            NSURL *bundleURL = [NSURL fileURLWithFileSystemRepresentation:settingsPath isDirectory:YES relativeToURL:nil];
            return LCMReadOrWritePreferencePage(request, settings, [NSBundle bundleWithURL:bundleURL], directory, entry[@"bundleIdentifier"]);
        } @finally {
            if (accessed) [external stopAccessingSecurityScopedResource];
            if (directory >= 0) close(directory);
            if (settings >= 0) close(settings);
            close(app);
        }
    }
}
