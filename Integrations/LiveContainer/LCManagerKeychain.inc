#import <Foundation/Foundation.h>
#import <Security/Security.h>

static inline NSArray<NSNumber *> *LCMRemoveAccessibleKeychainItems(OSStatus (^deleteItem)(CFDictionaryRef)) {
    NSMutableArray<NSNumber *> *errors = [NSMutableArray array];
    for (id itemClass in @[(__bridge id)kSecClassGenericPassword, (__bridge id)kSecClassInternetPassword,
                           (__bridge id)kSecClassCertificate, (__bridge id)kSecClassKey,
                           (__bridge id)kSecClassIdentity]) {
        NSDictionary *query = @{(__bridge NSString *)kSecClass: itemClass,
                                (__bridge NSString *)kSecAttrSynchronizable: (__bridge id)kSecAttrSynchronizableAny};
        OSStatus status = deleteItem((__bridge CFDictionaryRef)query);
        if (status != errSecSuccess && status != errSecItemNotFound) {
            [errors addObject:@(status)];
        }
    }
    return errors;
}

static inline NSDictionary *LCMKeychainCleanupRequest(NSData *data, BOOL primary, NSArray<NSNumber *> *(^clear)(void)) {
    if (!primary || !clear || ![data isKindOfClass:NSData.class] || data.length > 256) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class] || [request count] != 1) {
        return nil;
    }
    if ([request[@"operation"] isEqual:@"capabilities"]) {
        return @{@"clearKeychain": @YES};
    }
    if (![request[@"operation"] isEqual:@"clear"]) {
        return nil;
    }
    return @{@"errors": clear()};
}
