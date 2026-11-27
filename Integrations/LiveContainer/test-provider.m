#include "LCManagerHostBridge.inc"
#include "LCManagerWorkspace.inc"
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

static id Workspace(NSString *request, NSUserDefaults *defaults, NSURL *home, BOOL primary) {
    NSData *response = LCMWorkspaceRequest([request dataUsingEncoding:NSUTF8StringEncoding],
                                            defaults, home.path, primary);
    return response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL] : nil;
}

static void TestWorkspace(NSUserDefaults *defaults, NSURL *home) {
    NSURL *tweaks = [home URLByAppendingPathComponent:@"Documents/Tweaks" isDirectory:YES];
    NSFileManager *files = NSFileManager.defaultManager;
    Check([files createDirectoryAtURL:tweaks withIntermediateDirectories:YES attributes:nil error:NULL],
          @"Could not create workspace fixtures");
    Check([files createSymbolicLinkAtURL:[tweaks URLByAppendingPathComponent:@"Escape"]
                   withDestinationURL:home error:NULL], @"Could not create a test symlink");
    NSString *setPreference = @"{\"operation\":\"setPreference\",\"preference\":\"switchWithoutAsking\",\"value\":true}";
    Check([Workspace(setPreference, defaults, home, YES)[@"switchWithoutAsking"] boolValue] &&
          [defaults boolForKey:@"LCSwitchAppWithoutAsking"], @"Preference did not update Host defaults");
    Check(Workspace(@"{\"operation\":\"setPreference\",\"preference\":\"LCStrictHiding\",\"value\":false}",
                    defaults, home, YES) == nil, @"An unmanaged preference was accepted");
    Check(Workspace(@"{\"operation\":\"setPreference\",\"preference\":\"switchWithoutAsking\",\"value\":1}",
                    defaults, home, YES) == nil, @"A number was accepted as a boolean");
    NSString *makeFolder = @"{\"operation\":\"createTweakFolder\",\"path\":[],\"name\":\"Sample\"}";
    Check(Workspace(makeFolder, defaults, home, NO) == nil, @"Secondary instance modified Tweaks");
    Check(Workspace(makeFolder, defaults, home, YES) != nil, @"Could not create a tweak folder");
    Check(Workspace(makeFolder, defaults, home, YES) == nil, @"Duplicate folder accepted");
    NSString *rename = @"{\"operation\":\"renameTweak\",\"path\":[],\"name\":\"Sample\",\"newName\":\"Guest Tweaks\"}";
    Check(Workspace(rename, defaults, home, YES) != nil, @"Could not rename a tweak folder");
    NSString *disable = @"{\"operation\":\"setTweakEnabled\",\"path\":[],\"name\":\"Guest Tweaks\",\"value\":false}";
    Check(Workspace(disable, defaults, home, YES) != nil, @"Could not disable a tweak folder");
    NSArray *items = Workspace(@"{\"operation\":\"listTweaks\",\"path\":[]}", defaults, home, YES);
    Check(items.count == 1 && [items.firstObject[@"id"] isEqual:@"Guest Tweaks.disabled"] &&
          ![items.firstObject[@"enabled"] boolValue], @"Wrong workspace entries after mutation");
    Check(Workspace(@"{\"operation\":\"listTweaks\",\"path\":[\"Escape\"]}", defaults, home, YES) == nil &&
          Workspace(@"{\"operation\":\"listTweaks\",\"path\":[\"..\"]}", defaults, home, YES) == nil,
          @"Workspace path escaped the tweak root");
    Check(Workspace(@"{\"operation\":\"createTweakFolder\",\"path\":[\"Guest Tweaks.disabled\"],\"name\":\"Nested\"}",
                    defaults, home, YES) != nil, @"Could not create a nested tweak folder");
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
        NSString *suite = [@"LCManagerBridgeFixture." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        NSData *locked = [@"{\"kind\":\"launch\",\"scope\":\"shared\",\"directory\":\"Locked.app\",\"bundleIdentifier\":\"test.reader\"}"
                          dataUsingEncoding:NSUTF8StringEncoding];
        NSData *visible = [@"{\"kind\":\"launch\",\"scope\":\"shared\",\"directory\":\"Reader.app\",\"bundleIdentifier\":\"test.reader\"}"
                           dataUsingEncoding:NSUTF8StringEncoding];
        NSData *insecure = [@"{\"kind\":\"install\",\"url\":\"http://example.com/app.ipa\"}" dataUsingEncoding:NSUTF8StringEncoding];
        NSData *install = [@"{\"kind\":\"install\",\"url\":\"https://example.com/app.ipa\"}" dataUsingEncoding:NSUTF8StringEncoding];
        Check(!LCMQueueManagerRequest(defaults, locked, home.path, group.path), @"Locked app request accepted");
        Check(!LCMQueueManagerRequest(defaults, insecure, home.path, group.path), @"Insecure install request accepted");
        Check(LCMQueueManagerRequest(defaults, visible, home.path, group.path), @"Visible launch request rejected");
        NSDictionary *pending = [defaults dictionaryForKey:@"LCManagerPendingRequestV1"];
        Check([pending[@"scope"] isEqual:@"shared"], @"Launch request lost storage scope");
        Check(!LCMQueueManagerRequest(defaults, install, home.path, group.path), @"Unconsumed request overwritten");
        [defaults setObject:@{@"issuedAt": [NSDate dateWithTimeIntervalSinceNow:-601]} forKey:@"LCManagerPendingRequestV1"];
        Check(LCMQueueManagerRequest(defaults, install, home.path, group.path), @"Expired slot did not accept a new request");
        Check(LCMGuestSwitchURL(visible, home.path, group.path, @"livecontainer2") == nil,
              @"An ambiguous shared folder name was routed");
        Check(LCMGuestSwitchURL(locked, home.path, group.path, @"livecontainer2") == nil,
              @"A locked target was routed");
        MakeApp(privateRoot, @"Launch & Read", @{
            @"LCPatchRevision": @6, @"LCDataUUID": @"daily",
            @"LCContainers": @[@{@"folderName": @"daily", @"name": @"Daily"},
                               @{@"folderName": @"sandbox", @"name": @"Sandbox",
                                 @"bookmarkData": [@"private" dataUsingEncoding:NSUTF8StringEncoding]},
                               @{@"folderName": @"../outside", @"name": @"Invalid"}]
        });
        NSData *unique = [@"{\"scope\":\"private\",\"directory\":\"Launch & Read.app\",\"bundleIdentifier\":\"test.reader\"}"
                          dataUsingEncoding:NSUTF8StringEncoding];
        NSURL *route = LCMGuestSwitchURL(unique, home.path, group.path, @"livecontainer2");
        NSURLComponents *parts = [NSURLComponents componentsWithURL:route resolvingAgainstBaseURL:NO];
        Check([parts.scheme isEqual:@"livecontainer2"] && [parts.host isEqual:@"livecontainer-launch"] &&
              parts.queryItems.count == 1 && [parts.queryItems.firstObject.name isEqual:@"bundle-name"] &&
              [parts.queryItems.firstObject.value isEqual:@"Launch & Read.app"], @"Wrong native Guest switch route");
        NSData *selectedContainer = [@"{\"scope\":\"private\",\"directory\":\"Launch & Read.app\",\"bundleIdentifier\":\"test.reader\",\"container\":\"sandbox\"}"
                                      dataUsingEncoding:NSUTF8StringEncoding];
        NSData *invalidContainer = [@"{\"scope\":\"private\",\"directory\":\"Launch & Read.app\",\"bundleIdentifier\":\"test.reader\",\"container\":\"../outside\"}"
                                    dataUsingEncoding:NSUTF8StringEncoding];
        NSURL *selectedRoute = LCMGuestSwitchURL(selectedContainer, home.path, group.path, @"livecontainer2");
        NSURLQueryItem *container = [NSURLComponents componentsWithURL:selectedRoute resolvingAgainstBaseURL:NO].queryItems.lastObject;
        Check([container.name isEqual:@"container-folder-name"] && [container.value isEqual:@"sandbox"],
              @"Validated container was not carried into the native switch");
        Check(LCMGuestSwitchURL(invalidContainer, home.path, group.path, @"livecontainer2") == nil,
              @"Invalid container was routed");
        NSString *catalogText = [[NSString alloc] initWithData:LCMVisibleAppCatalog(home.path, group.path)
                                                     encoding:NSUTF8StringEncoding];
        Check([catalogText containsString:@"\"defaultContainerID\":\"daily\""] &&
              ![catalogText containsString:@"bookmarkData"] && ![catalogText containsString:@"Invalid"],
              @"Catalog omitted the default container or exposed private metadata");
        TestWorkspace(defaults, home);
        [defaults removePersistentDomainForName:suite];
        [NSFileHandle.fileHandleWithStandardOutput writeData:result];
    }
}
