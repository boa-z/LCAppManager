#include "LCManagerHostBridge.inc"
#include <stdlib.h>

@interface NSUserDefaults (LCManagerSimulatorCatalog)
+ (NSData *)lcVisibleAppCatalogV1;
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
@end
