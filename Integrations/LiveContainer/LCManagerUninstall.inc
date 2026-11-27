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

static NSDictionary *LCMUninstallRequest(NSData *data, NSString *hostHome, NSString *hostGroup,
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
