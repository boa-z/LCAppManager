static int LCMOpenMigrationTweaks(NSURL *applications, BOOL create) {
    int parent = open(applications.URLByDeletingLastPathComponent.fileSystemRepresentation,
                      O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (parent < 0) {
        return -1;
    }
    int tweaks = -1;
    if (!create || mkdirat(parent, "Tweaks", 0700) == 0 || errno == EEXIST) {
        tweaks = openat(parent, "Tweaks", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    }
    int failure = errno;
    close(parent);
    errno = failure;
    return tweaks;
}

static BOOL LCMDistinctMigrationRoots(int source, int destination) {
    struct stat original, target;
    return fstat(source, &original) == 0 && fstat(destination, &target) == 0 &&
        (original.st_dev != target.st_dev || original.st_ino != target.st_ino);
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
    if ([request[@"operation"] isEqual:@"capabilities"]) {
        return @{@"moveDangling": @YES};
    }
    if (![request[@"operation"] isEqual:@"move"]) {
        return nil;
    }
    @synchronized (NSUserDefaults.class) {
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
        int sharedTweaks = LCMOpenMigrationTweaks(sharedRoot, NO);
        BOOL tweaksAbsent = sharedTweaks < 0 && errno == ENOENT;
        NSArray *dataNames = dataAbsent ? @[] : LCMDirectoryNames(sharedData);
        NSArray *tweakNames = tweaksAbsent ? @[] : LCMDirectoryNames(sharedTweaks);
        int privateData = dataNames.count ? LCMOpenDataRoot(home, nil, @"private", YES) : -1;
        int privateTweaks = tweakNames.count ? LCMOpenMigrationTweaks(privateRoot, YES) : -1;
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
