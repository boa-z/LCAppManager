#include <removefile.h>

static BOOL LCMRemoveOpenedDirectory(int root, int opened, NSString *name, BOOL *cleanupPending) {
    struct stat expected, current;
    char rootPath[PATH_MAX];
    const char *filename = name.fileSystemRepresentation;
    if (fcntl(root, F_GETPATH, rootPath) != 0 || fstat(opened, &expected) != 0 ||
        fstatat(root, filename, &current, AT_SYMLINK_NOFOLLOW) != 0 ||
        expected.st_dev != current.st_dev || expected.st_ino != current.st_ino) {
        return NO;
    }
    NSString *staged = [LCMRemovedContainerPrefix stringByAppendingString:NSUUID.UUID.UUIDString];
    if (renameatx_np(root, filename, root, staged.fileSystemRepresentation, RENAME_EXCL) != 0) {
        return NO;
    }
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *path = [files stringWithFileSystemRepresentation:rootPath length:strlen(rootPath)];
    NSURL *trash = [[NSURL fileURLWithPath:path isDirectory:YES] URLByAppendingPathComponent:staged isDirectory:YES];
    if (lstat(trash.fileSystemRepresentation, &current) != 0 || expected.st_dev != current.st_dev ||
        expected.st_ino != current.st_ino || ![files removeItemAtURL:trash error:NULL]) {
        *cleanupPending = YES;
    }
    return YES;
}

static int LCMOpenUninstallContainer(int dataRoot, NSDictionary *record, NSDictionary *request,
                                     NSString *hostHome, NSString *hostGroup, BOOL (^inUse)(NSString *)) {
    NSString *identity = record[@"folderName"];
    if (record[@"bookmarkData"] || [LCMContainerReferenceKey(identity) hasPrefix:LCMRemovedContainerPrefix] ||
        inUse(identity) || !LCMNoOtherContainerReference(request, hostHome, hostGroup, identity)) {
        return -1;
    }
    int container = openat(dataRoot, identity.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (container >= 0) {
        NSDictionary *info = LCMReadPlist(container, "LCContainerInfo.plist");
        if (![info[@"appIdentifier"] isEqual:request[@"bundleIdentifier"]] || inUse(identity)) {
            close(container);
            return -1;
        }
    }
    return container;
}

static BOOL LCMUninstallApp(int root, int app, NSDictionary *request, NSString *hostHome, NSString *hostGroup,
                           BOOL (^inUse)(NSString *), BOOL (^clearKeychain)(NSString *), BOOL *cleanupPending) {
    NSDictionary *metadata = LCMReadPlist(app, "LCAppInfo.plist");
    NSDictionary *entry = LCMAppEntry(app, request[@"directory"], @"private", NULL);
    NSArray *records = LCMBoundContainerRecords(metadata, entry);
    NSArray *identities = [records valueForKey:@"folderName"];
    if (!entry || !records || ![identities isEqual:request[@"expectedContainers"]] ||
        ![entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
        ![entry[@"version"] isEqual:request[@"expectedVersion"]] ||
        ![(entry[@"installationDate"] ?: NSNull.null) isEqual:request[@"expectedInstallationDate"]]) {
        return NO;
    }
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *identity in identities) {
        NSString *key = LCMContainerReferenceKey(identity);
        if ([seen containsObject:key] || inUse(identity)) {
            return NO;
        }
        [seen addObject:key];
    }
    BOOL deleteData = [request[@"deleteData"] boolValue] && records.count != 0;
    int dataRoot = deleteData ? LCMOpenDataRoot(hostHome, nil, @"private", NO) : -1;
    if (deleteData && dataRoot < 0) {
        return NO;
    }
    if (deleteData) {
        for (NSDictionary *record in records) {
            int container = LCMOpenUninstallContainer(dataRoot, record, request, hostHome, hostGroup, inUse);
            if (container < 0) {
                close(dataRoot);
                return NO;
            }
            close(container);
        }
    }
    BOOL removed = [metadata isEqual:LCMReadPlist(app, "LCAppInfo.plist")] &&
        [entry isEqual:LCMAppEntry(app, request[@"directory"], @"private", NULL)] &&
        LCMRemoveOpenedDirectory(root, app, request[@"directory"], cleanupPending);
    if (dataRoot >= 0) {
        if (removed) {
            for (NSDictionary *record in records) {
                NSString *identity = record[@"folderName"];
                int container = LCMOpenUninstallContainer(dataRoot, record, request, hostHome, hostGroup, inUse);
                BOOL removedData = NO;
                if (container >= 0) {
                    removedData = LCMRemoveOpenedDirectory(dataRoot, container, identity, cleanupPending);
                    close(container);
                }
                if (!removedData || !clearKeychain(identity)) {
                    *cleanupPending = YES;
                }
            }
        }
        close(dataRoot);
    }
    return removed;
}

static inline NSDictionary *LCMUninstallRequest(NSData *data, NSString *hostHome, NSString *hostGroup,
                                         BOOL (^inUse)(NSString *), BOOL (^clearKeychain)(NSString *)) {
    if (![data isKindOfClass:NSData.class] || data.length > 65536 || !inUse || !clearKeychain) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class] || ![request[@"scope"] isEqual:@"private"] ||
        !LCMIsBoolean(request[@"deleteData"]) || [request[@"bundleIdentifier"] isEqual:@"com.boa-z.LCAppManager"]) {
        return nil;
    }
    NSString *directory = LCMContainerFolder(request[@"directory"]);
    if (!LCMIsAppDirectory(directory)) {
        return nil;
    }
    @synchronized (NSUserDefaults.class) {
        NSURL *applications = LCMApplicationsRoot(hostHome, @"Documents");
        int root = applications ? open(applications.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC) : -1;
        if (root < 0) {
            return nil;
        }
        int app = openat(root, directory.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        BOOL cleanupPending = NO;
        BOOL removed = app >= 0 && LCMUninstallApp(root, app, request, hostHome, hostGroup, inUse, clearKeychain, &cleanupPending);
        if (app >= 0) {
            close(app);
        }
        close(root);
        return removed ? @{@"cleanupPending": @(cleanupPending)} : nil;
    }
}

static NSArray *LCMUnusedContainerIdentity(int root, NSString *name) {
    struct stat attributes;
    int result = name ? fstatat(root, name.fileSystemRepresentation, &attributes, AT_SYMLINK_NOFOLLOW)
                      : fstat(root, &attributes);
    if (result != 0 || !S_ISDIR(attributes.st_mode)) {
        return nil;
    }
    return @[@(attributes.st_dev), @(attributes.st_ino), @(attributes.st_birthtimespec.tv_sec),
             @(attributes.st_birthtimespec.tv_nsec)];
}

static BOOL LCMSharedApplicationsAbsent(NSString *hostGroup) {
    if (!hostGroup.length) {
        return YES;
    }
    if (![hostGroup isAbsolutePath]) {
        return NO;
    }
    NSURL *url = [[NSURL fileURLWithPath:hostGroup isDirectory:YES] URLByResolvingSymlinksInPath];
    for (NSString *component in @[@"LiveContainer", @"Applications"]) {
        url = [url URLByAppendingPathComponent:component isDirectory:YES];
        struct stat attributes;
        if (lstat(url.path.fileSystemRepresentation, &attributes) != 0) {
            return errno == ENOENT;
        }
        if (!S_ISDIR(attributes.st_mode)) {
            return NO;
        }
    }
    return NO;
}

static NSDictionary *LCMUnusedContainerSnapshot(int root, NSString *home, NSString *group,
                                                 BOOL (^inUse)(NSString *)) {
    NSMutableSet *references = [NSMutableSet set];
    NSURL *privateRoot = LCMApplicationsRoot(home, @"Documents");
    NSURL *sharedRoot = LCMApplicationsRoot(group, @"LiveContainer");
    if (!privateRoot || !LCMCollectContainerReferencesWithValidation(privateRoot, nil, references, YES, nil) ||
        (sharedRoot ? ![privateRoot.path isEqual:sharedRoot.path] &&
                  !LCMCollectContainerReferencesWithValidation(sharedRoot, nil, references, YES, nil)
                : !LCMSharedApplicationsAbsent(group))) {
        return nil;
    }
    NSArray *names = LCMDirectoryNames(root);
    if (!names) {
        return nil;
    }
    NSMutableDictionary *snapshot = [NSMutableDictionary dictionary];
    for (NSString *name in names) {
        if ([name hasPrefix:@"."] || [references containsObject:LCMContainerReferenceKey(name)] || inUse(name)) {
            continue;
        }
        NSArray *identity = LCMUnusedContainerIdentity(root, name);
        if (identity) {
            snapshot[name] = identity;
        }
    }
    return snapshot;
}

static BOOL LCMClearAppIconCache(int app, NSString *name, NSString *scope) {
    NSDictionary *original = LCMReadPlist(app, "LCAppInfo.plist");
    if (!LCMValidVisibility(original, YES) || [original[@"isHidden"] boolValue] ||
        !LCMAppEntryWithProtection(app, name, scope, NULL, YES)) {
        return YES;
    }
    if (![original isEqual:LCMReadPlist(app, "LCAppInfo.plist")]) {
        return NO;
    }
    NSMutableDictionary *updated = [original mutableCopy];
    [updated removeObjectsForKeys:@[@"cachedColor", @"cachedColorDark"]];
    if (!LCMWriteMetadata(app, "LCAppInfo.plist", original, updated)) {
        return NO;
    }
    BOOL complete = YES;
    for (NSString *filename in @[@"LCAppIconLight.png", @"LCAppIconDark.png"]) {
        if (unlinkat(app, filename.fileSystemRepresentation, 0) != 0 && errno != ENOENT) {
            complete = NO;
        }
    }
    return complete;
}

static BOOL LCMClearIconCacheRoot(NSURL *root, NSString *scope) {
    int directory = open(root.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (directory < 0) {
        return NO;
    }
    NSArray *names = LCMDirectoryNames(directory);
    BOOL complete = names != nil;
    for (NSString *name in names) {
        if (!LCMIsAppDirectory(name)) {
            continue;
        }
        int app = openat(directory, name.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        if (app >= 0) {
            complete = LCMClearAppIconCache(app, name, scope) && complete;
            close(app);
        }
    }
    close(directory);
    return complete;
}

static BOOL LCMIsHostTemporaryPath(NSString *home, NSString *temporaryPath) {
    NSString *expected = [home stringByAppendingPathComponent:@"tmp"];
    return [home isAbsolutePath] && [temporaryPath.stringByStandardizingPath isEqual:expected.stringByStandardizingPath];
}

static NSDictionary *LCMClearHostTemporaryFiles(NSString *home, NSString *temporaryPath) {
    if (!LCMIsHostTemporaryPath(home, temporaryPath)) {
        return nil;
    }
    NSURL *homeURL = [[NSURL fileURLWithPath:home isDirectory:YES] URLByResolvingSymlinksInPath];
    int parent = open(homeURL.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (parent < 0) {
        return nil;
    }
    int directory = openat(parent, "tmp", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    int failure = errno;
    close(parent);
    if (directory < 0) {
        return failure == ENOENT ? @{@"removed": @0, @"incomplete": @NO} : nil;
    }
    DIR *stream = fdopendir(directory);
    if (!stream) {
        close(directory);
        return nil;
    }
    NSMutableArray<NSData *> *entries = [NSMutableArray array];
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(stream);
        if (!entry) {
            if (errno != 0) {
                closedir(stream);
                return nil;
            }
            break;
        }
        if (strcmp(entry->d_name, ".") && strcmp(entry->d_name, "..")) {
            [entries addObject:[NSData dataWithBytes:entry->d_name length:entry->d_namlen + 1]];
        }
    }
    NSUInteger removed = 0;
    BOOL incomplete = NO;
    for (NSData *entry in entries) {
        if (removefileat(dirfd(stream), entry.bytes, NULL, REMOVEFILE_RECURSIVE) == 0) {
            removed++;
        } else if (errno != ENOENT) {
            incomplete = YES;
        }
    }
    closedir(stream);
    return @{@"removed": @(removed), @"incomplete": @(incomplete)};
}

static NSDictionary *LCMCleanupUnusedRequest(NSData *data, NSString *home, NSString *group, NSString *temporaryPath, BOOL primary,
                                              BOOL (^inUse)(NSString *), BOOL (^clearKeychain)(NSString *)) {
    if (!primary || !inUse || !clearKeychain || ![data isKindOfClass:NSData.class] || data.length > 1024) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    id operation = request[@"operation"];
    if ([operation isEqual:@"capabilities"]) {
        return @{@"cleanup": @YES, @"clearIconCache": @YES,
                 @"clearTemporaryFiles": @(LCMIsHostTemporaryPath(home, temporaryPath))};
    }
    if ([operation isEqual:@"clearTemporaryFiles"]) {
        @synchronized (NSUserDefaults.class) {
            return LCMClearHostTemporaryFiles(home, temporaryPath);
        }
    }
    if ([operation isEqual:@"clearIconCache"]) {
        @synchronized (NSUserDefaults.class) {
            NSURL *privateRoot = LCMApplicationsRoot(home, @"Documents");
            if (!privateRoot) {
                return nil;
            }
            NSURL *sharedRoot = LCMApplicationsRoot(group, @"LiveContainer");
            BOOL complete = LCMClearIconCacheRoot(privateRoot, @"private");
            if (sharedRoot && ![privateRoot.path isEqual:sharedRoot.path]) {
                complete = LCMClearIconCacheRoot(sharedRoot, @"shared") && complete;
            }
            return @{@"complete": @(complete)};
        }
    }
    BOOL review = [operation isEqual:@"review"];
    if (!review && ![operation isEqual:@"clean"]) {
        return nil;
    }
    static NSString *ticket;
    static NSDictionary *reviewed;
    static NSTimeInterval expiration;
    @synchronized (NSUserDefaults.class) {
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (!review && (!ticket || ![ticket isEqual:request[@"ticket"]] || now >= expiration)) {
            return nil;
        }
        NSDictionary *expected = reviewed;
        ticket = nil;
        reviewed = nil;
        int root = LCMOpenDataRoot(home, nil, @"private", NO);
        if (root < 0) {
            return review && errno == ENOENT ? @{@"count": @0} : nil;
        }
        NSDictionary *snapshot = LCMUnusedContainerSnapshot(root, home, group, inUse);
        if (review) {
            close(root);
            if (!snapshot) {
                return nil;
            }
            if (!snapshot.count) {
                return @{@"count": @0};
            }
            ticket = NSUUID.UUID.UUIDString;
            reviewed = snapshot;
            expiration = now + 300;
            return @{@"count": @(snapshot.count), @"ticket": ticket};
        }
        if (![snapshot isEqual:expected]) {
            close(root);
            return nil;
        }
        NSUInteger removed = 0;
        BOOL incomplete = NO;
        for (NSString *name in snapshot) {
            int folder = openat(root, name.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
            NSArray *identity = folder >= 0 ? LCMUnusedContainerIdentity(folder, nil) : nil;
            BOOL cleanupPending = NO;
            BOOL moved = [identity isEqual:snapshot[name]] && !inUse(name) &&
                LCMRemoveOpenedDirectory(root, folder, name, &cleanupPending);
            if (folder >= 0) {
                close(folder);
            }
            if (moved) {
                removed++;
                BOOL cleared = clearKeychain(name);
                incomplete = incomplete || cleanupPending || !cleared;
            } else {
                incomplete = YES;
            }
        }
        close(root);
        return @{@"removed": @(removed), @"incomplete": @(incomplete)};
    }
}
