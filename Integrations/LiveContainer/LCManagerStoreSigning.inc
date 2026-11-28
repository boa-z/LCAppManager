static NSString *const LCMStoreCertificateRequestKey = @"LCManagerStoreCertificateRequest";

static NSString *LCMCertificateStoreScheme(NSInteger store) {
    if (store == 0) return @"sidestore";
    if (store == 1) return @"altstore-classic";
    return nil;
}

static NSURL *LCMStoreCertificateURL(NSString *scheme, NSString *identifier) {
    NSURLComponents *route = [NSURLComponents new];
    route.scheme = scheme;
    route.host = @"certificate";
    NSString *callback = [NSString stringWithFormat:
        @"livecontainer://certificate?cert=$(BASE64_CERT)&password=$(PASSWORD)&request=%@", identifier];
    route.queryItems = @[[NSURLQueryItem queryItemWithName:@"callback_template" value:callback]];
    return route.URL;
}

static NSDictionary *LCMStoreCertificateFields(NSURL *url, NSDictionary *pending, NSTimeInterval now) {
    NSString *identifier = pending[@"id"];
    NSNumber *expires = pending[@"expires"];
    if (![identifier isKindOfClass:NSString.class] || !identifier.length ||
        ![expires isKindOfClass:NSNumber.class] || now >= expires.doubleValue ||
        ![url.scheme.lowercaseString isEqual:@"livecontainer"] ||
        ![url.host.lowercaseString isEqual:@"certificate"] || url.absoluteString.length > 4500000) return nil;
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) {
        NSString *key = item.name.lowercaseString;
        if (![@[@"request", @"cert", @"password"] containsObject:key]) continue;
        if (fields[key] || !item.value) return nil;
        fields[key] = item.value;
    }
    if (![fields[@"request"] isEqual:identifier]) return nil;
    NSString *encoded = fields[@"cert"];
    NSData *certificate = [[NSData alloc] initWithBase64EncodedString:encoded ?: @"" options:0];
    if (!certificate && encoded.length) {
        certificate = [[NSData alloc] initWithBase64EncodedString:encoded.stringByRemovingPercentEncoding ?: @"" options:0];
    }
    return @{@"certificate": certificate ?: NSData.data, @"password": fields[@"password"] ?: NSNull.null};
}

