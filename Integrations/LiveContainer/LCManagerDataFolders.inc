static NSDictionary<NSString *, NSString *> *LCMDataManagementPaths(NSString *home, NSString *group, NSURL *bundle) {
    NSMutableDictionary *paths = [NSMutableDictionary dictionary];
    if (home.isAbsolutePath) {
        NSURL *documents = [[NSURL fileURLWithPath:home isDirectory:YES] URLByAppendingPathComponent:@"Documents" isDirectory:YES];
        if (LCMIsDirectory(documents)) {
            paths[@"private"] = documents.path;
        }
    }
    if (group.isAbsolutePath) {
        NSURL *shared = [[NSURL fileURLWithPath:group isDirectory:YES] URLByAppendingPathComponent:@"LiveContainer" isDirectory:YES];
        if (LCMIsDirectory(shared)) {
            paths[@"shared"] = shared.path;
        }
    } else {
        paths[@"shared"] = paths[@"private"];
    }
    if (bundle.isFileURL && bundle.path.isAbsolutePath && LCMIsDirectory(bundle)) {
        paths[@"bundle"] = bundle.path;
    }
    return paths;
}

static NSDictionary *LCMVisibleFilza(NSString *home, NSString *group) {
    NSData *catalog = LCMVisibleAppCatalog(home, group);
    NSDictionary *response = catalog ? [NSJSONSerialization JSONObjectWithData:catalog options:0 error:NULL] : nil;
    for (NSDictionary *entry in response[@"apps"]) {
        if ([entry[@"bundleIdentifier"] isEqual:@"com.tigisoftware.Filza"]) {
            return entry;
        }
    }
    return nil;
}

static NSDictionary *LCMDataManagementFolders(NSString *home, NSString *group, NSURL *bundle) {
    return @{@"paths": LCMDataManagementPaths(home, group, bundle), @"canOpenFilza": @(LCMVisibleFilza(home, group) != nil)};
}

static NSURL *LCMDataManagementFilzaRoute(id folder, NSString *home, NSString *group, NSURL *bundle, NSString *scheme) {
    if (![folder isKindOfClass:NSString.class]) {
        return nil;
    }
    NSString *path = LCMDataManagementPaths(home, group, bundle)[folder];
    NSDictionary *filza = path ? LCMVisibleFilza(home, group) : nil;
    if (!filza) {
        return nil;
    }
    NSData *request = [NSJSONSerialization dataWithJSONObject:@{@"scope": filza[@"scope"],
        @"directory": filza[@"directory"], @"bundleIdentifier": filza[@"bundleIdentifier"]} options:0 error:NULL];
    NSURL *launchURL = LCMGuestSwitchURL(request, home, group, scheme);
    if (!launchURL) {
        return nil;
    }
    NSURLComponents *openURL = [NSURLComponents new];
    openURL.scheme = @"filza";
    openURL.host = @"view";
    openURL.path = [path stringByAppendingString:@"/."];
    NSString *encoded = [[openURL.string dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    if (!encoded) {
        return nil;
    }
    NSURLComponents *route = [NSURLComponents componentsWithURL:launchURL resolvingAgainstBaseURL:NO];
    route.queryItems = [route.queryItems arrayByAddingObject:[NSURLQueryItem queryItemWithName:@"open-url" value:encoded]];
    return route.URL;
}
