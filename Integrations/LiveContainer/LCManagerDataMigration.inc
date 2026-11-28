static int LCMOpenMigrationStorage(NSURL *applications, NSArray<NSString *> *components, BOOL create) {
    int directory = open(applications.URLByDeletingLastPathComponent.fileSystemRepresentation,
                         O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    for (NSString *component in components) {
        if (directory < 0) {
            break;
        }
        const char *name = component.fileSystemRepresentation;
        int child = -1;
        if (!create || mkdirat(directory, name, 0700) == 0 || errno == EEXIST) {
            child = openat(directory, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        }
        int failure = errno;
        close(directory);
        errno = failure;
        directory = child;
    }
    return directory;
}

static BOOL LCMDistinctMigrationRoots(int source, int destination) {
    struct stat original, target;
    return fstat(source, &original) == 0 && fstat(destination, &target) == 0 &&
        (original.st_dev != target.st_dev || original.st_ino != target.st_ino);
}

static NSURL *LCMPrepareMigrationApplications(NSString *base, NSString *intermediate) {
    if (![base isAbsolutePath]) return nil;
    NSURL *root = [[NSURL fileURLWithPath:base isDirectory:YES] URLByResolvingSymlinksInPath];
    int baseFD = open(root.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (baseFD < 0) return nil;
    int parent = -1;
    if (mkdirat(baseFD, intermediate.fileSystemRepresentation, 0700) == 0 || errno == EEXIST) {
        parent = openat(baseFD, intermediate.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    }
    close(baseFD);
    if (parent < 0) return nil;
    BOOL available = mkdirat(parent, "Applications", 0700) == 0 || errno == EEXIST;
    close(parent);
    return available ? LCMApplicationsRoot(base, intermediate) : nil;
}

static NSString *LCMMigrateAppCopy(NSDictionary *request, NSString *home, NSString *group, BOOL protectedApp,
                                  BOOL (^inUse)(NSString *), NSString *(^move)(NSArray *, NSArray *)) {
    NSString *scope = request[@"scope"];
    BOOL shared = [scope isEqual:@"shared"];
    NSString *directory = request[@"directory"];
    int descriptor = LCMOpenRequestedApp(request, home, group);
    if (descriptor < 0) return @"failed";
    @try {
        NSDictionary *metadata = LCMReadPlist(descriptor, "LCAppInfo.plist");
        NSDictionary *entry = LCMAppEntryWithProtection(descriptor, directory, scope, NULL, protectedApp);
        NSArray *records = LCMBoundContainerRecords(metadata, entry);
        if (![entry[@"bundleIdentifier"] isEqual:request[@"bundleIdentifier"]] ||
            [entry[@"bundleIdentifier"] isEqual:@"com.boa-z.LCAppManager"] || !records ||
            (protectedApp && !LCMMatchesProtectedLaunch(entry, request)) ||
            ![[entry[@"containers"] valueForKey:@"id"] isEqual:request[@"expectedContainers"]] ||
            ![metadata isEqual:LCMReadPlist(descriptor, "LCAppInfo.plist")]) return @"failed";

        NSString *tweak = LCMTweakName(metadata[@"LCTweakFolder"]);
        if (metadata[@"LCTweakFolder"] && ![metadata[@"LCTweakFolder"] isEqual:@""] &&
            !LCMEditableTweakName(tweak)) return @"failed";
        NSMutableArray *folders = [NSMutableArray array];
        for (NSDictionary *record in records) {
            NSString *folder = LCMContainerFolder(record[@"folderName"]);
            if (!folder || [LCMContainerReferenceKey(folder) hasPrefix:LCMRemovedContainerPrefix]) return @"failed";
            if (inUse(folder)) return @"inUse";
            if (!record[@"bookmarkData"]) [folders addObject:folder];
        }

        NSURL *source = LCMApplicationsRoot(shared ? group : home, shared ? @"LiveContainer" : @"Documents");
        NSURL *destination = LCMPrepareMigrationApplications(shared ? home : group, shared ? @"Documents" : @"LiveContainer");
        if (!source || !destination || [source.path isEqual:destination.path]) return @"failed";
        NSURL *bundle = [source URLByAppendingPathComponent:directory isDirectory:YES];
        if (!LCMAppBundleMatches(descriptor, bundle)) return @"failed";
        if (folders.count || tweak) {
            NSMutableSet *otherContainers = [NSMutableSet set];
            NSMutableSet *otherTweaks = [NSMutableSet set];
            if (!LCMCollectContainerReferencesWithValidation(source, directory, otherContainers, YES, otherTweaks) ||
                !LCMCollectContainerReferencesWithValidation(destination, nil, otherContainers, YES, otherTweaks)) {
                return @"failed";
            }
            for (NSString *folder in folders) {
                if ([otherContainers containsObject:LCMContainerReferenceKey(folder)]) return @"conflict";
            }
            if (tweak && ([otherTweaks containsObject:LCMContainerReferenceKey(tweak)] ||
                          LCMWorkspaceTweakSigning || LCMWorkspaceTweakWriters)) return @"conflict";
        }

        NSMutableArray *sources = [NSMutableArray arrayWithObject:bundle];
        NSMutableArray *destinations = [NSMutableArray arrayWithObject:[destination URLByAppendingPathComponent:directory]];
        for (NSArray *components in @[@[@"Data", @"Application"], @[@"Tweaks"]]) {
            NSArray *names = components.count == 2 ? folders : (tweak ? @[tweak] : @[]);
            if (!names.count) continue;
            int sourceFD = LCMOpenMigrationStorage(source, components, NO);
            int destinationFD = LCMOpenMigrationStorage(destination, components, YES);
            BOOL valid = sourceFD >= 0 && destinationFD >= 0 && LCMDistinctMigrationRoots(sourceFD, destinationFD);
            for (NSString *name in names) {
                struct stat attributes;
                if (!valid || fstatat(sourceFD, name.fileSystemRepresentation, &attributes, AT_SYMLINK_NOFOLLOW) != 0 ||
                    !S_ISDIR(attributes.st_mode)) {
                    valid = NO;
                    break;
                }
            }
            if (sourceFD >= 0) close(sourceFD);
            if (destinationFD >= 0) close(destinationFD);
            if (!valid) return @"failed";
            NSURL *from = source.URLByDeletingLastPathComponent;
            NSURL *to = destination.URLByDeletingLastPathComponent;
            for (NSString *component in components) {
                from = [from URLByAppendingPathComponent:component isDirectory:YES];
                to = [to URLByAppendingPathComponent:component isDirectory:YES];
            }
            for (NSString *name in names) {
                [sources addObject:[from URLByAppendingPathComponent:name isDirectory:YES]];
                [destinations addObject:[to URLByAppendingPathComponent:name isDirectory:YES]];
            }
        }
        return move(sources, destinations);
    } @finally {
        close(descriptor);
    }
}

static NSArray<NSData *> *LCMAppGroupEntries(int directory) {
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
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(stream);
        if (!entry) {
            BOOL complete = errno == 0;
            closedir(stream);
            return complete ? names : nil;
        }
        if (strcmp(entry->d_name, ".") && strcmp(entry->d_name, "..")) {
            [names addObject:[NSData dataWithBytes:entry->d_name length:entry->d_namlen + 1]];
        }
    }
}

static NSDictionary *LCMTransferAppGroup(NSURL *source, NSURL *destination) {
    NSArray *components = @[@"Data", @"AppGroup"];
    int sourceDirectory = LCMOpenMigrationStorage(source, components, YES);
    int targetDirectory = LCMOpenMigrationStorage(destination, components, YES);
    NSDictionary *result = nil;
    if (sourceDirectory >= 0 && targetDirectory >= 0 &&
        LCMDistinctMigrationRoots(sourceDirectory, targetDirectory)) {
        NSArray<NSData *> *targetEntries = LCMAppGroupEntries(targetDirectory);
        if (targetEntries.count) {
            result = @{@"state": @"destinationNotEmpty"};
        } else if (targetEntries) {
            NSArray<NSData *> *entries = LCMAppGroupEntries(sourceDirectory);
            if (entries) {
                NSUInteger moved = 0;
                for (NSData *entry in entries) {
                    const char *name = entry.bytes;
                    if (renameatx_np(sourceDirectory, name, targetDirectory, name, RENAME_EXCL) != 0) {
                        break;
                    }
                    moved++;
                }
                result = @{@"state": moved == entries.count ? @"complete" : @"incomplete",
                           @"moved": @(moved), @"remaining": @(entries.count - moved)};
            }
        }
    }
    if (sourceDirectory >= 0) {
        close(sourceDirectory);
    }
    if (targetDirectory >= 0) {
        close(targetDirectory);
    }
    return result;
}

static NSUInteger LCMMoveUnreferencedEntries(NSArray *names, int source, int destination, NSSet *references,
                                             BOOL tweaks, BOOL (^inUse)(NSString *), NSUInteger *skipped) {
    NSUInteger moved = 0;
    for (NSString *name in names) {
        if ([name hasPrefix:@"."]) {
            continue;
        }
        NSString *key = LCMContainerReferenceKey(name);
        NSString *enabledKey = tweaks && [key hasSuffix:LCMDisabledSuffix]
            ? [key substringToIndex:key.length - LCMDisabledSuffix.length] : key;
        if ([references containsObject:key] || [references containsObject:enabledKey] ||
            (tweaks && [references containsObject:[key stringByAppendingString:LCMDisabledSuffix]]) ||
            (tweaks ? !LCMEditableTweakName(name) : inUse(name))) {
            continue;
        }
        struct stat entry;
        const char *filename = name.fileSystemRepresentation;
        if (fstatat(source, filename, &entry, AT_SYMLINK_NOFOLLOW) != 0 ||
            (!S_ISDIR(entry.st_mode) && !(tweaks && S_ISREG(entry.st_mode)))) {
            continue;
        }
        if (renameatx_np(source, filename, destination, filename, RENAME_EXCL) == 0) {
            moved++;
        } else {
            (*skipped)++;
        }
    }
    return moved;
}

static NSDictionary *LCMMoveDanglingFoldersRequest(NSData *data, NSString *home, NSString *group, BOOL primary,
                                                    BOOL (^inUse)(NSString *)) {
    if (!primary || !inUse || ![data isKindOfClass:NSData.class] || data.length > 256) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    NSURL *privateRoot = LCMApplicationsRoot(home, @"Documents");
    NSURL *sharedRoot = LCMApplicationsRoot(group, @"LiveContainer");
    if (!privateRoot || !sharedRoot || [privateRoot.path isEqual:sharedRoot.path]) {
        return nil;
    }
    id operation = request[@"operation"];
    if ([operation isEqual:@"capabilities"]) {
        return @{@"moveDangling": @YES, @"moveAppGroup": @YES};
    }
    BOOL toPrivate = [operation isEqual:@"moveAppGroupToPrivate"];
    BOOL toShared = [operation isEqual:@"moveAppGroupToShared"];
    if (!toPrivate && !toShared && ![operation isEqual:@"move"]) {
        return nil;
    }
    @synchronized (NSUserDefaults.class) {
        if (toPrivate || toShared) {
            return toPrivate ? LCMTransferAppGroup(sharedRoot, privateRoot) : LCMTransferAppGroup(privateRoot, sharedRoot);
        }
        if (LCMWorkspaceTweakSigning || LCMWorkspaceTweakWriters) {
            return nil;
        }
        NSMutableSet *containers = [NSMutableSet set];
        NSMutableSet *tweaks = [NSMutableSet set];
        if (!LCMCollectContainerReferencesWithValidation(sharedRoot, nil, containers, YES, tweaks)) {
            return nil;
        }
        int sharedData = LCMOpenDataRoot(home, group, @"shared", NO);
        BOOL dataAbsent = sharedData < 0 && errno == ENOENT;
        int sharedTweaks = LCMOpenMigrationStorage(sharedRoot, @[@"Tweaks"], NO);
        BOOL tweaksAbsent = sharedTweaks < 0 && errno == ENOENT;
        NSArray *dataNames = dataAbsent ? @[] : LCMDirectoryNames(sharedData);
        NSArray *tweakNames = tweaksAbsent ? @[] : LCMDirectoryNames(sharedTweaks);
        int privateData = dataNames.count ? LCMOpenDataRoot(home, nil, @"private", YES) : -1;
        int privateTweaks = tweakNames.count ? LCMOpenMigrationStorage(privateRoot, @[@"Tweaks"], YES) : -1;
        NSDictionary *result = nil;
        if (dataNames && tweakNames &&
            (!dataNames.count || LCMDistinctMigrationRoots(sharedData, privateData)) &&
            (!tweakNames.count || LCMDistinctMigrationRoots(sharedTweaks, privateTweaks))) {
            NSUInteger skipped = 0;
            NSUInteger dataMoved = LCMMoveUnreferencedEntries(dataNames, sharedData, privateData, containers,
                                                              NO, inUse, &skipped);
            NSUInteger tweaksMoved = LCMMoveUnreferencedEntries(tweakNames, sharedTweaks, privateTweaks, tweaks,
                                                                YES, inUse, &skipped);
            result = @{@"dataMoved": @(dataMoved), @"tweaksMoved": @(tweaksMoved), @"skipped": @(skipped)};
        }
        for (NSNumber *descriptor in @[@(sharedData), @(sharedTweaks), @(privateData), @(privateTweaks)]) {
            if (descriptor.intValue >= 0) {
                close(descriptor.intValue);
            }
        }
        return result;
    }
}
