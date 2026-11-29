#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static NSString * const LCMRemovedContainerPrefix = @".lcm-removed-";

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

static BOOL LCMValidVisibility(NSDictionary *record, BOOL allowProtected) {
    for (NSString *key in @[@"isHidden", @"isLocked"]) {
        id value = record[key];
        if (value && (![value isKindOfClass:NSNumber.class] ||
                      CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() ||
                      (!allowProtected && [value boolValue]))) {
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

static NSString *LCMContainerReferenceKey(NSString *identity) {
    return identity.precomposedStringWithCanonicalMapping.lowercaseString;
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
            [containers addObject:@{@"id": identity, @"name": name,
                                   @"isExternal": record[@"bookmarkData"] ? @YES : @NO}];
        }
    }
    return containers;
}

static NSDictionary *LCMAppEntryWithProtection(int descriptor, NSString *directory, NSString *scope,
                                                NSDictionary **manifest, BOOL allowProtected) {
    NSDictionary *metadata = LCMReadPlist(descriptor, "LCAppInfo.plist");
    id revision = metadata[@"LCPatchRevision"];
    if (![revision isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)revision) != CFNumberGetTypeID() || !LCMValidVisibility(metadata, allowProtected)) {
        return nil;
    }
    NSDictionary *info = LCMReadPlist(descriptor, "Info.plist");
    if (!info || info[@"LCPatchRevision"] || !LCMValidVisibility(info, NO) ||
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
    if (allowProtected) {
        entry[@"isHidden"] = @([metadata[@"isHidden"] boolValue]);
        entry[@"isLocked"] = @([metadata[@"isLocked"] boolValue]);
    }
    if (allowProtected && [entry[@"isLocked"] boolValue] && ![entry[@"isHidden"] boolValue]) {
        id multitask = metadata[@"MultitaskSpecified"] ?: @0;
        if ([multitask isKindOfClass:NSNumber.class] &&
            CFGetTypeID((__bridge CFTypeRef)multitask) == CFNumberGetTypeID() &&
            [@[@0, @1, @2] containsObject:multitask]) {
            entry[@"multitask"] = multitask;
        }
    }
    for (NSString *key in @[@"isJITNeeded", @"is32bit"]) {
        id value = metadata[key];
        if ([value isKindOfClass:NSNumber.class]) {
            entry[key] = @([value boolValue]);
        }
    }
    for (NSString *key in @[@"lastLaunched", @"installationDate"]) {
        id value = metadata[key];
        if ([value isKindOfClass:NSDate.class]) {
            entry[key] = @([value timeIntervalSince1970]);
        }
    }
    if (manifest) {
        *manifest = info;
    }
    return entry;
}

static NSDictionary *LCMAppEntry(int descriptor, NSString *directory, NSString *scope, NSDictionary **manifest) {
    return LCMAppEntryWithProtection(descriptor, directory, scope, manifest, NO);
}

static BOOL LCMIsAppDirectory(NSString *directory) {
    return [directory hasSuffix:@".app"] && directory.length > 4;
}

typedef NS_ENUM(NSInteger, LCMCatalogMode) {
    LCMCatalogVisible,
    LCMCatalogProtected,
    LCMCatalogAppList,
};

static BOOL LCMManifestHandlesScheme(NSDictionary *manifest, NSString *scheme) {
    id types = manifest[@"CFBundleURLTypes"];
    if (![types isKindOfClass:NSArray.class]) return NO;
    for (id type in types) {
        id schemes = [type isKindOfClass:NSDictionary.class] ? type[@"CFBundleURLSchemes"] : nil;
        if (![schemes isKindOfClass:NSArray.class]) continue;
        for (id value in schemes) {
            if ([value isKindOfClass:NSString.class] && [value caseInsensitiveCompare:scheme] == NSOrderedSame) {
                return YES;
            }
        }
    }
    return NO;
}

static NSURL *LCMRedirectedURL(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 4096) return nil;
    NSURL *url = [NSURL URLWithString:value];
    NSString *scheme = url.scheme.lowercaseString;
    if (!scheme.length || [scheme hasPrefix:@"livecontainer"] ||
        [@[@"http", @"https", @"file", @"data", @"javascript", @"itms-services", @"liveprocess"]
            containsObject:scheme]) return nil;
    return url;
}

static BOOL LCMAppendApps(NSURL *root, NSString *scope, NSMutableArray *apps, LCMCatalogMode mode,
                          NSString *targetScheme) {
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
        NSDictionary *manifest = nil;
        NSDictionary *entry = LCMAppEntryWithProtection(appDescriptor, directory, scope,
            targetScheme ? &manifest : NULL, mode != LCMCatalogVisible);
        close(appDescriptor);
        if (!entry || (targetScheme && ([entry[@"bundleIdentifier"] isEqual:@"com.boa-z.LCAppManager"] ||
            !LCMManifestHandlesScheme(manifest, targetScheme)))) {
            continue;
        }
        BOOL hidden = [entry[@"isHidden"] boolValue];
        BOOL locked = [entry[@"isLocked"] boolValue];
        if ((mode == LCMCatalogProtected && !hidden && !locked) || (mode == LCMCatalogAppList && hidden)) {
            continue;
        }
        if (mode == LCMCatalogAppList && locked && !targetScheme) {
            NSMutableDictionary *preview = [entry mutableCopy];
            [preview removeObjectsForKeys:@[@"containers", @"defaultContainerID"]];
            entry = preview;
        }
        [apps addObject:entry];
    }
    close(rootDescriptor);
    return YES;
}

static NSData *LCMReadIconPNG(int descriptor, NSString *filename) {
    static const unsigned char header[] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};
    NSData *data = LCMReadFile(descriptor, filename.fileSystemRepresentation);
    return data.length >= sizeof(header) && memcmp(data.bytes, header, sizeof(header)) == 0 ? data : nil;
}

static NSData *LCMFallbackAppArtwork(int descriptor, NSDictionary *manifest) {
    NSData *data = LCMReadIconPNG(descriptor, @"LCAppIconLight.png");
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

static BOOL LCMAppBundleMatches(int descriptor, NSURL *url) {
    struct stat opened, current;
    return url && fstat(descriptor, &opened) == 0 && lstat(url.fileSystemRepresentation, &current) == 0 &&
           S_ISDIR(current.st_mode) && opened.st_dev == current.st_dev && opened.st_ino == current.st_ino;
}

typedef NSData *(^LCMAppArtworkRenderer)(NSURL *bundle, BOOL dark);

static BOOL LCMMatchesProtectedLaunch(NSDictionary *entry, NSDictionary *request);

static NSData *LCMAppIconRequestWithProtection(NSData *data, NSString *hostHome, NSString *hostGroup,
                                               LCMAppArtworkRenderer render, BOOL protectedIcon, BOOL allowHidden) {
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
    NSDictionary *entry = LCMAppEntryWithProtection(descriptor, directory, scope, &manifest, protectedIcon);
    NSData *icon = nil;
    @try {
        if (![entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
            (protectedIcon && (!LCMMatchesProtectedLaunch(entry, request) ||
                               (!allowHidden && [entry[@"isHidden"] boolValue])))) {
            return nil;
        }
        BOOL dark = [request[@"appearance"] isEqual:@"dark"];
        icon = LCMReadIconPNG(descriptor, dark ? @"LCAppIconDark.png" : @"LCAppIconLight.png");
        if (!icon && render) {
            BOOL shared = [scope isEqual:@"shared"];
            NSURL *bundle = [LCMApplicationsRoot(shared ? hostGroup : hostHome, shared ? @"LiveContainer" : @"Documents")
                            URLByAppendingPathComponent:directory isDirectory:YES];
            if (!LCMAppBundleMatches(descriptor, bundle)) {
                return nil;
            }
            icon = render(bundle, dark);
            NSDictionary *currentManifest = nil;
            if (!LCMAppBundleMatches(descriptor, bundle) ||
                ![entry isEqual:LCMAppEntryWithProtection(descriptor, directory, scope, &currentManifest, protectedIcon)] ||
                ![manifest isEqual:currentManifest]) {
                return nil;
            }
        }
        if (!icon.length || icon.length > 1000000) {
            icon = LCMFallbackAppArtwork(descriptor, manifest);
        }
        return [entry isEqual:LCMAppEntryWithProtection(descriptor, directory, scope, NULL, protectedIcon)] ? icon : nil;
    } @finally {
        close(descriptor);
    }
}

static NSData *LCMAppIconRequest(NSData *data, NSString *hostHome, NSString *hostGroup,
                                 LCMAppArtworkRenderer render) {
    return LCMAppIconRequestWithProtection(data, hostHome, hostGroup, render, NO, NO);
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

static inline BOOL LCMRecordClassicGuestEntry(NSString *bundlePath, NSDictionary *launchMetadata, NSDate *opened) {
    if (!LCMIsAppDirectory(bundlePath.lastPathComponent) ||
        ![launchMetadata[@"LCPatchRevision"] isKindOfClass:NSNumber.class]) return NO;
    int descriptor = open(bundlePath.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (descriptor < 0) return NO;
    NSMutableDictionary *updated = [launchMetadata mutableCopy];
    updated[@"lastLaunched"] = opened;
    BOOL saved = LCMWriteMetadata(descriptor, "LCAppInfo.plist", launchMetadata, updated);
    close(descriptor);
    return saved;
}

static int LCMOpenDataRoot(NSString *hostHome, NSString *hostGroup, NSString *scope, BOOL create) {
    BOOL shared = [scope isEqual:@"shared"];
    NSURL *apps = LCMApplicationsRoot(shared ? hostGroup : hostHome, shared ? @"LiveContainer" : @"Documents");
    int descriptor = apps ? open(apps.URLByDeletingLastPathComponent.fileSystemRepresentation,
                                  O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC) : -1;
    for (NSString *component in @[@"Data", @"Application"]) {
        if (descriptor < 0) {
            return -1;
        }
        const char *name = component.fileSystemRepresentation;
        if (create && mkdirat(descriptor, name, 0700) != 0 && errno != EEXIST) {
            close(descriptor);
            return -1;
        }
        int child = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        close(descriptor);
        descriptor = child;
    }
    return descriptor;
}

static const NSInteger LCMKeychainGroupCount = 128;

static NSInteger LCMKeychainGroup(NSDictionary *info) {
    id group = info[@"keychainGroupId"];
    if (![group isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)group) != CFNumberGetTypeID() ||
        [group doubleValue] != [group integerValue] || [group integerValue] < 0 ||
        [group integerValue] >= LCMKeychainGroupCount) {
        return -1;
    }
    return [group integerValue];
}

static NSURL *LCMResolveContainerBookmark(id bookmark) {
    if (![bookmark isKindOfClass:NSData.class]) {
        return nil;
    }
    BOOL stale = NO;
    NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark options:0 relativeToURL:nil
                              bookmarkDataIsStale:&stale error:NULL];
    return !stale && url.isFileURL ? url : nil;
}

static NSInteger LCMReadContainerKeychainGroup(int descriptor) {
    NSDictionary *info = LCMReadPlist(descriptor, "LCContainerInfo.plist");
    struct stat attributes;
    BOOL absent = !info && fstatat(descriptor, "LCContainerInfo.plist", &attributes, AT_SYMLINK_NOFOLLOW) != 0 &&
                  errno == ENOENT;
    return absent ? 0 : LCMKeychainGroup(info);
}

static NSMutableIndexSet *LCMUsedKeychainGroups(int dataRoot, NSArray *records) {
    NSMutableIndexSet *used = [NSMutableIndexSet indexSet];
    for (NSDictionary *record in records) {
        id bookmark = record[@"bookmarkData"];
        NSURL *external = LCMResolveContainerBookmark(bookmark);
        if (bookmark && ![external startAccessingSecurityScopedResource]) return nil;
        NSString *folderName = record[@"folderName"];
        int flags = O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC;
        int descriptor = bookmark ? open(external.fileSystemRepresentation, flags)
                                  : openat(dataRoot, folderName.fileSystemRepresentation, flags);
        NSInteger group = -1;
        if (descriptor < 0) {
            if (!bookmark && errno == ENOENT) group = 0;
        } else {
            group = LCMReadContainerKeychainGroup(descriptor);
            close(descriptor);
        }
        [external stopAccessingSecurityScopedResource];
        if (group < 0) {
            return nil;
        }
        [used addIndex:group];
    }
    return used;
}

static NSInteger LCMFreeKeychainGroup(NSIndexSet *used) {
    if (!used) {
        return -1;
    }
    NSInteger groupCount = LCMKeychainGroupCount;
    NSInteger start = arc4random_uniform((uint32_t)groupCount);
    for (NSInteger offset = 0; offset < groupCount; offset++) {
        NSInteger group = (start + offset) % groupCount;
        if (![used containsIndex:group]) {
            return group;
        }
    }
    return -1;
}

static void LCMAppendBinding(NSMutableDictionary *updated, NSMutableArray *records, NSString *identity,
                             NSString *name, NSData *bookmark) {
    if (![[records valueForKey:@"folderName"] containsObject:updated[@"LCDataUUID"] ?: NSNull.null]) {
        updated[@"LCDataUUID"] = identity;
    }
    NSMutableDictionary *record = [@{@"folderName": identity, @"name": name} mutableCopy];
    record[@"bookmarkData"] = bookmark;
    [records addObject:record];
    updated[@"LCContainers"] = records;
}

static BOOL LCMCreateContainer(int app, int dataRoot, NSDictionary *original, NSMutableArray *records,
                               NSString *name, NSString *appIdentifier, NSUUID *requestedIdentity) {
    if (records.count >= (NSUInteger)LCMKeychainGroupCount) {
        return NO;
    }
    NSInteger keychainGroup = LCMFreeKeychainGroup(LCMUsedKeychainGroups(dataRoot, records));
    if (keychainGroup < 0) {
        return NO;
    }
    NSString *identity = (requestedIdentity ?: NSUUID.UUID).UUIDString;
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
    LCMAppendBinding(updated, records, identity, name, nil);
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

static inline NSURL *LCMDataFolderRequest(NSDictionary *request, NSString *hostHome, BOOL protectedApp) {
    if (![request isKindOfClass:NSDictionary.class] || ![request[@"scope"] isEqual:@"private"]) {
        return nil;
    }
    NSString *folder = LCMContainerFolder(request[@"container"]);
    if (!folder || [LCMContainerReferenceKey(folder) hasPrefix:LCMRemovedContainerPrefix]) {
        return nil;
    }
    @synchronized (NSUserDefaults.class) {
        int app = LCMOpenRequestedApp(request, hostHome, nil);
        if (app < 0) {
            return nil;
        }
        NSDictionary *metadata = LCMReadPlist(app, "LCAppInfo.plist");
        NSDictionary *entry = LCMAppEntryWithProtection(app, request[@"directory"], @"private", NULL, protectedApp);
        NSArray *records = LCMBoundContainerRecords(metadata, entry);
        BOOL allowed = NO;
        if ([entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] &&
            (!protectedApp || LCMMatchesProtectedLaunch(entry, request)) &&
            [metadata isEqual:LCMReadPlist(app, "LCAppInfo.plist")]) {
            for (NSDictionary *record in records) {
                if ([record[@"folderName"] isEqual:folder] && !record[@"bookmarkData"]) {
                    allowed = YES;
                    break;
                }
            }
        }
        close(app);
        int root = allowed ? LCMOpenDataRoot(hostHome, nil, @"private", NO) : -1;
        if (root < 0) {
            return nil;
        }
        int directory = openat(root, folder.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        close(root);
        if (directory < 0) {
            return nil;
        }
        char path[PATH_MAX];
        BOOL found = fcntl(directory, F_GETPATH, path) == 0;
        close(directory);
        return found ? [NSURL fileURLWithFileSystemRepresentation:path isDirectory:YES relativeToURL:nil] : nil;
    }
}

static NSArray *LCMDirectoryNamesWithValidation(int directory, BOOL strictApps) {
    int duplicate = openat(directory, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (duplicate < 0) {
        return nil;
    }
    DIR *stream = fdopendir(duplicate);
    if (!stream) {
        close(duplicate);
        return nil;
    }
    NSMutableArray *names = [NSMutableArray array];
    while (names.count < 8192) {
        errno = 0;
        struct dirent *entry = readdir(stream);
        if (!entry) {
            BOOL complete = errno == 0;
            closedir(stream);
            return complete ? names : nil;
        }
        NSString *decoded = [NSString stringWithUTF8String:entry->d_name];
        NSString *name = LCMContainerFolder(decoded);
        if (name) {
            [names addObject:name];
        } else if (strictApps && (!decoded || LCMIsAppDirectory(decoded))) {
            closedir(stream);
            return nil;
        }
    }
    closedir(stream);
    return nil;
}

static NSArray *LCMDirectoryNames(int directory) {
    return LCMDirectoryNamesWithValidation(directory, NO);
}

static BOOL LCMCollectContainerReferencesWithValidation(NSURL *root, NSString *excludedApp,
                                                        NSMutableSet *references, BOOL strict,
                                                        NSMutableSet *tweakReferences) {
    int directory = open(root.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (directory < 0) {
        return NO;
    }
    NSArray *names = LCMDirectoryNamesWithValidation(directory, strict);
    BOOL complete = names != nil;
    for (NSString *name in names) {
        if (!LCMIsAppDirectory(name) || [name isEqual:excludedApp]) {
            continue;
        }
        const char *entry = name.fileSystemRepresentation;
        struct stat attributes;
        if (fstatat(directory, entry, &attributes, AT_SYMLINK_NOFOLLOW) == 0 && !S_ISDIR(attributes.st_mode)) {
            if (strict && S_ISLNK(attributes.st_mode)) {
                complete = NO;
                break;
            }
            continue;
        }
        int app = openat(directory, entry, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        if (app < 0) {
            complete = NO;
            break;
        }
        NSDictionary *metadata = LCMReadPlist(app, "LCAppInfo.plist");
        if (!metadata && fstatat(app, "LCAppInfo.plist", &attributes, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT) {
            metadata = LCMReadPlist(app, "Info.plist");
        }
        close(app);
        id records = metadata[@"LCContainers"];
        if (!metadata || (records && ![records isKindOfClass:NSArray.class])) {
            complete = NO;
            break;
        }
        if (tweakReferences && metadata[@"LCTweakFolder"] && ![metadata[@"LCTweakFolder"] isEqual:@""]) {
            NSString *folder = LCMContainerFolder(metadata[@"LCTweakFolder"]);
            if (!folder) {
                complete = NO;
                break;
            }
            [tweakReferences addObject:LCMContainerReferenceKey(folder)];
        }
        NSString *defaultID = LCMContainerFolder(metadata[@"LCDataUUID"]);
        if (strict && metadata[@"LCDataUUID"] && !defaultID) {
            complete = NO;
            break;
        }
        if (defaultID) {
            [references addObject:LCMContainerReferenceKey(defaultID)];
        }
        for (id record in records) {
            NSString *identity = [record isKindOfClass:NSDictionary.class] ? LCMContainerFolder(record[@"folderName"]) : nil;
            if (identity) {
                [references addObject:LCMContainerReferenceKey(identity)];
            } else if (strict) {
                complete = NO;
                break;
            }
        }
        if (!complete) {
            break;
        }
    }
    close(directory);
    return complete;
}

static BOOL LCMCollectContainerReferences(NSURL *root, NSString *excludedApp, NSMutableSet *references) {
    return LCMCollectContainerReferencesWithValidation(root, excludedApp, references, NO, nil);
}

static BOOL LCMSharedApplicationsAbsent(NSString *hostGroup) {
    if (!hostGroup.length) return YES;
    if (![hostGroup isAbsolutePath]) return NO;
    NSURL *url = [[NSURL fileURLWithPath:hostGroup isDirectory:YES] URLByResolvingSymlinksInPath];
    for (NSString *component in @[@"LiveContainer", @"Applications"]) {
        url = [url URLByAppendingPathComponent:component isDirectory:YES];
        struct stat attributes;
        if (lstat(url.path.fileSystemRepresentation, &attributes) != 0) return errno == ENOENT;
        if (!S_ISDIR(attributes.st_mode)) return NO;
    }
    return NO;
}

static NSData *LCMRebindRequest(int app, NSDictionary *request, NSString *hostHome, NSString *hostGroup,
                               BOOL (^containerInUse)(NSString *), BOOL protectedApp) {
    NSDictionary *original = LCMReadPlist(app, "LCAppInfo.plist");
    NSDictionary *entry = LCMAppEntryWithProtection(app, request[@"directory"], @"private", NULL, protectedApp);
    NSMutableArray *records = LCMBoundContainerRecords(original, entry);
    NSString *identifier = entry[@"bundleIdentifier"];
    if (!containerInUse || ![request[@"scope"] isEqual:@"private"] || ![identifier isEqual:request[@"bundleIdentifier"]] ||
        (protectedApp && !LCMMatchesProtectedLaunch(entry, request)) ||
        !records || ![original isEqual:LCMReadPlist(app, "LCAppInfo.plist")]) {
        return nil;
    }
    BOOL listing = [request[@"operation"] isEqual:@"listUnusedContainers"];
    id selected = listing ? @[] : request[@"value"];
    NSUInteger originalBindingCount = records.count;
    if (![selected isKindOfClass:NSArray.class] || (!listing &&
        ([selected count] == 0 || [selected count] + records.count > (NSUInteger)LCMKeychainGroupCount ||
         ![[records valueForKey:@"folderName"] isEqual:request[@"expectedContainers"]]))) {
        return nil;
    }
    NSURL *privateRoot = LCMApplicationsRoot(hostHome, @"Documents");
    NSURL *sharedRoot = LCMApplicationsRoot(hostGroup, @"LiveContainer");
    NSMutableSet *references = [NSMutableSet set];
    BOOL separateSharedRoot = sharedRoot && ![privateRoot.path isEqual:sharedRoot.path];
    if (!privateRoot || !LCMCollectContainerReferences(privateRoot, nil, references) ||
        (!sharedRoot && !LCMSharedApplicationsAbsent(hostGroup)) ||
        (separateSharedRoot && !LCMCollectContainerReferences(sharedRoot, nil, references))) {
        return nil;
    }
    int dataRoot = LCMOpenDataRoot(hostHome, nil, @"private", NO);
    if (dataRoot < 0) {
        return listing && errno == ENOENT ? [@"[]" dataUsingEncoding:NSUTF8StringEncoding] : nil;
    }
    NSMutableIndexSet *used = LCMUsedKeychainGroups(dataRoot, records);
    NSArray *names = listing ? LCMDirectoryNames(dataRoot) : selected;
    if (!used || !names) {
        close(dataRoot);
        return nil;
    }
    NSSet *visibleOwners = nil;
    if (listing) {
        NSMutableArray *visibleApps = [NSMutableArray array];
        if (LCMAppendApps(privateRoot, @"private", visibleApps, LCMCatalogVisible, nil) &&
            (!separateSharedRoot || LCMAppendApps(sharedRoot, @"shared", visibleApps, LCMCatalogVisible, nil))) {
            visibleOwners = [NSSet setWithArray:[visibleApps valueForKey:@"bundleIdentifier"]];
        }
    }
    NSMutableArray *choices = [NSMutableArray array];
    NSMutableDictionary *updated = [original mutableCopy];
    NSMutableArray<NSDictionary *> *metadataChanges = [NSMutableArray array];
    for (id value in names) {
        NSString *identity = LCMContainerFolder(value);
        NSString *key = LCMContainerReferenceKey(identity);
        if (!key || [key hasPrefix:LCMRemovedContainerPrefix] || [references containsObject:key]) {
            continue;
        }
        int container = openat(dataRoot, identity.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        if (container < 0) {
            continue;
        }
        NSDictionary *metadata = LCMReadPlist(container, "LCContainerInfo.plist");
        struct stat attributes;
        BOOL missing = !metadata && fstatat(container, "LCContainerInfo.plist", &attributes, AT_SYMLINK_NOFOLLOW) != 0 &&
            errno == ENOENT;
        NSNumber *storedGroup = metadata[@"keychainGroupId"];
        BOOL needsGroup = missing || (metadata && (!storedGroup || [storedGroup isEqual:@(-1)]));
        NSString *owner = LCMString(metadata[@"appIdentifier"]);
        NSString *name = LCMString(metadata[@"name"]) ?: (needsGroup ? identity : nil);
        NSInteger group = LCMKeychainGroup(metadata);
        BOOL validOwner = owner || !metadata[@"appIdentifier"];
        BOOL validGroup = needsGroup ? used.count < (NSUInteger)LCMKeychainGroupCount :
            group >= 0 && ![used containsIndex:group];
        if (!name || !validOwner || !validGroup || containerInUse(identity)) {
            close(container);
            continue;
        }
        if (listing) {
            NSString *displayOwner = owner && ([identifier isEqual:owner] || [visibleOwners containsObject:owner]) ? owner : nil;
            NSMutableDictionary *choice = [@{@"id": identity, @"name": name,
                                              @"ownerUnknown": displayOwner ? @NO : @YES} mutableCopy];
            choice[@"previousOwner"] = displayOwner;
            [choices addObject:choice];
        }
        if (!listing && (needsGroup || ![identifier isEqual:owner])) {
            [metadataChanges addObject:@{@"descriptor": @(container), @"id": identity, @"name": name,
                                         @"group": @(group), @"original": metadata ?: NSNull.null}];
        } else {
            close(container);
        }
        if (!listing) {
            if (!needsGroup) [used addIndex:group];
            [references addObject:key];
            LCMAppendBinding(updated, records, identity, name, nil);
        }
    }
    if (listing) {
        close(dataRoot);
        NSData *response = [NSJSONSerialization dataWithJSONObject:choices options:0 error:NULL];
        return response.length <= 1000000 ? response : nil;
    }
    BOOL saved = records.count == originalBindingCount + [selected count] &&
        [original isEqual:LCMReadPlist(app, "LCAppInfo.plist")];
    NSMutableArray<NSDictionary *> *written = [NSMutableArray array];
    for (NSDictionary *folder in metadataChanges) {
        if (!saved) break;
        NSString *identity = folder[@"id"];
        int descriptor = [folder[@"descriptor"] intValue];
        struct stat selectedFolder, currentFolder;
        NSInteger previousGroup = [folder[@"group"] integerValue];
        NSInteger group = previousGroup < 0 ? LCMFreeKeychainGroup(used) : previousGroup;
        if (group < 0 || containerInUse(identity) || fstat(descriptor, &selectedFolder) != 0 ||
            fstatat(dataRoot, identity.fileSystemRepresentation, &currentFolder, AT_SYMLINK_NOFOLLOW) != 0 ||
            selectedFolder.st_dev != currentFolder.st_dev || selectedFolder.st_ino != currentFolder.st_ino) {
            saved = NO;
            break;
        }
        NSDictionary *previous = folder[@"original"] == NSNull.null ? nil : folder[@"original"];
        NSMutableDictionary *metadata = [previous mutableCopy] ?: [NSMutableDictionary dictionary];
        metadata[@"appIdentifier"] = identifier;
        if (previousGroup < 0) {
            metadata[@"keychainGroupId"] = @(group);
            metadata[@"name"] = folder[@"name"];
            if (!metadata[@"isolateAppGroup"]) metadata[@"isolateAppGroup"] = @NO;
            if (!metadata[@"spoofIdentifierForVendor"]) metadata[@"spoofIdentifierForVendor"] = @NO;
        }
        saved = LCMWriteMetadata(descriptor, "LCContainerInfo.plist", previous, metadata);
        if (saved) {
            [used addIndex:group];
            [written addObject:@{@"folder": folder, @"metadata": metadata}];
        }
    }
    saved = saved && LCMWriteMetadata(app, "LCAppInfo.plist", original, updated);
    if (!saved) {
        for (NSDictionary *change in written.reverseObjectEnumerator) {
            NSDictionary *folder = change[@"folder"];
            int descriptor = [folder[@"descriptor"] intValue];
            NSDictionary *metadata = change[@"metadata"];
            if (folder[@"original"] == NSNull.null) {
                if ([metadata isEqual:LCMReadPlist(descriptor, "LCContainerInfo.plist")]) {
                    unlinkat(descriptor, "LCContainerInfo.plist", 0);
                }
            } else {
                LCMWriteMetadata(descriptor, "LCContainerInfo.plist", metadata, folder[@"original"]);
            }
        }
    }
    for (NSDictionary *folder in metadataChanges) close([folder[@"descriptor"] intValue]);
    close(dataRoot);
    return saved ? [@"{\"success\":true}" dataUsingEncoding:NSUTF8StringEncoding] : nil;
}

static BOOL LCMNoOtherContainerReference(NSDictionary *request, NSString *hostHome, NSString *hostGroup,
                                         NSString *identity) {
    BOOL shared = [request[@"scope"] isEqual:@"shared"];
    NSURL *privateRoot = LCMApplicationsRoot(hostHome, @"Documents");
    NSURL *sharedRoot = LCMApplicationsRoot(hostGroup, @"LiveContainer");
    NSMutableSet *references = [NSMutableSet set];
    return privateRoot && LCMCollectContainerReferences(privateRoot, shared ? nil : request[@"directory"], references) &&
        (!sharedRoot || [privateRoot.path isEqual:sharedRoot.path] ||
         LCMCollectContainerReferences(sharedRoot, shared ? request[@"directory"] : nil, references)) &&
        ![references containsObject:LCMContainerReferenceKey(identity)];
}

static BOOL LCMWriteExternalBinding(int app, int folder, NSDictionary *original, NSMutableArray *records,
                                    NSIndexSet *used, NSString *identity, NSString *appIdentifier,
                                    NSData *bookmark) {
    NSDictionary *metadata = LCMReadPlist(folder, "LCContainerInfo.plist");
    struct stat attributes;
    BOOL fresh = !metadata && fstatat(folder, "LCContainerInfo.plist", &attributes, AT_SYMLINK_NOFOLLOW) != 0 &&
                 errno == ENOENT;
    NSInteger group = fresh ? LCMFreeKeychainGroup(used) : LCMKeychainGroup(metadata);
    if (!used || group < 0 || [used containsIndex:group] ||
        (!fresh && ![appIdentifier isEqual:metadata[@"appIdentifier"]])) {
        return NO;
    }
    NSString *name = LCMString(metadata[@"name"]) ?: identity;
    if (fresh) {
        metadata = @{@"appIdentifier": appIdentifier, @"name": name, @"keychainGroupId": @(group),
                     @"isolateAppGroup": @NO, @"spoofIdentifierForVendor": @NO};
        if (!LCMWriteMetadata(folder, "LCContainerInfo.plist", nil, metadata)) return NO;
    }
    NSMutableDictionary *updated = [original mutableCopy];
    LCMAppendBinding(updated, records, identity, name, bookmark);
    BOOL saved = LCMWriteMetadata(app, "LCAppInfo.plist", original, updated);
    if (!saved && fresh && [metadata isEqual:LCMReadPlist(folder, "LCContainerInfo.plist")]) {
        unlinkat(folder, "LCContainerInfo.plist", 0);
    }
    return saved;
}

static BOOL LCMExternalFolderOverlapsManagedStorage(int folder, NSString *hostHome, NSString *hostGroup) {
    char resolved[PATH_MAX];
    if (fcntl(folder, F_GETPATH, resolved) != 0) return YES;
    NSString *path = [NSFileManager.defaultManager stringWithFileSystemRepresentation:resolved length:strlen(resolved)];
    NSString *selected = LCMContainerReferenceKey(path);
    NSURL *privateApps = LCMApplicationsRoot(hostHome, @"Documents");
    NSURL *sharedApps = LCMApplicationsRoot(hostGroup, @"LiveContainer");
    for (NSURL *apps in @[privateApps ?: NSNull.null, sharedApps ?: NSNull.null]) {
        if (![apps isKindOfClass:NSURL.class]) continue;
        NSURL *data = [apps.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"Data/Application"];
        for (NSURL *root in @[apps, data]) {
            NSString *managed = LCMContainerReferenceKey(root.URLByResolvingSymlinksInPath.path);
            if ([selected isEqual:managed] || [selected hasPrefix:[managed stringByAppendingString:@"/"]] ||
                [managed hasPrefix:[selected stringByAppendingString:@"/"]] || [selected isEqual:@"/"]) return YES;
        }
    }
    return NO;
}

static BOOL LCMWithExternalContainer(NSDictionary *record, NSString *hostHome, NSString *hostGroup,
                                     BOOL (^operation)(int)) {
    NSURL *url = LCMResolveContainerBookmark(record[@"bookmarkData"]);
    if (![url startAccessingSecurityScopedResource]) return NO;
    int directory = open(url.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    @try {
        return directory >= 0 && !LCMExternalFolderOverlapsManagedStorage(directory, hostHome, hostGroup) &&
            operation(directory);
    } @finally {
        if (directory >= 0) close(directory);
        [url stopAccessingSecurityScopedResource];
    }
}

static inline NSURL *LCMExternalDataFolderRequest(NSDictionary *request, NSString *home, NSString *group,
                                                  BOOL protectedApp, BOOL (^inUse)(NSString *)) {
    NSString *folder = LCMContainerFolder(request[@"value"]);
    if (!folder || [LCMContainerReferenceKey(folder) hasPrefix:LCMRemovedContainerPrefix]) return nil;
    @synchronized (NSUserDefaults.class) {
        int app = LCMOpenRequestedApp(request, home, group);
        if (app < 0) return nil;
        @try {
            NSDictionary *metadata = LCMReadPlist(app, "LCAppInfo.plist");
            NSDictionary *entry = LCMAppEntryWithProtection(app, request[@"directory"], request[@"scope"], NULL, protectedApp);
            NSArray *records = LCMBoundContainerRecords(metadata, entry);
            NSString *identifier = entry[@"bundleIdentifier"];
            if (![identifier isEqual:request[@"bundleIdentifier"]] ||
                (protectedApp && !LCMMatchesProtectedLaunch(entry, request)) ||
                ![[records valueForKey:@"folderName"] isEqual:request[@"expectedContainers"]] ||
                ![metadata isEqual:LCMReadPlist(app, "LCAppInfo.plist")] || inUse(folder)) return nil;
            for (NSDictionary *record in records) {
                if (![record[@"folderName"] isEqual:folder] || !record[@"bookmarkData"]) continue;
                __block NSURL *url = nil;
                LCMWithExternalContainer(record, home, group, ^BOOL(int container) {
                    char path[PATH_MAX];
                    if (![identifier isEqual:LCMReadPlist(container, "LCContainerInfo.plist")[@"appIdentifier"]] ||
                        fcntl(container, F_GETPATH, path) != 0) return NO;
                    url = [NSURL fileURLWithFileSystemRepresentation:path isDirectory:YES relativeToURL:nil];
                    return url != nil;
                });
                return url;
            }
            return nil;
        } @finally {
            close(app);
        }
    }
}

static inline BOOL LCMBindExternalContainer(NSDictionary *request, NSString *hostHome, NSString *hostGroup, BOOL primary,
                                            BOOL protectedApp,
                                            BOOL (^containerInUse)(NSString *), NSData *(^createBookmark)(NSURL *)) {
    if (![request isKindOfClass:NSDictionary.class] || !containerInUse || !createBookmark ||
        (!primary && [request[@"scope"] isEqual:@"shared"])) return NO;
    id value = request[@"value"];
    if (![value isKindOfClass:NSURL.class] || ![value isFileURL]) return NO;
    NSURL *url = value;
    NSString *identity = LCMContainerFolder(url.lastPathComponent);
    NSString *key = LCMContainerReferenceKey(identity);
    if (!identity || [key hasPrefix:LCMRemovedContainerPrefix] || ![url startAccessingSecurityScopedResource]) {
        return NO;
    }
    @try {
        @synchronized (NSUserDefaults.class) {
            int app = LCMOpenRequestedApp(request, hostHome, hostGroup);
            if (app < 0) return NO;
            @try {
                NSDictionary *original = LCMReadPlist(app, "LCAppInfo.plist");
                NSDictionary *entry = LCMAppEntryWithProtection(app, request[@"directory"], request[@"scope"], NULL, protectedApp);
                NSMutableArray *records = LCMBoundContainerRecords(original, entry);
                NSArray *identities = [records valueForKey:@"folderName"];
                if (![entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
                    (protectedApp && !LCMMatchesProtectedLaunch(entry, request)) ||
                    ![identities isEqual:request[@"expectedContainers"]] ||
                    records.count >= (NSUInteger)LCMKeychainGroupCount || containerInUse(identity) ||
                    !LCMNoOtherContainerReference(request, hostHome, hostGroup, identity)) return NO;
                for (NSString *bound in identities) {
                    if ([LCMContainerReferenceKey(bound) isEqual:key]) return NO;
                }
                NSData *bookmark = createBookmark(url);
                if (!bookmark.length) return NO;
                int folder = open(url.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
                if (folder < 0) return NO;
                if (LCMExternalFolderOverlapsManagedStorage(folder, hostHome, hostGroup)) {
                    close(folder);
                    return NO;
                }
                int dataRoot = LCMOpenDataRoot(hostHome, hostGroup, request[@"scope"], NO);
                NSIndexSet *used = LCMUsedKeychainGroups(dataRoot, records);
                if (dataRoot >= 0) close(dataRoot);
                BOOL saved = LCMWriteExternalBinding(app, folder, original, records, used, identity,
                                                     entry[@"bundleIdentifier"], bookmark);
                close(folder);
                return saved;
            } @finally {
                close(app);
            }
        }
    } @finally {
        [url stopAccessingSecurityScopedResource];
    }
}

static NSDictionary *LCMContainerPreferences(NSDictionary *record, NSDictionary *metadata) {
    NSMutableDictionary *preferences = [@{@"name": record[@"name"],
        @"isolateAppGroup": [metadata[@"isolateAppGroup"] isEqual:@YES] ? @YES : @NO,
        @"spoofIdentifierForVendor": [metadata[@"spoofIdentifierForVendor"] isEqual:@YES] ? @YES : @NO} mutableCopy];
    NSString *vendorID = LCMString(metadata[@"spoofedIdentifierForVendor"]);
    if (vendorID) {
        preferences[@"spoofedIdentifierForVendor"] = [[NSUUID alloc] initWithUUIDString:vendorID].UUIDString;
    }
    return preferences;
}

static BOOL LCMIsBoolean(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

static BOOL LCMSaveContainerPreferences(int app, int container, NSUInteger index, NSMutableArray *records,
                                       NSDictionary *appMetadata, NSDictionary *metadata, NSDictionary *current,
                                       NSDictionary *request) {
    id value = request[@"preferences"];
    if (![value isKindOfClass:NSDictionary.class] || ![current isEqual:request[@"expectedPreferences"]]) {
        return NO;
    }
    NSString *name = LCMString(value[@"name"]);
    id isolate = value[@"isolateAppGroup"];
    id spoof = value[@"spoofIdentifierForVendor"];
    id proposedID = value[@"spoofedIdentifierForVendor"];
    if (!name || !LCMIsBoolean(isolate) || !LCMIsBoolean(spoof) ||
        (proposedID && (![proposedID isKindOfClass:NSString.class] || [proposedID length] != 36))) {
        return NO;
    }
    NSString *vendorID = proposedID ? [[NSUUID alloc] initWithUUIDString:proposedID].UUIDString : nil;
    if (proposedID && !vendorID) {
        return NO;
    }
    vendorID = vendorID ?: current[@"spoofedIdentifierForVendor"];
    if ([spoof boolValue] && !vendorID) {
        vendorID = NSUUID.UUID.UUIDString;
    }
    NSMutableDictionary *updated = [metadata mutableCopy];
    updated[@"name"] = name;
    updated[@"isolateAppGroup"] = isolate;
    updated[@"spoofIdentifierForVendor"] = spoof;
    updated[@"spoofedIdentifierForVendor"] = vendorID;
    if (!LCMWriteMetadata(container, "LCContainerInfo.plist", metadata, updated)) {
        return NO;
    }
    if ([name isEqual:records[index][@"name"]] &&
        [appMetadata isEqual:LCMReadPlist(app, "LCAppInfo.plist")]) {
        return YES;
    }
    NSMutableDictionary *record = [records[index] mutableCopy];
    record[@"name"] = name;
    records[index] = record;
    NSMutableDictionary *updatedApp = [appMetadata mutableCopy];
    updatedApp[@"LCContainers"] = records;
    if (LCMWriteMetadata(app, "LCAppInfo.plist", appMetadata, updatedApp)) {
        return YES;
    }
    LCMWriteMetadata(container, "LCContainerInfo.plist", updated, metadata);
    return NO;
}

static NSData *LCMContainerPreferencesRequest(int app, NSDictionary *request, NSString *hostHome, NSString *hostGroup,
                                             BOOL (^containerInUse)(NSString *), BOOL protectedApp) {
    NSDictionary *original = LCMReadPlist(app, "LCAppInfo.plist");
    NSDictionary *entry = LCMAppEntryWithProtection(app, request[@"directory"], request[@"scope"], NULL, protectedApp);
    NSString *identifier = entry[@"bundleIdentifier"];
    NSString *identity = LCMContainerFolder(request[@"value"]);
    NSMutableArray *records = LCMBoundContainerRecords(original, entry);
    NSUInteger index = identity && records ? [[records valueForKey:@"folderName"] indexOfObject:identity] : NSNotFound;
    if (index == NSNotFound || !containerInUse ||
        ![identifier isEqual:request[@"bundleIdentifier"]] ||
        (protectedApp && !LCMMatchesProtectedLaunch(entry, request)) ||
        ![original isEqual:LCMReadPlist(app, "LCAppInfo.plist")]) {
        return nil;
    }
    BOOL reading = [request[@"operation"] isEqual:@"containerPreferences"];
    NSDictionary *record = records[index];
    if (request[@"expectedExternal"] && ![request[@"expectedExternal"] isEqual:@(record[@"bookmarkData"] != nil)]) return nil;
    __block NSData *response = nil;
    BOOL (^perform)(int) = ^BOOL(int container) {
        NSDictionary *metadata = LCMReadPlist(container, "LCContainerInfo.plist");
        if (![identifier isEqual:metadata[@"appIdentifier"]]) return NO;
        NSDictionary *current = LCMContainerPreferences(record, metadata);
        if (!reading && (!LCMNoOtherContainerReference(request, hostHome, hostGroup, identity) || containerInUse(identity) ||
            !LCMSaveContainerPreferences(app, container, index, records, original, metadata, current, request))) return NO;
        NSMutableDictionary *status = reading ? [current mutableCopy] :
            [LCMContainerPreferences(records[index], LCMReadPlist(container, "LCContainerInfo.plist")) mutableCopy];
        if (containerInUse(identity)) status[@"inUse"] = @YES;
        response = [NSJSONSerialization dataWithJSONObject:status options:0 error:NULL];
        return response != nil;
    };
    if (record[@"bookmarkData"]) {
        if (![[records valueForKey:@"folderName"] isEqual:request[@"expectedContainers"]]) return nil;
        if (LCMWithExternalContainer(record, hostHome, hostGroup, perform)) return response;
        if (!reading) return nil;
        return [NSJSONSerialization dataWithJSONObject:@{@"name": record[@"name"], @"isolateAppGroup": @NO,
                    @"spoofIdentifierForVendor": @NO, @"externalUnavailable": @YES,
                    @"inUse": @(containerInUse(identity))}
                                              options:0 error:NULL];
    }
    int dataRoot = LCMOpenDataRoot(hostHome, hostGroup, request[@"scope"], NO);
    if (dataRoot < 0) {
        return nil;
    }
    int container = openat(dataRoot, identity.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    close(dataRoot);
    if (container < 0) {
        return nil;
    }
    perform(container);
    close(container);
    return response;
}

static BOOL LCMDeleteLocalContainer(int app, int dataRoot, NSString *identity, NSString *appIdentifier,
                                    NSDictionary *original, NSDictionary *updated, BOOL *cleanupPending) {
    const char *folder = identity.fileSystemRepresentation;
    int container = openat(dataRoot, folder, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (container < 0) {
        return NO;
    }
    NSDictionary *metadata = LCMReadPlist(container, "LCContainerInfo.plist");
    struct stat opened, current;
    char rootPath[PATH_MAX];
    BOOL verified = [appIdentifier isEqual:metadata[@"appIdentifier"]] &&
        fstat(container, &opened) == 0 && fcntl(dataRoot, F_GETPATH, rootPath) == 0;
    NSString *root = verified
        ? [NSFileManager.defaultManager stringWithFileSystemRepresentation:rootPath length:strlen(rootPath)] : nil;
    if (!root || !LCMWriteMetadata(app, "LCAppInfo.plist", original, updated)) {
        close(container);
        return NO;
    }
    NSString *staged = [LCMRemovedContainerPrefix stringByAppendingString:NSUUID.UUID.UUIDString];
    BOOL moved = fstatat(dataRoot, folder, &current, AT_SYMLINK_NOFOLLOW) == 0 &&
        opened.st_dev == current.st_dev && opened.st_ino == current.st_ino &&
        renameatx_np(dataRoot, folder, dataRoot, staged.fileSystemRepresentation, RENAME_EXCL) == 0;
    close(container);
    if (!moved) {
        if (LCMWriteMetadata(app, "LCAppInfo.plist", updated, original)) {
            return NO;
        }
        *cleanupPending = YES;
        return YES;
    }
    NSURL *cleanupURL = [[NSURL fileURLWithPath:root isDirectory:YES] URLByAppendingPathComponent:staged isDirectory:YES];
    BOOL sameDirectory = lstat(cleanupURL.fileSystemRepresentation, &current) == 0 &&
        opened.st_dev == current.st_dev && opened.st_ino == current.st_ino;
    *cleanupPending = !sameDirectory || ![NSFileManager.defaultManager removeItemAtURL:cleanupURL error:NULL];
    return YES;
}

static BOOL LCMClearContainerDirectory(int container, NSString *appIdentifier, BOOL *cleanupPending) {
    NSDictionary *metadata = LCMReadPlist(container, "LCContainerInfo.plist");
    struct stat opened, current;
    char path[PATH_MAX];
    BOOL verified = [appIdentifier isEqual:metadata[@"appIdentifier"]] &&
        fstat(container, &opened) == 0 && fcntl(container, F_GETPATH, path) == 0;
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *folder = verified ? [files stringWithFileSystemRepresentation:path length:strlen(path)] : nil;
    NSURL *url = folder ? [NSURL fileURLWithPath:folder isDirectory:YES] : nil;
    BOOL matches = url && lstat(url.fileSystemRepresentation, &current) == 0 &&
        opened.st_dev == current.st_dev && opened.st_ino == current.st_ino;
    NSArray<NSURL *> *children = matches ? [files contentsOfDirectoryAtURL:url
                                               includingPropertiesForKeys:nil options:0 error:NULL] : nil;
    if (!children) {
        return NO;
    }
    for (NSURL *child in children) {
        if ([LCMContainerReferenceKey(child.lastPathComponent) isEqual:@"lccontainerinfo.plist"]) {
            continue;
        }
        if (lstat(url.fileSystemRepresentation, &current) != 0 || opened.st_dev != current.st_dev ||
            opened.st_ino != current.st_ino || ![files removeItemAtURL:child error:NULL]) {
            *cleanupPending = YES;
            break;
        }
    }
    return YES;
}

static BOOL LCMMatchesProtectedLaunch(NSDictionary *entry, NSDictionary *request) {
    return ([entry[@"isHidden"] boolValue] || [entry[@"isLocked"] boolValue]) &&
           LCMIsBoolean(request[@"expectedHidden"]) && LCMIsBoolean(request[@"expectedLocked"]) &&
           [entry[@"isHidden"] isEqual:request[@"expectedHidden"]] &&
           [entry[@"isLocked"] isEqual:request[@"expectedLocked"]];
}

static BOOL LCMUpdateAppSettings(int directory, NSDictionary *request, NSString *hostHome, NSString *hostGroup,
                                 BOOL (^containerInUse)(NSString *), BOOL *cleanupPending, BOOL protectedLaunch) {
    NSDictionary *original = LCMReadPlist(directory, "LCAppInfo.plist");
    NSDictionary *entry = LCMAppEntryWithProtection(directory, request[@"directory"], request[@"scope"], NULL,
                                                    protectedLaunch);
    id operation = request[@"operation"];
    if (![entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
        (protectedLaunch && !LCMMatchesProtectedLaunch(entry, request)) ||
        ![original isEqual:LCMReadPlist(directory, "LCAppInfo.plist")]) {
        return NO;
    }
    NSMutableDictionary *updated = [original mutableCopy];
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
               [operation isEqual:@"unbindContainer"] || [operation isEqual:@"deleteContainer"] ||
               [operation isEqual:@"clearContainerData"] || [operation isEqual:@"removeUnavailableExternalContainer"]) {
        NSMutableArray *records = LCMBoundContainerRecords(original, entry);
        if (!records || ![[records valueForKey:@"folderName"] isEqual:request[@"expectedContainers"]]) {
            return NO;
        }
        BOOL deleting = [operation isEqual:@"deleteContainer"];
        BOOL clearing = [operation isEqual:@"clearContainerData"];
        BOOL removingUnavailable = [operation isEqual:@"removeUnavailableExternalContainer"];
        if (!deleting && !clearing && !removingUnavailable && ![operation isEqual:@"unbindContainer"]) {
            BOOL first = [operation isEqual:@"prepareFirstContainer"];
            NSString *name = LCMString(request[@"value"]);
            id rawIdentity = request[@"identity"];
            NSUUID *identity = [rawIdentity isKindOfClass:NSString.class] && [rawIdentity length] == 36
                ? [[NSUUID alloc] initWithUUIDString:rawIdentity] : nil;
            if ((first && (records.count != 0 || rawIdentity)) || (!first && !name) || (rawIdentity && !identity)) {
                return NO;
            }
            if (identity) {
                NSString *key = LCMContainerReferenceKey(identity.UUIDString);
                for (NSString *bound in [records valueForKey:@"folderName"]) {
                    if ([LCMContainerReferenceKey(bound) isEqual:key]) return NO;
                }
                if (!LCMNoOtherContainerReference(request, hostHome, hostGroup, identity.UUIDString)) return NO;
            }
            int dataRoot = LCMOpenDataRoot(hostHome, hostGroup, request[@"scope"], YES);
            if (dataRoot < 0) {
                return NO;
            }
            BOOL created = NO;
            if (flock(directory, LOCK_EX | LOCK_NB) == 0) {
                created = [original isEqual:LCMReadPlist(directory, "LCAppInfo.plist")] &&
                    LCMCreateContainer(directory, dataRoot, original, records, name, entry[@"bundleIdentifier"], identity);
                flock(directory, LOCK_UN);
            }
            close(dataRoot);
            return created;
        }
        NSString *identity = LCMContainerFolder(request[@"value"]);
        NSArray *identities = [records valueForKey:@"folderName"];
        NSUInteger index = identity ? [identities indexOfObject:identity] : NSNotFound;
        if (index == NSNotFound || !containerInUse || containerInUse(identity)) {
            return NO;
        }
        NSDictionary *record = records[index];
        NSString *identifier = entry[@"bundleIdentifier"];
        if (request[@"expectedExternal"] && ![request[@"expectedExternal"] isEqual:@(record[@"bookmarkData"] != nil)]) return NO;
        if (removingUnavailable && (!record[@"bookmarkData"] ||
            LCMWithExternalContainer(record, hostHome, hostGroup, ^BOOL(int container) {
                return [identifier isEqual:LCMReadPlist(container, "LCContainerInfo.plist")[@"appIdentifier"]];
            }) || containerInUse(identity))) return NO;
        if (deleting || clearing) {
            NSString *key = LCMContainerReferenceKey(identity);
            if ([key hasPrefix:LCMRemovedContainerPrefix] || (deleting && record[@"bookmarkData"]) ||
                !LCMNoOtherContainerReference(request, hostHome, hostGroup, identity) || containerInUse(identity)) {
                return NO;
            }
            for (NSUInteger other = 0; other < identities.count; other++) {
                if (other != index && [key isEqual:LCMContainerReferenceKey(identities[other])]) {
                    return NO;
                }
            }
        }
        if (clearing && record[@"bookmarkData"]) {
            return LCMWithExternalContainer(record, hostHome, hostGroup, ^BOOL(int container) {
                return !containerInUse(identity) && [original isEqual:LCMReadPlist(directory, "LCAppInfo.plist")] &&
                    LCMClearContainerDirectory(container, identifier, cleanupPending);
            });
        }
        if (!clearing) {
            [records removeObjectAtIndex:index];
            updated[@"LCContainers"] = records;
            if (!records.count || [identity isEqual:original[@"LCDataUUID"]]) {
                updated[@"LCDataUUID"] = records.firstObject[@"folderName"];
            }
        }
        if (deleting || clearing) {
            if (![original isEqual:LCMReadPlist(directory, "LCAppInfo.plist")]) {
                return NO;
            }
            int dataRoot = LCMOpenDataRoot(hostHome, hostGroup, request[@"scope"], NO);
            if (dataRoot < 0) {
                return NO;
            }
            BOOL removed;
            if (clearing) {
                int container = openat(dataRoot, identity.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
                removed = container >= 0 && LCMClearContainerDirectory(container, identifier, cleanupPending);
                if (container >= 0) close(container);
            } else {
                removed = LCMDeleteLocalContainer(directory, dataRoot, identity, identifier, original, updated, cleanupPending);
            }
            close(dataRoot);
            return removed;
        }
    } else {
        return NO;
    }
    return LCMWriteMetadata(directory, "LCAppInfo.plist", original, updated);
}

static NSDictionary *LCMDecodeAppSettingsRequest(NSData *data) {
    if (![data isKindOfClass:NSData.class] || data.length > 65536) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [request isKindOfClass:NSDictionary.class] ? request : nil;
}

static BOOL LCMClearContainerKeychain(int app, NSDictionary *request, NSString *home, NSString *group,
                                     BOOL protectedApp, BOOL (^inUse)(NSString *), BOOL (^clear)(NSString *)) {
    NSString *identity = LCMContainerFolder(request[@"value"]);
    NSString *key = LCMContainerReferenceKey(identity);
    if (!inUse || !clear || !key || [key hasPrefix:LCMRemovedContainerPrefix]) return NO;
    NSDictionary *metadata = LCMReadPlist(app, "LCAppInfo.plist");
    NSDictionary *entry = LCMAppEntryWithProtection(app, request[@"directory"], request[@"scope"], NULL, protectedApp);
    NSArray *records = LCMBoundContainerRecords(metadata, entry);
    NSArray *bindings = [records valueForKey:@"folderName"];
    if (![entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
        (protectedApp && !LCMMatchesProtectedLaunch(entry, request)) ||
        ![bindings isEqual:request[@"expectedContainers"]] || ![bindings containsObject:identity]) return NO;
    NSUInteger matches = 0;
    for (NSString *binding in bindings) {
        if ([LCMContainerReferenceKey(binding) isEqual:key]) matches++;
    }
    return matches == 1 && LCMNoOtherContainerReference(request, home, group, identity) &&
        [metadata isEqual:LCMReadPlist(app, "LCAppInfo.plist")] && !inUse(identity) && clear(identity);
}

static NSData *LCMApplyAppSettingsRequest(NSDictionary *request, NSString *hostHome, NSString *hostGroup,
                                          BOOL primary, BOOL protectedApp, BOOL (^containerInUse)(NSString *),
                                          BOOL (^clearKeychain)(NSString *)) {
    id operation = request[@"operation"];
    if (!operation || [operation isEqual:@"prepareFirstContainer"]) return nil;
    if (!protectedApp && [operation isEqual:@"capabilities"]) {
        return [NSJSONSerialization dataWithJSONObject:@{@"private": @YES, @"shared": @(primary),
                                                        @"protectedRemark": @YES,
                                                        @"containerLifecycle": @YES, @"rebindContainers": @YES,
                                                        @"deleteLocalContainer": @YES, @"containerPreferences": @YES,
                                                        @"externalContainerPreferences": @YES,
                                                        @"clearContainerKeychain": clearKeychain ? @YES : @NO,
                                                        @"clearLocalContainerData": @YES}
                                              options:0 error:NULL];
    }
    if (!primary && [request[@"scope"] isEqual:@"shared"]) {
        return nil;
    }
    @synchronized (NSUserDefaults.class) {
        int descriptor = LCMOpenRequestedApp(request, hostHome, hostGroup);
        if (descriptor < 0) {
            return nil;
        }
        NSData *response = nil;
        if ([operation isEqual:@"listUnusedContainers"] || [operation isEqual:@"bindContainers"]) {
            response = LCMRebindRequest(descriptor, request, hostHome, hostGroup, containerInUse, protectedApp);
        } else if ([operation isEqual:@"containerPreferences"] || [operation isEqual:@"saveContainerPreferences"]) {
            response = LCMContainerPreferencesRequest(descriptor, request, hostHome, hostGroup, containerInUse, protectedApp);
        } else if ([operation isEqual:@"clearContainerKeychain"]) {
            if (LCMClearContainerKeychain(descriptor, request, hostHome, hostGroup, protectedApp, containerInUse, clearKeychain)) {
                response = [@"{\"success\":true}" dataUsingEncoding:NSUTF8StringEncoding];
            }
        } else {
            BOOL cleanupPending = NO;
            if (LCMUpdateAppSettings(descriptor, request, hostHome, hostGroup, containerInUse, &cleanupPending, protectedApp)) {
                response = cleanupPending ? [@"{\"success\":true,\"cleanupPending\":true}" dataUsingEncoding:NSUTF8StringEncoding]
                                          : [@"{\"success\":true}" dataUsingEncoding:NSUTF8StringEncoding];
            }
        }
        close(descriptor);
        return response;
    }
}

static NSData *LCMAppSettingsRequest(NSData *data, NSString *hostHome, NSString *hostGroup, BOOL primary,
                                     BOOL (^containerInUse)(NSString *), BOOL (^clearKeychain)(NSString *)) {
    return LCMApplyAppSettingsRequest(LCMDecodeAppSettingsRequest(data), hostHome, hostGroup, primary, NO,
                                     containerInUse, clearKeychain);
}

static NSData *LCMAppCatalog(NSString *hostHome, NSString *hostGroup, LCMCatalogMode mode) {
    NSURL *privateRoot = LCMApplicationsRoot(hostHome, @"Documents");
    NSURL *sharedRoot = LCMApplicationsRoot(hostGroup, @"LiveContainer");
    if (!privateRoot) {
        return nil;
    }
    if ([privateRoot.path isEqualToString:sharedRoot.path]) {
        sharedRoot = nil;
    }
    NSMutableArray *apps = [NSMutableArray array];
    if (!LCMAppendApps(privateRoot, @"private", apps, mode, nil) ||
        !LCMAppendApps(sharedRoot, @"shared", apps, mode, nil)) {
        return nil;
    }
    NSData *catalog = [NSJSONSerialization dataWithJSONObject:@{@"version": @1, @"apps": apps}
                                                      options:0 error:NULL];
    return catalog.length <= 1000000 ? catalog : nil;
}

static NSData *LCMVisibleAppCatalog(NSString *hostHome, NSString *hostGroup) {
    return LCMAppCatalog(hostHome, hostGroup, LCMCatalogVisible);
}

static NSDictionary *LCMAppForLink(id value, NSString *hostHome, NSString *hostGroup,
                                   NSUserDefaults *shared, BOOL authorized, BOOL manual) {
    NSString *scheme = LCMRedirectedURL(value).scheme.lowercaseString;
    if (!scheme.length) return nil;
    if (!manual) {
        if (![shared boolForKey:@"LCRedirectURLToHost"]) return nil;
        BOOL indexed = NO;
        for (NSString *registered in [shared stringArrayForKey:@"LCGuestURLSchemes"]) {
            if ([registered caseInsensitiveCompare:scheme] == NSOrderedSame) {
                indexed = YES;
                break;
            }
        }
        if (!indexed) return nil;
    }

    NSURL *privateRoot = LCMApplicationsRoot(hostHome, @"Documents");
    NSURL *sharedRoot = LCMApplicationsRoot(hostGroup, @"LiveContainer");
    if (!privateRoot) return nil;
    if ([privateRoot.path isEqualToString:sharedRoot.path]) sharedRoot = nil;
    NSMutableArray *matches = [NSMutableArray array];
    if (!LCMAppendApps(privateRoot, @"private", matches, LCMCatalogAppList, scheme) ||
        !LCMAppendApps(sharedRoot, @"shared", matches, LCMCatalogAppList, scheme)) return nil;
    NSDictionary *app = matches.firstObject;
    if (!app && (authorized || ![shared boolForKey:@"LCStrictHiding"])) {
        if (!LCMAppendApps(privateRoot, @"private", matches, LCMCatalogProtected, scheme) ||
            !LCMAppendApps(sharedRoot, @"shared", matches, LCMCatalogProtected, scheme)) return nil;
        app = matches.firstObject;
    }
    if (!app) return @{@"state": @"notFound"};
    if (([app[@"isLocked"] boolValue] || [app[@"isHidden"] boolValue]) && !authorized) {
        return @{@"state": @"authenticate"};
    }
    return @{@"state": @"ready", @"catalog": @{@"version": @1, @"apps": @[app]}};
}

static NSDictionary *LCMRedirectedApp(id value, NSString *hostHome, NSString *hostGroup,
                                      NSUserDefaults *shared, BOOL authorized) {
    return LCMAppForLink(value, hostHome, hostGroup, shared, authorized, NO);
}

static NSArray<NSString *> *LCMWebsiteBundleIDs(id value) {
    if (![value isKindOfClass:NSArray.class] || [value count] == 0 || [value count] > 12) return nil;
    for (id item in value) {
        if (!LCMString(item) || [item lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 255) return nil;
    }
    return value;
}

static NSURL *LCMWebsiteURL(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 4096) return nil;
    NSURL *url = [NSURL URLWithString:value];
    return [url.scheme.lowercaseString isEqual:@"https"] && url.host.length && !url.user && !url.password &&
        (!url.port || [url.port isEqual:@443]) ? url : nil;
}

static NSURL *LCMLaunchRequestLink(NSDictionary *request) {
    if (request[@"associatedBundleIDs"]) {
        if (!LCMIsBoolean(request[@"manualLink"]) || ![request[@"manualLink"] boolValue] ||
            !LCMWebsiteBundleIDs(request[@"associatedBundleIDs"])) return nil;
        return LCMWebsiteURL(request[@"openURL"]);
    }
    return LCMRedirectedURL(request[@"openURL"]);
}

static NSDictionary *LCMAppForWebsite(id value, id bundleIDs, NSString *hostHome, NSString *hostGroup,
                                      NSUserDefaults *shared, BOOL authorized) {
    NSArray<NSString *> *identifiers = LCMWebsiteBundleIDs(bundleIDs);
    if (!identifiers || !LCMWebsiteURL(value)) return nil;
    NSURL *privateRoot = LCMApplicationsRoot(hostHome, @"Documents");
    NSURL *sharedRoot = LCMApplicationsRoot(hostGroup, @"LiveContainer");
    if (!privateRoot) return nil;
    if ([privateRoot.path isEqualToString:sharedRoot.path]) sharedRoot = nil;
    NSMutableArray *apps = [NSMutableArray array];
    if (!LCMAppendApps(privateRoot, @"private", apps, LCMCatalogVisible, nil) ||
        !LCMAppendApps(sharedRoot, @"shared", apps, LCMCatalogVisible, nil)) return nil;
    NSMutableArray *protected = [NSMutableArray array];
    if (!LCMAppendApps(privateRoot, @"private", protected, LCMCatalogProtected, nil) ||
        !LCMAppendApps(sharedRoot, @"shared", protected, LCMCatalogProtected, nil)) return nil;
    BOOL strict = [shared boolForKey:@"LCStrictHiding"];
    for (NSString *identifier in identifiers) {
        if ([identifier isEqual:@"com.boa-z.LCAppManager"]) continue;
        for (NSDictionary *app in apps) {
            if ([app[@"bundleIdentifier"] isEqual:identifier]) {
                return @{@"state": @"ready", @"catalog": @{@"version": @1, @"apps": @[app]}};
            }
        }
        for (NSDictionary *app in protected) {
            if (![app[@"bundleIdentifier"] isEqual:identifier] ||
                (strict && !authorized && [app[@"isHidden"] boolValue])) continue;
            if (!authorized) return @{@"state": @"authenticate"};
            return @{@"state": @"ready", @"catalog": @{@"version": @1, @"apps": @[app]}};
        }
    }
    return @{@"state": @"notFound"};
}

static BOOL LCMCanLaunchWithLink(NSDictionary *request, NSUserDefaults *shared) {
    id manual = request[@"manualLink"];
    if (manual && (!LCMIsBoolean(manual) || !request[@"openURL"])) return NO;
    if (request[@"associatedBundleIDs"] && !LCMLaunchRequestLink(request)) return NO;
    return !request[@"openURL"] || [manual isEqual:@YES] || [shared boolForKey:@"LCRedirectURLToHost"];
}

static NSURL *LCMGuestLaunchURLWithProtection(NSData *data, NSString *hostHome, NSString *hostGroup,
                                             NSString *scheme, BOOL prepareContainer, BOOL protectedLaunch) {
    if (!scheme.length || ![data isKindOfClass:NSData.class] || data.length > 8192) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    NSURL *openURL = LCMLaunchRequestLink(request);
    if (request[@"openURL"] && !openURL) return nil;
    NSData *catalog = LCMAppCatalog(hostHome, hostGroup, protectedLaunch ? LCMCatalogProtected : LCMCatalogVisible);
    NSDictionary *response = catalog ? [NSJSONSerialization JSONObjectWithData:catalog options:0 error:NULL] : nil;
    for (NSDictionary *app in response[@"apps"]) {
        NSString *scope = app[@"scope"];
        NSString *directory = app[@"directory"];
        if (![scope isEqual:request[@"scope"]] || ![directory isEqual:request[@"directory"]] ||
            ![app[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
            (protectedLaunch && !LCMMatchesProtectedLaunch(app, request))) {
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
        if (openURL) {
            int descriptor = LCMOpenRequestedApp(request, hostHome, hostGroup);
            if (descriptor < 0) return nil;
            NSDictionary *manifest = nil;
            NSDictionary *current = LCMAppEntryWithProtection(descriptor, directory, scope, &manifest, protectedLaunch);
            close(descriptor);
            NSArray *websiteBundleIDs = request[@"associatedBundleIDs"];
            if (![current[@"bundleIdentifier"] isEqual:app[@"bundleIdentifier"]] ||
                (protectedLaunch && !LCMMatchesProtectedLaunch(current, request)) ||
                (websiteBundleIDs
                    ? ![websiteBundleIDs containsObject:current[@"bundleIdentifier"]]
                    : !LCMManifestHandlesScheme(manifest, openURL.scheme))) return nil;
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
        } else if (prepareContainer && [app[@"containers"] count] == 0) {
            NSMutableDictionary *prepare = [request mutableCopy];
            prepare[@"operation"] = @"prepareFirstContainer";
            prepare[@"expectedContainers"] = @[];
            prepare[@"value"] = nil;
            @synchronized (NSUserDefaults.class) {
                int descriptor = LCMOpenRequestedApp(prepare, hostHome, hostGroup);
                if (descriptor < 0) {
                    return nil;
                }
                BOOL created = LCMUpdateAppSettings(descriptor, prepare, hostHome, hostGroup, nil, NULL, protectedLaunch);
                close(descriptor);
                if (!created) {
                    return nil;
                }
            }
        }
        if (openURL) {
            NSData *payload = [openURL.absoluteString dataUsingEncoding:NSUTF8StringEncoding];
            [queryItems addObject:[NSURLQueryItem queryItemWithName:@"open-url"
                value:[payload base64EncodedStringWithOptions:0]]];
        }
        route.queryItems = queryItems;
        return route.URL;
    }
    return nil;
}

static NSURL *LCMGuestLaunchURL(NSData *data, NSString *hostHome, NSString *hostGroup,
                               NSString *scheme, BOOL prepareContainer) {
    return LCMGuestLaunchURLWithProtection(data, hostHome, hostGroup, scheme, prepareContainer, NO);
}

static NSURL *LCMGuestSwitchURL(NSData *data, NSString *hostHome, NSString *hostGroup, NSString *scheme) {
    return LCMGuestLaunchURL(data, hostHome, hostGroup, scheme, YES);
}

static NSString *const LCMPendingRequestKey = @"LCManagerPendingRequestV1";
static const NSTimeInterval LCMInstallRequestLifetime = 600;

static BOOL LCMPendingRequestIsCurrent(NSDictionary *pending) {
    id issuedAt = pending[@"issuedAt"];
    NSTimeInterval age = [issuedAt isKindOfClass:NSDate.class] ? -[issuedAt timeIntervalSinceNow] : -1;
    return age >= 0 && age < LCMInstallRequestLifetime;
}

static int LCMOpenInstallInbox(NSString *hostHome, BOOL create) {
    if (![hostHome isAbsolutePath]) {
        return -1;
    }
    NSURL *home = [[NSURL fileURLWithPath:hostHome isDirectory:YES] URLByResolvingSymlinksInPath];
    int root = open(home.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (root < 0) {
        return -1;
    }
    int documents = openat(root, "Documents", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    close(root);
    if (documents < 0) {
        return -1;
    }
    if (create && mkdirat(documents, "Inbox", 0700) != 0 && errno != EEXIST) {
        close(documents);
        return -1;
    }
    int inbox = openat(documents, "Inbox", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    close(documents);
    return inbox;
}

static NSString *LCMStagedInstallName(id identifier) {
    NSString *value = LCMString(identifier);
    NSUUID *uuid = value ? [[NSUUID alloc] initWithUUIDString:value] : nil;
    return uuid ? [NSString stringWithFormat:@"LCManager-%@.ipa", uuid.UUIDString] : nil;
}

static void LCMDiscardExpiredInstall(NSDictionary *pending, NSString *hostHome) {
    if (![pending[@"kind"] isEqual:@"installLocal"]) {
        return;
    }
    NSString *name = LCMStagedInstallName(pending[@"id"]);
    int inbox = name ? LCMOpenInstallInbox(hostHome, NO) : -1;
    if (inbox >= 0) {
        unlinkat(inbox, name.fileSystemRepresentation, 0);
        close(inbox);
    }
}

static inline void LCMRecoverInstallInbox(NSUserDefaults *defaults, NSString *hostHome) {
    NSDictionary *pending = [defaults dictionaryForKey:LCMPendingRequestKey];
    NSString *liveArchive = nil;
    if ([pending[@"kind"] isEqual:@"installLocal"]) {
        if (LCMPendingRequestIsCurrent(pending)) {
            liveArchive = LCMStagedInstallName(pending[@"id"]);
        } else {
            LCMDiscardExpiredInstall(pending, hostHome);
            [defaults removeObjectForKey:LCMPendingRequestKey];
        }
    }
    int inbox = LCMOpenInstallInbox(hostHome, NO);
    if (inbox < 0) {
        return;
    }
    time_t now = time(NULL);
    for (NSString *name in LCMDirectoryNames(inbox)) {
        if (name.length != 50 || ![name hasPrefix:@"LCManager-"] || [name isEqual:liveArchive] ||
            ![name isEqual:LCMStagedInstallName([name substringWithRange:NSMakeRange(10, 36)])]) {
            continue;
        }
        struct stat info;
        const char *filename = name.fileSystemRepresentation;
        if (now != (time_t)-1 && fstatat(inbox, filename, &info, AT_SYMLINK_NOFOLLOW) == 0 &&
            S_ISREG(info.st_mode) && difftime(now, info.st_mtime) >= LCMInstallRequestLifetime) {
            unlinkat(inbox, filename, 0);
        }
    }
    close(inbox);
}

static BOOL LCMCopyInstallArchive(int input, int output, off_t size) {
    char buffer[65536];
    off_t remaining = size;
    while (remaining > 0) {
        ssize_t count = read(input, buffer, (size_t)MIN(remaining, (off_t)sizeof(buffer)));
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            return NO;
        }
        for (ssize_t offset = 0; offset < count;) {
            ssize_t written = write(output, buffer + offset, (size_t)(count - offset));
            if (written < 0 && errno == EINTR) {
                continue;
            }
            if (written <= 0) {
                return NO;
            }
            offset += written;
        }
        remaining -= count;
    }
    struct stat attributes;
    return fstat(input, &attributes) == 0 && attributes.st_size == size && fsync(output) == 0;
}

static BOOL LCMStageManagerInstall(NSUserDefaults *defaults, NSDictionary *request, NSString *hostHome) {
    NSString *path = LCMString(request[@"path"]);
    NSString *displayName = LCMContainerFolder(request[@"name"]);
    NSSet *extensions = [NSSet setWithArray:@[@"ipa", @"tipa"]];
    if (!defaults || !path.isAbsolutePath ||
        ![extensions containsObject:path.pathExtension.lowercaseString ?: @""] ||
        ![extensions containsObject:displayName.pathExtension.lowercaseString ?: @""]) {
        return NO;
    }
    @synchronized (defaults) {
        NSDictionary *pending = [defaults dictionaryForKey:LCMPendingRequestKey];
        if (LCMPendingRequestIsCurrent(pending)) {
            return NO;
        }
        int input = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
        if (input < 0) {
            return NO;
        }
        struct stat attributes;
        const char zipHeader[] = {'P', 'K', 3, 4};
        char header[sizeof(zipHeader)];
        BOOL valid = fstat(input, &attributes) == 0 && S_ISREG(attributes.st_mode) &&
            attributes.st_size > (off_t)sizeof(zipHeader) &&
            pread(input, header, sizeof(header), 0) == sizeof(header) &&
            memcmp(header, zipHeader, sizeof(header)) == 0;
        int inbox = valid ? LCMOpenInstallInbox(hostHome, YES) : -1;
        if (inbox < 0) {
            close(input);
            return NO;
        }
        NSString *identifier = NSUUID.UUID.UUIDString;
        NSString *name = LCMStagedInstallName(identifier);
        int output = openat(inbox, name.fileSystemRepresentation,
                            O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
        BOOL staged = NO;
        if (output >= 0) {
            staged = LCMCopyInstallArchive(input, output, attributes.st_size);
            BOOL closed = close(output) == 0;
            staged = staged && closed;
            if (!staged) {
                unlinkat(inbox, name.fileSystemRepresentation, 0);
            }
        }
        close(inbox);
        close(input);
        if (staged) {
            LCMDiscardExpiredInstall(pending, hostHome);
            [defaults setObject:@{@"kind": @"installLocal", @"id": identifier, @"name": displayName,
                                  @"issuedAt": NSDate.date} forKey:LCMPendingRequestKey];
        }
        return staged;
    }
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
        NSDictionary *previous = [defaults dictionaryForKey:LCMPendingRequestKey];
        if (LCMPendingRequestIsCurrent(previous)) {
            return NO;
        }
        LCMDiscardExpiredInstall(previous, hostHome);
        pending[@"issuedAt"] = NSDate.date;
        [defaults setObject:pending forKey:LCMPendingRequestKey];
    }
    return YES;
}
