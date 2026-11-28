static NSString *LCMSourceURL(NSString *value) {
    if (![value isKindOfClass:NSString.class] || [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 4096) return nil;
    NSURLComponents *parts = [NSURLComponents componentsWithString:
        [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
    if (![parts.scheme.lowercaseString isEqual:@"https"] || !parts.host.length || parts.user || parts.password) return nil;
    parts.scheme = @"https";
    parts.host = parts.host.lowercaseString;
    parts.fragment = nil;
    if (!parts.path.length) parts.path = @"/";
    if ([parts.port isEqual:@443]) parts.port = nil;
    return parts.URL.absoluteString;
}

static NSData *LCMSourceSubscriptions(NSUserDefaults *defaults, NSData *data) {
    if (!defaults || ![data isKindOfClass:NSData.class] || data.length > 1048576) return nil;
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) return nil;
    id operation = request[@"operation"];
    BOOL add = [operation isEqual:@"add"];
    BOOL remove = [operation isEqual:@"remove"];
    BOOL migrate = [operation isEqual:@"migrate"];
    if (!add && !remove && !migrate && ![operation isEqual:@"read"]) return nil;
    id input = request[@"urls"];
    if (![input isKindOfClass:NSArray.class] || (remove && [input count] != 1)) return nil;
    NSMutableOrderedSet<NSString *> *requested = [NSMutableOrderedSet orderedSet];
    for (id value in input) {
        NSString *url = LCMSourceURL(value);
        if (!url) return nil;
        [requested addObject:url];
    }

    NSString *key = @"LCAltStoreSourceURLs";
    NSString *migrationKey = @"LCManagerImportedSourceSubscriptionsV1";
    @synchronized (defaults) {
        id stored = [defaults objectForKey:key];
        if (stored && ![stored isKindOfClass:NSArray.class]) return nil;
        NSMutableArray<NSString *> *updated = [NSMutableArray array];
        NSMutableOrderedSet<NSString *> *visible = [NSMutableOrderedSet orderedSet];
        BOOL changed = NO;
        for (id value in stored) {
            if (![value isKindOfClass:NSString.class]) return nil;
            NSString *url = LCMSourceURL(value);
            if (remove && url && [requested containsObject:url]) {
                changed = YES;
                continue;
            }
            [updated addObject:value];
            if (url) [visible addObject:url];
        }
        BOOL import = migrate && ![defaults boolForKey:migrationKey];
        if (add || import) {
            for (NSString *url in requested) {
                if ([visible containsObject:url]) continue;
                [visible addObject:url];
                [updated addObject:url];
                changed = YES;
            }
        }
        NSData *response = [NSJSONSerialization dataWithJSONObject:@{@"urls": visible.array, @"changed": @(changed)}
                                                            options:0 error:NULL];
        if (!response || response.length > 1048576) return nil;
        if (changed) [defaults setObject:updated forKey:key];
        if (import) [defaults setBool:YES forKey:migrationKey];
        return response;
    }
}
