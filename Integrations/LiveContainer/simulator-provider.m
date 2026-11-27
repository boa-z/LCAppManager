#include "LCManagerHostBridge.inc"
#include "LCManagerWorkspace.inc"
#include <stdlib.h>

@interface NSUserDefaults (LCManagerSimulatorCatalog)
+ (NSData *)lcVisibleAppCatalogV1;
+ (NSNumber *)lcQueueManagerRequestV1:(NSData *)request;
+ (NSNumber *)lcSwitchManagerGuestV1:(NSData *)request;
+ (NSData *)lcManagerWorkspaceV1:(NSData *)request;
+ (NSData *)lcManagerAppIconV1:(NSData *)request;
+ (NSData *)lcManagerAppSettingsV1:(NSData *)request;
@end

@implementation NSUserDefaults (LCManagerSimulatorCatalog)
+ (NSData *)lcVisibleAppCatalogV1 {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    return LCMVisibleAppCatalog([root stringByAppendingPathComponent:@"Home"],
                                [root stringByAppendingPathComponent:@"Group"]);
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

+ (NSData *)lcManagerWorkspaceV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    NSString *suite = [@"LCM.Workspace." stringByAppendingString:root.stringByDeletingLastPathComponent.lastPathComponent];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    return LCMWorkspaceRequest(request, defaults, [root stringByAppendingPathComponent:@"Home"], YES);
}

+ (NSData *)lcManagerAppIconV1:(NSData *)request {
    const char *path = getenv("LCM_BRIDGE_FIXTURE");
    if (!path) {
        return nil;
    }
    NSString *root = [NSString stringWithUTF8String:path];
    return LCMAppIconRequest(request, [root stringByAppendingPathComponent:@"Home"],
                            [root stringByAppendingPathComponent:@"Group"]);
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
    });
}
@end
