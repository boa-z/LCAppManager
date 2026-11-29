#include "LCManagerHostBridge.inc"
#include "LCManagerLaunchPreferences.inc"
#include "LCManagerAppCompatibility.inc"
#include "LCManagerUninstall.inc"
#include "LCManagerWorkspace.inc"
#include "LCManagerAppSigning.inc"
#include "LCManagerDataMigration.inc"
#include "LCManagerProtection.inc"
#include "LCManagerDataFolders.inc"
#include "LCManagerKeychain.inc"
#include <stdlib.h>

static BOOL fixtureProtectionSession;
static BOOL fixtureProtectionSettingsAuthorized;

@interface NSUserDefaults (LCManagerSimulatorCatalog)
+ (NSData *)lcVisibleAppCatalogV1;
+ (NSData *)lcManagerAppListV1;
+ (NSNumber *)lcQueueManagerRequestV1:(NSData *)request;
+ (NSNumber *)lcManagerLocalInstallV1:(NSData *)request;
+ (NSNumber *)lcSwitchManagerGuestV1:(NSData *)request;
+ (NSData *)lcManagerWorkspaceV1:(NSData *)request;
+ (NSDictionary *)lcManagerDataCleanupV1:(NSData *)request;
+ (NSDictionary *)lcManagerDataManagementFoldersV1:(NSData *)request;
+ (NSDictionary *)lcManagerKeychainCleanupV1:(NSData *)request;
+ (NSDictionary *)lcManagerMoveDanglingFoldersV1:(NSData *)request;
+ (NSNumber *)lcManagerCanSignTweaksV1:(NSData *)request;
+ (void)lcManagerSignTweaksV1:(NSData *)request completion:(void (^)(NSString *))completion;
+ (NSData *)lcManagerAppIconV1:(NSData *)request;
+ (NSData *)lcManagerAppSettingsV1:(NSData *)request;
@end

@implementation NSUserDefaults (LCManagerSimulatorCatalog)
+ (NSNumber *)lcManagerHostNotificationsV1:(NSString *)operation {
    const char *fixture = getenv("LCM_BRIDGE_FIXTURE");
    if (!fixture) return @NO;
    if ([operation isEqual:@"probe"]) return @YES;
    if (![operation isEqual:@"clear"]) return @NO;
    NSString *root = [NSString stringWithUTF8String:fixture];
    NSString *marker = [root stringByAppendingPathComponent:@"notifications-cleared.txt"];
    return @([@"clear" writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
}

+ (NSDictionary *)lcManagerKeychainCleanupV1:(NSData *)request {
    const char *fixture = getenv("LCM_BRIDGE_FIXTURE");
    if (!fixture) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:fixture];
    return LCMKeychainCleanupRequest(request, YES, ^NSArray<NSNumber *> *{
        NSString *marker = [root stringByAppendingPathComponent:@"keychain-cleanup.txt"];
        return LCMRemoveAccessibleKeychainItems(^OSStatus(CFDictionaryRef query) {
            [@"clear" writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:NULL];
            id itemClass = ((__bridge NSDictionary *)query)[(__bridge NSString *)kSecClass];
            return [itemClass isEqual:(__bridge id)kSecClassGenericPassword] ? errSecMissingEntitlement : errSecItemNotFound;
        });
    });
}

+ (NSData *)lcVisibleAppCatalogV1 {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    return LCMVisibleAppCatalog([root stringByAppendingPathComponent:@"Home"],
                                [root stringByAppendingPathComponent:@"Group"]);
}

+ (NSData *)lcManagerAppListV1 {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    return LCMAppCatalog([root stringByAppendingPathComponent:@"Home"],
                         [root stringByAppendingPathComponent:@"Group"], LCMCatalogAppList);
}

+ (NSNumber *)lcQueueManagerRequestV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return @NO;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    NSString *suite = [@"LCManagerSimulatorFixture." stringByAppendingString:root.stringByDeletingLastPathComponent.lastPathComponent];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    return @(LCMQueueManagerRequest(defaults, request, [root stringByAppendingPathComponent:@"Home"],
                                    [root stringByAppendingPathComponent:@"Group"]));
}

+ (NSNumber *)lcSwitchManagerGuestV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return @NO;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    id fields = [NSJSONSerialization JSONObjectWithData:request options:0 error:NULL];
    if ([fields isKindOfClass:NSDictionary.class] && [fields[@"operation"] isEqual:@"openDataManagementFolder"]) {
        NSString *folders = [root stringByAppendingPathComponent:@"Folders"];
        NSURL *bundle = [NSURL fileURLWithPath:[folders stringByAppendingPathComponent:@"LiveContainer #1.app"]];
        NSURL *route = LCMDataManagementFilzaRoute(fields[@"folder"], [folders stringByAppendingPathComponent:@"Home"],
                                                  [folders stringByAppendingPathComponent:@"Group"], bundle, @"livecontainer");
        return @(route && [route.absoluteString writeToFile:[root stringByAppendingPathComponent:@"filza-route.txt"]
                                              atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    }
    NSURL *route = LCMGuestSwitchURL(request, [root stringByAppendingPathComponent:@"Home"],
                                   [root stringByAppendingPathComponent:@"Group"], @"livecontainer");
    const char *expected = getenv("LCM_BRIDGE_EXPECT_CONTAINER");
    if (route && expected) {
        NSURLQueryItem *container = [NSURLComponents componentsWithURL:route resolvingAgainstBaseURL:NO].queryItems.lastObject;
        return @([container.name isEqual:@"container-folder-name"] &&
                 [container.value isEqual:[NSString stringWithUTF8String:expected]]);
    }
    return @(route != nil);
}

+ (void)lcManagerLaunchInModeV1:(NSData *)request completion:(void (^)(NSDictionary *))completion {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    NSDictionary *fields = [NSJSONSerialization JSONObjectWithData:request options:0 error:NULL];
    if (!path || !fixtureProtectionSession || ![fields[@"expectedLocked"] isEqual:@YES] ||
        CFGetTypeID((__bridge CFTypeRef)(fields[@"multitaskOverride"] ?: NSNull.null)) != CFBooleanGetTypeID()) {
        completion(@{@"state": @"failed"});
        return;
    }
    NSString *record = [[NSString stringWithUTF8String:path] stringByAppendingPathComponent:@"protected-launch-mode.txt"];
    BOOL saved = [[fields[@"multitaskOverride"] stringValue] writeToFile:record atomically:YES
                                                               encoding:NSUTF8StringEncoding error:NULL];
    completion(@{@"state": saved ? @"classic" : @"failed"});
}

+ (void)lcManagerLaunchWithProgressV1:(NSData *)request progress:(void (^)(double))progress
                          completion:(void (^)(NSDictionary *))completion {
    if (!getenv("LCM_BRIDGE_SIGNING_PROGRESS")) {
        NSDictionary *fields = [NSJSONSerialization JSONObjectWithData:request options:0 error:NULL];
        if (fields[@"multitaskOverride"] && [fields[@"expectedLocked"] isEqual:@YES]) {
            [self lcManagerLaunchInModeV1:request completion:completion];
        } else {
            completion(@{@"state": @"classic"});
        }
        return;
    }
    progress(0.42);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        completion(@{@"state": @"opened"});
    });
}

+ (NSDictionary *)lcManagerDataManagementFoldersV1:(__unused NSData *)request {
    const char *fixture = getenv("LCM_BRIDGE_FIXTURE");
    if (!fixture) {
        return nil;
    }
    NSString *root = [[NSString stringWithUTF8String:fixture] stringByAppendingPathComponent:@"Folders"];
    NSURL *bundle = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"LiveContainer #1.app"]];
    return LCMDataManagementFolders([root stringByAppendingPathComponent:@"Home"],
                                    [root stringByAppendingPathComponent:@"Group"], bundle);
}

+ (NSNumber *)lcManagerSwitchProtectedGuestV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path || !fixtureProtectionSession) {
        return @NO;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    NSURL *route = LCMGuestLaunchURLWithProtection(request, [root stringByAppendingPathComponent:@"Home"],
                                                  [root stringByAppendingPathComponent:@"Group"],
                                                  @"livecontainer", YES, YES);
    NSString *record = [root stringByAppendingPathComponent:@"protected-launch.txt"];
    return @(route && [route.absoluteString writeToFile:record atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
}

+ (NSNumber *)lcManagerLocalInstallV1:(NSData *)data {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (!path || ![request isKindOfClass:NSDictionary.class]) {
        return @NO;
    }
    if ([request[@"operation"] isEqual:@"capabilities"]) {
        return @YES;
    }
    if ([request[@"operation"] isEqual:@"stage"]) {
        NSString *root = [NSString stringWithUTF8String:path];
        NSString *suite = [@"LCM.LocalInstall." stringByAppendingString:root.stringByDeletingLastPathComponent.lastPathComponent];
        return @(LCMStageManagerInstall([[NSUserDefaults alloc] initWithSuiteName:suite], request,
                                        [root stringByAppendingPathComponent:@"Home"]));
    }
    return @NO;
}

+ (NSData *)lcManagerWorkspaceV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    NSString *suite = [@"LCM.Workspace." stringByAppendingString:root.stringByDeletingLastPathComponent.lastPathComponent];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:[suite stringByAppendingString:@".Shared"]];
    return LCMWorkspaceRequest(request, defaults, shared, [root stringByAppendingPathComponent:@"Home"], YES,
                               [root stringByAppendingPathComponent:@"Group"], fixtureProtectionSettingsAuthorized);
}

+ (NSDictionary *)lcManagerDataCleanupV1:(NSData *)request {
    const char *fixture = getenv("LCM_BRIDGE_FIXTURE");
    if (!fixture) {
        return nil;
    }
    NSString *base = [[NSString stringWithUTF8String:fixture] stringByAppendingPathComponent:@"Bulk"];
    NSString *home = [base stringByAppendingPathComponent:@"Home"];
    return LCMCleanupUnusedRequest(request, home, [base stringByAppendingPathComponent:@"Group"],
                                   [home stringByAppendingPathComponent:@"tmp"], YES, YES, ^BOOL(NSString *name) {
        return [name isEqual:@"ActiveData"];
    }, ^BOOL(__unused NSString *name) {
        return YES;
    });
}

+ (NSDictionary *)lcManagerMoveDanglingFoldersV1:(NSData *)request {
    const char *fixture = getenv("LCM_BRIDGE_FIXTURE");
    if (!fixture) {
        return nil;
    }
    NSString *base = [[NSString stringWithUTF8String:fixture] stringByAppendingPathComponent:@"Migration"];
    return LCMMoveDanglingFoldersRequest(request, [base stringByAppendingPathComponent:@"Home"],
                                         [base stringByAppendingPathComponent:@"Group"], YES, ^BOOL(NSString *name) {
        return [name isEqual:@"Active"];
    });
}

+ (NSDictionary *)lcManagerAppStorageV1:(NSData *)request {
    const char *fixture = getenv("LCM_BRIDGE_FIXTURE");
    if (!fixture) return nil;
    id fields = [NSJSONSerialization JSONObjectWithData:request options:0 error:NULL];
    if (![fields isKindOfClass:NSDictionary.class]) return nil;
    if ([fields[@"operation"] isEqual:@"capabilities"]) {
        return @{@"toPrivate": @YES, @"toShared": @YES, @"protectedMove": @YES};
    }
    if (![fields[@"operation"] isEqual:@"move"] || ![fields[@"directory"] isEqual:@"Storage Fixture.app"]) return nil;
    BOOL protectedApp = fields[@"expectedLocked"] || fields[@"expectedHidden"];
    if (protectedApp && !fixtureProtectionSession) return nil;
    NSString *base = [NSString stringWithUTF8String:fixture];
    NSString *state = LCMMigrateAppCopy(fields, [base stringByAppendingPathComponent:@"Home"],
                                      [base stringByAppendingPathComponent:@"Group"], protectedApp, ^BOOL(__unused NSString *folder) {
        return NO;
    }, ^NSString *(NSArray<NSURL *> *sources, NSArray<NSURL *> *destinations) {
        if (sources.count != 1 || destinations.count != 1) return @"failed";
        return [NSFileManager.defaultManager moveItemAtURL:sources.firstObject toURL:destinations.firstObject
                                                    error:NULL] ? @"moved" : @"failed";
    });
    return @{@"state": state};
}

+ (NSNumber *)lcManagerCanSignTweaksV1:(__unused NSData *)request {
    return @(getenv("LCM_TEST_TWEAK_SIGNING") != NULL);
}

+ (void)lcManagerSignTweaksV1:(NSData *)request completion:(void (^)(NSString *))completion {
    const char *fixture = getenv("LCM_BRIDGE_FIXTURE");
    const char *result = getenv("LCM_TEST_TWEAK_SIGNING");
    if (!fixture || !result) {
        completion(@"unavailable");
        return;
    }
    NSString *home = [[NSString stringWithUTF8String:fixture] stringByAppendingPathComponent:@"Home"];
    if (!LCMWorkspaceSigningFolder(request, home)) {
        completion(@"failed");
        return;
    }
    NSString *status = [NSString stringWithUTF8String:result];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        completion(status);
    });
}

+ (NSData *)lcManagerAppIconV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    return LCMAppIconRequest(request, [root stringByAppendingPathComponent:@"Home"],
                            [root stringByAppendingPathComponent:@"Group"], nil);
}

+ (NSData *)lcManagerProtectedAppIconV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    return LCMAppIconRequestWithProtection(request, [root stringByAppendingPathComponent:@"Home"],
                                           [root stringByAppendingPathComponent:@"Group"], nil, YES,
                                           NSThread.isMainThread && fixtureProtectionSession);
}

+ (NSData *)lcManagerMultitaskSettingsV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    NSString *fixture = root.stringByDeletingLastPathComponent.lastPathComponent;
    NSUserDefaults *host = [[NSUserDefaults alloc] initWithSuiteName:[@"LCM.Multitask.Host." stringByAppendingString:fixture]];
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:[@"LCM.Multitask.Shared." stringByAppendingString:fixture]];
    return LCMMultitaskSettingsRequest(request, host, shared);
}

+ (NSDictionary *)lcManagerResolveRedirectedURLV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) return nil;
    NSString *root = [NSString stringWithUTF8String:path];
    NSString *fixture = root.stringByDeletingLastPathComponent.lastPathComponent;
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:[@"LCM.Multitask.Shared." stringByAppendingString:fixture]];
    NSDictionary *fields = [NSJSONSerialization JSONObjectWithData:request options:0 error:NULL];
    return LCMRedirectedApp(fields[@"url"], [root stringByAppendingPathComponent:@"Home"],
                            [root stringByAppendingPathComponent:@"Group"], shared, fixtureProtectionSession);
}

+ (void)lcManagerProtectedAppsV1:(NSData *)data completion:(void (^)(NSData *))completion {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (!path || ![request isKindOfClass:NSDictionary.class]) {
        completion(nil);
        return;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    if (![request[@"operation"] isEqual:@"listActive"]) {
        fixtureProtectionSession = ![request[@"operation"] isEqual:@"close"];
    }
    NSData *result = LCMProtectedAppsRequest(request, fixtureProtectionSession, [root stringByAppendingPathComponent:@"Home"],
                                            [root stringByAppendingPathComponent:@"Group"], nil);
    if (result && ([request[@"operation"] isEqual:@"list"] || [request[@"operation"] isEqual:@"unlock"])) {
        static dispatch_once_t observer;
        dispatch_once(&observer, ^{
            [NSNotificationCenter.defaultCenter addObserverForName:@"UIApplicationDidEnterBackgroundNotification"
                                                            object:nil queue:NSOperationQueue.mainQueue
                                                        usingBlock:^(__unused NSNotification *notification) {
                fixtureProtectionSession = NO;
                fixtureProtectionSettingsAuthorized = NO;
            }];
        });
        fixtureProtectionSettingsAuthorized = YES;
    }
    completion(result);
}

+ (NSData *)lcManagerProtectedLaunchPreferencesV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path || !fixtureProtectionSession) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    return LCMLaunchPreferencesRequest(request, [root stringByAppendingPathComponent:@"Home"],
                                       [root stringByAppendingPathComponent:@"Group"], YES, YES, nil);
}

+ (NSData *)lcManagerLaunchPreferencesV1:(NSData *)request {
    const char *fixture = getenv("LCM_COMPATIBILITY_FIXTURE");
    if (!fixture) return nil;
    NSString *root = [NSString stringWithUTF8String:fixture];
    return LCMLaunchPreferencesRequest(request, [root stringByAppendingPathComponent:@"Home"],
                                       [root stringByAppendingPathComponent:@"Group"], YES, NO, nil);
}

+ (NSDictionary *)lcManagerAppCompatibilityV1:(NSData *)request {
    const char *fixture = getenv("LCM_COMPATIBILITY_FIXTURE");
    if (!fixture) return nil;
    id fields = [NSJSONSerialization JSONObjectWithData:request options:0 error:NULL];
    if (![fields isKindOfClass:NSDictionary.class]) return nil;
    NSString *root = [NSString stringWithUTF8String:fixture];
    BOOL protectedApp = fixtureProtectionSession && [fields[@"expectedLocked"] isEqual:@YES];
    return LCMAppCompatibilityRequest(fields, [root stringByAppendingPathComponent:@"Home"],
        [root stringByAppendingPathComponent:@"Group"], YES, protectedApp, @"test.host",
        ^NSNumber *(__unused NSURL *url, __unused BOOL is32Bit) { return @0x1a0000; });
}

+ (NSDictionary *)lcManagerAppSigningStateV1:(NSData *)data {
    const char *fixture = getenv("LCM_FORCE_SIGN_FIXTURE");
    if (!fixture) return nil;
    id fields = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![fields isKindOfClass:NSDictionary.class]) return nil;
    NSString *home = [[NSString stringWithUTF8String:fixture] stringByAppendingPathComponent:@"Home"];
    return LCMAppSigningTarget(fields, home, nil, YES, NO, ^BOOL(__unused NSString *name) { return NO; }, NULL);
}

+ (void)lcManagerForceSignV1:(NSData *)data progress:(void (^)(double))progress completion:(void (^)(NSString *))completion {
    NSDictionary *state = [self lcManagerAppSigningStateV1:data];
    NSDictionary *fields = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![state[@"requiresConfirmation"] isEqual:fields[@"confirmedUnsigned"]]) {
        completion(@"changed");
        return;
    }
    progress(0.42);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        completion(@"skipped");
    });
}

+ (NSData *)lcManagerAppSettingsV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    return LCMAppSettingsRequest(request, [root stringByAppendingPathComponent:@"Home"],
                                [root stringByAppendingPathComponent:@"Group"], YES, ^BOOL(NSString *folder) {
        return [folder isEqual:@"in-use"];
    }, nil);
}
@end
