#import <CommonCrypto/CommonDigest.h>

static const NSUInteger LCMJITScriptLimit = 512 * 1024;

static NSString *LCMJITScriptRevision(NSString *script) {
    if (!script.length) return @"";
    NSData *bytes = [script dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, digest);
    return [[NSData dataWithBytes:digest length:sizeof(digest)] base64EncodedStringWithOptions:0];
}

static NSDictionary *LCMJITScriptRequest(NSDictionary *request, NSString *home, NSString *group, BOOL primary,
                                         BOOL protectedSession) {
    if (![request isKindOfClass:NSDictionary.class]) return nil;
    BOOL save = [request[@"operation"] isEqual:@"save"];
    if ((!save && ![request[@"operation"] isEqual:@"read"]) ||
        (save && !primary && [request[@"scope"] isEqual:@"shared"])) return nil;
    NSData *script = request[@"script"];
    if (save && (![script isKindOfClass:NSData.class] || script.length > LCMJITScriptLimit)) return nil;
    @synchronized (NSUserDefaults.class) {
        int descriptor = LCMOpenRequestedApp(request, home, group);
        if (descriptor < 0) return nil;
        @try {
            NSDictionary *original = LCMReadPlist(descriptor, "LCAppInfo.plist");
            NSDictionary *entry = LCMAppEntryWithProtection(descriptor, request[@"directory"], request[@"scope"],
                                                          NULL, protectedSession);
            if (!original || ![entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
                [entry[@"bundleIdentifier"] isEqual:@"com.boa-z.LCAppManager"] ||
                [entry[@"is32bit"] boolValue] ||
                (protectedSession && !LCMMatchesProtectedLaunch(entry, request)) ||
                ![original isEqual:LCMReadPlist(descriptor, "LCAppInfo.plist")]) return nil;
            NSString *value = original[@"jitLaunchScriptJs"];
            if (![value isKindOfClass:NSString.class]) value = nil;
            NSString *revision = LCMJITScriptRevision(value);
            if (save) {
                if (![original[@"isJITNeeded"] isEqual:@YES] || ![revision isEqual:request[@"expected"]]) return nil;
                NSMutableDictionary *updated = [original mutableCopy];
                value = script.length ? [script base64EncodedStringWithOptions:0] : nil;
                updated[@"jitLaunchScriptJs"] = value;
                if (!LCMWriteMetadata(descriptor, "LCAppInfo.plist", original, updated)) return nil;
                revision = LCMJITScriptRevision(value);
            }
            return @{@"loaded": @(revision.length > 0), @"revision": revision};
        } @finally {
            close(descriptor);
        }
    }
}
