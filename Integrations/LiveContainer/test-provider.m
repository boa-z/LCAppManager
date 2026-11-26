#include "LCManagerHostBridge.inc"
#include <stdlib.h>

static void Check(BOOL condition, NSString *message) {
    if (!condition) {
        [NSFileHandle.fileHandleWithStandardError writeData:
            [[message stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
        exit(EXIT_FAILURE);
    }
}

static void MakeApp(NSURL *root, NSString *name, NSDictionary *metadata) {
    NSURL *app = [root URLByAppendingPathComponent:[name stringByAppendingString:@".app"] isDirectory:YES];
    Check([NSFileManager.defaultManager createDirectoryAtURL:app withIntermediateDirectories:YES attributes:nil error:NULL],
          @"Could not create fixture");
    NSDictionary *info = @{@"CFBundleName": name, @"CFBundleIdentifier": @"test.reader", @"CFBundleVersion": @"2"};
    Check([info writeToURL:[app URLByAppendingPathComponent:@"Info.plist"] error:NULL], @"Could not write fixture Info.plist");
    if (metadata) {
        Check([metadata writeToURL:[app URLByAppendingPathComponent:@"LCAppInfo.plist"] error:NULL], @"Could not write fixture metadata");
    }
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        Check(argc == 2, @"Pass a disposable fixture directory");
        NSURL *base = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
        NSURL *home = [base URLByAppendingPathComponent:@"Home" isDirectory:YES];
        NSURL *group = [base URLByAppendingPathComponent:@"Group" isDirectory:YES];
        NSURL *privateRoot = [home URLByAppendingPathComponent:@"Documents/Applications" isDirectory:YES];
        NSURL *sharedRoot = [group URLByAppendingPathComponent:@"LiveContainer/Applications" isDirectory:YES];
        MakeApp(privateRoot, @"Reader", @{@"LCPatchRevision": @6});
        MakeApp(sharedRoot, @"Reader", @{@"LCPatchRevision": @6, @"isLocked": @NO, @"isHidden": @NO});
        MakeApp(privateRoot, @"Hidden", @{@"LCPatchRevision": @6, @"isHidden": @YES});
        MakeApp(sharedRoot, @"Locked", @{@"LCPatchRevision": @6, @"isLocked": @YES});
        MakeApp(privateRoot, @"Malformed", @{@"LCPatchRevision": @6, @"isHidden": @"false"});
        MakeApp(sharedRoot, @"Unknown", nil);
        Check([NSFileManager.defaultManager createSymbolicLinkAtURL:[privateRoot URLByAppendingPathComponent:@"Alias.app"]
                                                withDestinationURL:[sharedRoot URLByAppendingPathComponent:@"Reader.app"]
                                                             error:NULL], @"Could not link fixture");

        NSData *result = LCMVisibleAppCatalog(home.path, group.path);
        Check(result != nil, @"Catalog unavailable");
        NSDictionary *catalog = [NSJSONSerialization JSONObjectWithData:result options:0 error:NULL];
        NSArray *entries = catalog[@"apps"];
        Check([catalog[@"version"] isEqual:@1] && entries.count == 2, @"Unexpected catalog schema or count");
        for (NSDictionary *entry in entries) {
            Check([entry[@"directory"] isEqual:@"Reader.app"], @"Unexpected entry exported");
        }
        Check([[NSSet setWithArray:[entries valueForKey:@"scope"]] isEqual:[NSSet setWithArray:@[@"private", @"shared"]]],
              @"Wrong scopes exported");
        Check(LCMVisibleAppCatalog([base.path stringByAppendingString:@"/missing"], group.path) == nil,
              @"Missing private root advertised a catalog");
        [NSFileHandle.fileHandleWithStandardOutput writeData:result];
    }
}
