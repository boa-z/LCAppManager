#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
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

static BOOL LCMWriteAppMetadata(int directory, NSDictionary *original, NSDictionary *updated) {
    if ([original isEqual:updated]) {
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
    if ([file closeAndReturnError:NULL] && written && [original isEqual:LCMReadPlist(directory, "LCAppInfo.plist")] &&
        renameat(directory, temporary.fileSystemRepresentation, directory, "LCAppInfo.plist") == 0) {
        return YES;
    }
    unlinkat(directory, temporary.fileSystemRepresentation, 0);
    return NO;
}

static BOOL LCMUpdateAppSettings(int directory, NSDictionary *request) {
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
    } else {
        return NO;
    }
    return LCMWriteAppMetadata(directory, original, updated);
}

static NSData *LCMAppSettingsRequest(NSData *data, NSString *hostHome, NSString *hostGroup, BOOL primary) {
    if (![data isKindOfClass:NSData.class] || data.length > 16384) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    if ([request[@"operation"] isEqual:@"capabilities"]) {
        return [NSJSONSerialization dataWithJSONObject:@{@"private": @YES, @"shared": @(primary)} options:0 error:NULL];
    }
    if (!primary && [request[@"scope"] isEqual:@"shared"]) {
        return nil;
    }
    @synchronized (NSUserDefaults.class) {
        int descriptor = LCMOpenRequestedApp(request, hostHome, hostGroup);
        if (descriptor < 0) {
            return nil;
        }
        BOOL saved = LCMUpdateAppSettings(descriptor, request);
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
