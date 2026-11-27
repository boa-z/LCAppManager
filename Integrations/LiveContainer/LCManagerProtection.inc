static void LCMUpdateGuestSchemes(NSDictionary *manifest, NSUserDefaults *shared, BOOL hidden) {
    if (!shared || ![manifest[@"CFBundleURLTypes"] isKindOfClass:NSArray.class]) {
        return;
    }
    NSMutableOrderedSet *schemes = [NSMutableOrderedSet orderedSetWithArray:
        [shared stringArrayForKey:@"LCGuestURLSchemes"] ?: @[]];
    for (id type in manifest[@"CFBundleURLTypes"]) {
        id values = [type isKindOfClass:NSDictionary.class] ? type[@"CFBundleURLSchemes"] : nil;
        if (![values isKindOfClass:NSArray.class]) {
            continue;
        }
        for (id value in values) {
            NSString *scheme = LCMString(value);
            if (scheme) {
                if (hidden) {
                    [schemes removeObject:scheme];
                } else {
                    [schemes addObject:scheme];
                }
            }
        }
    }
    [shared setObject:schemes.array forKey:@"LCGuestURLSchemes"];
}

static NSData *LCMProtectedAppsRequest(NSDictionary *request, BOOL authorized, NSString *home, NSString *group,
                                        NSUserDefaults *shared) {
    if (!authorized) {
        return nil;
    }
    id operation = request[@"operation"];
    if ([operation isEqual:@"list"] || [operation isEqual:@"listActive"]) {
        return LCMAppCatalog(home, group, LCMCatalogProtected);
    }
    if (![operation isEqual:@"lock"] && ![operation isEqual:@"unlock"] &&
        ![operation isEqual:@"hide"] && ![operation isEqual:@"unhide"]) {
        return nil;
    }
    int descriptor = LCMOpenRequestedApp(request, home, group);
    if (descriptor < 0) {
        return nil;
    }
    @try {
        NSDictionary *original = LCMReadPlist(descriptor, "LCAppInfo.plist");
        NSDictionary *manifest = nil;
        NSDictionary *entry = LCMAppEntryWithProtection(descriptor, request[@"directory"], request[@"scope"],
                                                         &manifest, YES);
        NSString *identifier = entry[@"bundleIdentifier"];
        if (![identifier isEqual:request[@"bundleIdentifier"]] || [identifier isEqual:@"com.boa-z.LCAppManager"] ||
            !LCMWorkspaceBoolean(request[@"expectedHidden"]) || !LCMWorkspaceBoolean(request[@"expectedLocked"]) ||
            ![entry[@"isHidden"] isEqual:request[@"expectedHidden"]] ||
            ![entry[@"isLocked"] isEqual:request[@"expectedLocked"]]) {
            return nil;
        }
        BOOL wasHidden = [entry[@"isHidden"] boolValue];
        BOOL hidden = wasHidden;
        BOOL locked = [entry[@"isLocked"] boolValue];
        if ([operation isEqual:@"hide"]) {
            hidden = YES;
            locked = YES;
        } else if ([operation isEqual:@"unhide"]) {
            hidden = NO;
        } else if ([operation isEqual:@"unlock"]) {
            locked = NO;
            hidden = NO;
        } else {
            locked = YES;
        }
        NSMutableDictionary *updated = [original mutableCopy];
        updated[@"isHidden"] = @(hidden);
        updated[@"isLocked"] = @(locked);
        if (!LCMWriteMetadata(descriptor, "LCAppInfo.plist", original, updated)) {
            return nil;
        }
        if (hidden != wasHidden) {
            LCMUpdateGuestSchemes(manifest, shared, hidden);
        }
        return [@"{\"success\":true}" dataUsingEncoding:NSUTF8StringEncoding];
    } @finally {
        close(descriptor);
    }
}
