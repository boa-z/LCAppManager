#include "LCManagerHostBridge.inc"
#include "LCManagerHomeScreen.inc"
#include "LCManagerLaunchPreferences.inc"
#include "LCManagerJITScript.inc"
#include "LCManagerAppCompatibility.inc"
#include "LCManagerUninstall.inc"
#include "LCManagerWorkspace.inc"
#include "LCManagerDeveloperTools.inc"
#include "LCManagerAppSigning.inc"
#include "LCManagerDataMigration.inc"
#include "LCManagerProtection.inc"
#include "LCManagerDataFolders.inc"
#include "LCManagerKeychain.inc"
#include "LCManagerStartup.inc"
#include "LCManagerStorage.inc"
#include "LCManagerStoreSigning.inc"
#include "LCManagerSources.inc"
#include <stdlib.h>

static void Check(BOOL condition, NSString *message) {
    if (!condition) {
        [NSFileHandle.fileHandleWithStandardError writeData:
            [[message stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
        exit(EXIT_FAILURE);
    }
}

static void TestSourceSubscriptions(void) {
    NSString *suite = [@"com.boa-z.LCAppManager.source-test." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    NSString *key = @"LCAltStoreSourceURLs";
    NSArray *original = @[@"https://Example.invalid:443/feed#stock", @"file:///local-source.json", @"http://legacy.invalid/"];
    [defaults setObject:original forKey:key];
    NSDictionary *(^edit)(NSString *, NSArray *) = ^NSDictionary *(NSString *operation, NSArray *urls) {
        NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"operation": operation, @"urls": urls} options:0 error:NULL];
        NSData *response = LCMSourceSubscriptions(defaults, data);
        return response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL] : nil;
    };
    NSString *stock = @"https://example.invalid/feed";
    NSString *legacy = @"https://guest.invalid/feed";
    NSString *addition = @"https://new.invalid/feed";
    Check([edit(@"read", @[])[@"urls"] isEqual:@[stock]] && [[defaults arrayForKey:key] isEqual:original],
          @"Native source read modified storage or exposed unsupported subscriptions");
    Check([edit(@"migrate", @[stock, legacy])[@"urls"] isEqual:(@[stock, legacy])] &&
          [[defaults arrayForKey:key] isEqual:[original arrayByAddingObject:legacy]],
          @"Source migration lost order or duplicated the stock source");
    Check([edit(@"add", @[addition])[@"changed"] boolValue] &&
          ![edit(@"add", @[addition])[@"changed"] boolValue] &&
          !edit(@"add", @[@"https://user:password@example.invalid/feed"]),
          @"Source add did not reject duplicates or credentialed URLs");
    Check([edit(@"remove", @[legacy])[@"urls"] isEqual:(@[stock, addition])] &&
          [edit(@"migrate", @[legacy])[@"urls"] isEqual:(@[stock, addition])],
          @"Source migration resurrected a removed subscription");
    Check([edit(@"remove", @[stock])[@"urls"] isEqual:@[addition]] &&
          [[defaults arrayForKey:key] isEqual:(@[original[1], original[2], addition])],
          @"Removing a normalized source affected unrelated native subscriptions");
    [defaults removePersistentDomainForName:suite];
}

static void TestStoreCertificateRoutes(void) {
    NSString *identifier = NSUUID.UUID.UUIDString;
    NSDictionary *pending = @{@"id": identifier, @"expires": @200};
    for (NSString *scheme in @[@"sidestore", @"altstore-classic"]) {
        NSURL *url = LCMStoreCertificateURL(scheme, identifier);
        NSURLComponents *route = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        NSURLQueryItem *template = route.queryItems.firstObject;
        Check([route.scheme isEqual:scheme] && [route.host isEqual:@"certificate"] &&
              [template.name isEqual:@"callback_template"] &&
              [template.value isEqual:[@"livecontainer://certificate?cert=$(BASE64_CERT)&password=$(PASSWORD)&request="
                                       stringByAppendingString:identifier]], @"Store callback template changed");
    }
    Check([LCMCertificateStoreScheme(0) isEqual:@"sidestore"] &&
          [LCMCertificateStoreScheme(1) isEqual:@"altstore-classic"] &&
          !LCMCertificateStoreScheme(2), @"Unsupported store can request a certificate");
    NSURLComponents *callback = [NSURLComponents componentsWithString:@"livecontainer://certificate"];
    NSURLQueryItem *request = [NSURLQueryItem queryItemWithName:@"request" value:identifier];
    NSURLQueryItem *certificate = [NSURLQueryItem queryItemWithName:@"cert" value:@"+%2F8%3D"];
    NSURLQueryItem *password = [NSURLQueryItem queryItemWithName:@"password" value:@"p+%&?= 密码"];
    callback.queryItems = @[request, certificate, password];
    NSDictionary *result = LCMStoreCertificateFields(callback.URL, pending, 100);
    Check([result[@"certificate"] isEqual:[[NSData alloc] initWithBase64EncodedString:@"+/8=" options:0]] &&
          [result[@"password"] isEqual:password.value], @"Store callback lost percent-encoded data");
    Check(!LCMStoreCertificateFields(callback.URL, nil, 100) &&
          !LCMStoreCertificateFields(callback.URL, pending, 200) &&
          !LCMStoreCertificateFields(callback.URL, @{@"id": @"another", @"expires": @200}, 100),
          @"Unexpected or expired store callback was accepted");
    callback.queryItems = @[request, certificate, password, password];
    Check(!LCMStoreCertificateFields(callback.URL, pending, 100), @"Ambiguous store callback was accepted");
    callback.queryItems = @[request, certificate, [NSURLQueryItem queryItemWithName:@"password" value:@""]];
    Check([LCMStoreCertificateFields(callback.URL, pending, 100)[@"password"] isEqual:@""],
          @"Empty store certificate password was dropped");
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

static void TestClassicGuestEntry(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"ClassicEntry"];
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSURL *bundle = [root URLByAppendingPathComponent:@"Reader.app"];
    NSURL *metadataURL = [bundle URLByAppendingPathComponent:@"LCAppInfo.plist"];
    NSDictionary *original = @{@"LCPatchRevision": @7, @"remark": @"Keep", @"LCDataUUID": @"local"};
    MakeApp(root, @"Reader", original);
    NSDate *opened = [NSDate dateWithTimeIntervalSince1970:1700000000];
    Check(LCMRecordClassicGuestEntry(bundle.path, original, opened), @"Could not record classic Guest entry");
    NSMutableDictionary *expected = [original mutableCopy];
    expected[@"lastLaunched"] = opened;
    NSDictionary *catalog = [NSJSONSerialization JSONObjectWithData:LCMAppCatalog(home.path, nil, LCMCatalogVisible)
                                                           options:0 error:NULL];
    Check([catalog[@"apps"] count] == 1 && [catalog[@"apps"][0][@"lastLaunched"] isEqual:@1700000000],
          @"The catalog did not publish the classic launch date");
    Check(!LCMRecordClassicGuestEntry(bundle.path, original, NSDate.now) &&
          [[NSDictionary dictionaryWithContentsOfURL:metadataURL] isEqual:expected],
          @"Recording a classic launch overwrote changed metadata");
    NSURL *alias = [root URLByAppendingPathComponent:@"Alias.app"];
    Check(symlink(bundle.fileSystemRepresentation, alias.fileSystemRepresentation) == 0 &&
          !LCMRecordClassicGuestEntry(alias.path, expected, NSDate.now), @"Launch recording followed a bundle symlink");
}

static void TestJITScript(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"JITScript"];
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSURL *metadata = [root URLByAppendingPathComponent:@"JIT.app/LCAppInfo.plist"];
    MakeApp(root, @"JIT", @{@"LCPatchRevision": @7, @"isJITNeeded": @YES, @"remark": @"preserved"});
    NSMutableDictionary *request = [@{@"operation": @"read", @"scope": @"private", @"directory": @"JIT.app",
                                      @"bundleIdentifier": @"test.reader"} mutableCopy];
    NSDictionary *(^send)(BOOL) = ^NSDictionary *(BOOL protectedSession) {
        return LCMJITScriptRequest(request, home.path, nil, YES, protectedSession);
    };
    Check([send(NO) isEqual:@{@"loaded": @NO, @"revision": @""}], @"Empty script state is incorrect");
    NSData *script = [@"console.log('fixture');\n" dataUsingEncoding:NSUTF8StringEncoding];
    request[@"operation"] = @"save";
    request[@"expected"] = @"";
    request[@"script"] = script;
    NSDictionary *saved = send(NO);
    NSDictionary *raw = [NSDictionary dictionaryWithContentsOfURL:metadata];
    Check([saved[@"loaded"] isEqual:@YES] && [saved count] == 2 &&
          [raw[@"jitLaunchScriptJs"] isEqual:[script base64EncodedStringWithOptions:0]] &&
          [raw[@"remark"] isEqual:@"preserved"], @"Script was not saved in native format");
    Check(!send(NO), @"A stale script revision was accepted");
    request[@"expected"] = saved[@"revision"];
    request[@"script"] = [NSMutableData dataWithLength:LCMJITScriptLimit + 1];
    Check(!send(NO), @"An oversized script was accepted");
    request[@"script"] = NSData.data;
    request[@"bundleIdentifier"] = @"test.wrong";
    Check(!send(NO), @"A wrong app identifier was accepted");
    request[@"bundleIdentifier"] = @"test.reader";
    NSMutableDictionary *locked = [raw mutableCopy];
    locked[@"isLocked"] = @YES;
    Check([locked writeToURL:metadata error:NULL], @"Could not lock JIT script fixture");
    request[@"expectedLocked"] = @YES;
    request[@"expectedHidden"] = @NO;
    Check(!send(NO) && [send(YES)[@"loaded"] isEqual:@NO] &&
          ![NSDictionary dictionaryWithContentsOfURL:metadata][@"jitLaunchScriptJs"],
          @"Protected script removal used the wrong authorization or failed to clear metadata");
}

static void TestExternalContainerBinding(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"ExternalBinding"];
    NSURL *apps = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSURL *bundle = [apps URLByAppendingPathComponent:@"Reader.app"];
    NSURL *external = [base URLByAppendingPathComponent:@"External Folder"];
    NSDictionary *original = @{@"LCPatchRevision": @7};
    MakeApp(apps, @"Reader", original);
    Check([NSFileManager.defaultManager createDirectoryAtURL:external withIntermediateDirectories:NO attributes:nil error:NULL],
          @"Could not create external folder fixture");
    int app = open(bundle.fileSystemRepresentation, O_DIRECTORY | O_RDONLY);
    int folder = open(external.fileSystemRepresentation, O_DIRECTORY | O_RDONLY);
    Check(app >= 0 && folder >= 0, @"Could not open external binding fixtures");
    NSData *bookmark = [@"fixture" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableArray *records = [NSMutableArray array];
    NSIndexSet *empty = NSIndexSet.indexSet;
    Check(LCMExternalFolderOverlapsManagedStorage(app, home.path, nil) &&
          !LCMExternalFolderOverlapsManagedStorage(folder, home.path, nil), @"Incorrect managed storage bounds");
    Check(!LCMWriteExternalBinding(app, folder, @{}, records, empty, @"External Folder", @"test.reader", bookmark) &&
          !LCMReadPlist(folder, "LCContainerInfo.plist"), @"A stale write left fresh external metadata behind");
    [records removeAllObjects];
    Check(LCMWriteExternalBinding(app, folder, original, records, empty, @"External Folder", @"test.reader", bookmark),
          @"Could not persist the external container binding");
    NSDictionary *saved = LCMReadPlist(app, "LCAppInfo.plist");
    NSDictionary *metadata = LCMReadPlist(folder, "LCContainerInfo.plist");
    NSInteger group = LCMKeychainGroup(metadata);
    Check([saved[@"LCDataUUID"] isEqual:@"External Folder"] && [records.firstObject[@"bookmarkData"] isEqual:bookmark] &&
          group >= 0 && [metadata[@"appIdentifier"] isEqual:@"test.reader"], @"External metadata differs from native format");
    Check(!LCMWriteExternalBinding(app, folder, saved, records, empty, @"Other", @"test.other", bookmark) &&
          !LCMWriteExternalBinding(app, folder, saved, records, [NSIndexSet indexSetWithIndex:group],
                                   @"Other", @"test.reader", bookmark), @"Incompatible external metadata was accepted");
    Check(!LCMBindExternalContainer(@{@"scope": @"private", @"value": external.path}, home.path, nil, YES, NO,
                                    ^BOOL(NSString *name) { return name.length == 0; },
                                    ^NSData *(NSURL *url) { return url.isFileURL ? bookmark : nil; }),
          @"External binding accepted a raw path");
    close(folder);
    close(app);
}

static void TestAppSigningTarget(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"ForceSign"];
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSURL *bundle = [root URLByAppendingPathComponent:@"Sign.app"];
    NSDictionary *metadata = @{@"LCPatchRevision": @7, @"dontSign": @YES, @"LCDataUUID": @"container"};
    MakeApp(root, @"Sign", metadata);
    NSURL *manifest = [bundle URLByAppendingPathComponent:@"Info.plist"];
    NSMutableDictionary *info = [[NSDictionary dictionaryWithContentsOfURL:manifest] mutableCopy];
    info[@"CFBundleExecutable"] = @"Binary";
    Check([info writeToURL:manifest error:NULL], @"Could not create signing manifest");
    NSURL *binary = [bundle URLByAppendingPathComponent:@"Binary"];
    Check([[@"fixture" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:binary atomically:YES],
          @"Could not create signing executable");
    NSMutableDictionary *request = [@{@"scope": @"private", @"directory": @"Sign.app",
                                      @"bundleIdentifier": @"test.reader"} mutableCopy];
    BOOL (^inUse)(NSString *) = ^BOOL(NSString *name) { return [name isEqual:@"container"]; };
    NSURL *found = nil;
    NSDictionary *state = LCMAppSigningTarget(request, home.path, nil, YES, NO, inUse, &found);
    Check([state[@"busy"] isEqual:@YES] && [state[@"requiresConfirmation"] isEqual:@YES] &&
          [found.lastPathComponent isEqual:@"Sign.app"], @"Signing lost busy or unsigned state");
    request[@"bundleIdentifier"] = @"test.other";
    Check(!LCMAppSigningTarget(request, home.path, nil, YES, NO, inUse, NULL), @"Wrong signing identity accepted");
    request[@"bundleIdentifier"] = @"test.reader";
    NSURL *settings = [bundle URLByAppendingPathComponent:@"LCAppInfo.plist"];
    NSMutableDictionary *locked = [metadata mutableCopy];
    locked[@"isLocked"] = @YES;
    Check([locked writeToURL:settings error:NULL], @"Could not lock signing fixture");
    request[@"expectedLocked"] = @YES;
    request[@"expectedHidden"] = @NO;
    Check(!LCMAppSigningTarget(request, home.path, nil, YES, NO, inUse, NULL) &&
          LCMAppSigningTarget(request, home.path, nil, YES, YES, inUse, NULL), @"Signing bypassed protection");
    NSFileManager *files = NSFileManager.defaultManager;
    Check([files removeItemAtURL:binary error:NULL] &&
          [files createSymbolicLinkAtURL:binary withDestinationURL:manifest error:NULL] &&
          !LCMAppSigningTarget(request, home.path, nil, YES, YES, inUse, NULL), @"Signing accepted a symlink");
}

static void TestAppCompatibility(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Compatibility/Home"];
    NSURL *group = [base URLByAppendingPathComponent:@"Compatibility/Group"];
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSURL *bundle = [root URLByAppendingPathComponent:@"Compatibility.app"];
    NSURL *manifest = [bundle URLByAppendingPathComponent:@"Info.plist"];
    NSURL *settings = [bundle URLByAppendingPathComponent:@"LCAppInfo.plist"];
    MakeApp(root, @"Compatibility", @{@"LCPatchRevision": @7, @"remark": @"Keep"});
    NSMutableDictionary *info = [[NSDictionary dictionaryWithContentsOfURL:manifest] mutableCopy];
    info[@"CFBundleExecutable"] = @"Executable";
    Check([info writeToURL:manifest error:NULL], @"Could not prepare compatibility manifest");
    NSURL *binary = [bundle URLByAppendingPathComponent:@"Executable"];
    Check([[NSData data] writeToURL:binary atomically:YES], @"Could not prepare compatibility executable");
    LCMSDKVersionProbe probe = ^NSNumber *(NSURL *url, BOOL is32Bit) {
        Check([url.lastPathComponent isEqual:@"Executable"] && !is32Bit, @"Incorrect SDK target");
        return @0x1a0000;
    };
    NSMutableDictionary *request = [@{@"operation": @"read", @"scope": @"private", @"directory": @"Compatibility.app",
                                      @"bundleIdentifier": @"test.reader"} mutableCopy];
    NSDictionary *(^send)(BOOL) = ^NSDictionary *(BOOL protectedSession) {
        return LCMAppCompatibilityRequest(request, home.path, group.path, YES,
                                          protectedSession, @"test.host", probe);
    };
    Check([send(NO) isEqual:@{@"useHostBundleID": @NO, @"spoofSDKVersion": @NO}], @"Incorrect compatibility defaults");
    request[@"operation"] = @"save";
    request[@"key"] = @"useHostBundleID";
    request[@"expected"] = @NO;
    request[@"value"] = @YES;
    Check([send(NO)[@"useHostBundleID"] isEqual:@YES] && !send(NO), @"Bundle ID edit failed or accepted a stale snapshot");
    Check([[NSDictionary dictionaryWithContentsOfURL:manifest][@"CFBundleIdentifier"] isEqual:@"test.host"] &&
          [[NSDictionary dictionaryWithContentsOfURL:settings][@"LCOrignalBundleIdentifier"] isEqual:@"test.reader"],
          @"Bundle ID edit did not preserve original identity");
    request[@"expected"] = @YES;
    request[@"value"] = @NO;
    Check([send(NO)[@"useHostBundleID"] isEqual:@NO] && [info isEqual:[NSDictionary dictionaryWithContentsOfURL:manifest]] &&
          ![NSDictionary dictionaryWithContentsOfURL:settings][@"LCOrignalBundleIdentifier"], @"Bundle ID did not restore");

    request[@"key"] = @"spoofSDKVersion";
    request[@"expected"] = @NO;
    request[@"value"] = @YES;
    Check([send(NO)[@"spoofSDKVersion"] isEqual:@YES] &&
          [[NSDictionary dictionaryWithContentsOfURL:settings][@"spoofSDKVersion"] isEqual:@0x1a0000],
          @"SDK version was not saved as its native value");
    NSMutableDictionary *protected = [[NSDictionary dictionaryWithContentsOfURL:settings] mutableCopy];
    protected[@"isLocked"] = @YES;
    Check([protected writeToURL:settings error:NULL], @"Could not lock compatibility fixture");
    request[@"expected"] = @YES;
    request[@"value"] = @NO;
    request[@"expectedLocked"] = @YES;
    request[@"expectedHidden"] = @NO;
    Check(!send(NO) && [send(YES)[@"spoofSDKVersion"] isEqual:@NO], @"SDK setting violated lock authorization");
    NSDictionary *final = [NSDictionary dictionaryWithContentsOfURL:settings];
    Check([final[@"spoofSDKVersion"] isEqual:@0] && [final[@"remark"] isEqual:@"Keep"],
          @"SDK reset changed unrelated metadata");
}

static void TestAppStorageMove(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"AppStorage/Home"];
    NSURL *group = [base URLByAppendingPathComponent:@"AppStorage/Group"];
    NSURL *privateRoot = [home URLByAppendingPathComponent:@"Documents"];
    NSURL *sharedRoot = [group URLByAppendingPathComponent:@"LiveContainer"];
    NSArray *localPaths = @[@"Applications/Storage Move.app", @"Data/Application/local", @"Tweaks/Reader Tweaks"];
    NSString *externalPath = @"Data/Application/external";
    NSDictionary *metadata = @{
        @"LCPatchRevision": @7, @"remark": @"Keep", @"LCTweakFolder": @"Reader Tweaks", @"LCDataUUID": @"local",
        @"LCContainers": @[@{@"folderName": @"local", @"name": @"Local"},
                           @{@"folderName": @"external", @"name": @"External", @"bookmarkData": [NSData data]}]
    };
    NSFileManager *files = NSFileManager.defaultManager;
    MakeApp([privateRoot URLByAppendingPathComponent:@"Applications"], @"Storage Move", metadata);
    for (NSString *path in @[localPaths[1], localPaths[2], externalPath]) {
        Check([files createDirectoryAtURL:[privateRoot URLByAppendingPathComponent:path]
             withIntermediateDirectories:YES attributes:nil error:NULL], @"Could not prepare app storage");
    }
    NSURL *conflict = [sharedRoot URLByAppendingPathComponent:localPaths[1]];
    Check([files createDirectoryAtURL:conflict withIntermediateDirectories:YES attributes:nil error:NULL],
          @"Could not prepare destination conflict");

    NSString *(^run)(NSString *, BOOL, NSArray *, NSDictionary *, BOOL) =
        ^NSString *(NSString *scope, BOOL inUse, NSArray *expected, NSDictionary *protection, BOOL authorized) {
        NSMutableDictionary *request = [@{@"scope": scope, @"directory": @"Storage Move.app",
            @"bundleIdentifier": @"test.reader", @"expectedContainers": expected} mutableCopy];
        if (protection) [request addEntriesFromDictionary:protection];
        return LCMMigrateAppCopy(request, home.path, group.path, authorized, ^BOOL(NSString *folder) {
            return inUse && [folder isEqual:@"local"];
        }, ^NSString *(NSArray<NSURL *> *sources, NSArray<NSURL *> *destinations) {
            Check(sources.count == localPaths.count && destinations.count == sources.count, @"Unexpected move plan");
            for (NSURL *destination in destinations) {
                if ([files fileExistsAtPath:destination.path]) return @"conflict";
            }
            for (NSUInteger index = 0; index < sources.count; index++) {
                Check([files moveItemAtURL:sources[index] toURL:destinations[index] error:NULL], @"Fixture move failed");
            }
            return @"moved";
        });
    };
    NSArray *expected = @[@"local", @"external"];
    Check([run(@"private", YES, expected, nil, NO) isEqual:@"inUse"], @"Migration accepted an occupied container");
    Check([run(@"private", NO, @[@"local"], nil, NO) isEqual:@"failed"], @"Migration accepted stale container bindings");
    Check([run(@"private", NO, expected, nil, NO) isEqual:@"conflict"], @"Migration accepted an occupied destination");
    Check([files removeItemAtURL:conflict error:NULL], @"Could not clear conflict");
    for (NSString *scope in @[@"private", @"shared"]) {
        NSURL *from = [scope isEqual:@"private"] ? privateRoot : sharedRoot;
        NSURL *to = [scope isEqual:@"private"] ? sharedRoot : privateRoot;
        Check([run(scope, NO, expected, nil, NO) isEqual:@"moved"], @"Could not migrate app copy");
        for (NSString *path in localPaths) {
            Check(![files fileExistsAtPath:[from URLByAppendingPathComponent:path].path] &&
                  [files fileExistsAtPath:[to URLByAppendingPathComponent:path].path], @"Incorrect migrated storage");
        }
        NSURL *plist = [to URLByAppendingPathComponent:@"Applications/Storage Move.app/LCAppInfo.plist"];
        Check([[NSDictionary dictionaryWithContentsOfURL:plist] isEqual:metadata], @"Migration changed app settings");
        Check([files fileExistsAtPath:[privateRoot URLByAppendingPathComponent:externalPath].path] &&
              ![files fileExistsAtPath:[sharedRoot URLByAppendingPathComponent:externalPath].path],
              @"Migration touched an external bookmark's namesake");
    }

    NSURL *privateMetadata = [privateRoot URLByAppendingPathComponent:@"Applications/Storage Move.app/LCAppInfo.plist"];
    NSURL *sharedMetadata = [sharedRoot URLByAppendingPathComponent:@"Applications/Storage Move.app/LCAppInfo.plist"];
    NSMutableDictionary *lockedMetadata = [metadata mutableCopy];
    lockedMetadata[@"isLocked"] = @YES;
    Check([lockedMetadata writeToURL:privateMetadata error:NULL], @"Fixture could not lock app");
    NSDictionary *locked = @{@"expectedLocked": @YES, @"expectedHidden": @NO};
    Check([run(@"private", NO, expected, locked, NO) isEqual:@"failed"], @"Migration bypassed locked visibility");
    Check([run(@"private", NO, expected, @{@"expectedLocked": @YES, @"expectedHidden": @YES}, YES) isEqual:@"failed"],
          @"Migration accepted stale protection state");
    Check([run(@"private", NO, expected, locked, YES) isEqual:@"moved"], @"Could not move authorized locked app");
    Check([[NSDictionary dictionaryWithContentsOfURL:sharedMetadata] isEqual:lockedMetadata], @"Move changed lock state");
    Check([run(@"shared", NO, expected, locked, YES) isEqual:@"moved"], @"Could not move locked app back");
    Check([[NSDictionary dictionaryWithContentsOfURL:privateMetadata] isEqual:lockedMetadata], @"Return move changed lock state");
}

static void TestManagerStartup(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Startup"];
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSString *directory = @"Local Manager.app";
    NSString *container = @"manager-data";
    MakeApp(root, @"Local Manager", @{@"LCPatchRevision": @7, @"LCDataUUID": container});
    NSURL *manifest = [root URLByAppendingPathComponent:@"Local Manager.app/Info.plist"];
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithContentsOfURL:manifest];
    info[@"CFBundleIdentifier"] = @"com.boa-z.LCAppManager";
    Check([info writeToURL:manifest error:NULL], @"Could not prepare startup app fixture");
    NSURL *data = [home URLByAppendingPathComponent:@"Documents/Data/Application/manager-data"];
    Check([NSFileManager.defaultManager createDirectoryAtURL:data withIntermediateDirectories:YES attributes:nil error:NULL],
          @"Could not prepare startup container fixture");
    NSDictionary *selection = @{@"directory": directory, @"container": container};
    NSString *suite = [@"LCM.Startup." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSUserDefaults *host = [[NSUserDefaults alloc] initWithSuiteName:suite];
    Check(!LCMTakeStartupTarget(host, home.path, nil), @"An unset preference selected a launcher");
    [host setObject:selection forKey:LCMStartupSelectionKey];
    Check([LCMTakeStartupTarget(host, home.path, nil) isEqual:selection], @"Valid startup target was refused");
    [host setObject:@{@"issuedAt": NSDate.date} forKey:LCMPendingRequestKey];
    Check(!LCMTakeStartupTarget(host, home.path, nil) && [host objectForKey:LCMStartupSelectionKey],
          @"Pending stock review did not bypass the default once");
    [host removeObjectForKey:LCMPendingRequestKey];
    [host setBool:YES forKey:LCMStartupPendingKey];
    Check(!LCMTakeStartupTarget(host, home.path, nil) && ![host objectForKey:LCMStartupSelectionKey] &&
          ![host boolForKey:LCMStartupPendingKey] && [host stringForKey:@"error"], @"Startup did not recover from an unready attempt");
    [host removeObjectForKey:@"error"];
    NSURL *metadata = [root URLByAppendingPathComponent:@"Local Manager.app/LCAppInfo.plist"];
    Check([@{@"LCPatchRevision": @7, @"LCDataUUID": container, @"isLocked": @YES} writeToURL:metadata error:NULL],
          @"Could not lock startup fixture");
    [host setObject:selection forKey:LCMStartupSelectionKey];
    Check(!LCMTakeStartupTarget(host, home.path, nil) && ![host objectForKey:LCMStartupSelectionKey],
          @"Protected startup target was not rejected");
    [host removePersistentDomainForName:suite];
}

static void TestStorageReport(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Storage"];
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSURL *group = [base URLByAppendingPathComponent:@"SharedStorage"];
    NSURL *shared = [group URLByAppendingPathComponent:@"LiveContainer/Applications"];
    NSURL *temporary = [home URLByAppendingPathComponent:@"tmp"];
    NSArray *containers = @[@{@"folderName": @"local", @"name": @"Local"},
                            @{@"folderName": @"external", @"name": @"External", @"bookmarkData": [NSData data]}];
    MakeApp(root, @"Reader", @{@"LCPatchRevision": @7, @"LCContainers": containers});
    MakeApp(root, @"Copy", @{@"LCPatchRevision": @7, @"LCContainers": containers});
    MakeApp(root, @"Protected", @{@"LCPatchRevision": @7, @"isHidden": @YES});
    MakeApp(shared, @"Shared", @{@"LCPatchRevision": @7});
    NSFileManager *manager = NSFileManager.defaultManager;
    NSData *payload = [NSMutableData dataWithLength:8192];
    for (NSString *name in @[@"Documents/Data/Application/local", @"Documents/Data/Application/external",
                            @"Documents/Data/AppGroup", @"Documents/Tweaks", @"Library", @"tmp"]) {
        NSURL *folder = [home URLByAppendingPathComponent:name];
        Check([manager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:NULL] &&
              [payload writeToURL:[folder URLByAppendingPathComponent:@"payload"] atomically:YES],
              @"Could not create a storage folder");
    }
    NSURL *local = [home URLByAppendingPathComponent:@"Documents/Data/Application/local"];
    NSString *link = [[local URLByAppendingPathComponent:@"link"] path];
    Check([manager createSymbolicLinkAtPath:link withDestinationPath:temporary.path error:NULL],
          @"Could not create a storage symlink");
    NSData *data = LCMStorageReport(home.path, group.path, temporary.path);
    Check(data != nil, @"Storage bridge returned no report");
    NSDictionary *report = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    NSArray *rows = report[@"apps"];
    NSDictionary *categories = report[@"categories"];
    Check(rows.count == 3 && ![[rows valueForKey:@"name"] containsObject:@"Protected"],
          @"Storage report exposed a protected app or lost a visible app");
    int fd = open(local.fileSystemRepresentation, O_RDONLY | O_DIRECTORY);
    struct stat file;
    Check(fd >= 0 && fstatat(fd, "payload", &file, AT_SYMLINK_NOFOLLOW) == 0,
          @"Could not read expected allocated size");
    close(fd);
    NSNumber *expected = @(file.st_blocks * 512);
    Check([expected longLongValue] > 0 && [categories[@"containers"] isEqual:expected] &&
          [categories[@"temporary"] isEqual:expected] && [categories[@"appGroup"] isEqual:expected] &&
          [categories[@"tweaks"] isEqual:expected] && [categories[@"other"] longLongValue] > 0,
          @"Storage summary followed a link, double counted a container, or lost a category");
    for (NSDictionary *row in rows) {
        if ([row[@"scope"] isEqual:@"shared"]) continue;
        Check([row[@"containerBytes"] isEqual:@{@"local": expected}],
              @"Per-app storage included external files or lost the local container");
    }
}

static void MakeEmulator(NSURL *root, NSString *name, BOOL hidden, BOOL runnable) {
    MakeApp(root, name, @{@"LCPatchRevision": @7, @"isHidden": @(hidden)});
    NSURL *bundle = [root URLByAppendingPathComponent:[name stringByAppendingString:@".app"]];
    NSURL *manifest = [bundle URLByAppendingPathComponent:@"Info.plist"];
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithContentsOfURL:manifest];
    info[@"LC32BitTranslationLayer"] = @YES;
    info[@"CFBundleExecutable"] = @"emulator";
    Check([info writeToURL:manifest error:NULL], @"Could not write emulator manifest");
    if (runnable) {
        Check([[NSData data] writeToURL:[bundle URLByAppendingPathComponent:@"emulator"] atomically:YES],
              @"Could not create emulator binary fixture");
    }
}

static void TestEmulatorPreferences(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"EmulatorHome"];
    NSURL *group = [base URLByAppendingPathComponent:@"EmulatorGroup"];
    NSURL *privateRoot = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSURL *sharedRoot = [group URLByAppendingPathComponent:@"LiveContainer/Applications"];
    MakeEmulator(privateRoot, @"Local", NO, YES);
    MakeEmulator(privateRoot, @"Hidden", YES, YES);
    MakeEmulator(privateRoot, @"MissingExecutable", NO, NO);
    MakeEmulator(sharedRoot, @"Shared", NO, YES);
    MakeEmulator(sharedRoot, @"Shadowed", NO, YES);
    MakeApp(privateRoot, @"Shadowed", @{@"LCPatchRevision": @7});
    MakeApp(privateRoot, @"Legacy", @{@"LCPatchRevision": @7, @"is32bit": @YES});
    NSArray *choices = LCMEmulatorChoices(home.path, group.path);
    Check([[NSSet setWithArray:[choices valueForKey:@"id"]] isEqual:[NSSet setWithArray:@[@"Local.app", @"Shared.app"]]],
          @"Emulator choices included a hidden, broken or shadowed copy");
    NSString *suite = [@"LCM.Emulator." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [shared setObject:@"Hidden.app" forKey:@"LCSelected32BitEmulator"];
    NSData *settings = LCMDefaultEmulatorPreference(@{@"operation": @"readEmulator"}, shared, home.path, group.path);
    NSDictionary *reply = settings ? [NSJSONSerialization JSONObjectWithData:settings options:0 error:NULL] : nil;
    Check([reply[@"selected"] isEqual:@"unavailable"], @"The default disclosed a hidden emulator");
    Check(!LCMDefaultEmulatorPreference(@{@"operation": @"saveEmulator", @"selection": @"Hidden.app",
          @"expectedSelection": @"unavailable"}, shared, home.path, group.path), @"A hidden emulator was accepted");
    Check(LCMDefaultEmulatorPreference(@{@"operation": @"saveEmulator", @"selection": @"Shared.app",
          @"expectedSelection": @"unavailable"}, shared, home.path, group.path) &&
          [[shared objectForKey:@"LCSelected32BitEmulator"] isEqual:@"Shared.app"], @"The native default was not saved");
    NSMutableDictionary *request = [@{@"operation": @"saveEmulator", @"selection": @"Local.app",
        @"expectedSelection": @"", @"scope": @"private", @"directory": @"Legacy.app", @"bundleIdentifier": @"test.reader"} mutableCopy];
    NSData *(^send)(void) = ^NSData *{
        return LCMLaunchPreferencesRequest([NSJSONSerialization dataWithJSONObject:request options:0 error:NULL],
                                            home.path, group.path, YES, NO, nil);
    };
    NSURL *metadata = [privateRoot URLByAppendingPathComponent:@"Legacy.app/LCAppInfo.plist"];
    Check(send() && [[NSDictionary dictionaryWithContentsOfURL:metadata][@"selected32BitEmulator"] isEqual:@"Local.app"],
          @"The native per-app override was not saved");
    Check(!send(), @"A stale emulator override was accepted");
    request[@"selection"] = @"";
    request[@"expectedSelection"] = @"Local.app";
    Check(send() && ![NSDictionary dictionaryWithContentsOfURL:metadata][@"selected32BitEmulator"],
          @"Resetting the override did not restore inheritance");
    [shared removePersistentDomainForName:suite];
}

static void TestAppListPresentation(NSURL *home, NSURL *group, NSURL *privateRoot, NSURL *sharedRoot) {
    NSMutableArray *expected = [NSMutableArray arrayWithObject:@"Reader.app"];
    for (NSString *directory in [NSFileManager.defaultManager contentsOfDirectoryAtPath:sharedRoot.path error:NULL]) {
        if ([@[@"Reader.app", @"Locked.app"] containsObject:directory]) {
            [expected addObject:directory];
        }
    }
    Check(expected.count == 3, @"Missing app list fixtures");
    NSArray *(^readApps)(LCMCatalogMode) = ^NSArray *(LCMCatalogMode mode) {
        NSData *data = LCMAppCatalog(home.path, group.path, mode);
        NSDictionary *catalog = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        Check([catalog[@"version"] isEqual:@1], @"App list fixture catalog unavailable");
        return catalog[@"apps"];
    };
    NSArray *presentation = readApps(LCMCatalogAppList);
    Check([[presentation valueForKey:@"directory"] isEqual:expected] &&
          [[presentation.firstObject objectForKey:@"scope"] isEqual:@"private"], @"App list changed native enumeration order");
    NSDictionary *preview = presentation[[expected indexOfObject:@"Locked.app"]];
    Check([preview[@"isLocked"] isEqual:@YES] && [preview[@"multitask"] isEqual:@0] &&
          !preview[@"containers"] && !preview[@"defaultContainerID"],
          @"App list exposed a locked container");
    NSURL *reader = [privateRoot URLByAppendingPathComponent:@"Reader.app/LCAppInfo.plist"];
    NSDictionary *original = [NSDictionary dictionaryWithContentsOfURL:reader];
    NSMutableDictionary *metadata = [original mutableCopy];
    metadata[@"isLocked"] = @YES;
    metadata[@"MultitaskSpecified"] = @2;
    Check([metadata writeToURL:reader error:NULL], @"Could not lock the first card");
    NSArray *locked = readApps(LCMCatalogAppList);
    Check([[locked valueForKey:@"directory"] isEqual:expected] &&
          [[locked.firstObject objectForKey:@"isLocked"] isEqual:@YES] &&
          [[locked.firstObject objectForKey:@"multitask"] isEqual:@2] && readApps(LCMCatalogVisible).count == 1,
          @"Locking changed app list order or exposed a protected entry in the ordinary catalog");
    Check([original writeToURL:reader error:NULL], @"Could not restore app list fixtures");
}

static void TestLaunchPreferences(NSURL *home, NSURL *group) {
    NSURL *privateRoot = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSURL *sharedRoot = [group URLByAppendingPathComponent:@"LiveContainer/Applications"];
    NSDictionary *metadata = @{@"LCPatchRevision": @7, @"remark": @"Keep this"};
    MakeApp(privateRoot, @"Launch Policy", metadata);
    MakeApp(sharedRoot, @"Launch Policy", metadata);
    MakeApp(privateRoot, @"Hidden Policy", @{@"LCPatchRevision": @7, @"isHidden": @YES});
    MakeApp(privateRoot, @"32-bit Policy", @{@"LCPatchRevision": @7, @"is32bit": @YES});
    NSDictionary *legacyBaseline = @{@"orientation": @0, @"multitask": @0, @"helperProcesses": @NO};
    NSMutableDictionary *baseline = [legacyBaseline mutableCopy];
    baseline[@"fixes"] = @{@"fixFilePickerNew": @NO, @"fixLocalNotification": @NO,
                           @"fixBackgroundTaskIdentifiers": @NO, @"doSymlinkInbox": @NO};
    NSDictionary *enabledFixes = @{@"fixFilePickerNew": @YES, @"fixLocalNotification": @YES,
                                   @"fixBackgroundTaskIdentifiers": @YES, @"doSymlinkInbox": @YES};
    NSDictionary *edited = @{@"orientation": @1, @"multitask": @2, @"helperProcesses": @YES, @"fixes": enabledFixes};
    NSDictionary *(^request)(NSDictionary *, BOOL) = ^NSDictionary *(NSDictionary *overrides, BOOL primary) {
        NSMutableDictionary *fields = [@{@"scope": @"private", @"directory": @"Launch Policy.app",
                                        @"bundleIdentifier": @"test.reader", @"operation": @"read"} mutableCopy];
        [fields addEntriesFromDictionary:overrides];
        NSData *data = [NSJSONSerialization dataWithJSONObject:fields options:0 error:NULL];
        NSData *response = LCMLaunchPreferencesRequest(data, home.path, group.path, primary, NO, nil);
        return response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL] : nil;
    };
    NSDictionary *save = @{@"operation": @"save", @"preferences": edited, @"expected": baseline};
    NSDictionary *initial = request(@{}, YES);
    Check([initial isEqual:baseline] && LCMIsBoolean(initial[@"helperProcesses"]) &&
          [request(@{@"scope": @"shared"}, NO) isEqual:baseline], @"Missing launch settings have incorrect defaults");
    Check([request(save, YES) isEqual:edited] && [request(@{}, YES) isEqual:edited] && !request(save, YES),
          @"Launch preferences were not applied or a stale edit was accepted");
    NSURL *plist = [privateRoot URLByAppendingPathComponent:@"Launch Policy.app/LCAppInfo.plist"];
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfURL:plist];
    Check([saved[@"LCOrientationLock"] isEqual:@1] && [saved[@"MultitaskSpecified"] isEqual:@2] &&
          [saved[@"helperProcessesSupport"] isEqual:@YES] && [saved[@"remark"] isEqual:metadata[@"remark"]],
          @"Launch preferences did not preserve the native metadata");
    for (NSString *key in enabledFixes) {
        Check(LCMIsBoolean(saved[key]) && [saved[key] boolValue], @"A fix did not write its native metadata key");
    }
    NSMutableDictionary *malformedFixes = [enabledFixes mutableCopy];
    malformedFixes[@"fixLocalNotification"] = @0;
    NSMutableDictionary *malformedSettings = [edited mutableCopy];
    malformedSettings[@"fixes"] = malformedFixes;
    Check(!request(@{@"operation": @"save", @"preferences": malformedSettings, @"expected": edited}, YES),
          @"Fix settings accepted a number in place of a boolean");
    NSMutableDictionary *legacyExpected = [edited mutableCopy];
    [legacyExpected removeObjectForKey:@"fixes"];
    Check([request(@{@"operation": @"save", @"preferences": legacyBaseline, @"expected": legacyExpected}, YES)
          isEqual:legacyBaseline] && [request(@{}, YES)[@"fixes"] isEqual:enabledFixes],
          @"An older client could not save launch settings without changing the fixes");
    Check(!request(@{@"operation": @"save", @"preferences": edited, @"expected": baseline, @"scope": @"shared"}, NO) &&
          !request(@{@"operation": @"save", @"preferences": edited, @"expected": baseline, @"directory": @"32-bit Policy.app"}, YES) &&
          !request(@{@"operation": @"save", @"preferences": @{@"orientation": @YES, @"multitask": @2, @"helperProcesses": @YES},
                     @"expected": edited}, YES) &&
          !request(@{@"directory": @"Hidden Policy.app"}, YES) &&
          !request(@{@"bundleIdentifier": @"wrong.app"}, YES),
          @"Invalid launch setting writes or protected reads were accepted");
    NSDictionary *(^protectedRequest)(NSDictionary *) = ^NSDictionary *(NSDictionary *overrides) {
        NSMutableDictionary *fields = [@{@"scope": @"private", @"directory": @"Hidden Policy.app",
            @"bundleIdentifier": @"test.reader", @"operation": @"read",
            @"expectedHidden": @YES, @"expectedLocked": @NO} mutableCopy];
        [fields addEntriesFromDictionary:overrides];
        NSData *data = [NSJSONSerialization dataWithJSONObject:fields options:0 error:NULL];
        NSData *response = LCMLaunchPreferencesRequest(data, home.path, group.path, YES, YES, nil);
        return response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL] : nil;
    };
    Check([protectedRequest(@{}) isEqual:baseline] && !protectedRequest(@{@"expectedLocked": @YES}) &&
          !protectedRequest(@{@"directory": @"Launch Policy.app"}) &&
          [protectedRequest(save) isEqual:edited] && !protectedRequest(save),
          @"Protected settings failed to save or accepted the wrong copy, flags or snapshot");
    NSDictionary *hidden = [NSDictionary dictionaryWithContentsOfURL:
                            [privateRoot URLByAppendingPathComponent:@"Hidden Policy.app/LCAppInfo.plist"]];
    Check([hidden[@"isHidden"] isEqual:@YES] && !hidden[@"isLocked"] &&
          [hidden[@"MultitaskSpecified"] isEqual:@2] && [hidden[@"fixFilePickerNew"] isEqual:@YES] &&
          !request(@{@"directory": @"Hidden Policy.app"}, YES),
          @"Protected edit changed visibility or made the app available to the public settings provider");

    NSURL *bundle = plist.URLByDeletingLastPathComponent;
    NSFileManager *fileManager = NSFileManager.defaultManager;
    for (NSString *name in @[@"Base.lproj", @"en.lproj", @"zh-Hant.lproj"]) {
        Check([fileManager createDirectoryAtURL:[bundle URLByAppendingPathComponent:name]
                    withIntermediateDirectories:NO attributes:nil error:NULL], @"Could not create language fixture");
    }
    Check([fileManager createSymbolicLinkAtURL:[bundle URLByAppendingPathComponent:@"de.lproj"]
                           withDestinationURL:[bundle URLByAppendingPathComponent:@"en.lproj"] error:NULL],
          @"Could not create language symlink fixture");
    Check([[NSData data] writeToURL:[bundle URLByAppendingPathComponent:@"fr.lproj"] atomically:YES],
          @"Could not create a language file fixture");
    NSDictionary *languages = request(@{@"includeLanguages": @YES}, YES);
    Check([languages[@"availableLanguages"] isEqual:@[@"en", @"zh-Hant"]] &&
          [languages[@"selectedLanguage"] isEqual:@""], @"Wrong bundle languages or automatic default");
    NSMutableDictionary *beforeLanguage = [languages mutableCopy];
    [beforeLanguage removeObjectForKey:@"availableLanguages"];
    NSMutableDictionary *afterLanguage = [beforeLanguage mutableCopy];
    afterLanguage[@"selectedLanguage"] = @"de";
    NSDictionary *languageSave = @{@"operation": @"save", @"preferences": afterLanguage, @"expected": beforeLanguage};
    Check(!request(languageSave, YES), @"A symlinked localization was accepted");
    afterLanguage[@"selectedLanguage"] = @"zh-Hant";
    Check([request(languageSave, YES)[@"selectedLanguage"] isEqual:@"zh-Hant"] && !request(languageSave, YES) &&
          [[NSDictionary dictionaryWithContentsOfURL:plist][@"LCSelectedLanguage"] isEqual:@"zh-Hant"],
          @"Language was not written using the native key or a stale edit was accepted");
    NSDictionary *summary = request(@{@"includeSelectedLanguage": @YES}, YES);
    Check([summary[@"selectedLanguage"] isEqual:@"zh-Hant"] && !summary[@"availableLanguages"],
          @"Settings summary must report the selected language without enumerating options");
    Check([request(@{@"operation": @"save", @"preferences": beforeLanguage, @"expected": afterLanguage}, YES)
          isEqual:languages] && ![NSDictionary dictionaryWithContentsOfURL:plist][@"LCSelectedLanguage"],
          @"Automatic did not remove the native override");
}

static void TestClassicMode(NSURL *home, NSURL *group) {
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Applications"];
    MakeApp(root, @"Compatibility Fixture", @{@"LCPatchRevision": @6, @"remark": @"Preserve"});
    NSURL *bundle = [root URLByAppendingPathComponent:@"Compatibility Fixture.app"];
    NSURL *manifestURL = [bundle URLByAppendingPathComponent:@"Info.plist"];
    NSURL *metadataURL = [bundle URLByAppendingPathComponent:@"LCAppInfo.plist"];
    NSMutableDictionary *manifest = [NSMutableDictionary dictionaryWithContentsOfURL:manifestURL];
    manifest[@"CFBundleExecutable"] = @"AppBinary";
    Check([manifest writeToURL:manifestURL error:NULL], @"Could not write compatibility fixture manifest");
    NSUInteger __block probeCount = 0;
    LCMClassicModeProbe probe = ^NSNumber *(NSURL *target) {
        probeCount++;
        Check([target.path isEqual:bundle.path], @"Compatibility probe used the wrong copy");
        return @2;
    };
    NSDictionary *(^request)(NSDictionary *, LCMClassicModeProbe) =
        ^NSDictionary *(NSDictionary *overrides, LCMClassicModeProbe modeProbe) {
            NSMutableDictionary *fields = [@{@"scope": @"private", @"directory": @"Compatibility Fixture.app",
                @"bundleIdentifier": @"test.reader", @"operation": @"read"} mutableCopy];
            [fields addEntriesFromDictionary:overrides];
            NSData *data = [NSJSONSerialization dataWithJSONObject:fields options:0 error:NULL];
            NSData *response = LCMLaunchPreferencesRequest(data, home.path, group.path, YES, NO, modeProbe);
            return response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL] : nil;
        };
    NSDictionary *original = request(@{}, probe);
    NSDictionary *includeClassicMode = @{@"includeClassicModeState": @YES};
    NSDictionary *withoutProbe = request(includeClassicMode, nil);
    Check([original[@"classicMode"] isEqual:@NO] && !original[@"classicModeProbeUnavailable"] &&
          [withoutProbe[@"classicMode"] isEqual:@NO] &&
          [withoutProbe[@"classicModeProbeUnavailable"] isEqual:@YES] && probeCount == 0,
          @"Compatibility mode did not distinguish stored state and probe availability");
    NSMutableDictionary *enabled = [original mutableCopy];
    enabled[@"classicMode"] = @YES;
    NSDictionary *save = @{@"operation": @"save", @"preferences": enabled, @"expected": original};
    Check(!request(save, probe) && !request(save, nil) && probeCount == 0,
          @"A missing executable or unavailable probe enabled compatibility mode");
    NSURL *executable = [bundle URLByAppendingPathComponent:@"AppBinary"];
    Check([[@"fixture" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:executable atomically:YES],
          @"Could not write compatibility fixture executable");
    Check(!request(save, ^NSNumber *(NSURL *target) { (void)target; return nil; }) &&
          ![NSDictionary dictionaryWithContentsOfURL:metadataURL][@"classicMode"],
          @"A probe failure left a partially applied setting");
    Check([request(save, probe) isEqual:enabled] && !request(save, probe) && probeCount == 1,
          @"Compatibility mode failed to save or accepted a stale snapshot");
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfURL:metadataURL];
    Check([saved[@"classicMode"] isEqual:@YES] &&
          [saved[@"LCClassicModeCache"][@"defaultClassicMode"] isEqual:@2] &&
          [saved[@"LCClassicModeCache"][@"systemMajorVersion"] isEqual:
           @(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion)] &&
          [saved[@"remark"] isEqual:@"Preserve"], @"The native compatibility cache was not persisted");
    Check([request(includeClassicMode, nil)[@"classicMode"] isEqual:@YES], @"An unavailable probe hid the enabled setting");
    NSMutableDictionary *changedOrientation = [enabled mutableCopy];
    changedOrientation[@"orientation"] = @1;
    NSDictionary *changed = request(@{@"operation": @"save", @"preferences": changedOrientation, @"expected": enabled}, nil);
    Check([changed[@"orientation"] isEqual:@1] && [changed[@"classicMode"] isEqual:@YES] &&
          [changed[@"classicModeProbeUnavailable"] isEqual:@YES] && probeCount == 1,
          @"An unavailable probe blocked a change to another setting");
    NSDictionary *disabled = request(@{@"operation": @"save", @"preferences": original, @"expected": changedOrientation}, nil);
    Check([disabled[@"classicMode"] isEqual:@NO] && [disabled[@"classicModeProbeUnavailable"] isEqual:@YES] &&
          ![NSDictionary dictionaryWithContentsOfURL:metadataURL][@"LCClassicModeCache"] && probeCount == 1,
          @"Turning compatibility mode off without a probe did not clear the native cache");
}

static void TestAppTweakFolder(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Tweak Test Home"];
    NSURL *group = [base URLByAppendingPathComponent:@"Tweak Test Group"];
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Tweaks"];
    NSURL *privateApps = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSURL *sharedApps = [group URLByAppendingPathComponent:@"LiveContainer/Applications"];
    MakeApp(privateApps, @"Selection", @{@"LCPatchRevision": @6, @"remark": @"Preserve"});
    MakeApp(privateApps, @"Protected Selection", @{@"LCPatchRevision": @6, @"isLocked": @YES});
    MakeApp(sharedApps, @"Selection", @{@"LCPatchRevision": @6, @"LCTweakFolder": @"Shared Folder"});

    NSFileManager *files = NSFileManager.defaultManager;
    for (NSString *name in @[@"Enabled", @"Enabled.disabled", @"Paused.disabled", @"Alias.disabled"]) {
        Check([files createDirectoryAtURL:[root URLByAppendingPathComponent:name] withIntermediateDirectories:YES
                               attributes:nil error:NULL], @"Could not create tweak selection fixtures");
    }
    Check([files createSymbolicLinkAtURL:[root URLByAppendingPathComponent:@"Alias"]
                           withDestinationURL:[root URLByAppendingPathComponent:@"Enabled"] error:NULL] &&
          [[NSData data] writeToURL:[root URLByAppendingPathComponent:@"library.dylib"] atomically:YES],
          @"Could not create a tweak symlink or file fixture");

    NSDictionary *(^request)(NSDictionary *, BOOL) = ^NSDictionary *(NSDictionary *overrides, BOOL protectedSession) {
        NSMutableDictionary *fields = [@{@"scope": @"private",
            @"directory": protectedSession ? @"Protected Selection.app" : @"Selection.app",
            @"bundleIdentifier": @"test.reader", @"operation": @"readTweakFolder",
            @"expectedHidden": @NO, @"expectedLocked": @(protectedSession)} mutableCopy];
        [fields addEntriesFromDictionary:overrides];
        NSData *data = [NSJSONSerialization dataWithJSONObject:fields options:0 error:NULL];
        NSData *response = LCMLaunchPreferencesRequest(data, home.path, group.path, YES, protectedSession, nil);
        return response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL] : nil;
    };
    NSDictionary *initial = request(@{}, NO);
    Check([initial isEqual:@{@"selected": @"", @"folders": @[@"Enabled", @"Paused"]}] &&
          [request(@{@"scope": @"shared"}, NO) isEqual:@{@"selected": @"Shared Folder"}],
          @"Tweak folder choices included an invalid path or were exposed for a shared copy");
    NSDictionary *save = @{@"operation": @"saveTweakFolder", @"selection": @"Paused", @"expectedSelection": @""};
    Check([request(save, NO)[@"selected"] isEqual:@"Paused"] && !request(save, NO) &&
          !request(@{@"operation": @"saveTweakFolder", @"selection": @"Enabled", @"expectedSelection": @"Shared Folder",
                     @"scope": @"shared"}, NO) &&
          !request(@{@"operation": @"saveTweakFolder", @"selection": @"Alias", @"expectedSelection": @"Paused"}, NO),
          @"Tweak folder settings accepted a stale, shared, or symlinked selection");
    NSURL *metadataURL = [privateApps URLByAppendingPathComponent:@"Selection.app/LCAppInfo.plist"];
    NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfURL:metadataURL];
    Check([metadata[@"LCTweakFolder"] isEqual:@"Paused"] && [metadata[@"remark"] isEqual:@"Preserve"],
          @"Tweak selection did not persist the native folder name");
    Check([request(@{@"operation": @"saveTweakFolder", @"selection": @"", @"expectedSelection": @"Paused"}, NO)
             isEqual:initial] && ![NSDictionary dictionaryWithContentsOfURL:metadataURL][@"LCTweakFolder"],
          @"Selecting None did not clear the native folder");
    Check(!request(@{@"directory": @"Protected Selection.app"}, NO) && [request(save, YES)[@"selected"] isEqual:@"Paused"] &&
          [[NSDictionary dictionaryWithContentsOfURL:[privateApps URLByAppendingPathComponent:
           @"Protected Selection.app/LCAppInfo.plist"]][@"isLocked"] isEqual:@YES],
          @"Protected tweak selection failed to respect the session or visibility");
}

static void TestInstallInboxRecovery(NSUserDefaults *defaults, NSURL *home, NSURL *active) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *inbox = active.URLByDeletingLastPathComponent;
    NSURL *old = [inbox URLByAppendingPathComponent:LCMStagedInstallName(NSUUID.UUID.UUIDString)];
    NSURL *recent = [inbox URLByAppendingPathComponent:LCMStagedInstallName(NSUUID.UUID.UUIDString)];
    NSURL *other = [inbox URLByAppendingPathComponent:@"Personal.ipa"];
    NSURL *directory = [inbox URLByAppendingPathComponent:LCMStagedInstallName(NSUUID.UUID.UUIDString)];
    NSURL *alias = [inbox URLByAppendingPathComponent:LCMStagedInstallName(NSUUID.UUID.UUIDString)];
    NSData *data = [NSData dataWithContentsOfURL:active];
    Check([data writeToURL:old atomically:YES] && [data writeToURL:recent atomically:YES] &&
          [data writeToURL:other atomically:YES] &&
          [files createDirectoryAtURL:directory withIntermediateDirectories:NO attributes:nil error:NULL] &&
          [files createSymbolicLinkAtURL:alias withDestinationURL:other error:NULL],
          @"Could not prepare recovery fixtures");
    time_t past = time(NULL) - 601;
    struct timespec timestamps[] = {{past, 0}, {past, 0}};
    for (NSURL *aged in @[active, old, other, directory, alias]) {
        Check(utimensat(AT_FDCWD, aged.fileSystemRepresentation, timestamps, AT_SYMLINK_NOFOLLOW) == 0,
              @"Could not age recovery fixture");
    }
    LCMRecoverInstallInbox(defaults, home.path);
    Check(![files fileExistsAtPath:old.path] && [files fileExistsAtPath:active.path] &&
          [files fileExistsAtPath:recent.path] && [files fileExistsAtPath:other.path] &&
          [files fileExistsAtPath:directory.path] &&
          [[files destinationOfSymbolicLinkAtPath:alias.path error:NULL] isEqual:other.path],
          @"Recovery discarded a live or unrelated entry, or kept an orphan");
    NSMutableDictionary *pending = [[defaults dictionaryForKey:LCMPendingRequestKey] mutableCopy];
    pending[@"issuedAt"] = [NSDate dateWithTimeIntervalSinceNow:-601];
    [defaults setObject:pending forKey:LCMPendingRequestKey];
    LCMRecoverInstallInbox(defaults, home.path);
    Check(![files fileExistsAtPath:active.path] && ![defaults objectForKey:LCMPendingRequestKey],
          @"Recovery kept an expired request or archive");
}

static void TestDataFolder(NSURL *privateRoot, NSURL *home) {
    NSString *folder = @"Fixtures & Files #1";
    NSURL *dataRoot = [home URLByAppendingPathComponent:@"Documents/Data/Application"];
    NSURL *bound = [dataRoot URLByAppendingPathComponent:folder isDirectory:YES];
    NSFileManager *files = NSFileManager.defaultManager;
    Check([files createDirectoryAtURL:bound withIntermediateDirectories:YES attributes:nil error:NULL] &&
          [files createSymbolicLinkAtURL:[dataRoot URLByAppendingPathComponent:@"Linked"]
                     withDestinationURL:bound error:NULL], @"Could not create data folder fixtures");
    NSDictionary *records = @{@"LCPatchRevision": @6, @"LCContainers": @[
        @{@"folderName": folder, @"name": @"Local"},
        @{@"folderName": @"Linked", @"name": @"Linked"},
        @{@"folderName": @"External", @"name": @"External", @"bookmarkData": [NSData data]}
    ]};
    MakeApp(privateRoot, @"Open Folder", records);
    MakeApp(privateRoot, @"Hidden Folder", @{@"LCPatchRevision": @6, @"isHidden": @YES, @"LCDataUUID": folder});
    NSURL *(^resolve)(NSString *, NSString *, NSString *, NSString *) =
        ^NSURL *(NSString *app, NSString *scope, NSString *identifier, NSString *container) {
        return LCMDataFolderRequest(@{
            @"directory": app, @"scope": scope, @"bundleIdentifier": identifier, @"container": container
        }, home.path, NO);
    };
    NSURL *folderURL = resolve(@"Open Folder.app", @"private", @"test.reader", folder);
    Check([folderURL.path isEqual:bound.URLByResolvingSymlinksInPath.path] &&
          !resolve(@"Open Folder.app", @"private", @"test.other", folder) &&
          !resolve(@"Open Folder.app", @"shared", @"test.reader", folder) &&
          !resolve(@"Open Folder.app", @"private", @"test.reader", @"Not Bound") &&
          !resolve(@"Open Folder.app", @"private", @"test.reader", @"External") &&
          !resolve(@"Open Folder.app", @"private", @"test.reader", @"Linked") &&
          !resolve(@"Open Folder.app", @"private", @"test.reader", @"../") &&
          !resolve(@"Hidden Folder.app", @"private", @"test.reader", folder),
          @"Data folder lookup escaped the visible private binding or lost the folder name");
    NSMutableDictionary *protectedRequest = [@{@"directory": @"Hidden Folder.app", @"scope": @"private",
        @"bundleIdentifier": @"test.reader", @"container": folder, @"expectedHidden": @YES, @"expectedLocked": @NO} mutableCopy];
    Check([LCMDataFolderRequest(protectedRequest, home.path, YES).path isEqual:bound.URLByResolvingSymlinksInPath.path],
          @"Authorized hidden app could not resolve a bound folder");
    protectedRequest[@"expectedLocked"] = @YES;
    Check(!LCMDataFolderRequest(protectedRequest, home.path, YES),
          @"Data folder resolver accepted stale protection flags");
}

static void TestUninstall(NSURL *privateRoot, NSURL *sharedRoot, NSURL *home, NSURL *group) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *dataRoot = [home URLByAppendingPathComponent:@"Documents/Data/Application"];
    NSString *folder = NSUUID.UUID.UUIDString;
    NSURL *container = [dataRoot URLByAppendingPathComponent:folder];
    Check([files createDirectoryAtURL:container withIntermediateDirectories:YES attributes:nil error:NULL] &&
          [@{@"appIdentifier": @"test.reader"} writeToURL:[container URLByAppendingPathComponent:@"LCContainerInfo.plist"] error:NULL],
          @"Could not create uninstall data fixture");
    NSDictionary *app = @{@"LCPatchRevision": @6, @"LCDataUUID": folder};
    MakeApp(privateRoot, @"Uninstall Fixture", app);
    NSURL *bundle = [privateRoot URLByAppendingPathComponent:@"Uninstall Fixture.app"];
    __block NSUInteger cleared = 0;
    NSDictionary *(^uninstall)(BOOL, BOOL, NSString *) = ^NSDictionary *(BOOL deleteData, BOOL busy, NSString *version) {
        NSData *request = [NSJSONSerialization dataWithJSONObject:@{
            @"scope": @"private", @"directory": bundle.lastPathComponent, @"bundleIdentifier": @"test.reader",
            @"expectedContainers": @[folder], @"expectedVersion": version,
            @"expectedInstallationDate": NSNull.null, @"deleteData": @(deleteData)
        } options:0 error:NULL];
        return LCMUninstallRequest(request, home.path, group.path, ^BOOL(NSString *identity) {
            return busy && [identity isEqual:folder];
        }, ^BOOL(NSString *identity) {
            Check([identity isEqual:folder], @"Uninstall cleared the wrong Keychain label");
            cleared++;
            return YES;
        });
    };
    MakeApp(sharedRoot, @"Uninstall Reference", app);
    Check(!uninstall(YES, NO, @"2") && !uninstall(NO, YES, @"2") && !uninstall(NO, NO, @"1") &&
          [files fileExistsAtPath:bundle.path] && [files fileExistsAtPath:container.path] && cleared == 0,
          @"Uninstall accepted a shared data reference, running container or stale confirmation");
    Check([uninstall(NO, NO, @"2")[@"cleanupPending"] isEqual:@NO] &&
          ![files fileExistsAtPath:bundle.path] && [files fileExistsAtPath:container.path] && cleared == 0,
          @"Uninstall with Keep Data deleted owned data or left the app");
    Check([files removeItemAtURL:[sharedRoot URLByAppendingPathComponent:@"Uninstall Reference.app"] error:NULL],
          @"Could not clear shared uninstall reference fixture");
    MakeApp(privateRoot, @"Uninstall Fixture", app);
    Check([uninstall(YES, NO, @"2")[@"cleanupPending"] isEqual:@NO] &&
          ![files fileExistsAtPath:bundle.path] && ![files fileExistsAtPath:container.path] && cleared == 1,
          @"Uninstall with Delete Data did not remove the app, data, and Keychain label");
}

static id Workspace(NSString *request, NSUserDefaults *defaults, NSURL *home, BOOL primary) {
    NSData *response = LCMWorkspaceRequest([request dataUsingEncoding:NSUTF8StringEncoding],
                                            defaults, nil, home.path, primary, nil, NO);
    return response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL] : nil;
}

static NSData *AppIcon(NSString *directory, NSString *scope, NSString *bundleIdentifier, NSString *appearance,
                       NSURL *home, NSURL *group) {
    NSData *request = [NSJSONSerialization dataWithJSONObject:@{
        @"directory": directory, @"scope": scope, @"bundleIdentifier": bundleIdentifier, @"appearance": appearance
    } options:0 error:NULL];
    return LCMAppIconRequest(request, home.path, group.path, nil);
}

static void TestArtworkRenderer(NSURL *home, NSURL *group, NSData *icon) {
    NSData *(^request)(NSString *, NSString *, NSString *, LCMAppArtworkRenderer) =
        ^NSData *(NSString *directory, NSString *scope, NSString *appearance, LCMAppArtworkRenderer renderer) {
        NSData *data = [NSJSONSerialization dataWithJSONObject:@{
            @"scope": scope, @"directory": directory, @"appearance": appearance, @"bundleIdentifier": @"test.reader"
        } options:0 error:NULL];
        return LCMAppIconRequest(data, home.path, group.path, renderer);
    };
    __block NSUInteger calls = 0;
    LCMAppArtworkRenderer renderer = ^NSData *(NSURL *bundle, BOOL dark) {
        calls++;
        Check([bundle.lastPathComponent isEqual:@"Reader.app"] && dark, @"The renderer got the wrong app or appearance");
        return icon;
    };
    Check([request(@"Reader.app", @"private", @"light", renderer) isEqual:icon] && calls == 0,
          @"Cached light artwork invoked the renderer");
    Check([request(@"Reader.app", @"private", @"dark", renderer) isEqual:icon] && calls == 1,
          @"Dark cache miss did not invoke the renderer");
    Check([request(@"Reader.app", @"private", @"dark", ^NSData *(NSURL *bundle, BOOL dark) {
        Check(dark && [bundle.lastPathComponent isEqual:@"Reader.app"], @"Wrong app for artwork fallback");
        return [NSMutableData dataWithLength:1000001];
    }) isEqual:icon], @"Oversized generated artwork prevented fallback to the cached light icon");
    Check(!request(@"Hidden.app", @"private", @"dark", renderer) &&
          !request(@"Locked.app", @"shared", @"dark", renderer) &&
          !request(@"Alias.app", @"private", @"dark", renderer) && calls == 1,
          @"A protected or symlinked app reached the renderer");
    NSData *(^protectedIcon)(NSString *, NSString *, BOOL, BOOL, BOOL) =
        ^NSData *(NSString *directory, NSString *scope, BOOL hidden, BOOL locked, BOOL authenticated) {
        NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"directory": directory, @"scope": scope,
            @"bundleIdentifier": @"test.reader", @"appearance": @"light",
            @"expectedHidden": @(hidden), @"expectedLocked": @(locked)} options:0 error:NULL];
        return LCMAppIconRequestWithProtection(data, home.path, group.path, nil, YES, authenticated);
    };
    Check([protectedIcon(@"Locked.app", @"shared", NO, YES, NO) isEqual:icon] &&
          !protectedIcon(@"Hidden.app", @"private", YES, NO, NO) &&
          !protectedIcon(@"Hidden.app", @"private", NO, YES, YES) &&
          [protectedIcon(@"Hidden.app", @"private", YES, NO, YES) isEqual:icon],
          @"Protected artwork failed authorization or visibility revalidation");
    NSURL *manifestURL = [home URLByAppendingPathComponent:@"Documents/Applications/Reader.app/Info.plist"];
    NSData *original = [NSData dataWithContentsOfURL:manifestURL];
    Check(!request(@"Reader.app", @"private", @"dark", ^NSData *(NSURL *bundle, BOOL dark) {
        Check(dark, @"Wrong appearance while testing manifest revalidation");
        NSURL *url = [bundle URLByAppendingPathComponent:@"Info.plist"];
        NSMutableDictionary *manifest = [NSMutableDictionary dictionaryWithContentsOfURL:url];
        manifest[@"CFBundleVersion"] = @"999";
        Check([manifest writeToURL:url error:NULL], @"Could not replace the manifest during rendering");
        return icon;
    }), @"Artwork was returned after the app manifest changed");
    Check([original writeToURL:manifestURL atomically:YES], @"Could not restore the fixture manifest");
}

static void TestHomeScreen(NSURL *home, NSURL *group, NSData *icon) {
    NSDictionary *base = @{@"scope": @"private", @"directory": @"Launch & Read.app",
                           @"bundleIdentifier": @"test.reader", @"container": @"sandbox",
                           @"kind": @"profile", @"style": @"dark"};
    __block NSUInteger renders = 0;
    NSData *(^request)(NSDictionary *) = ^NSData *(NSDictionary *overrides) {
        NSMutableDictionary *fields = [base mutableCopy];
        [fields addEntriesFromDictionary:overrides];
        NSData *data = [NSJSONSerialization dataWithJSONObject:fields options:0 error:NULL];
        return LCMHomeScreenRequest(data, home.path, group.path, @"livecontainer2",
                                    ^NSData *(NSURL *bundle, NSURL *route, NSDictionary *app, NSInteger style) {
            renders++;
            Check([bundle.lastPathComponent isEqual:fields[@"directory"]] &&
                  [app[@"bundleIdentifier"] isEqual:@"test.reader"],
                  @"Home Screen renderer was given the wrong app");
            if (!route) {
                Check([fields[@"kind"] isEqual:@"icon"] && style == -1, @"Incorrect icon style");
                return icon;
            }
            NSURLComponents *parts = [NSURLComponents componentsWithURL:route resolvingAgainstBaseURL:NO];
            Check(style == 1 && [parts.scheme isEqual:@"livecontainer2"] &&
                  [parts.queryItems.firstObject.value isEqual:@"Launch & Read.app"] &&
                  [parts.queryItems.lastObject.value isEqual:@"sandbox"], @"Incorrect Web Clip launch route");
            return icon;
        });
    };
    Check([request(@{}) isEqual:icon] &&
          [request(@{@"kind": @"icon", @"directory": @"Reader.app", @"style": @"original"}) isEqual:icon],
          @"The bridge did not export a visible app");
    Check(!request(@{@"style": @"unexpected"}) && !request(@{@"container": @"another"}) &&
          !request(@{@"directory": @"Reader.app", @"container": NSNull.null}) &&
          !request(@{@"directory": @"Hidden.app", @"kind": @"icon", @"style": @"original"}) &&
          !request(@{@"scope": @"shared", @"directory": @"Locked.app", @"kind": @"icon", @"style": @"original"}) &&
          !request(@{@"directory": @"Alias.app", @"kind": @"icon", @"style": @"original"}) &&
          !request(@{@"bundleIdentifier": @"incorrect"}) && renders == 2,
          @"An invalid or protected Home Screen request reached the renderer");
}

static BOOL ChangeAppSetting(NSString *operation, NSString *scope, NSString *directory, NSString *expected,
                             NSString *value, NSURL *home, NSURL *group, BOOL primary) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{
        @"operation": operation, @"scope": scope, @"directory": directory, @"bundleIdentifier": @"test.reader",
        @"expected": expected, @"value": value
    } options:0 error:NULL];
    return LCMAppSettingsRequest(data, home.path, group.path, primary, nil, nil) != nil;
}

static id ContainersRequest(NSString *operation, NSString *scope, NSString *directory, NSArray *expected,
                            id value, NSURL *home, NSURL *group, BOOL primary) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{
        @"operation": operation, @"scope": scope, @"directory": directory, @"bundleIdentifier": @"test.reader",
        @"expectedContainers": expected, @"value": value
    } options:0 error:NULL];
    NSData *response = LCMAppSettingsRequest(data, home.path, group.path, primary, ^BOOL(NSString *folder) {
        return [folder isEqual:@"in-use"];
    }, nil);
    return response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL] : nil;
}

static BOOL ChangeContainers(NSString *operation, NSString *scope, NSString *directory, NSArray *expected,
                             NSString *value, NSURL *home, NSURL *group, BOOL primary) {
    return ContainersRequest(operation, scope, directory, expected, value, home, group, primary) != nil;
}

static NSDictionary *ContainerPreferences(NSString *directory, NSString *identity, NSDictionary *expected,
                                          NSDictionary *preferences, NSURL *home, NSURL *group) {
    NSMutableDictionary *request = [@{@"operation": preferences ? @"saveContainerPreferences" : @"containerPreferences",
        @"scope": @"private", @"directory": directory, @"bundleIdentifier": @"test.reader", @"value": identity}
        mutableCopy];
    request[@"expectedPreferences"] = expected;
    request[@"preferences"] = preferences;
    NSData *data = [NSJSONSerialization dataWithJSONObject:request options:0 error:NULL];
    NSData *response = LCMAppSettingsRequest(data, home.path, group.path, YES, ^BOOL(NSString *folder) {
        return [folder isEqual:@"in-use"];
    }, nil);
    return response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL] : nil;
}

static void TestContainerLifecycle(NSURL *privateRoot, NSURL *sharedRoot, NSURL *home, NSURL *group) {
    MakeApp(privateRoot, @"Container Test", @{@"LCPatchRevision": @6});
    NSURL *settings = [privateRoot URLByAppendingPathComponent:@"Container Test.app/LCAppInfo.plist"];
    NSURL *dataRoot = [home URLByAppendingPathComponent:@"Documents/Data/Application"];
    Check(ChangeContainers(@"createContainer", @"private", @"Container Test.app", @[], @"First", home, group, YES),
          @"Could not create the first data container");
    NSDictionary *state = [NSDictionary dictionaryWithContentsOfURL:settings];
    NSString *first = state[@"LCDataUUID"];
    Check([[NSUUID alloc] initWithUUIDString:first] != nil, @"First container did not become the native default");
    Check(!ChangeContainers(@"createContainer", @"private", @"Container Test.app", @[], @"Stale", home, group, YES),
          @"Stale binding list accepted");
    Check(ChangeContainers(@"createContainer", @"private", @"Container Test.app", @[first], @"Second", home, group, YES),
          @"Could not create a second data container");
    state = [NSDictionary dictionaryWithContentsOfURL:settings];
    NSArray *records = state[@"LCContainers"];
    Check(records.count == 2 && [state[@"LCDataUUID"] isEqual:first], @"Unexpected bindings after creation");
    NSString *second = records[1][@"folderName"];
    NSURL *firstFolder = [dataRoot URLByAppendingPathComponent:first];
    NSDictionary *firstInfo = [NSDictionary dictionaryWithContentsOfURL:
        [firstFolder URLByAppendingPathComponent:@"LCContainerInfo.plist"]];
    NSDictionary *secondInfo = [NSDictionary dictionaryWithContentsOfURL:
        [dataRoot URLByAppendingPathComponent:[second stringByAppendingPathComponent:@"LCContainerInfo.plist"]]];
    Check([firstInfo[@"appIdentifier"] isEqual:@"test.reader"] && [firstInfo[@"name"] isEqual:@"First"] &&
          [firstInfo[@"isolateAppGroup"] isEqual:@NO] && firstInfo[@"keychainGroupId"] != nil &&
          secondInfo[@"keychainGroupId"] != nil && ![firstInfo[@"keychainGroupId"] isEqual:secondInfo[@"keychainGroupId"]],
          @"Missing native container metadata or reused keychain group");
    NSString *target = @"Container Test.app";
    NSURL *firstMetadata = [firstFolder URLByAppendingPathComponent:@"LCContainerInfo.plist"];
    NSDictionary *before = ContainerPreferences(target, first, nil, nil, home, group);
    NSDictionary *draft = @{@"name": @"Renamed", @"isolateAppGroup": @YES, @"spoofIdentifierForVendor": @YES};
    NSDictionary *invalid = @{@"name": @"Renamed", @"isolateAppGroup": @YES, @"spoofIdentifierForVendor": @YES,
                              @"spoofedIdentifierForVendor": @"invalid"};
    Check([before[@"name"] isEqual:@"First"] && !ContainerPreferences(target, first, before, invalid, home, group),
          @"Could not read preferences or an invalid UUID was accepted");
    if (geteuid() != 0) {
        NSURL *bundle = settings.URLByDeletingLastPathComponent;
        Check(chmod(bundle.fileSystemRepresentation, 0500) == 0, @"Could not restrict disposable app bundle");
        NSDictionary *failedSave = ContainerPreferences(target, first, before, draft, home, group);
        Check(chmod(bundle.fileSystemRepresentation, 0700) == 0, @"Could not restore disposable app bundle");
        Check(!failedSave && [firstInfo isEqual:[NSDictionary dictionaryWithContentsOfURL:firstMetadata]],
              @"Failed rename left container metadata changed");
    }
    NSDictionary *savedPreferences = ContainerPreferences(target, first, before, draft, home, group);
    NSString *vendorID = savedPreferences[@"spoofedIdentifierForVendor"];
    NSDictionary *savedMetadata = [NSDictionary dictionaryWithContentsOfURL:firstMetadata];
    state = [NSDictionary dictionaryWithContentsOfURL:settings];
    Check(vendorID && [[NSUUID alloc] initWithUUIDString:vendorID] &&
          [savedMetadata[@"name"] isEqual:@"Renamed"] && [savedMetadata[@"isolateAppGroup"] isEqual:@YES] &&
          [savedMetadata[@"keychainGroupId"] isEqual:firstInfo[@"keychainGroupId"]] &&
          [state[@"LCContainers"][0][@"name"] isEqual:@"Renamed"] && [state[@"LCDataUUID"] isEqual:first],
          @"Container preferences did not update original fields and preserve the binding");
    Check(!ContainerPreferences(target, first, before, draft, home, group), @"Stale container preferences were accepted");
    NSMutableDictionary *customDraft = [draft mutableCopy];
    NSString *customID = @"0D1477D7-0978-4420-A671-EFD44D388885";
    customDraft[@"spoofedIdentifierForVendor"] = customID.lowercaseString;
    NSDictionary *custom = ContainerPreferences(target, first, savedPreferences, customDraft, home, group);
    Check([custom[@"spoofedIdentifierForVendor"] isEqual:customID], @"Custom UUID was not normalized and saved");
    Check(ContainerPreferences(target, first, custom, before, home, group) != nil,
          @"Could not restore preference fixture");
    firstInfo = [NSDictionary dictionaryWithContentsOfURL:firstMetadata];
    NSURL *sample = [firstFolder URLByAppendingPathComponent:@"sample.txt"];
    Check([@"sample" writeToURL:sample atomically:YES encoding:NSUTF8StringEncoding error:NULL], @"Could not write sample data");
    Check(ChangeContainers(@"unbindContainer", @"private", @"Container Test.app", @[first, second], first, home, group, YES),
          @"Could not unbind the default container");
    state = [NSDictionary dictionaryWithContentsOfURL:settings];
    Check([state[@"LCDataUUID"] isEqual:second] && [state[@"LCContainers"] count] == 1 &&
          [NSFileManager.defaultManager fileExistsAtPath:sample.path],
          @"Unbinding removed data or did not replace the default");
    Check(ChangeContainers(@"unbindContainer", @"private", @"Container Test.app", @[second], second, home, group, YES),
          @"Could not unbind the final container");
    state = [NSDictionary dictionaryWithContentsOfURL:settings];
    Check(state[@"LCDataUUID"] == nil && [state[@"LCContainers"] count] == 0, @"Final unbind retained a stale default");
    MakeApp(sharedRoot, @"Reserved Container", @{@"LCPatchRevision": @6, @"LCDataUUID": second, @"isHidden": @YES});
    NSURL *alias = [dataRoot URLByAppendingPathComponent:@"Container Alias"];
    Check([NSFileManager.defaultManager createSymbolicLinkAtURL:alias withDestinationURL:firstFolder error:NULL],
          @"Could not create symlink fixture");
    NSArray *unused = ContainersRequest(@"listUnusedContainers", @"private", target, @[], @[], home, group, YES);
    Check(unused.count == 1 && [unused.firstObject[@"id"] isEqual:first] && [unused.firstObject[@"name"] isEqual:@"First"],
          @"Picker included a symlink or a container held by a hidden app");
    Check(!ContainersRequest(@"bindContainers", @"private", target, @[], @[first, second], home, group, YES) &&
          [NSDictionary dictionaryWithContentsOfURL:settings][@"LCDataUUID"] == nil, @"A partial bind was committed");
    Check([NSFileManager.defaultManager removeItemAtURL:[sharedRoot URLByAppendingPathComponent:@"Reserved Container.app"]
                                          error:NULL], @"Could not release test binding");
    Check(ContainersRequest(@"bindContainers", @"private", target, @[], @[second, first], home, group, YES) != nil,
          @"Could not rebind original containers");
    state = [NSDictionary dictionaryWithContentsOfURL:settings];
    Check([state[@"LCDataUUID"] isEqual:second] && [state[@"LCContainers"] count] == 2 &&
          [firstInfo isEqual:[NSDictionary dictionaryWithContentsOfURL:
              [firstFolder URLByAppendingPathComponent:@"LCContainerInfo.plist"]]] &&
          [NSFileManager.defaultManager fileExistsAtPath:sample.path],
          @"Rebinding changed container metadata or data");
    Check(ChangeContainers(@"unbindContainer", @"private", target, @[second, first], first, home, group, YES) &&
          ChangeContainers(@"unbindContainer", @"private", target, @[second], second, home, group, YES),
          @"Could not restore fixture after rebinding");
    NSURL *legacy = [dataRoot URLByAppendingPathComponent:@"Legacy Container"];
    NSURL *legacyInfo = [legacy URLByAppendingPathComponent:@"LCContainerInfo.plist"];
    NSURL *legacySample = [legacy URLByAppendingPathComponent:@"sample.txt"];
    Check([NSFileManager.defaultManager createDirectoryAtURL:legacy withIntermediateDirectories:NO attributes:nil error:NULL] &&
          [@"legacy data" writeToURL:legacySample atomically:YES encoding:NSUTF8StringEncoding error:NULL],
          @"Could not write legacy container fixture");
    unused = ContainersRequest(@"listUnusedContainers", @"private", target, @[], @[], home, group, YES);
    NSArray *legacyChoices = [unused filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"id == %@", legacy.lastPathComponent]];
    id ownerUnknown = legacyChoices.firstObject[@"ownerUnknown"];
    Check(legacyChoices.count == 1 && CFGetTypeID((__bridge CFTypeRef)ownerUnknown) == CFBooleanGetTypeID() &&
          [ownerUnknown isEqual:@YES] &&
          ![NSFileManager.defaultManager fileExistsAtPath:legacyInfo.path], @"Legacy listing changed metadata or omitted the folder");
    Check(!ContainersRequest(@"bindContainers", @"private", target, @[], @[legacy.lastPathComponent, @"Missing"], home, group, YES) &&
          ![NSFileManager.defaultManager fileExistsAtPath:legacyInfo.path], @"Invalid batch initialized a legacy container");
    NSURL *legacyNamed = [dataRoot URLByAppendingPathComponent:@"Named Legacy Container"];
    NSURL *legacyNamedInfo = [legacyNamed URLByAppendingPathComponent:@"LCContainerInfo.plist"];
    NSDictionary *legacyOriginal = @{@"name": @"Previous Name", @"keychainGroupId": @(-1), @"isolateAppGroup": @YES};
    Check([NSFileManager.defaultManager createDirectoryAtURL:legacyNamed withIntermediateDirectories:NO attributes:nil error:NULL] &&
          [legacyOriginal writeToURL:legacyNamedInfo error:NULL], @"Could not write named legacy container fixture");
    NSArray *batch = @[legacyNamed.lastPathComponent, legacy.lastPathComponent];
    NSData *adoption = [NSJSONSerialization dataWithJSONObject:@{@"operation": @"bindContainers", @"scope": @"private",
        @"directory": target, @"bundleIdentifier": @"test.reader", @"expectedContainers": @[], @"value": batch}
        options:0 error:NULL];
    __block NSUInteger checks = 0;
    Check(!LCMAppSettingsRequest(adoption, home.path, group.path, YES, ^BOOL(NSString *folder) {
        return [folder isEqual:legacy.lastPathComponent] && ++checks == 2;
    }, nil) && checks == 2 && [legacyOriginal isEqual:[NSDictionary dictionaryWithContentsOfURL:legacyNamedInfo]] &&
        ![NSFileManager.defaultManager fileExistsAtPath:legacyInfo.path] &&
        [NSDictionary dictionaryWithContentsOfURL:settings][@"LCDataUUID"] == nil,
        @"An intervening use did not restore the previous container metadata");
    Check(ContainersRequest(@"bindContainers", @"private", target, @[], @[legacy.lastPathComponent, first], home, group, YES) != nil,
          @"Could not bind a legacy folder together with an initialized container");
    state = [NSDictionary dictionaryWithContentsOfURL:settings];
    NSDictionary *legacyMetadata = [NSDictionary dictionaryWithContentsOfURL:legacyInfo];
    Check([state[@"LCDataUUID"] isEqual:legacy.lastPathComponent] &&
          [legacyMetadata[@"appIdentifier"] isEqual:@"test.reader"] && LCMKeychainGroup(legacyMetadata) >= 0 &&
          LCMKeychainGroup(legacyMetadata) != LCMKeychainGroup(firstInfo) &&
          [[NSString stringWithContentsOfURL:legacySample encoding:NSUTF8StringEncoding error:NULL] isEqual:@"legacy data"],
          @"Legacy binding did not preserve data or assign a distinct group and default");
    Check(ChangeContainers(@"unbindContainer", @"private", target, @[legacy.lastPathComponent, first], legacy.lastPathComponent, home, group, YES) &&
          ChangeContainers(@"unbindContainer", @"private", target, @[first], first, home, group, YES),
          @"Could not restore fixture after adopting a legacy container");
    NSString *donorID = @"test.donor";
    NSString *foreignID = @"Other App Container";
    NSURL *foreign = [dataRoot URLByAppendingPathComponent:foreignID];
    NSURL *foreignInfo = [foreign URLByAppendingPathComponent:@"LCContainerInfo.plist"];
    NSURL *foreignSample = [foreign URLByAppendingPathComponent:@"marker.txt"];
    NSInteger conflictingGroup = LCMKeychainGroup(firstInfo);
    NSMutableDictionary *foreignMetadata = [@{@"name": @"Donor Data", @"appIdentifier": donorID,
        @"keychainGroupId": @(conflictingGroup), @"isolateAppGroup": @YES, @"spoofIdentifierForVendor": @YES} mutableCopy];
    Check([NSFileManager.defaultManager createDirectoryAtURL:foreign withIntermediateDirectories:NO attributes:nil error:NULL] &&
          [foreignMetadata writeToURL:foreignInfo error:NULL] &&
          [@"preserve me" writeToURL:foreignSample atomically:YES encoding:NSUTF8StringEncoding error:NULL],
          @"Could not create foreign container fixture");
    MakeApp(privateRoot, @"Donor", @{@"LCPatchRevision": @7, @"LCOrignalBundleIdentifier": donorID, @"isHidden": @YES});
    unused = ContainersRequest(@"listUnusedContainers", @"private", target, @[], @[], home, group, YES);
    NSArray *foreignChoices = [unused filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"id == %@", foreignID]];
    Check(foreignChoices.count == 1 && [foreignChoices.firstObject[@"ownerUnknown"] isEqual:@YES] &&
          foreignChoices.firstObject[@"previousOwner"] == nil, @"Unused folder leaked its hidden owner");
    MakeApp(privateRoot, @"Donor", @{@"LCPatchRevision": @7, @"LCOrignalBundleIdentifier": donorID, @"LCDataUUID": foreignID});
    Check(!ContainersRequest(@"bindContainers", @"private", target, @[], @[foreignID], home, group, YES),
          @"Reassignment accepted a folder still bound to its owner");
    MakeApp(privateRoot, @"Donor", @{@"LCPatchRevision": @7, @"LCOrignalBundleIdentifier": donorID});
    unused = ContainersRequest(@"listUnusedContainers", @"private", target, @[], @[], home, group, YES);
    foreignChoices = [unused filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"id == %@", foreignID]];
    Check(foreignChoices.count == 1 && [foreignChoices.firstObject[@"previousOwner"] isEqual:donorID],
          @"Picker omitted the foreign container's visible owner");
    Check(!ContainersRequest(@"bindContainers", @"private", target, @[], @[foreignID, first], home, group, YES) &&
          [foreignMetadata isEqual:[NSDictionary dictionaryWithContentsOfURL:foreignInfo]],
          @"Conflicting foreign group changed existing container metadata");
    Check(ContainersRequest(@"bindContainers", @"private", target, @[], @[foreignID], home, group, YES) != nil,
          @"Could not reassign a free container to another app");
    foreignMetadata[@"appIdentifier"] = @"test.reader";
    Check([foreignMetadata isEqual:[NSDictionary dictionaryWithContentsOfURL:foreignInfo]] &&
          [[NSString stringWithContentsOfURL:foreignSample encoding:NSUTF8StringEncoding error:NULL] isEqual:@"preserve me"] &&
          [[NSDictionary dictionaryWithContentsOfURL:settings][@"LCDataUUID"] isEqual:foreignID],
          @"Reassignment lost the container settings, data or default binding");
    Check(ChangeContainers(@"unbindContainer", @"private", target, @[foreignID], foreignID, home, group, YES),
          @"Could not unbind the reassigned container");
    NSData *launch = [@"{\"scope\":\"private\",\"directory\":\"Container Test.app\",\"bundleIdentifier\":\"test.reader\"}"
                      dataUsingEncoding:NSUTF8StringEncoding];
    Check(LCMGuestSwitchURL(launch, home.path, group.path, @"livecontainer") != nil, @"First launch did not prepare a container");
    state = [NSDictionary dictionaryWithContentsOfURL:settings];
    Check(state[@"LCDataUUID"] != nil && ![state[@"LCDataUUID"] isEqual:first] &&
          ![state[@"LCDataUUID"] isEqual:second] && [state[@"LCContainers"] count] == 1,
          @"First launch did not create and select a new native container");
    NSString *toDelete = state[@"LCDataUUID"];
    Check(ChangeContainers(@"createContainer", @"private", target, @[toDelete], @"Replacement", home, group, YES),
          @"Could not create a fallback container for deletion");
    state = [NSDictionary dictionaryWithContentsOfURL:settings];
    NSString *fallback = state[@"LCContainers"][1][@"folderName"];
    NSURL *deletionFolder = [dataRoot URLByAppendingPathComponent:toDelete];
    NSURL *linkedSample = [deletionFolder URLByAppendingPathComponent:@"Linked Sample"];
    NSURL *localData = [deletionFolder URLByAppendingPathComponent:@"Documents/sample.txt"];
    NSFileManager *files = NSFileManager.defaultManager;
    Check([files createDirectoryAtURL:localData.URLByDeletingLastPathComponent withIntermediateDirectories:NO
                            attributes:nil error:NULL] &&
          [@"data" writeToURL:localData atomically:YES encoding:NSUTF8StringEncoding error:NULL],
          @"Could not create reset data fixture");
    Check([NSFileManager.defaultManager createSymbolicLinkAtURL:linkedSample withDestinationURL:sample error:NULL],
          @"Could not create linked data fixture");
    MakeApp(sharedRoot, @"Reserved For Deletion", @{@"LCPatchRevision": @6, @"LCDataUUID": toDelete.lowercaseString, @"isHidden": @YES});
    Check(!ChangeContainers(@"deleteContainer", @"private", target, @[toDelete, fallback], toDelete, home, group, YES) &&
          [NSFileManager.defaultManager fileExistsAtPath:deletionFolder.path], @"Container held by a hidden app was deleted");
    Check(!ChangeContainers(@"clearContainerData", @"private", target, @[toDelete, fallback], toDelete, home, group, YES) &&
          [files fileExistsAtPath:localData.path], @"Container data held by another app was erased");
    Check([NSFileManager.defaultManager removeItemAtURL:[sharedRoot URLByAppendingPathComponent:@"Reserved For Deletion.app"]
                                          error:NULL], @"Could not remove disposable reference");
    if (geteuid() != 0) {
        Check(chmod(dataRoot.fileSystemRepresentation, 0500) == 0, @"Could not restrict disposable data root");
        BOOL moved = ChangeContainers(@"deleteContainer", @"private", target, @[toDelete, fallback], toDelete,
                                      home, group, YES);
        Check(chmod(dataRoot.fileSystemRepresentation, 0700) == 0, @"Could not restore disposable data root");
        Check(!moved && [[NSDictionary dictionaryWithContentsOfURL:settings][@"LCDataUUID"] isEqual:toDelete] &&
              [NSFileManager.defaultManager fileExistsAtPath:deletionFolder.path],
              @"Failed staging move did not restore the binding and preserve data");
    }
    NSURL *resetMetadataURL = [deletionFolder URLByAppendingPathComponent:@"LCContainerInfo.plist"];
    NSData *resetMetadata = [NSData dataWithContentsOfURL:resetMetadataURL];
    NSData *resetBindings = [NSData dataWithContentsOfURL:settings];
    NSDictionary *cleared = ContainersRequest(@"clearContainerData", @"private", target, @[toDelete, fallback],
                                              toDelete, home, group, YES);
    NSArray *remaining = [files contentsOfDirectoryAtPath:deletionFolder.path error:NULL];
    Check([cleared[@"success"] boolValue] && ![cleared[@"cleanupPending"] boolValue] &&
          [remaining isEqual:@[@"LCContainerInfo.plist"]] && [files fileExistsAtPath:sample.path] &&
          [resetMetadata isEqual:[NSData dataWithContentsOfURL:resetMetadataURL]] &&
          [resetBindings isEqual:[NSData dataWithContentsOfURL:settings]],
          @"Clear data changed the binding or metadata or removed data outside the target");
    NSData *launchReset = [NSJSONSerialization dataWithJSONObject:@{@"scope": @"private", @"directory": target,
        @"bundleIdentifier": @"test.reader", @"container": toDelete} options:0 error:NULL];
    NSURL *launchURL = LCMGuestSwitchURL(launchReset, home.path, group.path, @"livecontainer");
    NSArray *parameters = [NSURLComponents componentsWithURL:launchURL resolvingAgainstBaseURL:NO].queryItems;
    Check([[parameters.lastObject value] isEqual:toDelete], @"Reset container was no longer selectable for launch");
    if (geteuid() != 0) {
        NSURL *blockedFile = [deletionFolder URLByAppendingPathComponent:@"Read-only fixture"];
        Check([@"data" writeToURL:blockedFile atomically:YES encoding:NSUTF8StringEncoding error:NULL] &&
              chmod(deletionFolder.fileSystemRepresentation, 0500) == 0, @"Could not restrict disposable container");
        NSDictionary *incomplete = ContainersRequest(@"clearContainerData", @"private", target, @[toDelete, fallback],
                                                     toDelete, home, group, YES);
        Check(chmod(deletionFolder.fileSystemRepresentation, 0700) == 0, @"Could not restore disposable container");
        Check([incomplete[@"cleanupPending"] boolValue] && [files fileExistsAtPath:blockedFile.path] &&
              [resetBindings isEqual:[NSData dataWithContentsOfURL:settings]],
              @"Failed cleanup did not report remaining data and preserve the binding");
    }
    NSDictionary *deleted = ContainersRequest(@"deleteContainer", @"private", target, @[toDelete, fallback], toDelete,
                                              home, group, YES);
    state = [NSDictionary dictionaryWithContentsOfURL:settings];
    Check([deleted[@"success"] boolValue] && ![deleted[@"cleanupPending"] boolValue] &&
          [state[@"LCDataUUID"] isEqual:fallback] && [state[@"LCContainers"] count] == 1 &&
          ![NSFileManager.defaultManager fileExistsAtPath:deletionFolder.path] &&
          [NSFileManager.defaultManager fileExistsAtPath:sample.path],
          @"Deletion did not remove exactly the target and update the default");

    MakeApp(sharedRoot, @"Shared Container Test", @{@"LCPatchRevision": @6});
    Check(!ChangeContainers(@"createContainer", @"shared", @"Shared Container Test.app", @[], @"Secondary", home, group, NO) &&
          ChangeContainers(@"createContainer", @"shared", @"Shared Container Test.app", @[], @"Shared", home, group, YES),
          @"Wrong shared container permissions");
    NSURL *sharedSettings = [sharedRoot URLByAppendingPathComponent:@"Shared Container Test.app/LCAppInfo.plist"];
    NSString *sharedDefault = [NSDictionary dictionaryWithContentsOfURL:sharedSettings][@"LCDataUUID"];
    NSURL *sharedFolder = [group URLByAppendingPathComponent:
        [@"LiveContainer/Data/Application/" stringByAppendingString:sharedDefault]];
    Check(!ChangeContainers(@"deleteContainer", @"shared", @"Shared Container Test.app", @[sharedDefault], sharedDefault,
                            home, group, NO) && [NSFileManager.defaultManager fileExistsAtPath:sharedFolder.path] &&
          ChangeContainers(@"deleteContainer", @"shared", @"Shared Container Test.app", @[sharedDefault], sharedDefault,
                           home, group, YES) && ![NSFileManager.defaultManager fileExistsAtPath:sharedFolder.path],
          @"Shared deletion ignored the primary instance or selected the wrong root");
    MakeApp(privateRoot, @"Active Container Test", @{@"LCPatchRevision": @6, @"LCDataUUID": @"in-use"});
    Check(!ChangeContainers(@"unbindContainer", @"private", @"Active Container Test.app", @[@"in-use"], @"in-use",
                            home, group, YES), @"Running container was unbound");
    NSURL *running = [dataRoot URLByAppendingPathComponent:@"in-use"];
    Check([NSFileManager.defaultManager createDirectoryAtURL:running withIntermediateDirectories:NO attributes:nil error:NULL] &&
          [@{@"appIdentifier": @"test.reader"} writeToURL:[running URLByAppendingPathComponent:@"LCContainerInfo.plist"]
                                                   error:NULL], @"Could not create active container fixture");
    Check(!ChangeContainers(@"deleteContainer", @"private", @"Active Container Test.app", @[@"in-use"], @"in-use",
                            home, group, YES) && [NSFileManager.defaultManager fileExistsAtPath:running.path],
          @"Running container was deleted");
    Check(!ChangeContainers(@"clearContainerData", @"private", @"Active Container Test.app", @[@"in-use"], @"in-use",
                            home, group, YES), @"Running container data was cleared");
    NSDictionary *runningPreferences = ContainerPreferences(@"Active Container Test.app", @"in-use", nil, nil, home, group);
    Check([runningPreferences[@"inUse"] isEqual:@YES] && !ContainerPreferences(@"Active Container Test.app", @"in-use", runningPreferences,
                                                      draft, home, group), @"Running container accepted a settings change");
    MakeApp(privateRoot, @"External Container Test", @{
        @"LCPatchRevision": @6, @"LCDataUUID": @"external",
        @"LCContainers": @[@{@"folderName": @"external", @"name": @"External", @"bookmarkData": [NSData data]}]
    });
    NSURL *external = [dataRoot URLByAppendingPathComponent:@"external"];
    Check([NSFileManager.defaultManager createDirectoryAtURL:external withIntermediateDirectories:NO attributes:nil error:NULL] &&
          [@{@"appIdentifier": @"test.reader"} writeToURL:[external URLByAppendingPathComponent:@"LCContainerInfo.plist"]
                                                   error:NULL], @"Could not create external container fixture");
    Check(!ChangeContainers(@"deleteContainer", @"private", @"External Container Test.app", @[@"external"], @"external",
                            home, group, YES) && [NSFileManager.defaultManager fileExistsAtPath:external.path],
          @"An external binding selected a local directory for deletion");
    Check(!ChangeContainers(@"clearContainerData", @"private", @"External Container Test.app", @[@"external"], @"external",
                            home, group, YES), @"An external binding selected local data for reset");
    NSDictionary *unavailable = ContainersRequest(@"containerPreferences", @"private", @"External Container Test.app",
                                                    @[@"external"], @"external", home, group, YES);
    Check([unavailable[@"externalUnavailable"] isEqual:@YES] &&
          !ChangeContainers(@"removeUnavailableExternalContainer", @"private", @"External Container Test.app",
                            @[@"stale"], @"external", home, group, YES) &&
          ChangeContainers(@"removeUnavailableExternalContainer", @"private", @"External Container Test.app",
                           @[@"external"], @"external", home, group, YES) &&
          [NSFileManager.defaultManager fileExistsAtPath:external.path],
          @"Unavailable bookmark removal did not preserve the local namesake or enforce the current binding");
}

static void TestRedirectedURL(NSURL *home, NSURL *group) {
    NSString *suite = [@"LCM.Redirect." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:suite];
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Applications"];
    NSArray *names = @[@"Redirect Visible", @"Redirect Locked", @"Redirect Hidden"];
    NSArray *schemes = @[@"fixture-visible", @"fixture-locked", @"fixture-hidden"];
    for (NSUInteger index = 0; index < names.count; index++) {
        MakeApp(root, names[index], @{@"LCPatchRevision": @7, @"LCDataUUID": @"redirect-container",
                                      @"isLocked": index == 1 ? @YES : @NO, @"isHidden": index == 2 ? @YES : @NO});
        NSURL *plist = [root URLByAppendingPathComponent:[names[index] stringByAppendingString:@".app/Info.plist"]];
        NSMutableDictionary *info = [NSMutableDictionary dictionaryWithContentsOfURL:plist];
        info[@"CFBundleURLTypes"] = @[@{@"CFBundleURLSchemes": @[schemes[index]]}];
        Check([info writeToURL:plist error:NULL], @"Could not register URL fixture");
    }
    NSString *link = @"fixture-visible://open?token=a%2Bb&name=two";
    NSDictionary *manual = LCMAppForLink(link, home.path, group.path, shared, NO, YES);
    Check([manual[@"catalog"][@"apps"][0][@"directory"] isEqual:@"Redirect Visible.app"] &&
          LCMCanLaunchWithLink(@{@"openURL": link, @"manualLink": @YES}, shared) &&
          !LCMCanLaunchWithLink(@{@"openURL": link}, shared) &&
          !LCMCanLaunchWithLink(@{@"openURL": link, @"manualLink": @1}, shared) &&
          !LCMCanLaunchWithLink(@{@"manualLink": @YES}, shared),
          @"Manual launch must work without automatic forwarding and require a typed request");
    [shared setObject:[schemes arrayByAddingObjectsFromArray:@[@"fixture-stale", @"livecontainer", @"https"]]
               forKey:@"LCGuestURLSchemes"];
    Check(!LCMRedirectedApp(link, home.path, group.path, shared, NO), @"Redirected URL ignored disabled preference");
    [shared setBool:YES forKey:@"LCRedirectURLToHost"];
    NSDictionary *visible = LCMRedirectedApp(link, home.path, group.path, shared, NO);
    Check([visible[@"state"] isEqual:@"ready"] &&
          [visible[@"catalog"][@"apps"][0][@"directory"] isEqual:@"Redirect Visible.app"], @"Visible URL did not resolve");
    NSDictionary *locked = LCMRedirectedApp(@"fixture-locked://open", home.path, group.path, shared, NO);
    Check([locked[@"state"] isEqual:@"authenticate"] && !locked[@"catalog"], @"Locked URL disclosed app metadata");
    Check([LCMRedirectedApp(@"fixture-locked://open", home.path, group.path, shared, YES)[@"state"] isEqual:@"ready"],
          @"Authenticated URL did not resolve");
    [shared setBool:YES forKey:@"LCStrictHiding"];
    Check([LCMRedirectedApp(@"fixture-hidden://open", home.path, group.path, shared, NO)[@"state"] isEqual:@"notFound"] &&
          [LCMRedirectedApp(@"fixture-stale://open", home.path, group.path, shared, NO)[@"state"] isEqual:@"notFound"] &&
          !LCMRedirectedApp(@"https://example.com/", home.path, group.path, shared, YES) &&
          !LCMRedirectedApp(@"livecontainer://open-url", home.path, group.path, shared, YES),
          @"Hidden, stale or reserved scheme escaped URL filtering");
    Check([LCMAppForLink(@"fixture-hidden://open", home.path, group.path, shared, NO, YES)[@"state"] isEqual:@"notFound"] &&
          [LCMAppForLink(@"fixture-locked://open", home.path, group.path, shared, NO, YES)[@"state"] isEqual:@"authenticate"] &&
          !LCMAppForLink(@"livecontainer://open-url", home.path, group.path, shared, YES, YES),
          @"A manual link bypassed visibility, authentication or reserved routes");
    NSMutableDictionary *fields = [@{@"scope": @"private", @"directory": @"Redirect Visible.app",
        @"bundleIdentifier": @"test.reader", @"container": @"redirect-container", @"openURL": link} mutableCopy];
    NSURL *(^route)(void) = ^NSURL *{
        NSData *data = [NSJSONSerialization dataWithJSONObject:fields options:0 error:NULL];
        return LCMGuestSwitchURL(data, home.path, group.path, @"livecontainer");
    };
    NSURLQueryItem *item = [NSURLComponents componentsWithURL:route() resolvingAgainstBaseURL:NO].queryItems.lastObject;
    NSData *payload = [[NSData alloc] initWithBase64EncodedString:item.value ?: @"" options:0];
    Check([item.name isEqual:@"open-url"] && [payload isEqual:[link dataUsingEncoding:NSUTF8StringEncoding]],
          @"Native route lost or changed the forwarded URL");
    fields[@"openURL"] = @"fixture-locked://open";
    Check(!route(), @"Native route accepted a URL for a different app");
    NSString *website = @"https://example.com/videos?id=a%2Bb";
    NSDictionary *associated = LCMAppForWebsite(website, @[@"test.reader"], home.path, group.path, shared, NO);
    Check([associated[@"state"] isEqual:@"ready"] &&
          [LCMAppForWebsite(website, @[@"test.absent"], home.path, group.path, shared, NO)[@"state"] isEqual:@"notFound"] &&
          !LCMAppForWebsite(@"http://example.com/videos", @[@"test.reader"], home.path, group.path, shared, NO),
          @"Website association resolved an invalid URL or an unrelated bundle identifier");
    fields[@"openURL"] = website;
    fields[@"manualLink"] = @YES;
    fields[@"associatedBundleIDs"] = @[@"test.reader"];
    item = [NSURLComponents componentsWithURL:route() resolvingAgainstBaseURL:NO].queryItems.lastObject;
    payload = [[NSData alloc] initWithBase64EncodedString:item.value ?: @"" options:0];
    Check([item.name isEqual:@"open-url"] && [payload isEqual:[website dataUsingEncoding:NSUTF8StringEncoding]],
          @"HTTPS association lost query encoding");
    fields[@"associatedBundleIDs"] = @[@"test.absent"];
    Check(!route(), @"HTTPS association opened a different app");
    fields[@"associatedBundleIDs"] = @[@"test.reader"];
    [fields removeObjectForKey:@"manualLink"];
    Check(!route(), @"HTTPS association accepted an automatic launch request");
    [shared removePersistentDomainForName:suite];
}

static void TestMultitaskSettings(NSUserDefaults *host) {
    NSString *suite = [@"LCM.Multitask.Shared." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:suite];
    NSData *(^request)(NSString *) = ^NSData *(NSString *json) {
        return LCMMultitaskSettingsRequest([json dataUsingEncoding:NSUTF8StringEncoding], host, shared);
    };
    NSData *initial = request(@"{\"operation\":\"read\"}");
    NSDictionary *settings = initial ? [NSJSONSerialization JSONObjectWithData:initial options:0 error:NULL] : nil;
    NSNumber *restartDefault = settings[@"toggles"][@"restartTerminatedApp"];
    Check([settings[@"mode"] isEqual:@0] && [settings[@"dockWidth"] isEqual:@80] &&
          LCMWorkspaceBoolean(restartDefault) && !restartDefault.boolValue,
          @"Unexpected initial multitask settings");
    Check(request(@"{\"operation\":\"set\",\"setting\":\"autoLaunch\",\"value\":true}") &&
          [host boolForKey:@"LCLaunchInMultitaskMode"] && ![shared objectForKey:@"LCLaunchInMultitaskMode"],
          @"Auto launch did not use Host defaults");
    Check(request(@"{\"operation\":\"set\",\"setting\":\"mode\",\"value\":1}") &&
          [shared integerForKey:@"LCMultitaskMode"] == 1 && ![host objectForKey:@"LCMultitaskMode"],
          @"Multitask mode did not use shared defaults");
    Check(request(@"{\"operation\":\"set\",\"setting\":\"dockWidth\",\"value\":92.5}") &&
          [shared doubleForKey:@"LCDockWidth"] == 92.5, @"Dock width did not use shared defaults");
    NSData *restart = request(@"{\"operation\":\"set\",\"setting\":\"restartTerminatedApp\",\"value\":true}");
    NSDictionary *updated = restart ? [NSJSONSerialization JSONObjectWithData:restart options:0 error:NULL] : nil;
    Check([updated[@"toggles"][@"restartTerminatedApp"] isEqual:@YES] && [shared boolForKey:@"LCRestartTerminatedApp"] &&
          ![host objectForKey:@"LCRestartTerminatedApp"], @"Automatic restart did not use shared defaults");
    Check(!request(@"{\"operation\":\"set\",\"setting\":\"mode\",\"value\":true}") &&
          !request(@"{\"operation\":\"set\",\"setting\":\"mode\",\"value\":0.5}") &&
          !request(@"{\"operation\":\"set\",\"setting\":\"dockWidth\",\"value\":121}") &&
          !request(@"{\"operation\":\"set\",\"setting\":\"autoLaunch\",\"value\":0}") &&
          !request(@"{\"operation\":\"set\",\"setting\":\"restartTerminatedApp\",\"value\":0}") &&
          !request(@"{\"operation\":\"set\",\"setting\":\"LCStrictHiding\",\"value\":false}"),
          @"Multitask settings accepted invalid values or keys");
    [shared removePersistentDomainForName:suite];
}

static void TestInterfacePreferences(NSUserDefaults *host) {
    NSString *suite = [@"LCM.Interface.Shared." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:suite];
    NSDictionary *(^request)(NSString *) = ^NSDictionary *(NSString *json) {
        NSData *data = LCMWorkspaceRequest([json dataUsingEncoding:NSUTF8StringEncoding], host, shared, nil, YES, nil, NO);
        return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    };
    NSDictionary *initial = request(@"{\"operation\":\"preferences\"}");
    Check(LCMWorkspaceBoolean(initial[@"dynamicColors"]) && [initial[@"dynamicColors"] isEqual:@YES] &&
          [initial[@"darkModeIcon"] isEqual:@NO] && [initial[@"dontSignNewApps"] isEqual:@NO],
          @"Interface defaults differed from LiveContainer");
    NSDictionary *colors = request(@"{\"operation\":\"setPreference\",\"preference\":\"dynamicColors\",\"value\":false}");
    NSDictionary *artwork = request(@"{\"operation\":\"setPreference\",\"preference\":\"darkModeIcon\",\"value\":true}");
    Check([colors[@"dynamicColors"] isEqual:@NO] && [[shared objectForKey:@"dynamicColors"] isEqual:@NO] &&
          [artwork[@"darkModeIcon"] isEqual:@YES] && [shared boolForKey:@"darkModeIcon"] &&
          ![host objectForKey:@"dynamicColors"] && ![host objectForKey:@"darkModeIcon"],
          @"Interface settings did not persist in shared defaults");
    Check(!request(@"{\"operation\":\"setPreference\",\"preference\":\"darkModeIcon\",\"value\":1}"),
          @"Interface preferences accepted a number in place of a boolean");
    NSDictionary *enabled = request(@"{\"operation\":\"setPreference\",\"preference\":\"dontSignNewApps\",\"value\":true}");
    NSDictionary *reloaded = request(@"{\"operation\":\"preferences\"}");
    Check([enabled[@"dontSignNewApps"] isEqual:@YES] && [reloaded[@"dontSignNewApps"] isEqual:@YES] &&
          [shared boolForKey:@"LCDontSignApp"] && ![host objectForKey:@"LCDontSignApp"],
          @"The installer preference did not persist in shared defaults");
    NSDictionary *disabled = request(@"{\"operation\":\"setPreference\",\"preference\":\"dontSignNewApps\",\"value\":false}");
    Check([disabled[@"dontSignNewApps"] isEqual:@NO] && ![shared boolForKey:@"LCDontSignApp"],
          @"The installer preference did not reset");
    NSString *strict = @"{\"operation\":\"setPreference\",\"preference\":\"strictHiding\",\"value\":true}";
    NSData *strictRequest = [strict dataUsingEncoding:NSUTF8StringEncoding];
    Check([initial[@"canEditStrictHiding"] isEqual:@NO] && [initial[@"strictHiding"] isEqual:@NO] &&
          !request(strict) && !LCMWorkspaceRequest(strictRequest, host, shared, nil, NO, nil, YES) &&
          ![shared boolForKey:@"LCStrictHiding"], @"Strict Hiding accepted an unauthorized write");
    NSData *authorized = LCMWorkspaceRequest(strictRequest, host, shared, nil, YES, nil, YES);
    NSDictionary *authorizedValues = authorized ? [NSJSONSerialization JSONObjectWithData:authorized options:0 error:NULL] : nil;
    Check([authorizedValues[@"canEditStrictHiding"] isEqual:@YES] &&
          [authorizedValues[@"strictHiding"] isEqual:@YES] && [shared boolForKey:@"LCStrictHiding"],
          @"Authorized Strict Hiding did not persist in shared defaults");
    NSData *unshared = LCMWorkspacePreferences(@{@"operation": @"preferences"}, host, nil, NO);
    NSDictionary *unsharedValues = [NSJSONSerialization JSONObjectWithData:unshared options:0 error:NULL];
    Check(unsharedValues && !unsharedValues[@"dontSignNewApps"] &&
          !LCMWorkspacePreferences(@{@"operation": @"setPreference", @"preference": @"dontSignNewApps", @"value": @YES},
                                   host, nil, NO),
          @"The installer preference was exposed without shared defaults");
    [shared removePersistentDomainForName:suite];
}

static void TestProtectedApps(NSURL *home, NSURL *group, NSUserDefaults *shared) {
    NSURL *root = [home URLByAppendingPathComponent:@"Documents/Applications"];
    MakeApp(root, @"Protection Fixture", @{@"LCPatchRevision": @6});
    NSURL *manifestURL = [root URLByAppendingPathComponent:@"Protection Fixture.app/Info.plist"];
    NSMutableDictionary *manifest = [NSMutableDictionary dictionaryWithContentsOfURL:manifestURL];
    manifest[@"CFBundleURLTypes"] = @[@{@"CFBundleURLSchemes": @[@"fixture-protected"]}];
    Check([manifest writeToURL:manifestURL error:NULL], @"Could not write fixture URL schemes");
    [shared setObject:@[@"fixture-protected"] forKey:@"LCGuestURLSchemes"];
    BOOL previousStrictHiding = [shared boolForKey:@"LCStrictHiding"];
    [shared setBool:NO forKey:@"LCStrictHiding"];
    NSDictionary *(^presentation)(BOOL) = ^NSDictionary *(BOOL primary) {
        NSData *data = LCMWorkspaceRequest([@"{\"operation\":\"hiddenAppPresentation\"}"
            dataUsingEncoding:NSUTF8StringEncoding], shared, shared, home.path, primary, group.path, NO);
        return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    };
    NSDictionary *(^lockedPresentation)(void) = ^NSDictionary *{
        NSData *data = LCMWorkspaceRequest([@"{\"operation\":\"lockedAppPresentation\"}"
            dataUsingEncoding:NSUTF8StringEncoding], shared, shared, home.path, YES, group.path, NO);
        return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    };
    NSDictionary *baseline = presentation(YES);
    Check([baseline[@"placeholderCount"] isKindOfClass:NSNumber.class] && !presentation(NO),
          @"Hidden app presentation returned an invalid count or allowed a secondary host");
    NSData *(^request)(NSString *, BOOL, BOOL, BOOL) = ^NSData *(NSString *op, BOOL hidden, BOOL locked, BOOL authorized) {
        return LCMProtectedAppsRequest(@{@"operation": op, @"directory": @"Protection Fixture.app",
                                         @"scope": @"private", @"bundleIdentifier": @"test.reader",
                                         @"expectedHidden": @(hidden), @"expectedLocked": @(locked)},
                                       authorized, home.path, group.path, shared);
    };
    Check(!request(@"list", NO, NO, NO) && !request(@"listActive", NO, NO, NO) && !request(@"hide", NO, NO, NO),
          @"An unauthorized session accessed protected apps");
    Check(request(@"hide", NO, NO, YES) != nil && !request(@"unlock", NO, NO, YES) &&
          ![[shared stringArrayForKey:@"LCGuestURLSchemes"] containsObject:@"fixture-protected"],
          @"Hide did not save native protection or reject stale flags");
    Check([presentation(YES) isEqual:@{@"placeholderCount": @([baseline[@"placeholderCount"] integerValue] + 1)}],
          @"Anonymous presentation did not return only the new hidden count");
    [shared setBool:YES forKey:@"LCStrictHiding"];
    Check([presentation(YES) isEqual:@{}], @"Strict hiding disclosed a placeholder count");
    NSDictionary *locked = lockedPresentation();
    Check([locked[@"version"] isEqual:@1] && [locked[@"apps"] count] > 0, @"Strict hiding removed the locked-only cards");
    for (NSDictionary *preview in locked[@"apps"]) {
        Check([preview[@"isLocked"] isEqual:@YES] && [preview[@"isHidden"] isEqual:@NO] &&
              !preview[@"containers"] && !preview[@"defaultContainerID"],
              @"Locked preview disclosed a hidden copy or a private data container");
    }
    [shared setBool:NO forKey:@"LCStrictHiding"];
    NSData *catalog = request(@"list", NO, NO, YES);
    NSDictionary *response = [NSJSONSerialization JSONObjectWithData:catalog options:0 error:NULL];
    NSData *activeCatalog = request(@"listActive", NO, NO, YES);
    Check(activeCatalog && [response isEqual:[NSJSONSerialization JSONObjectWithData:activeCatalog options:0 error:NULL]],
          @"Active protection refresh returned a different catalog");
    NSPredicate *fixture = [NSPredicate predicateWithFormat:@"directory == %@", @"Protection Fixture.app"];
    NSDictionary *entry = [response[@"apps"] filteredArrayUsingPredicate:fixture].firstObject;
    Check([entry[@"isHidden"] isEqual:@YES] && [entry[@"isLocked"] isEqual:@YES], @"Protected catalog lost the flags");
    NSMutableDictionary *target = [@{@"directory": @"Protection Fixture.app", @"scope": @"private",
        @"bundleIdentifier": @"test.reader", @"expectedHidden": @YES, @"expectedLocked": @YES} mutableCopy];
    NSURL *(^launch)(BOOL) = ^NSURL *(BOOL protectedLaunch) {
        NSData *data = [NSJSONSerialization dataWithJSONObject:target options:0 error:NULL];
        return LCMGuestLaunchURLWithProtection(data, home.path, group.path, @"livecontainer", YES, protectedLaunch);
    };
    Check(!launch(NO), @"Public launch accepted a protected app");
    target[@"expectedHidden"] = @NO;
    Check(!launch(YES), @"Protected launch accepted stale flags");
    target[@"expectedHidden"] = @YES;
    target[@"container"] = @"unknown-container";
    Check(!launch(YES), @"Protected launch accepted an unbound data container");
    [target removeObjectForKey:@"container"];
    Check([launch(YES).host isEqual:@"livecontainer-launch"], @"Protected launch did not build the native route");
    NSURL *metadataURL = [[manifestURL URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"LCAppInfo.plist"];
    NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfURL:metadataURL];
    target[@"container"] = metadata[@"LCDataUUID"];
    Check([metadata[@"isHidden"] isEqual:@YES] && [metadata[@"isLocked"] isEqual:@YES] && target[@"container"] &&
          [[[NSURLComponents componentsWithURL:launch(YES) resolvingAgainstBaseURL:NO] queryItems].lastObject.value
           isEqual:target[@"container"]], @"Protected first launch modified visibility or lost the selected container");
    NSData *publicCatalog = LCMVisibleAppCatalog(home.path, group.path);
    NSDictionary *visible = [NSJSONSerialization JSONObjectWithData:publicCatalog options:0 error:NULL];
    Check([visible[@"apps"] filteredArrayUsingPredicate:fixture].count == 0, @"Protected app leaked into the public catalog");
    Check(request(@"unhide", YES, YES, YES) && [presentation(YES) isEqual:baseline] &&
          request(@"unlock", NO, YES, YES) &&
          [[shared stringArrayForKey:@"LCGuestURLSchemes"] containsObject:@"fixture-protected"],
          @"Unhide or unlock did not restore visibility and routing");
    Check(!launch(YES) && launch(NO), @"Formerly protected copy did not return to the public launch path");
    [shared setBool:previousStrictHiding forKey:@"LCStrictHiding"];
    Check([NSFileManager.defaultManager removeItemAtURL:[root URLByAppendingPathComponent:@"Protection Fixture.app"]
                                                error:NULL], @"Could not remove the protection fixture");
}

static NSData *TweakTestImage(void) {
    NSMutableData *data = [NSMutableData dataWithLength:4096];
    struct mach_header_64 *header = data.mutableBytes;
    header->magic = MH_MAGIC_64;
    header->cputype = CPU_TYPE_ARM64;
    header->filetype = MH_DYLIB;
    header->ncmds = 1;
    header->sizeofcmds = sizeof(struct segment_command_64) + sizeof(struct section_64);
    struct segment_command_64 *segment = (struct segment_command_64 *)(header + 1);
    segment->cmd = LC_SEGMENT_64;
    segment->cmdsize = header->sizeofcmds;
    segment->filesize = data.length;
    segment->nsects = 1;
    struct section_64 *section = (struct section_64 *)(segment + 1);
    section->offset = 1024;
    section->size = 1;
    ((char *)data.mutableBytes)[section->offset] = 'X';
    return data;
}

static void TestTweakImport(NSUserDefaults *defaults, NSURL *home) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *tweaks = [home URLByAppendingPathComponent:@"Documents/Tweaks" isDirectory:YES];
    NSURL *destination = [tweaks URLByAppendingPathComponent:@"Guest Tweaks.disabled"];
    NSURL *library = [home URLByAppendingPathComponent:@"Sample.dylib"];
    NSURL *framework = [home URLByAppendingPathComponent:@"Sample.framework" isDirectory:YES];
    NSData *image = TweakTestImage();
    Check([image writeToURL:library atomically:YES] &&
          [files createDirectoryAtURL:framework withIntermediateDirectories:NO attributes:nil error:NULL] &&
          [@{@"CFBundleExecutable": @"Sample"} writeToURL:[framework URLByAppendingPathComponent:@"Info.plist"] error:NULL] &&
          [image writeToURL:[framework URLByAppendingPathComponent:@"Sample"] atomically:YES],
          @"Could not create tweak import fixtures");
    id (^import)(NSURL *, NSString *, BOOL) = ^id(NSURL *url, NSString *name, BOOL primary) {
        NSData *request = [NSJSONSerialization dataWithJSONObject:@{@"operation": @"importTweak",
            @"name": name, @"source": url.path, @"path": @[@"Guest Tweaks.disabled"]} options:0 error:NULL];
        return LCMWorkspaceRequest(request, defaults, defaults, home.path, primary, nil, NO);
    };
    Check(import(library, @"Sample.dylib", NO) == nil, @"Secondary Host accepted a tweak import");
    Check(import(library, @"TweakLoader.dylib", YES) == nil, @"Imported over the reserved loader name");
    Check(import(home, @"Home.framework", YES) == nil, @"Import accepted an unrelated directory as a framework");
    Check(import(library, @"Sample.dylib", YES) != nil, @"Could not import a thin library into a nested folder");
    NSURL *importedLibrary = [destination URLByAppendingPathComponent:@"Sample.dylib"];
    NSData *patched = [NSData dataWithContentsOfURL:importedLibrary];
    size_t initialEnd = sizeof(struct mach_header_64) + sizeof(struct segment_command_64) + sizeof(struct section_64);
    const struct mach_header_64 *header = patched.bytes;
    Check(patched.length == image.length && header->ncmds == 3 && ((const char *)patched.bytes)[1024] == 'X' &&
          strcmp((const char *)patched.bytes + initialEnd + sizeof(struct rpath_command), "@executable_path/../../Tweaks") == 0,
          @"Imported library did not preserve its payload or add the native search paths");
    Check([[NSData dataWithContentsOfURL:library] isEqualToData:image], @"Import changed the source library");
    Check(import(library, @"Sample.dylib", YES) == nil &&
          [[NSData dataWithContentsOfURL:importedLibrary] isEqualToData:patched], @"Import replaced an existing tweak");
    Check(import(framework, @"Sample.framework", YES) != nil, @"Could not import an iOS framework");
    Check([[NSData dataWithContentsOfURL:[destination URLByAppendingPathComponent:@"Sample.framework/Sample"]]
          isEqualToData:patched], @"Framework executable was not prepared");
    NSURL *alias = [home URLByAppendingPathComponent:@"Alias.framework"];
    Check([files createSymbolicLinkAtURL:alias withDestinationURL:framework error:NULL] &&
          import(alias, @"Alias.framework", YES) == nil, @"Import followed a symlink to a framework");
    Check([files createSymbolicLinkAtURL:[framework URLByAppendingPathComponent:@"External"]
                   withDestinationURL:library error:NULL] && import(framework, @"Unsafe.framework", YES) == nil,
          @"Import accepted a symlink inside a framework");
    NSMutableData *invalid = image.mutableCopy;
    ((struct mach_header_64 *)invalid.mutableBytes)->sizeofcmds = UINT32_MAX;
    Check([invalid writeToURL:library atomically:YES] && import(library, @"Malformed.dylib", YES) == nil,
          @"Import accepted an out-of-bounds load command area");
    invalid = image.mutableCopy;
    ((char *)invalid.mutableBytes)[initialEnd] = 'X';
    Check([invalid writeToURL:library atomically:YES] && import(library, @"No Padding.dylib", YES) == nil,
          @"Import overwrote occupied header space");
    NSMutableData *universal = [NSMutableData dataWithLength:8192];
    struct fat_header *fat = universal.mutableBytes;
    fat->magic = FAT_CIGAM;
    fat->nfat_arch = CFSwapInt32HostToBig(1);
    struct fat_arch *arch = (struct fat_arch *)(fat + 1);
    arch->cputype = CFSwapInt32HostToBig(CPU_TYPE_ARM64);
    arch->offset = CFSwapInt32HostToBig(4096);
    arch->size = CFSwapInt32HostToBig((uint32_t)image.length);
    memcpy((char *)universal.mutableBytes + 4096, image.bytes, image.length);
    Check([universal writeToURL:library atomically:YES] && import(library, @"Universal.dylib", YES) != nil,
          @"Import could not prepare a universal library");
    NSArray *entries = [files contentsOfDirectoryAtPath:destination.path error:NULL];
    Check(entries.count == 3, @"Import left temporary or rejected entries in Tweaks");
    for (NSString *entry in entries) {
        Check(![entry hasPrefix:@"."], @"Import leaked a staging directory");
    }
    for (NSString *entry in @[@"Sample.dylib", @"Sample.framework", @"Universal.dylib"]) {
        Check([files removeItemAtURL:[destination URLByAppendingPathComponent:entry] error:NULL],
              @"Could not clean up imported test fixtures");
    }
}

static void TestDanglingFolderMigration(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Migration/Home" isDirectory:YES];
    NSURL *group = [base URLByAppendingPathComponent:@"Migration/Group" isDirectory:YES];
    NSURL *private = [home URLByAppendingPathComponent:@"Documents"];
    NSURL *shared = [group URLByAppendingPathComponent:@"LiveContainer"];
    MakeApp([private URLByAppendingPathComponent:@"Applications"], @"Private", @{});
    NSURL *applications = [shared URLByAppendingPathComponent:@"Applications"];
    MakeApp(applications, @"Hidden", @{@"isHidden": @YES, @"LCDataUUID": @"Bound", @"LCTweakFolder": @"Keep"});
    NSFileManager *files = NSFileManager.defaultManager;
    for (NSString *relative in @[@"Data/Application/Bound", @"Data/Application/Active", @"Data/Application/Move",
                                  @"Data/Application/Conflict", @"Tweaks/Keep.disabled", @"Tweaks/Loose"]) {
        Check([files createDirectoryAtURL:[shared URLByAppendingPathComponent:relative]
               withIntermediateDirectories:YES attributes:nil error:NULL], @"Could not create shared migration fixture");
    }
    Check([files createDirectoryAtURL:[private URLByAppendingPathComponent:@"Data/Application/Conflict"]
           withIntermediateDirectories:YES attributes:nil error:NULL], @"Could not create collision fixture");
    Check([files createSymbolicLinkAtURL:[shared URLByAppendingPathComponent:@"Tweaks/Alias"]
               withDestinationURL:private error:NULL], @"Could not create migration symlink");
    NSURL *loader = [shared URLByAppendingPathComponent:@"Tweaks/TweakLoader.dylib"];
    Check([[@"test" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:loader atomically:YES], @"Could not create loader fixture");
    NSData *request = [@"{\"operation\":\"move\"}" dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *(^move)(NSString *, BOOL) = ^NSDictionary *(NSString *groupPath, BOOL primary) {
        return LCMMoveDanglingFoldersRequest(request, home.path, groupPath, primary, ^BOOL(NSString *name) {
            return [name isEqual:@"Active"];
        });
    };
    Check(move(group.path, NO) == nil && move(nil, YES) == nil, @"Moved data without a distinct primary App Group");
    MakeApp(applications, @"Invalid", @{@"LCTweakFolder": @123});
    Check(move(group.path, YES) == nil &&
          [files removeItemAtURL:[applications URLByAppendingPathComponent:@"Invalid.app"] error:NULL],
          @"Moved data despite malformed shared bindings");
    LCMWorkspaceTweakSigning = YES;
    Check(move(group.path, YES) == nil, @"Moved tweaks during signing");
    LCMWorkspaceTweakSigning = NO;
    NSDictionary *result = move(group.path, YES);
    Check([result[@"dataMoved"] isEqual:@1] && [result[@"tweaksMoved"] isEqual:@1] &&
          [result[@"skipped"] isEqual:@1], @"Migration did not report moves and the existing destination");
    for (NSString *relative in @[@"Data/Application/Bound", @"Data/Application/Active", @"Data/Application/Conflict",
                                  @"Tweaks/Keep.disabled", @"Tweaks/Alias", @"Tweaks/TweakLoader.dylib"]) {
        Check([files fileExistsAtPath:[shared URLByAppendingPathComponent:relative].path], @"Migration moved a protected item");
    }
    for (NSString *relative in @[@"Data/Application/Move", @"Tweaks/Loose"]) {
        NSURL *source = [shared URLByAppendingPathComponent:relative];
        NSURL *destination = [private URLByAppendingPathComponent:relative];
        Check(![files fileExistsAtPath:source.path] && [files moveItemAtURL:destination toURL:source error:NULL],
              @"Migration did not move the item, or fixture could not be restored");
    }
}

static void TestAppGroupTransfer(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Migration/Home" isDirectory:YES];
    NSURL *group = [base URLByAppendingPathComponent:@"Migration/Group" isDirectory:YES];
    NSURL *source = [home URLByAppendingPathComponent:@"Documents/Data/AppGroup" isDirectory:YES];
    NSURL *target = [group URLByAppendingPathComponent:@"LiveContainer/Data/AppGroup" isDirectory:YES];
    NSURL *payload = [source URLByAppendingPathComponent:@"group.fixture" isDirectory:YES];
    NSFileManager *files = NSFileManager.defaultManager;
    Check([files createDirectoryAtURL:payload withIntermediateDirectories:YES attributes:nil error:NULL] &&
          [files createDirectoryAtURL:target withIntermediateDirectories:YES attributes:nil error:NULL],
          @"Could not create App Group transfer fixtures");
    NSData *contents = [@"payload" dataUsingEncoding:NSUTF8StringEncoding];
    Check([contents writeToURL:[payload URLByAppendingPathComponent:@"state.bin"] atomically:YES] &&
          [contents writeToURL:[source URLByAppendingPathComponent:@".source-metadata"] atomically:YES],
          @"Could not write transfer data");
    NSDictionary *(^run)(NSString *, BOOL) = ^NSDictionary *(NSString *operation, BOOL primary) {
        NSData *request = [NSJSONSerialization dataWithJSONObject:@{@"operation": operation} options:0 error:NULL];
        return LCMMoveDanglingFoldersRequest(request, home.path, group.path, primary, ^BOOL(__unused NSString *name) {
            return NO;
        });
    };
    NSString *toShared = @"moveAppGroupToShared";
    NSString *toPrivate = @"moveAppGroupToPrivate";
    Check(run(toShared, NO) == nil && [run(@"capabilities", YES)[@"moveAppGroup"] isEqual:@YES],
          @"Incorrect App Group transfer capability");
    NSURL *conflict = [target URLByAppendingPathComponent:@".occupied"];
    Check([contents writeToURL:conflict atomically:YES] &&
          [run(toShared, YES)[@"state"] isEqual:@"destinationNotEmpty"] &&
          [files fileExistsAtPath:payload.path] && [files removeItemAtURL:conflict error:NULL],
          @"App Group transfer did not guard a nonempty destination");
    Check([files removeItemAtURL:target error:NULL] &&
          [files createSymbolicLinkAtURL:target withDestinationURL:source error:NULL] &&
          run(toShared, YES) == nil && [files fileExistsAtPath:payload.path] &&
          [files removeItemAtURL:target error:NULL], @"App Group transfer traversed a symlink");
    NSDictionary *outbound = run(toShared, YES);
    Check([outbound[@"state"] isEqual:@"complete"] && [outbound[@"moved"] isEqual:@2] &&
          ![files fileExistsAtPath:payload.path] &&
          [[NSData dataWithContentsOfURL:[target URLByAppendingPathComponent:@"group.fixture/state.bin"]] isEqual:contents] &&
          [files fileExistsAtPath:[target URLByAppendingPathComponent:@".source-metadata"].path],
          @"App Group transfer lost data going to shared storage");
    NSDictionary *inbound = run(toPrivate, YES);
    Check([inbound[@"state"] isEqual:@"complete"] && [inbound[@"moved"] isEqual:@2] &&
          [[NSData dataWithContentsOfURL:[payload URLByAppendingPathComponent:@"state.bin"]] isEqual:contents] &&
          [files contentsOfDirectoryAtPath:target.path error:NULL].count == 0,
          @"App Group transfer lost data coming back to private storage");
}

static void TestBulkCleanup(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Bulk/Home" isDirectory:YES];
    NSURL *group = [base URLByAppendingPathComponent:@"Bulk/Group" isDirectory:YES];
    NSURL *apps = [home URLByAppendingPathComponent:@"Documents/Applications" isDirectory:YES];
    NSURL *shared = [group URLByAppendingPathComponent:@"LiveContainer/Applications" isDirectory:YES];
    NSURL *data = [home URLByAppendingPathComponent:@"Documents/Data/Application" isDirectory:YES];
    NSFileManager *files = NSFileManager.defaultManager;
    MakeApp(apps, @"Protected", @{@"isHidden": @YES, @"LCDataUUID": @"HiddenData"});
    MakeApp(shared, @"Shared", @{@"LCContainers": @[@{@"folderName": @"SharedData"}]});
    for (NSString *name in @[@"HiddenData", @"SharedData", @"ActiveData", @"Orphan", @".lcm-removed-old"]) {
        Check([files createDirectoryAtURL:[data URLByAppendingPathComponent:name] withIntermediateDirectories:YES
                                attributes:nil error:NULL], @"Could not create cleanup data");
    }
    Check([files createSymbolicLinkAtURL:[data URLByAppendingPathComponent:@"Alias"]
                      withDestinationURL:home error:NULL], @"Could not create cleanup symlink");
    NSMutableArray *cleared = [NSMutableArray array];
    NSDictionary *(^run)(NSDictionary *, BOOL) = ^NSDictionary *(NSDictionary *fields, BOOL primary) {
        NSData *request = [NSJSONSerialization dataWithJSONObject:fields options:0 error:NULL];
        return LCMCleanupUnusedRequest(request, home.path, group.path, nil, primary, NO, ^BOOL(NSString *name) {
            return [name isEqual:@"ActiveData"];
        }, ^BOOL(NSString *name) {
            [cleared addObject:name];
            return NO;
        });
    };
    NSDictionary *review = @{@"operation": @"review"};
    Check(run(review, NO) == nil, @"Secondary instance reviewed private data");
    NSDictionary *preview = run(review, YES);
    Check([preview[@"count"] isEqual:@1] && preview.count == 2 &&
          [preview[@"ticket"] isKindOfClass:NSString.class], @"Review exposed protected data or the wrong count");
    NSDictionary *confirmation = @{@"operation": @"clean", @"ticket": preview[@"ticket"]};
    MakeApp(apps, @"Moved", @{@"LCDataUUID": @"Orphan"});
    Check(run(confirmation, YES) == nil && cleared.count == 0, @"Stale cleanup removed newly bound data");
    NSURL *moved = [apps URLByAppendingPathComponent:@"Moved.app"];
    Check([files removeItemAtURL:moved error:NULL], @"Could not reset stale cleanup fixture");
    MakeApp(apps, @"Invalid", @{@"LCContainers": @[@{}]});
    Check(run(review, YES) == nil, @"Review accepted malformed container bindings");
    Check([files removeItemAtURL:[apps URLByAppendingPathComponent:@"Invalid.app"] error:NULL],
          @"Could not reset invalid cleanup fixture");
    MakeApp(apps, @"Invalid\\Directory", nil);
    Check(run(review, YES) == nil &&
          [files removeItemAtURL:[apps URLByAppendingPathComponent:@"Invalid\\Directory.app"] error:NULL],
          @"Review ignored an unrecognized application directory");
    preview = run(review, YES);
    Check([preview[@"count"] isEqual:@1], @"Expected one orphan after removing fixture binding");
    confirmation = @{@"operation": @"clean", @"ticket": preview[@"ticket"]};
    NSDictionary *result = run(confirmation, YES);
    Check([result[@"removed"] isEqual:@1] && [result[@"incomplete"] isEqual:@YES] &&
          [cleared isEqual:@[@"Orphan"]] && run(confirmation, YES) == nil,
          @"Cleanup did not report Keychain failure or accepted ticket reuse");
    NSURL *orphan = [data URLByAppendingPathComponent:@"Orphan"];
    Check(![files fileExistsAtPath:orphan.path], @"Cleanup left the reviewed data folder");
    for (NSString *name in @[@"HiddenData", @"SharedData", @"ActiveData", @"Alias", @".lcm-removed-old"]) {
        Check([files fileExistsAtPath:[data URLByAppendingPathComponent:name].path], @"Cleanup touched a protected folder");
    }
    Check([files createDirectoryAtURL:orphan withIntermediateDirectories:NO attributes:nil error:NULL],
          @"Could not restore orphan for UI fixture");
}

static void TestKeychainCleanup(void) {
    NSArray *classes = @[(__bridge id)kSecClassGenericPassword, (__bridge id)kSecClassInternetPassword,
                         (__bridge id)kSecClassCertificate, (__bridge id)kSecClassKey, (__bridge id)kSecClassIdentity];
    NSMutableArray *visited = [NSMutableArray array];
    NSArray<NSNumber *> *(^clear)(void) = ^NSArray<NSNumber *> *{
        return LCMRemoveAccessibleKeychainItems(^OSStatus(CFDictionaryRef query) {
            NSDictionary *fields = (__bridge NSDictionary *)query;
            id itemClass = fields[(__bridge NSString *)kSecClass];
            Check(fields.count == 2 &&
                  [fields[(__bridge NSString *)kSecAttrSynchronizable] isEqual:(__bridge id)kSecAttrSynchronizableAny],
                  @"Keychain cleanup changed the native Security query");
            [visited addObject:itemClass];
            if ([itemClass isEqual:(__bridge id)kSecClassKey]) {
                return errSecMissingEntitlement;
            }
            return [itemClass isEqual:classes.firstObject] ? errSecSuccess : errSecItemNotFound;
        });
    };
    NSData *clean = [@"{\"operation\":\"clear\"}" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *capabilities = [@"{\"operation\":\"capabilities\"}" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *unexpected = [@"{\"operation\":\"clear\",\"filter\":\"unsupported\"}" dataUsingEncoding:NSUTF8StringEncoding];
    Check(!LCMKeychainCleanupRequest(clean, NO, clear) && !LCMKeychainCleanupRequest(unexpected, YES, clear) &&
          [LCMKeychainCleanupRequest(capabilities, YES, clear)[@"clearKeychain"] isEqual:@YES] && !visited.count,
          @"Keychain cleanup ran before an eligible clear request");
    NSDictionary *result = LCMKeychainCleanupRequest(clean, YES, clear);
    Check([result isEqual:@{@"errors": @[@(errSecMissingEntitlement)]}] && [visited isEqual:classes],
          @"Keychain cleanup skipped a class or reported success for a Security failure");
}

static void TestDataManagementFolders(NSURL *base) {
    NSURL *root = [base URLByAppendingPathComponent:@"Folders" isDirectory:YES];
    NSURL *home = [root URLByAppendingPathComponent:@"Home"];
    NSURL *group = [root URLByAppendingPathComponent:@"Group"];
    NSURL *documents = [home URLByAppendingPathComponent:@"Documents"];
    NSURL *shared = [group URLByAppendingPathComponent:@"LiveContainer"];
    NSURL *apps = [documents URLByAppendingPathComponent:@"Applications"];
    NSURL *bundle = [root URLByAppendingPathComponent:@"LiveContainer #1.app"];
    NSFileManager *files = NSFileManager.defaultManager;
    for (NSURL *directory in @[apps, shared, bundle]) {
        Check([files createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:NULL],
              @"Could not create the directory fixture");
    }
    NSDictionary *filza = @{@"LCPatchRevision": @7, @"LCOrignalBundleIdentifier": @"com.tigisoftware.Filza",
        @"LCDataUUID": @"FilzaData"};
    NSMutableDictionary *hidden = [filza mutableCopy];
    hidden[@"isHidden"] = @YES;
    MakeApp(apps, @"Filza", hidden);
    NSDictionary *folders = LCMDataManagementFolders(home.path, group.path, bundle);
    Check([folders[@"paths"] isEqual:@{@"private": documents.path, @"shared": shared.path, @"bundle": bundle.path}] &&
          [folders[@"canOpenFilza"] isEqual:@NO] &&
          [LCMDataManagementFolders(home.path, nil, bundle)[@"paths"][@"shared"] isEqual:documents.path] &&
          !LCMDataManagementFilzaRoute(@"private", home.path, group.path, bundle, @"livecontainer"),
          @"Directory list used the wrong Host roots or exposed a hidden Filza");
    MakeApp(apps, @"Filza", filza);
    NSURL *route = LCMDataManagementFilzaRoute(@"bundle", home.path, group.path, bundle, @"livecontainer");
    NSURLComponents *components = [NSURLComponents componentsWithURL:route resolvingAgainstBaseURL:NO];
    NSString *encoded = components.queryItems.lastObject.value;
    NSData *decoded = [[NSData alloc] initWithBase64EncodedString:encoded ?: @"" options:0];
    NSURLComponents *target = [NSURLComponents componentsWithString:[[NSString alloc] initWithData:decoded encoding:NSUTF8StringEncoding] ?: @""];
    Check([LCMDataManagementFolders(home.path, group.path, bundle)[@"canOpenFilza"] isEqual:@YES] &&
          [components.host isEqual:@"livecontainer-launch"] &&
          [components.queryItems.firstObject.value isEqual:@"Filza.app"] &&
          [components.queryItems.lastObject.name isEqual:@"open-url"] &&
          [target.scheme isEqual:@"filza"] && [target.host isEqual:@"view"] &&
          [target.path isEqual:[bundle.path stringByAppendingString:@"/."]] &&
          !LCMDataManagementFilzaRoute(@"/private/var", home.path, group.path, bundle, @"livecontainer"),
          @"Directory handoff did not use the selected Host directory and native launch route");
}

static void TestApplicationCacheCleanup(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Bulk/Home" isDirectory:YES];
    NSURL *group = [base URLByAppendingPathComponent:@"Bulk/Group" isDirectory:YES];
    NSURL *apps = [home URLByAppendingPathComponent:@"Documents/Applications" isDirectory:YES];
    NSFileManager *files = NSFileManager.defaultManager;
    MakeApp(apps, @"CachePrivate", @{@"LCDataUUID": @"PrivateCache"});
    MakeApp(apps, @"CacheSecondReference", @{@"LCContainers": @[@{@"folderName": @"PrivateCache"}]});
    MakeApp(apps, @"CacheActive", @{@"LCDataUUID": @"ActiveData"});
    MakeApp(apps, @"CacheUnresolved", @{@"LCContainers": @[@{@"folderName": @"BookmarkCache",
        @"bookmarkData": [@"invalid" dataUsingEncoding:NSUTF8StringEncoding]}]});
    NSArray<NSURL *> *cleanedRoots = @[home, [home URLByAppendingPathComponent:@"Documents/SideStore"],
        [home URLByAppendingPathComponent:@"Documents/Data/Application/PrivateCache"],
        [home URLByAppendingPathComponent:@"Documents/Data/Application/HiddenData"],
        [group URLByAppendingPathComponent:@"LiveContainer/Data/Application/SharedData"]];
    NSArray<NSURL *> *preservedRoots = @[[home URLByAppendingPathComponent:@"Documents/Data/Application/ActiveData"],
        [home URLByAppendingPathComponent:@"Documents/Data/Application/Orphan"],
        [home URLByAppendingPathComponent:@"Documents/Data/Application/BookmarkCache"]];
    NSData *marker = [@"marker" dataUsingEncoding:NSUTF8StringEncoding];
    void (^seed)(NSArray<NSURL *> *) = ^(NSArray<NSURL *> *roots) {
        for (NSURL *root in roots) {
            NSURL *cache = [root URLByAppendingPathComponent:@"Library/Caches/Nested" isDirectory:YES];
            Check([files createDirectoryAtURL:cache withIntermediateDirectories:YES attributes:nil error:NULL] &&
                  [marker writeToURL:[cache URLByAppendingPathComponent:@"marker"] atomically:YES] &&
                  [marker writeToURL:[root URLByAppendingPathComponent:@"Library/keep"] atomically:YES],
                  @"Could not seed the application cache fixture");
        }
    };
    seed(cleanedRoots);
    seed(preservedRoots);
    NSDictionary *(^run)(NSString *, BOOL) = ^NSDictionary *(NSString *operation, BOOL primary) {
        NSData *request = [NSJSONSerialization dataWithJSONObject:@{@"operation": operation} options:0 error:NULL];
        return LCMCleanupUnusedRequest(request, home.path, group.path, nil, primary, YES, ^BOOL(NSString *name) {
            return [name isEqual:@"ActiveData"];
        }, ^BOOL(__unused NSString *name) {
            return NO;
        });
    };
    Check([run(@"capabilities", YES)[@"clearCaches"] isEqual:@YES] && !run(@"clearCaches", NO),
          @"Application cache cleanup exposed the wrong capability");
    Check([run(@"clearCaches", YES) isEqual:@{@"cleaned": @5, @"incomplete": @YES}],
          @"Application cache cleanup did not report deduplicated roots and skipped containers");
    for (NSURL *root in cleanedRoots) {
        NSURL *cache = [root URLByAppendingPathComponent:@"Library/Caches"];
        Check([files fileExistsAtPath:cache.path] &&
              ![files fileExistsAtPath:[cache URLByAppendingPathComponent:@"Nested"].path] &&
              [files fileExistsAtPath:[root URLByAppendingPathComponent:@"Library/keep"].path],
              @"Application cache cleanup touched files outside the cache or left cache contents");
    }
    for (NSURL *root in preservedRoots) {
        Check([files fileExistsAtPath:[root URLByAppendingPathComponent:@"Library/Caches/Nested/marker"].path],
              @"Application cache cleanup touched an active, unbound, or unresolved container");
    }
    seed(cleanedRoots);
}

static void TestTemporaryFileCleanup(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Bulk/Home" isDirectory:YES];
    NSURL *tmp = [home URLByAppendingPathComponent:@"tmp" isDirectory:YES];
    NSURL *target = [home URLByAppendingPathComponent:@"Documents" isDirectory:YES];
    NSURL *nested = [tmp URLByAppendingPathComponent:@"Nested" isDirectory:YES];
    NSURL *outsideMarker = [target URLByAppendingPathComponent:@"keep"];
    NSURL *hiddenFile = [tmp URLByAppendingPathComponent:@".pending"];
    NSFileManager *files = NSFileManager.defaultManager;
    NSData *marker = [@"keep" dataUsingEncoding:NSUTF8StringEncoding];
    void (^seed)(void) = ^{
        Check([files createDirectoryAtURL:nested withIntermediateDirectories:YES attributes:nil error:NULL] &&
              [marker writeToURL:hiddenFile atomically:YES] &&
              [marker writeToURL:[nested URLByAppendingPathComponent:@"data"] atomically:YES] &&
              [files createSymbolicLinkAtURL:[nested URLByAppendingPathComponent:@"link"] withDestinationURL:target error:NULL],
              @"Could not seed the temporary cleanup fixture");
    };
    Check([marker writeToURL:outsideMarker atomically:YES], @"Could not seed the outside marker");
    seed();
    NSDictionary *(^run)(NSString *, NSString *, BOOL) = ^NSDictionary *(NSString *operation, NSString *path, BOOL primary) {
        NSData *request = [NSJSONSerialization dataWithJSONObject:@{@"operation": operation} options:0 error:NULL];
        return LCMCleanupUnusedRequest(request, home.path, nil, path, primary, NO, ^BOOL(__unused NSString *name) {
            return NO;
        }, ^BOOL(__unused NSString *name) {
            return NO;
        });
    };
    NSString *operation = @"clearTemporaryFiles";
    Check([run(@"capabilities", tmp.path, YES)[operation] isEqual:@YES] &&
          [run(@"capabilities", target.path, YES)[operation] isEqual:@NO] &&
          !run(operation, tmp.path, NO) && !run(operation, target.path, YES),
          @"Temporary cleanup accepted the wrong scope");
    Check([run(operation, tmp.path, YES) isEqual:@{@"removed": @2, @"incomplete": @NO}] &&
          [files fileExistsAtPath:tmp.path] &&
          [marker isEqual:[NSData dataWithContentsOfURL:outsideMarker]] &&
          [run(operation, tmp.path, YES) isEqual:@{@"removed": @0, @"incomplete": @NO}],
          @"Temporary cleanup failed to preserve the root or the symlink target");
    Check([files removeItemAtURL:tmp error:NULL] &&
          [files createSymbolicLinkAtURL:tmp withDestinationURL:target error:NULL] &&
          !run(operation, tmp.path, YES) && [files fileExistsAtPath:outsideMarker.path] &&
          [files removeItemAtURL:tmp error:NULL], @"Temporary cleanup followed a symlink root");
    seed();
}

static void TestIconCacheCleanup(NSURL *base) {
    NSURL *home = [base URLByAppendingPathComponent:@"Bulk/Home" isDirectory:YES];
    NSURL *group = [base URLByAppendingPathComponent:@"Bulk/Group" isDirectory:YES];
    NSURL *privateRoot = [home URLByAppendingPathComponent:@"Documents/Applications" isDirectory:YES];
    NSURL *sharedRoot = [group URLByAppendingPathComponent:@"LiveContainer/Applications" isDirectory:YES];
    NSURL *visible = [privateRoot URLByAppendingPathComponent:@"IconVisible.app" isDirectory:YES];
    NSURL *locked = [sharedRoot URLByAppendingPathComponent:@"IconLocked.app" isDirectory:YES];
    NSURL *hidden = [privateRoot URLByAppendingPathComponent:@"IconHidden.app" isDirectory:YES];
    NSData *cache = [@"cache" dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *metadata = @{@"LCPatchRevision": @7, @"cachedColor": cache, @"cachedColorDark": cache,
                               @"remark": @"Preserve me"};
    void (^seed)(void) = ^{
        MakeApp(privateRoot, @"IconVisible", metadata);
        NSMutableDictionary *lockedMetadata = [metadata mutableCopy];
        lockedMetadata[@"isLocked"] = @YES;
        MakeApp(sharedRoot, @"IconLocked", lockedMetadata);
        for (NSURL *bundle in @[visible, locked]) {
            for (NSString *name in @[@"LCAppIconLight.png", @"LCAppIconDark.png", @"AppIcon.png"]) {
                Check([cache writeToURL:[bundle URLByAppendingPathComponent:name] atomically:YES], @"Could not seed icon cache");
            }
        }
    };
    seed();
    NSMutableDictionary *hiddenMetadata = [metadata mutableCopy];
    hiddenMetadata[@"isHidden"] = @YES;
    MakeApp(privateRoot, @"IconHidden", hiddenMetadata);
    NSURL *hiddenIcon = [hidden URLByAppendingPathComponent:@"LCAppIconLight.png"];
    Check([cache writeToURL:hiddenIcon atomically:YES], @"Could not seed hidden icon cache");

    NSDictionary *(^run)(NSString *, BOOL) = ^NSDictionary *(NSString *operation, BOOL primary) {
        NSData *request = [NSJSONSerialization dataWithJSONObject:@{@"operation": operation} options:0 error:NULL];
        return LCMCleanupUnusedRequest(request, home.path, group.path, nil, primary, NO, ^BOOL(__unused NSString *name) {
            return NO;
        }, ^BOOL(__unused NSString *name) {
            return NO;
        });
    };
    NSFileManager *files = NSFileManager.defaultManager;
    Check([run(@"capabilities", YES)[@"clearIconCache"] isEqual:@YES] && run(@"clearIconCache", NO) == nil,
          @"Icon cleanup capability should be limited to the primary Host");
    Check([run(@"clearIconCache", YES)[@"complete"] isEqual:@YES], @"Icon cleanup did not complete");
    for (NSURL *bundle in @[visible, locked]) {
        NSDictionary *updated = [NSDictionary dictionaryWithContentsOfURL:[bundle URLByAppendingPathComponent:@"LCAppInfo.plist"]];
        Check(!updated[@"cachedColor"] && !updated[@"cachedColorDark"] &&
              [updated[@"remark"] isEqual:metadata[@"remark"]] &&
              ![files fileExistsAtPath:[bundle URLByAppendingPathComponent:@"LCAppIconLight.png"].path] &&
              ![files fileExistsAtPath:[bundle URLByAppendingPathComponent:@"LCAppIconDark.png"].path] &&
              [files fileExistsAtPath:[bundle URLByAppendingPathComponent:@"AppIcon.png"].path],
              @"Icon cleanup removed source artwork or retained a generated cache");
    }
    Check([cache isEqual:[NSData dataWithContentsOfURL:hiddenIcon]] &&
          [hiddenMetadata isEqual:[NSDictionary dictionaryWithContentsOfURL:[hidden URLByAppendingPathComponent:@"LCAppInfo.plist"]]],
          @"Icon cleanup touched a hidden app");
    NSURL *obstruction = [visible URLByAppendingPathComponent:@"LCAppIconLight.png" isDirectory:YES];
    Check([files createDirectoryAtURL:obstruction withIntermediateDirectories:NO attributes:nil error:NULL] &&
          [run(@"clearIconCache", YES)[@"complete"] isEqual:@NO] &&
          [files removeItemAtURL:obstruction error:NULL], @"Icon cleanup failed to report a blocked removal");
    seed();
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
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:suite];
    id (^developer)(NSDictionary *, NSUserDefaults *) = ^id(NSDictionary *request, NSUserDefaults *domain) {
        NSData *body = [NSJSONSerialization dataWithJSONObject:request options:0 error:NULL];
        NSData *reply = LCMWorkspaceRequest(body, defaults, domain, home.path, YES, nil, NO);
        return reply ? [NSJSONSerialization JSONObjectWithData:reply options:0 error:NULL] : nil;
    };
    NSDictionary *settings = @{@"loadTweaksToSelf": @"LCLoadTweaksToSelf", @"ignoreJITOnLaunch": @"LCIgnoreJITOnLaunch",
                              @"keepSelectedWhenQuit": @"LCKeepSelectedWhenQuit", @"waitForDebugger": @"LCWaitForDebugger",
                              @"sharePrivateDataWithLiveProcess": @"LCSharePrivateDataWithLiveProcess",
                              @"disableLiveProcessWatchdog": @"BKNoWatchdogs"};
    for (NSString *setting in settings) {
        NSDictionary *reply = developer(@{@"operation": @"setDeveloperPreference", @"preference": setting, @"value": @YES}, shared);
        Check([reply[setting] isEqual:@YES] && [defaults boolForKey:settings[setting]] &&
              ![shared objectForKey:settings[setting]], @"Developer preference did not update the Host domain only");
        [defaults removeObjectForKey:settings[setting]];
    }
    Check(!developer(@{@"operation": @"setDeveloperPreference", @"preference": @"LCWaitForDebugger", @"value": @YES}, shared) &&
          !developer(@{@"operation": @"setDeveloperPreference", @"preference": @"waitForDebugger", @"value": @1}, shared),
          @"Developer preference accepted an unmanaged key or a number");
    [shared setObject:@{@"fixture": @42} forKey:@"symbolOffsetCache"];
    [shared setObject:@"keep" forKey:@"fixture"];
    [defaults setObject:@"keep" forKey:@"symbolOffsetCache"];
    NSDictionary *reset = @{@"operation": @"resetSymbolOffsets"};
    NSNumber *resetCapability = developer(@{@"operation": @"developerSettings"}, shared)[@"canResetSymbolOffsets"];
    Check(LCMWorkspaceBoolean(resetCapability) && resetCapability.boolValue,
          @"Developer capabilities must use JSON booleans");
    Check([developer(@{@"operation": @"developerSettings"}, nil)[@"canResetSymbolOffsets"] isEqual:@NO] &&
          !developer(reset, nil) && [developer(reset, shared)[@"canResetSymbolOffsets"] isEqual:@YES] &&
          ![shared objectForKey:@"symbolOffsetCache"] && [[shared stringForKey:@"fixture"] isEqual:@"keep"] &&
          [[defaults stringForKey:@"symbolOffsetCache"] isEqual:@"keep"], @"Reset touched the wrong preferences");
    [defaults removeObjectForKey:@"symbolOffsetCache"];
    [shared removePersistentDomainForName:suite];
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
    NSData *validSigningPath = [@"{\"path\":[\"Guest Tweaks.disabled\",\"Nested\"]}" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *invalidSigningPath = [@"{\"path\":[\"Escape\"]}" dataUsingEncoding:NSUTF8StringEncoding];
    Check([LCMWorkspaceSigningFolder(validSigningPath, home.path).lastPathComponent isEqual:@"Nested"] &&
          LCMWorkspaceSigningFolder(invalidSigningPath, home.path) == nil,
          @"Tweak signing did not enforce workspace path validation");
    LCMWorkspaceTweakSigning = YES;
    Check(Workspace(makeFolder, defaults, home, YES) == nil &&
          Workspace(@"{\"operation\":\"listTweaks\",\"path\":[]}", defaults, home, YES) != nil,
          @"Tweak signing should block writes while preserving list reads");
    LCMWorkspaceTweakSigning = NO;
    NSURL *nested = [tweaks URLByAppendingPathComponent:@"Guest Tweaks.disabled/Nested" isDirectory:YES];
    NSURL *loader = [tweaks URLByAppendingPathComponent:@"TweakLoader.dylib"];
    NSURL *library = [nested URLByAppendingPathComponent:@"Sample.dylib"];
    NSURL *neighbor = [nested URLByAppendingPathComponent:@"Keep.dylib"];
    NSData *sample = [@"fixture" dataUsingEncoding:NSUTF8StringEncoding];
    Check([sample writeToURL:loader atomically:YES] && [sample writeToURL:library atomically:YES] &&
          [sample writeToURL:neighbor atomically:YES], @"Could not create deletion fixtures");
    Check([files createSymbolicLinkAtURL:[nested URLByAppendingPathComponent:@"Link"]
                   withDestinationURL:loader error:NULL], @"Could not create nested symlink");
    NSString *deleteLibrary = @"{\"operation\":\"deleteTweak\",\"path\":[\"Guest Tweaks.disabled\",\"Nested\"],\"name\":\"Sample.dylib\"}";
    Check(Workspace(deleteLibrary, defaults, home, NO) == nil &&
          [files fileExistsAtPath:library.path], @"Secondary instance deleted a tweak");
    Check(Workspace(deleteLibrary, defaults, home, YES) != nil &&
          ![files fileExistsAtPath:library.path] && [files fileExistsAtPath:neighbor.path],
          @"Deleting a tweak did not preserve its neighbor");
    Check(Workspace(deleteLibrary, defaults, home, YES) == nil, @"Missing tweak deletion succeeded");
    Check(Workspace(@"{\"operation\":\"deleteTweak\",\"path\":[],\"name\":\"TweakLoader.dylib\"}",
                    defaults, home, YES) == nil, @"Workspace allowed deleting the loader");
    Check(Workspace(@"{\"operation\":\"deleteTweak\",\"path\":[],\"name\":\"Escape\"}",
                    defaults, home, YES) == nil, @"Workspace allowed deleting a top-level symlink");
    Check(Workspace(@"{\"operation\":\"deleteTweak\",\"path\":[\"Escape\"],\"name\":\"Documents\"}",
                    defaults, home, YES) == nil, @"Workspace followed a symlink in a deletion path");
    Check(Workspace(@"{\"operation\":\"deleteTweak\",\"path\":[\"Guest Tweaks.disabled\"],\"name\":\"Nested\"}",
                    defaults, home, YES) != nil && ![files fileExistsAtPath:nested.path] &&
          [files fileExistsAtPath:loader.path], @"Folder deletion followed a nested symlink or left contents behind");
}

static void TestDeveloperExports(NSURL *base, NSURL *home) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *source = [base URLByAppendingPathComponent:@"Developer Fixture.app" isDirectory:YES];
    Check([files createDirectoryAtURL:source withIntermediateDirectories:NO attributes:nil error:NULL],
          @"Could not create export source");
    NSData *sample = [@"original" dataUsingEncoding:NSUTF8StringEncoding];
    NSURL *file = [source URLByAppendingPathComponent:@"dyld"];
    Check([sample writeToURL:file atomically:YES], @"Could not write export fixture");
    NSURL *documents = [home URLByAppendingPathComponent:@"Documents" isDirectory:YES];
    NSURL *bundleCopy = [documents URLByAppendingPathComponent:source.lastPathComponent isDirectory:YES];
    NSURL *fileCopy = [documents URLByAppendingPathComponent:file.lastPathComponent];
    Check([LCMExportDeveloperFile(source, home.path, YES) isEqual:@"exported"] &&
          [LCMExportDeveloperFile(file, home.path, NO) isEqual:@"exported"] &&
          [sample isEqual:[NSData dataWithContentsOfURL:[bundleCopy URLByAppendingPathComponent:@"dyld"]]] &&
          [sample isEqual:[NSData dataWithContentsOfURL:fileCopy]], @"Developer export produced unexpected output");
    Check([LCMExportDeveloperFile(file, home.path, NO) isEqual:@"exists"] &&
          [LCMExportDeveloperFile(file, home.path, YES) isEqual:@"unavailable"] &&
          [sample isEqual:[NSData dataWithContentsOfURL:fileCopy]], @"Developer export replaced the destination");
    for (NSString *name in [files contentsOfDirectoryAtPath:documents.path error:NULL]) {
        Check(![name hasPrefix:@".LCMExport-"], @"Developer export left a staging directory");
    }
}

static void TestDeveloperSideStoreReset(NSURL *base) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *group = [base URLByAppendingPathComponent:@"DisposableSideStoreGroup" isDirectory:YES];
    NSURL *database = [group URLByAppendingPathComponent:@"Database" isDirectory:YES];
    NSURL *apps = [group URLByAppendingPathComponent:@"Apps" isDirectory:YES];
    NSURL *liveContainer = [group URLByAppendingPathComponent:@"LiveContainer" isDirectory:YES];
    for (NSURL *folder in @[database, liveContainer]) {
        Check([files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:NULL],
              @"Could not create SideStore reset fixture");
    }
    Check(LCMDeveloperSideStoreGroup(@"group.com.SideStore.SideStore", nil) &&
          LCMDeveloperSideStoreGroup(@"group.com.SideStore.SideStore.TESTTEAM", @"TESTTEAM") &&
          !LCMDeveloperSideStoreGroup(@"group.com.SideStore.SideStore.OTHERTEAM", @"TESTTEAM") &&
          !LCMDeveloperSideStoreGroup(@"group.com.rileytestut.AltStore.TESTTEAM", @"TESTTEAM"),
          @"Developer reset accepted an unrelated App Group");
    NSURL *marker = [liveContainer URLByAppendingPathComponent:@"keep"];
    Check([[@"keep" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:marker atomically:YES] &&
          [files createSymbolicLinkAtURL:apps withDestinationURL:liveContainer error:NULL],
          @"Could not create the protected sibling and link");
    Check([LCMResetDeveloperSideStore(group) isEqual:@"unavailable"] &&
          [files fileExistsAtPath:database.path] && [files fileExistsAtPath:marker.path],
          @"Developer reset modified the group with a symlink in place of Apps");
    Check([files removeItemAtURL:apps error:NULL] &&
          [files createDirectoryAtURL:apps withIntermediateDirectories:NO attributes:nil error:NULL] &&
          [files createSymbolicLinkAtURL:[apps URLByAppendingPathComponent:@"nested"]
                      withDestinationURL:liveContainer error:NULL],
          @"Could not create an Apps fixture with a nested link");
    Check([LCMResetDeveloperSideStore(group) isEqual:@"reset"] &&
          ![files fileExistsAtPath:database.path] && ![files fileExistsAtPath:apps.path] &&
          [files fileExistsAtPath:marker.path] && [LCMResetDeveloperSideStore(group) isEqual:@"reset"],
          @"Developer reset failed to clear only SideStore data");
}

static void TestDeveloperCertificateExport(NSURL *base, NSURL *home) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSData *sample = [@"synthetic-not-a-certificate" dataUsingEncoding:NSUTF8StringEncoding];
    NSURL *profile = [base URLByAppendingPathComponent:@"embedded.mobileprovision"];
    NSURL *documents = [home URLByAppendingPathComponent:@"Documents" isDirectory:YES];
    NSURL *destination = [documents URLByAppendingPathComponent:profile.lastPathComponent];
    NSURL *certificate = [documents URLByAppendingPathComponent:@"cert.p12"];
    NSURL *password = [documents URLByAppendingPathComponent:@"pass.txt"];
    Check([sample writeToURL:profile atomically:YES] &&
          [[@"old-certificate" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:certificate atomically:YES],
          @"Could not prepare synthetic signing files");
    NSDictionary *result = LCMExportDeveloperCertificate(profile, sample, @"fixture-password", home.path);
    Check([result isEqualToDictionary:@{@"profile": @"exported", @"certificate": @"exported", @"password": @"exported"}] &&
          [sample isEqual:[NSData dataWithContentsOfURL:destination]] &&
          [sample isEqual:[NSData dataWithContentsOfURL:certificate]] &&
          [[[NSString alloc] initWithContentsOfURL:password encoding:NSUTF8StringEncoding error:NULL] isEqual:@"fixture-password"],
          @"Developer certificate export did not write its three fixed files");
    struct stat attributes;
    Check(lstat(password.fileSystemRepresentation, &attributes) == 0 && (attributes.st_mode & 0777) == 0600,
          @"Developer password export should have private file permissions");
    Check([files removeItemAtURL:certificate error:NULL] &&
          [files createSymbolicLinkAtURL:certificate withDestinationURL:profile error:NULL],
          @"Could not prepare a signing export symlink fixture");
    result = LCMExportDeveloperCertificate(profile, sample, nil, home.path);
    Check([result isEqualToDictionary:@{@"profile": @"exists", @"certificate": @"exists", @"password": @"unavailable"}] &&
          [sample isEqual:[NSData dataWithContentsOfURL:profile]],
          @"Developer certificate export mishandled a conflict or missing password");
    for (NSString *name in [files contentsOfDirectoryAtPath:documents.path error:NULL]) {
        Check(![name hasPrefix:@".LCMExport-"], @"Certificate export left an intermediate directory");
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
        NSDate *lastLaunched = [NSDate dateWithTimeIntervalSince1970:1700000100];
        NSDate *installationDate = [NSDate dateWithTimeIntervalSince1970:1700000000];
        MakeApp(privateRoot, @"Reader", @{@"LCPatchRevision": @6, @"lastLaunched": lastLaunched,
                                         @"installationDate": installationDate});
        MakeApp(sharedRoot, @"Reader", @{@"LCPatchRevision": @6, @"isLocked": @NO, @"isHidden": @NO});
        MakeApp(privateRoot, @"Hidden", @{@"LCPatchRevision": @6, @"isHidden": @YES});
        MakeApp(sharedRoot, @"Locked", @{@"LCPatchRevision": @6, @"isLocked": @YES, @"LCDataUUID": @"locked-data"});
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
            if ([entry[@"scope"] isEqual:@"private"]) {
                Check([entry[@"lastLaunched"] isEqual:@1700000100] &&
                      [entry[@"installationDate"] isEqual:@1700000000], @"Native dates were not exported");
            } else {
                Check(!entry[@"lastLaunched"] && !entry[@"installationDate"], @"Missing dates must stay absent");
            }
        }
        Check([[NSSet setWithArray:[entries valueForKey:@"scope"]] isEqual:[NSSet setWithArray:@[@"private", @"shared"]]],
              @"Wrong scopes exported");
        Check(LCMVisibleAppCatalog([base.path stringByAppendingString:@"/missing"], group.path) == nil,
              @"Missing private root advertised a catalog");
        TestAppListPresentation(home, group, privateRoot, sharedRoot);
        TestLaunchPreferences(home, group);
        TestClassicMode(home, group);
        TestAppTweakFolder(base);
        NSData *icon = [[NSData alloc] initWithBase64EncodedString:
            @"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jP1sAAAAASUVORK5CYII=" options:0];
        NSURL *visibleIcon = [privateRoot URLByAppendingPathComponent:@"Reader.app/LCAppIconLight.png"];
        Check([icon writeToURL:visibleIcon atomically:YES], @"Could not write icon fixture");
        Check([icon writeToURL:[privateRoot URLByAppendingPathComponent:@"Hidden.app/LCAppIconLight.png"] atomically:YES] &&
              [icon writeToURL:[sharedRoot URLByAppendingPathComponent:@"Locked.app/LCAppIconLight.png"] atomically:YES],
              @"Could not write protected icon fixtures");
        Check([NSFileManager.defaultManager createSymbolicLinkAtURL:
            [sharedRoot URLByAppendingPathComponent:@"Reader.app/LCAppIconLight.png"]
            withDestinationURL:visibleIcon error:NULL], @"Could not link icon fixture");
        Check([AppIcon(@"Reader.app", @"private", @"test.reader", @"dark", home, group) isEqual:icon],
              @"Visible app did not fall back to the light icon");
        Check(AppIcon(@"Reader.app", @"private", @"test.other", @"light", home, group) == nil &&
              AppIcon(@"Hidden.app", @"private", @"test.reader", @"light", home, group) == nil &&
              AppIcon(@"Locked.app", @"shared", @"test.reader", @"light", home, group) == nil &&
              AppIcon(@"Reader.app", @"shared", @"test.reader", @"light", home, group) == nil,
              @"Mismatched, protected or symlinked icon was returned");
        TestArtworkRenderer(home, group, icon);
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
        [defaults removeObjectForKey:LCMPendingRequestKey];
        NSURL *archive = [base URLByAppendingPathComponent:@"Sample.tipa"];
        NSURL *invalidArchive = [base URLByAppendingPathComponent:@"Bad.ipa"];
        const char archiveBytes[] = {'P', 'K', 3, 4, 5, 6};
        NSData *contents = [NSData dataWithBytes:archiveBytes length:sizeof(archiveBytes)];
        Check([contents writeToURL:archive atomically:YES] &&
              [[@"Invalid" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:invalidArchive atomically:YES],
              @"Could not create archive fixtures");
        NSDictionary *local = @{@"path": archive.path, @"name": archive.lastPathComponent};
        NSURL *alias = [base URLByAppendingPathComponent:@"Alias.tipa"];
        Check([NSFileManager.defaultManager createSymbolicLinkAtURL:alias withDestinationURL:archive error:NULL],
              @"Could not create archive symlink fixture");
        Check(!LCMStageManagerInstall(defaults, @{@"path": invalidArchive.path, @"name": @"Bad.ipa"}, home.path) &&
              !LCMStageManagerInstall(defaults, @{@"path": alias.path, @"name": @"Alias.tipa"}, home.path) &&
              !LCMStageManagerInstall(defaults, @{@"path": archive.path, @"name": @"../Sample.tipa"}, home.path),
              @"Invalid source or name was staged");
        Check(LCMStageManagerInstall(defaults, local, home.path), @"Local archive was not staged");
        NSMutableDictionary *localPending = [[defaults dictionaryForKey:LCMPendingRequestKey] mutableCopy];
        NSString *stagedName = LCMStagedInstallName(localPending[@"id"]);
        NSURL *staged = [[home URLByAppendingPathComponent:@"Documents/Inbox"] URLByAppendingPathComponent:stagedName];
        Check([localPending[@"kind"] isEqual:@"installLocal"] && [localPending[@"name"] isEqual:@"Sample.tipa"] &&
              !localPending[@"path"] && [[NSData dataWithContentsOfURL:staged] isEqual:contents] &&
              [[NSData dataWithContentsOfURL:archive] isEqual:contents], @"The pending archive was changed or misidentified");
        Check(!LCMStageManagerInstall(defaults, local, home.path), @"A live request was overwritten");
        localPending[@"issuedAt"] = [NSDate dateWithTimeIntervalSinceNow:-601];
        [defaults setObject:localPending forKey:LCMPendingRequestKey];
        Check(LCMQueueManagerRequest(defaults, install, home.path, group.path) &&
              ![NSFileManager.defaultManager fileExistsAtPath:staged.path], @"Expired staged archive was retained");
        [defaults removeObjectForKey:LCMPendingRequestKey];
        Check(LCMStageManagerInstall(defaults, local, home.path), @"Could not stage a recovery request");
        NSDictionary *recovery = [defaults dictionaryForKey:LCMPendingRequestKey];
        TestInstallInboxRecovery(defaults, home, [staged.URLByDeletingLastPathComponent
            URLByAppendingPathComponent:LCMStagedInstallName(recovery[@"id"])]);
        Check(LCMGuestSwitchURL(visible, home.path, group.path, @"livecontainer2") == nil,
              @"An ambiguous shared folder name was routed");
        Check(LCMGuestSwitchURL(locked, home.path, group.path, @"livecontainer2") == nil,
              @"A locked target was routed");
        MakeApp(privateRoot, @"Read Only Launch", @{@"LCPatchRevision": @6});
        NSData *copyTarget = [@"{\"scope\":\"private\",\"directory\":\"Read Only Launch.app\",\"bundleIdentifier\":\"test.reader\"}"
                              dataUsingEncoding:NSUTF8StringEncoding];
        NSURL *copied = LCMGuestLaunchURL(copyTarget, home.path, group.path, @"livecontainer2", NO);
        NSURLComponents *copiedParts = [NSURLComponents componentsWithURL:copied resolvingAgainstBaseURL:NO];
        NSDictionary *copyMetadata = [NSDictionary dictionaryWithContentsOfURL:
            [privateRoot URLByAppendingPathComponent:@"Read Only Launch.app/LCAppInfo.plist"]];
        Check([copiedParts.scheme isEqual:@"livecontainer2"] && [copiedParts.host isEqual:@"livecontainer-launch"] &&
              [copiedParts.queryItems.firstObject.value isEqual:@"Read Only Launch.app"] &&
              !copyMetadata[@"LCDataUUID"] && !copyMetadata[@"LCContainers"] &&
              !LCMGuestLaunchURL(visible, home.path, group.path, @"livecontainer2", NO) &&
              !LCMGuestLaunchURL(locked, home.path, group.path, @"livecontainer2", NO),
              @"Copied launch URL mutated storage or bypassed visibility or scope checks");
        MakeApp(sharedRoot, @"First Shared Launch", @{@"LCPatchRevision": @6});
        NSData *firstShared = [@"{\"scope\":\"shared\",\"directory\":\"First Shared Launch.app\",\"bundleIdentifier\":\"test.reader\"}"
                               dataUsingEncoding:NSUTF8StringEncoding];
        NSURL *firstSharedMetadata = [sharedRoot URLByAppendingPathComponent:@"First Shared Launch.app/LCAppInfo.plist"];
        NSDictionary *emptyShared = [NSDictionary dictionaryWithContentsOfURL:firstSharedMetadata];
        Check(LCMGuestLaunchURL(firstShared, home.path, group.path, @"livecontainer2", NO) &&
              [emptyShared isEqual:[NSDictionary dictionaryWithContentsOfURL:firstSharedMetadata]],
              @"Generating a shared launch URL created a container");
        int sharedAppLock = open(firstSharedMetadata.URLByDeletingLastPathComponent.fileSystemRepresentation,
                                 O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        Check(sharedAppLock >= 0 && flock(sharedAppLock, LOCK_EX | LOCK_NB) == 0 &&
              !LCMGuestSwitchURL(firstShared, home.path, group.path, @"livecontainer2") &&
              [emptyShared isEqual:[NSDictionary dictionaryWithContentsOfURL:firstSharedMetadata]],
              @"First shared launch ignored the container allocation lock");
        MakeApp(sharedRoot, @"Another Shared Launch", @{@"LCPatchRevision": @6});
        NSData *anotherShared = [@"{\"scope\":\"shared\",\"directory\":\"Another Shared Launch.app\",\"bundleIdentifier\":\"test.reader\"}"
                                 dataUsingEncoding:NSUTF8StringEncoding];
        Check(LCMGuestSwitchURL(anotherShared, home.path, group.path, @"livecontainer2"),
              @"An unrelated shared app was blocked by the allocation lock");
        close(sharedAppLock);
        NSURL *firstSharedRoute = LCMGuestSwitchURL(firstShared, home.path, group.path, @"livecontainer2");
        NSDictionary *firstSharedBinding = [NSDictionary dictionaryWithContentsOfURL:firstSharedMetadata];
        NSString *firstSharedID = firstSharedBinding[@"LCDataUUID"];
        NSURL *firstSharedData = [group URLByAppendingPathComponent:@"LiveContainer/Data/Application"];
        NSDictionary *firstSharedContainer = firstSharedID ? [NSDictionary dictionaryWithContentsOfURL:
            [[firstSharedData URLByAppendingPathComponent:firstSharedID] URLByAppendingPathComponent:@"LCContainerInfo.plist"]] : nil;
        Check([firstSharedRoute.scheme isEqual:@"livecontainer2"] &&
              [[NSUUID alloc] initWithUUIDString:firstSharedID ?: @""] &&
              [[firstSharedBinding[@"LCContainers"] valueForKey:@"folderName"] isEqual:@[firstSharedID]] &&
              [firstSharedContainer[@"appIdentifier"] isEqual:@"test.reader"] &&
              LCMGuestSwitchURL(firstShared, home.path, group.path, @"livecontainer2") &&
              [firstSharedBinding isEqual:[NSDictionary dictionaryWithContentsOfURL:firstSharedMetadata]],
              @"Secondary launch did not create and reuse a single shared default container");
        MakeApp(privateRoot, @"Launch & Read", @{
            @"LCPatchRevision": @6, @"LCDataUUID": @"daily",
            @"LCContainers": @[@{@"folderName": @"daily", @"name": @"Daily"},
                               @{@"folderName": @"sandbox", @"name": @"Sandbox",
                                 @"bookmarkData": [@"private" dataUsingEncoding:NSUTF8StringEncoding]},
                               @{@"folderName": @"../outside", @"name": @"Invalid"}]
        });
        Check([NSFileManager.defaultManager createDirectoryAtURL:
            [privateRoot URLByAppendingPathComponent:@"Launch & Read.app/zh-Hant.lproj"]
            withIntermediateDirectories:NO attributes:nil error:NULL], @"Could not create UI language fixture");
        TestHomeScreen(home, group, icon);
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
              [catalogText containsString:@"\"isExternal\":true"] && [catalogText containsString:@"\"isExternal\":false"] &&
              ![catalogText containsString:@"bookmarkData"] && ![catalogText containsString:@"Invalid"],
              @"Catalog lost the default or storage type, or exposed private metadata");
        Check(ChangeAppSetting(@"setRemark", @"private", @"Launch & Read.app", @"", @"Fixture note", home, group, YES),
              @"Remark was not saved");
        Check(!ChangeAppSetting(@"setRemark", @"private", @"Launch & Read.app", @"", @"Stale note", home, group, YES) &&
              !ChangeAppSetting(@"setRemark", @"shared", @"Reader.app", @"", @"Secondary note", home, group, NO) &&
              !ChangeAppSetting(@"setRemark", @"shared", @"Locked.app", @"", @"Protected note", home, group, YES) &&
              !ChangeAppSetting(@"setRemark", @"private", @"Alias.app", @"", @"Aliased note", home, group, YES),
              @"Stale or unauthorized remark was accepted");
        NSMutableDictionary *protectedRemark = [@{@"operation": @"setRemark", @"scope": @"shared",
            @"directory": @"Locked.app", @"bundleIdentifier": @"test.reader", @"expectedLocked": @YES,
            @"expectedHidden": @NO, @"expected": @"", @"value": @"Protected note"} mutableCopy];
        NSData *remarkRequest = [NSJSONSerialization dataWithJSONObject:protectedRemark options:0 error:NULL];
        Check(!LCMLaunchPreferencesRequest(remarkRequest, home.path, group.path, YES, NO, nil) &&
              !LCMLaunchPreferencesRequest(remarkRequest, home.path, group.path, NO, YES, nil) &&
              LCMLaunchPreferencesRequest(remarkRequest, home.path, group.path, YES, YES, nil) &&
              !LCMLaunchPreferencesRequest(remarkRequest, home.path, group.path, YES, YES, nil),
              @"Protected remark ignored visibility, shared scope, or the expected value");
        protectedRemark[@"expected"] = @"Protected note";
        protectedRemark[@"value"] = @"";
        remarkRequest = [NSJSONSerialization dataWithJSONObject:protectedRemark options:0 error:NULL];
        Check(LCMLaunchPreferencesRequest(remarkRequest, home.path, group.path, YES, YES, nil) != nil,
              @"Could not restore the protected remark");
        MakeApp(privateRoot, @"Protected Container Settings", @{@"LCPatchRevision": @7, @"isLocked": @YES});
        NSMutableDictionary *protectedContainer = [@{@"operation": @"createContainer", @"scope": @"private",
            @"directory": @"Protected Container Settings.app", @"bundleIdentifier": @"test.reader",
            @"expectedLocked": @YES, @"expectedHidden": @NO, @"value": @"Protected Data",
            @"expectedContainers": @[]} mutableCopy];
        BOOL (^containerIdle)(NSString *) = ^BOOL(__unused NSString *folder) { return NO; };
        Check(!LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, NO, containerIdle, nil) &&
              LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, YES, containerIdle, nil),
              @"Protected container creation ignored the authorization mode");
        NSURL *protectedSettings = [privateRoot URLByAppendingPathComponent:@"Protected Container Settings.app/LCAppInfo.plist"];
        NSString *protectedFolder = [NSDictionary dictionaryWithContentsOfURL:protectedSettings][@"LCDataUUID"];
        protectedContainer[@"operation"] = @"containerPreferences";
        protectedContainer[@"value"] = protectedFolder;
        protectedContainer[@"expectedHidden"] = @YES;
        Check(!LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, YES, containerIdle, nil),
              @"Stale protection flags allowed reading container preferences");
        protectedContainer[@"expectedHidden"] = @NO;
        Check(protectedFolder && LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, YES, containerIdle, nil),
              @"Authorized protected container preferences were unavailable");
        NSMutableArray *cleared = [NSMutableArray array];
        BOOL (^clearContainer)(NSString *) = ^BOOL(NSString *identity) {
            [cleared addObject:identity];
            return YES;
        };
        NSData *capabilitiesData = LCMApplyAppSettingsRequest(@{@"operation": @"capabilities"},
            home.path, group.path, YES, NO, containerIdle, clearContainer);
        NSDictionary *capabilities = [NSJSONSerialization JSONObjectWithData:capabilitiesData options:0 error:NULL];
        Check(LCMIsBoolean(capabilities[@"clearContainerKeychain"]) && [capabilities[@"clearContainerKeychain"] boolValue],
              @"Keychain cleanup capability must be advertised as a JSON boolean");
        protectedContainer[@"operation"] = @"clearContainerKeychain";
        Check(!LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, YES, containerIdle, clearContainer),
              @"Stale bindings could clear a keychain");
        protectedContainer[@"expectedContainers"] = @[protectedFolder];
        Check(!LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, NO, containerIdle, clearContainer) &&
              !LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, YES,
                ^BOOL(__unused NSString *folder) { return YES; }, clearContainer),
              @"Unauthorized or running container could clear a keychain");
        MakeApp(sharedRoot, @"Conflicting Keychain Label", @{@"LCPatchRevision": @7, @"LCDataUUID": protectedFolder});
        Check(!LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, YES, containerIdle, clearContainer),
              @"A label shared with another app could be cleared");
        Check([NSFileManager.defaultManager removeItemAtURL:[sharedRoot URLByAppendingPathComponent:@"Conflicting Keychain Label.app"]
                                                    error:NULL], @"Could not remove duplicate label fixture");
        NSData *beforeCleanup = [NSData dataWithContentsOfURL:protectedSettings];
        Check(cleared.count == 0 &&
              LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, YES, containerIdle, clearContainer) &&
              [cleared isEqual:@[protectedFolder]] && [beforeCleanup isEqual:[NSData dataWithContentsOfURL:protectedSettings]],
              @"Scoped cleanup failed to use the exact label or changed the binding");
        protectedContainer[@"operation"] = @"deleteContainer";
        Check(LCMApplyAppSettingsRequest(protectedContainer, home.path, group.path, YES, YES, containerIdle, nil) != nil,
              @"Authorized protected container could not be removed");
        Check([NSFileManager.defaultManager removeItemAtURL:protectedSettings.URLByDeletingLastPathComponent error:NULL],
              @"Could not remove protected container test fixture");
        Check(!ChangeAppSetting(@"setDefaultContainer", @"private", @"Launch & Read.app", @"daily", @"../outside",
                                home, group, YES) &&
              ChangeAppSetting(@"setDefaultContainer", @"private", @"Launch & Read.app", @"daily", @"sandbox",
                               home, group, YES), @"Default accepted an invalid container or rejected a bound container");
        NSURL *settings = [privateRoot URLByAppendingPathComponent:@"Launch & Read.app/LCAppInfo.plist"];
        NSDictionary *saved = [NSDictionary dictionaryWithContentsOfURL:settings];
        NSArray *savedContainers = saved[@"LCContainers"];
        Check([saved[@"remark"] isEqual:@"Fixture note"] && [saved[@"LCDataUUID"] isEqual:@"sandbox"] &&
              savedContainers.count == 3 && savedContainers[1][@"bookmarkData"] != nil,
              @"Settings did not update native metadata or preserve existing container data");
        Check(ChangeAppSetting(@"setRemark", @"private", @"Launch & Read.app", @"Fixture note", @"", home, group, YES) &&
              ChangeAppSetting(@"setDefaultContainer", @"private", @"Launch & Read.app", @"sandbox", @"daily",
                               home, group, YES), @"Could not restore fixture settings");
        Check([NSDictionary dictionaryWithContentsOfURL:settings][@"remark"] == nil, @"Empty remark did not clear the key");
        TestContainerLifecycle(privateRoot, sharedRoot, home, group);
        TestUninstall(privateRoot, sharedRoot, home, group);
        TestDataFolder(privateRoot, home);
        TestWorkspace(defaults, home);
        TestDeveloperExports(base, home);
        TestDeveloperSideStoreReset(base);
        TestDeveloperCertificateExport(base, home);
        TestBulkCleanup(base);
        TestDataManagementFolders(base);
        TestKeychainCleanup();
        TestApplicationCacheCleanup(base);
        TestTemporaryFileCleanup(base);
        TestIconCacheCleanup(base);
        TestDanglingFolderMigration(base);
        TestAppGroupTransfer(base);
        TestAppStorageMove(base);
        TestAppCompatibility(base);
        TestAppSigningTarget(base);
        TestExternalContainerBinding(base);
        TestClassicGuestEntry(base);
        TestJITScript(base);
        TestTweakImport(defaults, home);
        TestInterfacePreferences(defaults);
        TestMultitaskSettings(defaults);
        TestRedirectedURL(home, group);
        TestManagerStartup(base);
        TestStorageReport(base);
        TestStoreCertificateRoutes();
        TestSourceSubscriptions();
        TestEmulatorPreferences(base);
        TestProtectedApps(home, group, defaults);
        [defaults removePersistentDomainForName:suite];
        [NSFileHandle.fileHandleWithStandardOutput writeData:result];
    }
}
