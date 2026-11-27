typedef NSData *(^LCMHomeScreenRenderer)(NSURL *bundle, NSURL *launchURL, NSDictionary *app, NSInteger style);

static BOOL LCMHomeScreenBundleMatches(int descriptor, NSURL *url) {
    struct stat opened, current;
    return url && fstat(descriptor, &opened) == 0 && lstat(url.fileSystemRepresentation, &current) == 0 &&
           S_ISDIR(current.st_mode) && opened.st_dev == current.st_dev && opened.st_ino == current.st_ino;
}

static NSData *LCMHomeScreenRequest(NSData *data, NSString *hostHome, NSString *hostGroup, NSString *scheme,
                                    LCMHomeScreenRenderer render) {
    if (![data isKindOfClass:NSData.class] || data.length > 8192) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    BOOL profile = [request[@"kind"] isEqual:@"profile"];
    NSDictionary *styles = @{@"original": @(-1), @"light": @0, @"dark": @1};
    NSString *styleName = LCMString(request[@"style"]);
    NSNumber *style = styleName ? styles[styleName] : nil;
    if ((!profile && ![request[@"kind"] isEqual:@"icon"]) || !style) {
        return nil;
    }
    NSURL *route = profile ? LCMGuestLaunchURL(data, hostHome, hostGroup, scheme, NO) : nil;
    if (profile && !route) {
        return nil;
    }
    int descriptor = LCMOpenRequestedApp(request, hostHome, hostGroup);
    if (descriptor < 0) {
        return nil;
    }
    NSString *scope = request[@"scope"];
    NSString *directory = request[@"directory"];
    BOOL shared = [scope isEqual:@"shared"];
    NSURL *bundle = [LCMApplicationsRoot(shared ? hostGroup : hostHome, shared ? @"LiveContainer" : @"Documents")
                    URLByAppendingPathComponent:directory isDirectory:YES];
    NSDictionary *manifest = nil;
    NSDictionary *app = LCMAppEntry(descriptor, directory, scope, &manifest);
    NSData *result = nil;
    @try {
        if ([app[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] &&
            LCMHomeScreenBundleMatches(descriptor, bundle)) {
            result = render(bundle, route, app, style.integerValue);
        }
        NSDictionary *currentManifest = nil;
        if (result && (!LCMHomeScreenBundleMatches(descriptor, bundle) ||
                       ![app isEqual:LCMAppEntry(descriptor, directory, scope, &currentManifest)] ||
                       ![manifest isEqual:currentManifest] ||
                       (profile && ![route isEqual:LCMGuestLaunchURL(data, hostHome, hostGroup, scheme, NO)]))) {
            result = nil;
        }
    } @finally {
        close(descriptor);
    }
    return result.length <= (profile ? 2000000 : 1000000) ? result : nil;
}
