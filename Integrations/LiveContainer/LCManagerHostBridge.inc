#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *LCMString(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 1024) {
        return nil;
    }
    return [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length] ? value : nil;
}

static BOOL LCMIsDirectory(NSURL *url) {
    struct stat attributes;
    return lstat(url.fileSystemRepresentation, &attributes) == 0 && S_ISDIR(attributes.st_mode);
}

static NSURL *LCMApplicationsRoot(NSString *basePath, NSString *intermediate) {
    if (![basePath isAbsolutePath]) {
        return nil;
    }
    NSURL *base = [[NSURL fileURLWithPath:basePath isDirectory:YES] URLByResolvingSymlinksInPath];
    NSURL *parent = [base URLByAppendingPathComponent:intermediate isDirectory:YES];
    NSURL *root = [parent URLByAppendingPathComponent:@"Applications" isDirectory:YES];
    return LCMIsDirectory(parent) && LCMIsDirectory(root) ? root : nil;
}

static NSData *LCMReadFile(int directory, const char *filename) {
    int descriptor = openat(directory, filename, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (descriptor < 0) {
        return nil;
    }
    NSFileHandle *file = [[NSFileHandle alloc] initWithFileDescriptor:descriptor closeOnDealloc:YES];
    struct stat attributes;
    if (fstat(descriptor, &attributes) != 0 || !S_ISREG(attributes.st_mode) || attributes.st_size > 1000000) {
        return nil;
    }
    NSData *data = [file readDataUpToLength:1000001 error:NULL];
    return data.length <= 1000000 ? data : nil;
}

static NSDictionary *LCMReadPlist(int directory, const char *filename) {
    NSData *data = LCMReadFile(directory, filename);
    if (!data) {
        return nil;
    }
    id plist = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    return [plist isKindOfClass:NSDictionary.class] ? plist : nil;
}

static BOOL LCMAllowsVisibility(NSDictionary *record) {
    for (NSString *key in @[@"isHidden", @"isLocked"]) {
        id value = record[key];
        if (value && (![value isKindOfClass:NSNumber.class] ||
                      CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() ||
                      [value boolValue])) {
            return NO;
        }
    }
    return YES;
}

static NSString *LCMContainerFolder(id value) {
    NSString *name = LCMString(value);
    if (!name || [name isEqualToString:@"."] || [name isEqualToString:@".."] ||
        [name containsString:@"/"] || [name containsString:@"\\"] ||
        [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
        [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 255) {
        return nil;
    }
    return name;
}

static NSArray *LCMContainers(NSDictionary *metadata, NSString *defaultID) {
    id records = metadata[@"LCContainers"];
    if (!records && defaultID) {
        return @[@{@"id": defaultID, @"name": defaultID}];
    }
    if (![records isKindOfClass:NSArray.class] || [records count] > 128) {
        return @[];
    }
    NSMutableArray *containers = [NSMutableArray array];
    NSMutableSet *identities = [NSMutableSet set];
    for (id record in records) {
        if (![record isKindOfClass:NSDictionary.class]) {
            continue;
        }
        NSString *identity = LCMContainerFolder(record[@"folderName"]);
        NSString *name = LCMString(record[@"name"]);
        if (identity && name && ![identities containsObject:identity]) {
            [identities addObject:identity];
            [containers addObject:@{@"id": identity, @"name": name}];
        }
    }
    return containers;
}

static NSDictionary *LCMAppEntry(int descriptor, NSString *directory, NSString *scope, NSDictionary **manifest) {
    NSDictionary *metadata = LCMReadPlist(descriptor, "LCAppInfo.plist");
    id revision = metadata[@"LCPatchRevision"];
    if (![revision isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)revision) != CFNumberGetTypeID() || !LCMAllowsVisibility(metadata)) {
        return nil;
    }
    NSDictionary *info = LCMReadPlist(descriptor, "Info.plist");
    if (!info || info[@"LCPatchRevision"] || !LCMAllowsVisibility(info) ||
        ![metadata isEqual:LCMReadPlist(descriptor, "LCAppInfo.plist")]) {
        return nil;
    }
    NSString *name = LCMString(info[@"CFBundleDisplayName"]) ?: LCMString(info[@"CFBundleName"]);
    NSString *identifier = LCMString(metadata[@"LCOrignalBundleIdentifier"]) ?: LCMString(info[@"CFBundleIdentifier"]);
    NSString *version = LCMString(info[@"CFBundleShortVersionString"]) ?: LCMString(info[@"CFBundleVersion"]);
    if (!name || !identifier || !version) {
        return nil;
    }
    NSString *defaultID = LCMContainerFolder(metadata[@"LCDataUUID"]);
    NSMutableDictionary *entry = [@{@"scope": scope, @"directory": directory, @"name": name,
                                    @"bundleIdentifier": identifier, @"version": version,
                                    @"containers": LCMContainers(metadata, defaultID)} mutableCopy];
    if (defaultID && [[entry[@"containers"] valueForKey:@"id"] containsObject:defaultID]) {
        entry[@"defaultContainerID"] = defaultID;
    }
    entry[@"remark"] = LCMString(metadata[@"remark"]);
    for (NSString *key in @[@"isJITNeeded", @"is32bit"]) {
        id value = metadata[key];
        if ([value isKindOfClass:NSNumber.class]) {
            entry[key] = @([value boolValue]);
        }
    }
    if (manifest) {
        *manifest = info;
    }
    return entry;
}

static BOOL LCMIsAppDirectory(NSString *directory) {
    return [directory hasSuffix:@".app"] && directory.length > 4;
}

static BOOL LCMAppendApps(NSURL *root, NSString *scope, NSMutableArray *apps) {
    if (!root) {
        return YES;
    }
    NSArray<NSString *> *entries = [NSFileManager.defaultManager contentsOfDirectoryAtPath:root.path error:NULL];
    if (!entries) {
        return NO;
    }
    int rootDescriptor = open(root.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (rootDescriptor < 0) {
        return NO;
    }
    for (NSString *directory in entries) {
        if (!LCMIsAppDirectory(LCMContainerFolder(directory))) {
            continue;
        }
        int appDescriptor = openat(rootDescriptor, directory.fileSystemRepresentation,
                                   O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        if (appDescriptor < 0) {
            continue;
        }
        NSDictionary *entry = LCMAppEntry(appDescriptor, directory, scope, NULL);
        close(appDescriptor);
        if (entry) {
            [apps addObject:entry];
        }
    }
    close(rootDescriptor);
    return YES;
}

static NSData *LCMReadIconPNG(int descriptor, NSString *filename) {
    static const unsigned char header[] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};
    NSData *data = LCMReadFile(descriptor, filename.fileSystemRepresentation);
    return data.length >= sizeof(header) && memcmp(data.bytes, header, sizeof(header)) == 0 ? data : nil;
}

static NSData *LCMAppArtwork(int descriptor, NSDictionary *manifest, BOOL dark) {
    NSData *data = dark ? LCMReadIconPNG(descriptor, @"LCAppIconDark.png") : nil;
    data = data ?: LCMReadIconPNG(descriptor, @"LCAppIconLight.png");
    if (data) {
        return data;
    }
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *key in @[@"CFBundleIcons", @"CFBundleIcons~ipad"]) {
        id icons = manifest[key];
        id primary = [icons isKindOfClass:NSDictionary.class] ? icons[@"CFBundlePrimaryIcon"] : nil;
        id files = [primary isKindOfClass:NSDictionary.class] ? primary[@"CFBundleIconFiles"] : nil;
        if ([files isKindOfClass:NSArray.class] && [files count] <= 32) {
            [names addObjectsFromArray:files];
        }
    }
    id legacy = manifest[@"CFBundleIconFiles"];
    if ([legacy isKindOfClass:NSArray.class] && [legacy count] <= 32) {
        [names addObjectsFromArray:legacy];
    }
    if (manifest[@"CFBundleIconFile"]) {
        [names addObject:manifest[@"CFBundleIconFile"]];
    }
    for (id value in names.reverseObjectEnumerator) {
        NSString *name = LCMContainerFolder(value);
        if (!name) {
            continue;
        }
        NSString *base = [name.pathExtension caseInsensitiveCompare:@"png"] == NSOrderedSame
            ? name.stringByDeletingPathExtension : name;
        for (NSString *suffix in @[@"@3x.png", @"@2x.png", @".png"]) {
            NSData *image = LCMReadIconPNG(descriptor, [base stringByAppendingString:suffix]);
            if (image) {
                return image;
            }
        }
    }
    return nil;
}

static int LCMOpenRequestedApp(NSDictionary *request, NSString *hostHome, NSString *hostGroup) {
    NSString *directory = LCMContainerFolder(request[@"directory"]);
    NSString *scope = LCMString(request[@"scope"]);
    if (!LCMIsAppDirectory(directory) || (![scope isEqual:@"private"] && ![scope isEqual:@"shared"])) {
        return -1;
    }
    NSURL *privateRoot = LCMApplicationsRoot(hostHome, @"Documents");
    NSURL *sharedRoot = LCMApplicationsRoot(hostGroup, @"LiveContainer");
    if (!privateRoot || [privateRoot.path isEqualToString:sharedRoot.path]) {
        sharedRoot = nil;
    }
    NSURL *root = [scope isEqual:@"private"] ? privateRoot : sharedRoot;
    if (!root) {
        return -1;
    }
    int rootDescriptor = open(root.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (rootDescriptor < 0) {
        return -1;
    }
    int descriptor = openat(rootDescriptor, directory.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    close(rootDescriptor);
    return descriptor;
}

static NSData *LCMAppIconRequest(NSData *data, NSString *hostHome, NSString *hostGroup) {
    if (![data isKindOfClass:NSData.class] || data.length > 8192) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    int descriptor = LCMOpenRequestedApp(request, hostHome, hostGroup);
    if (descriptor < 0) {
        return nil;
    }
    NSString *directory = request[@"directory"];
    NSString *scope = request[@"scope"];
    NSDictionary *manifest = nil;
    NSDictionary *entry = LCMAppEntry(descriptor, directory, scope, &manifest);
    NSData *icon = [entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]]
        ? LCMAppArtwork(descriptor, manifest, [request[@"appearance"] isEqual:@"dark"]) : nil;
    if (icon && ![entry isEqual:LCMAppEntry(descriptor, directory, scope, NULL)]) {
        icon = nil;
    }
    close(descriptor);
    return icon;
}

static BOOL LCMWriteMetadata(int directory, const char *name, NSDictionary *original, NSDictionary *updated) {
    if (original && [original isEqual:updated]) {
        return YES;
    }
    NSData *bytes = [NSPropertyListSerialization dataWithPropertyList:updated format:NSPropertyListBinaryFormat_v1_0
                                                              options:0 error:NULL];
    if (!bytes.length || bytes.length > 1000000) {
        return NO;
    }
    NSString *temporary = [@".lcm-" stringByAppendingString:NSUUID.UUID.UUIDString];
    int descriptor = openat(directory, temporary.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (descriptor < 0) {
        return NO;
    }
    NSFileHandle *file = [[NSFileHandle alloc] initWithFileDescriptor:descriptor closeOnDealloc:YES];
    BOOL written = [file writeData:bytes error:NULL] && [file synchronizeAndReturnError:NULL];
    BOOL saved = NO;
    if ([file closeAndReturnError:NULL] && written) {
        if (!original) {
            saved = renameatx_np(directory, temporary.fileSystemRepresentation, directory, name, RENAME_EXCL) == 0;
        } else if ([original isEqual:LCMReadPlist(directory, name)] &&
                   renameat(directory, temporary.fileSystemRepresentation, directory, name) == 0) {
            return YES;
        }
    }
    if (!saved) {
        unlinkat(directory, temporary.fileSystemRepresentation, 0);
    }
    return saved;
}

static int LCMOpenDataRoot(NSString *hostHome, NSString *hostGroup, NSString *scope) {
    BOOL shared = [scope isEqual:@"shared"];
    NSURL *apps = LCMApplicationsRoot(shared ? hostGroup : hostHome, shared ? @"LiveContainer" : @"Documents");
    int descriptor = apps ? open(apps.URLByDeletingLastPathComponent.fileSystemRepresentation,
                                  O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC) : -1;
    for (NSString *component in @[@"Data", @"Application"]) {
        if (descriptor < 0) {
            return -1;
        }
        const char *name = component.fileSystemRepresentation;
        if (mkdirat(descriptor, name, 0700) != 0 && errno != EEXIST) {
            close(descriptor);
            return -1;
        }
        int child = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        close(descriptor);
        descriptor = child;
    }
    return descriptor;
}

static NSInteger LCMFreeKeychainGroup(int dataRoot, NSArray *records) {
    const NSInteger groupCount = 128;
    NSMutableIndexSet *used = [NSMutableIndexSet indexSet];
    for (NSDictionary *record in records) {
        if (record[@"bookmarkData"]) {
            return -1;
        }
        NSString *folderName = record[@"folderName"];
        int descriptor = openat(dataRoot, folderName.fileSystemRepresentation,
                                O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        if (descriptor < 0) {
            if (errno == ENOENT) {
                [used addIndex:0];
                continue;
            }
            return -1;
        }
        NSDictionary *info = LCMReadPlist(descriptor, "LCContainerInfo.plist");
        struct stat attributes;
        BOOL absent = !info && fstatat(descriptor, "LCContainerInfo.plist", &attributes, AT_SYMLINK_NOFOLLOW) != 0 &&
                      errno == ENOENT;
        close(descriptor);
        id group = info[@"keychainGroupId"];
        if (absent) {
            [used addIndex:0];
            continue;
        }
        if (![group isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)group) != CFNumberGetTypeID() ||
            [group doubleValue] != [group integerValue] || [group integerValue] < 0 || [group integerValue] >= groupCount) {
            return -1;
        }
        [used addIndex:[group integerValue]];
    }
    NSInteger start = arc4random_uniform((uint32_t)groupCount);
    for (NSInteger offset = 0; offset < groupCount; offset++) {
        NSInteger group = (start + offset) % groupCount;
        if (![used containsIndex:group]) {
            return group;
        }
    }
    return -1;
}

static BOOL LCMCreateContainer(int app, int dataRoot, NSDictionary *original, NSMutableArray *records,
                               NSString *name, NSString *appIdentifier) {
    if (records.count >= 128) {
        return NO;
    }
    NSInteger keychainGroup = LCMFreeKeychainGroup(dataRoot, records);
    if (keychainGroup < 0) {
        return NO;
    }
    NSString *identity = NSUUID.UUID.UUIDString;
    name = name ?: identity;
    const char *folder = identity.fileSystemRepresentation;
    if (mkdirat(dataRoot, folder, 0700) != 0) {
        return NO;
    }
    int container = openat(dataRoot, folder, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (container < 0) {
        unlinkat(dataRoot, folder, AT_REMOVEDIR);
        return NO;
    }
    NSDictionary *metadata = @{@"appIdentifier": appIdentifier, @"name": name, @"keychainGroupId": @(keychainGroup),
                               @"isolateAppGroup": @NO, @"spoofIdentifierForVendor": @NO};
    NSMutableDictionary *updated = [original mutableCopy];
    if (![[records valueForKey:@"folderName"] containsObject:original[@"LCDataUUID"] ?: NSNull.null]) {
        updated[@"LCDataUUID"] = identity;
    }
    [records addObject:@{@"folderName": identity, @"name": name}];
    updated[@"LCContainers"] = records;
    BOOL wroteContainer = LCMWriteMetadata(container, "LCContainerInfo.plist", nil, metadata);
    BOOL saved = wroteContainer && LCMWriteMetadata(app, "LCAppInfo.plist", original, updated);
    if (!saved) {
        if (wroteContainer) {
            unlinkat(container, "LCContainerInfo.plist", 0);
        }
        unlinkat(dataRoot, folder, AT_REMOVEDIR);
    }
    close(container);
    return saved;
}

static NSMutableArray *LCMBoundContainerRecords(NSDictionary *metadata, NSDictionary *entry) {
    id records = metadata[@"LCContainers"];
    if (!records) {
        NSString *legacyID = entry[@"defaultContainerID"];
        return legacyID ? [@[@{@"folderName": legacyID, @"name": legacyID}] mutableCopy] : [NSMutableArray array];
    }
    if (![records isKindOfClass:NSArray.class] || [records count] != [entry[@"containers"] count]) {
        return nil;
    }
    return [records mutableCopy];
}

static BOOL LCMUpdateAppSettings(int directory, NSDictionary *request, NSString *hostHome, NSString *hostGroup,
                                 BOOL (^containerInUse)(NSString *)) {
    NSDictionary *original = LCMReadPlist(directory, "LCAppInfo.plist");
    NSDictionary *entry = LCMAppEntry(directory, request[@"directory"], request[@"scope"], NULL);
    if (![entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
        ![original isEqual:LCMReadPlist(directory, "LCAppInfo.plist")]) {
        return NO;
    }
    NSMutableDictionary *updated = [original mutableCopy];
    id operation = request[@"operation"];
    if ([operation isEqual:@"setRemark"]) {
        id remark = request[@"value"];
        if (![remark isKindOfClass:NSString.class] || [remark length] > 1024 ||
            ![(entry[@"remark"] ?: @"") isEqual:request[@"expected"]]) {
            return NO;
        }
        updated[@"remark"] = [remark length] ? remark : nil;
    } else if ([operation isEqual:@"setDefaultContainer"]) {
        NSString *identity = LCMContainerFolder(request[@"value"]);
        if (!identity || ![[entry[@"containers"] valueForKey:@"id"] containsObject:identity] ||
            ![(entry[@"defaultContainerID"] ?: @"") isEqual:request[@"expected"]]) {
            return NO;
        }
        updated[@"LCDataUUID"] = identity;
    } else if ([operation isEqual:@"createContainer"] || [operation isEqual:@"prepareFirstContainer"] ||
               [operation isEqual:@"unbindContainer"]) {
        NSMutableArray *records = LCMBoundContainerRecords(original, entry);
        if (!records || ![[records valueForKey:@"folderName"] isEqual:request[@"expectedContainers"]]) {
            return NO;
        }
        if (![operation isEqual:@"unbindContainer"]) {
            BOOL first = [operation isEqual:@"prepareFirstContainer"];
            NSString *name = LCMString(request[@"value"]);
            if ((first && records.count != 0) || (!first && !name)) {
                return NO;
            }
            int dataRoot = LCMOpenDataRoot(hostHome, hostGroup, request[@"scope"]);
            if (dataRoot < 0) {
                return NO;
            }
            BOOL created = LCMCreateContainer(directory, dataRoot, original, records, name, entry[@"bundleIdentifier"]);
            close(dataRoot);
            return created;
        }
        NSString *identity = LCMContainerFolder(request[@"value"]);
        NSArray *identities = [records valueForKey:@"folderName"];
        NSUInteger index = identity ? [identities indexOfObject:identity] : NSNotFound;
        if (index == NSNotFound || !containerInUse || containerInUse(identity)) {
            return NO;
        }
        [records removeObjectAtIndex:index];
        updated[@"LCContainers"] = records;
        if (!records.count || [identity isEqual:original[@"LCDataUUID"]]) {
            updated[@"LCDataUUID"] = records.firstObject[@"folderName"];
        }
    } else {
        return NO;
    }
    return LCMWriteMetadata(directory, "LCAppInfo.plist", original, updated);
}

static NSData *LCMAppSettingsRequest(NSData *data, NSString *hostHome, NSString *hostGroup, BOOL primary,
                                     BOOL (^containerInUse)(NSString *)) {
    if (![data isKindOfClass:NSData.class] || data.length > 65536) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    if ([request[@"operation"] isEqual:@"capabilities"]) {
        return [NSJSONSerialization dataWithJSONObject:@{@"private": @YES, @"shared": @(primary),
                                                        @"containerLifecycle": @YES} options:0 error:NULL];
    }
    if (!primary && [request[@"scope"] isEqual:@"shared"]) {
        return nil;
    }
    @synchronized (NSUserDefaults.class) {
        int descriptor = LCMOpenRequestedApp(request, hostHome, hostGroup);
        if (descriptor < 0) {
            return nil;
        }
        BOOL saved = LCMUpdateAppSettings(descriptor, request, hostHome, hostGroup, containerInUse);
        close(descriptor);
        return saved ? [@"{\"success\":true}" dataUsingEncoding:NSUTF8StringEncoding] : nil;
    }
}

static NSData *LCMVisibleAppCatalog(NSString *hostHome, NSString *hostGroup) {
    NSURL *privateRoot = LCMApplicationsRoot(hostHome, @"Documents");
    NSURL *sharedRoot = LCMApplicationsRoot(hostGroup, @"LiveContainer");
    if (!privateRoot) {
        return nil;
    }
    if ([privateRoot.path isEqualToString:sharedRoot.path]) {
        sharedRoot = nil;
    }
    NSMutableArray *apps = [NSMutableArray array];
    if (!LCMAppendApps(privateRoot, @"private", apps) || !LCMAppendApps(sharedRoot, @"shared", apps)) {
        return nil;
    }
    NSData *catalog = [NSJSONSerialization dataWithJSONObject:@{@"version": @1, @"apps": apps}
                                                      options:0 error:NULL];
    return catalog.length <= 1000000 ? catalog : nil;
}

static NSURL *LCMGuestSwitchURL(NSData *data, NSString *hostHome, NSString *hostGroup, NSString *scheme) {
    if (!scheme.length || ![data isKindOfClass:NSData.class] || data.length > 8192) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    NSData *catalog = LCMVisibleAppCatalog(hostHome, hostGroup);
    NSDictionary *response = catalog ? [NSJSONSerialization JSONObjectWithData:catalog options:0 error:NULL] : nil;
    for (NSDictionary *app in response[@"apps"]) {
        NSString *scope = app[@"scope"];
        NSString *directory = app[@"directory"];
        if (![scope isEqual:request[@"scope"]] || ![directory isEqual:request[@"directory"]] ||
            ![app[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]]) {
            continue;
        }
        NSURL *privateRoot = LCMApplicationsRoot(hostHome, @"Documents");
        NSURL *sharedRoot = LCMApplicationsRoot(hostGroup, @"LiveContainer");
        if ([privateRoot.path isEqualToString:sharedRoot.path]) {
            sharedRoot = nil;
        }
        NSURL *otherRoot = [scope isEqualToString:@"private"] ? sharedRoot : privateRoot;
        NSURL *otherCopy = [otherRoot URLByAppendingPathComponent:directory isDirectory:NO];
        if (otherCopy) {
            struct stat attributes;
            if (lstat(otherCopy.fileSystemRepresentation, &attributes) == 0 || errno != ENOENT) {
                return nil;
            }
        }
        NSURLComponents *route = [[NSURLComponents alloc] init];
        route.scheme = scheme;
        route.host = @"livecontainer-launch";
        NSMutableArray *queryItems = [NSMutableArray arrayWithObject:
            [NSURLQueryItem queryItemWithName:@"bundle-name" value:directory]];
        id container = request[@"container"];
        if (container) {
            NSString *identity = LCMContainerFolder(container);
            if (!identity || ![[app[@"containers"] valueForKey:@"id"] containsObject:identity]) {
                return nil;
            }
            [queryItems addObject:[NSURLQueryItem queryItemWithName:@"container-folder-name" value:identity]];
        } else if ([app[@"containers"] count] == 0) {
            NSData *prepare = [NSJSONSerialization dataWithJSONObject:@{
                @"operation": @"prepareFirstContainer", @"scope": scope, @"directory": directory,
                @"bundleIdentifier": app[@"bundleIdentifier"], @"expectedContainers": @[]
            } options:0 error:NULL];
            if (!LCMAppSettingsRequest(prepare, hostHome, hostGroup, [scheme.lowercaseString isEqual:@"livecontainer"], nil)) {
                return nil;
            }
        }
        route.queryItems = queryItems;
        return route.URL;
    }
    return nil;
}

static BOOL LCMQueueManagerRequest(NSUserDefaults *defaults, NSData *data, NSString *hostHome, NSString *hostGroup) {
    if (!defaults || ![data isKindOfClass:NSData.class] || data.length > 8192) {
        return NO;
    }
    id decoded = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![decoded isKindOfClass:NSDictionary.class]) {
        return NO;
    }
    NSDictionary *request = decoded;
    NSMutableDictionary *pending = [NSMutableDictionary dictionary];
    if ([request[@"kind"] isEqual:@"install"]) {
        NSString *value = [request[@"url"] isKindOfClass:NSString.class] ? request[@"url"] : nil;
        NSURLComponents *parts = value.length <= 4096 && value ? [NSURLComponents componentsWithString:value] : nil;
        if (![parts.scheme.lowercaseString isEqual:@"https"] || !parts.host.length || parts.user || parts.password || !parts.URL) {
            return NO;
        }
        pending[@"kind"] = @"install";
        pending[@"url"] = parts.URL.absoluteString;
    } else if ([request[@"kind"] isEqual:@"launch"]) {
        NSData *catalog = LCMVisibleAppCatalog(hostHome, hostGroup);
        NSDictionary *response = catalog ? [NSJSONSerialization JSONObjectWithData:catalog options:0 error:NULL] : nil;
        for (NSDictionary *app in response[@"apps"]) {
            if ([app[@"scope"] isEqual:request[@"scope"]] &&
                [app[@"directory"] isEqual:request[@"directory"]] &&
                [app[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]]) {
                [pending addEntriesFromDictionary:app];
                pending[@"kind"] = @"launch";
                break;
            }
        }
        if (!pending.count) {
            return NO;
        }
    } else {
        return NO;
    }
    @synchronized (defaults) {
        NSString *key = @"LCManagerPendingRequestV1";
        id issuedAt = [defaults dictionaryForKey:key][@"issuedAt"];
        NSTimeInterval age = [issuedAt isKindOfClass:NSDate.class] ? -[issuedAt timeIntervalSinceNow] : -1;
        if (age >= 0 && age < 600) {
            return NO;
        }
        pending[@"issuedAt"] = NSDate.date;
        [defaults setObject:pending forKey:key];
    }
    return YES;
}
