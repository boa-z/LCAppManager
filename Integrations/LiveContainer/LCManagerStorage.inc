#include <stdint.h>

static BOOL LCMStorageAdd(int64_t *total, int64_t bytes) {
    if (bytes < 0 || bytes > INT64_MAX - *total) return NO;
    *total += bytes;
    return YES;
}

static int64_t LCMStorageDirectoryBytes(int directory, unsigned depth) {
    if (depth >= 64) return -1;
    int duplicate = openat(directory, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (duplicate < 0) return -1;
    DIR *stream = fdopendir(duplicate);
    if (!stream) {
        close(duplicate);
        return -1;
    }
    int64_t total = 0;
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(stream);
        if (!entry) {
            if (errno) total = -1;
            break;
        }
        const char *name = entry->d_name;
        if (strcmp(name, ".") == 0 || strcmp(name, "..") == 0) continue;
        struct stat attributes;
        if (fstatat(directory, name, &attributes, AT_SYMLINK_NOFOLLOW) != 0) {
            if (errno == ENOENT) continue;
            total = -1;
            break;
        }
        int64_t bytes = 0;
        if (S_ISREG(attributes.st_mode)) {
            bytes = attributes.st_blocks >= 0 && attributes.st_blocks <= INT64_MAX / 512
                ? attributes.st_blocks * 512 : -1;
        } else if (S_ISDIR(attributes.st_mode)) {
            int child = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
            if (child < 0 && errno == ENOENT) continue;
            bytes = child < 0 ? -1 : LCMStorageDirectoryBytes(child, depth + 1);
            if (child >= 0) close(child);
        }
        if (!LCMStorageAdd(&total, bytes)) {
            total = -1;
            break;
        }
    }
    closedir(stream);
    return total;
}

static int64_t LCMStorageChildBytes(int directory, const char *name) {
    int child = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (child < 0) return errno == ENOENT || errno == ENOTDIR || errno == ELOOP ? 0 : -1;
    int64_t bytes = LCMStorageDirectoryBytes(child, 0);
    close(child);
    return bytes;
}

typedef struct {
    int64_t documents, bundles, containers, appGroup, tweaks;
} LCMStorageTotals;

static BOOL LCMMeasureStorageRoot(NSURL *root, NSString *scope, LCMStorageTotals *totals, NSMutableArray *rows) {
    int documents = open(root.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (documents < 0) return NO;
    NSMutableArray *entries = [NSMutableArray array];
    NSURL *appsURL = [root URLByAppendingPathComponent:@"Applications" isDirectory:YES];
    BOOL complete = LCMStorageAdd(&totals->documents, LCMStorageDirectoryBytes(documents, 0)) &&
        LCMStorageAdd(&totals->tweaks, LCMStorageChildBytes(documents, "Tweaks")) &&
        LCMAppendApps(LCMIsDirectory(appsURL) ? appsURL : nil, scope, entries, LCMCatalogVisible, nil);
    int apps = openat(documents, "Applications", O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    int data = openat(documents, "Data", O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    int containers = data < 0 ? -1 : openat(data, "Application", O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (data >= 0) {
        complete = complete && LCMStorageAdd(&totals->appGroup, LCMStorageChildBytes(data, "AppGroup"));
        close(data);
    }
    NSMutableDictionary<NSString *, NSNumber *> *measured = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in entries) {
        if (!complete) break;
        NSString *directory = entry[@"directory"];
        int app = apps < 0 ? -1 : openat(apps, directory.fileSystemRepresentation,
                                        O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        if (app < 0) continue;
        int64_t bundleBytes = LCMStorageDirectoryBytes(app, 0);
        complete = LCMStorageAdd(&totals->bundles, bundleBytes);
        NSMutableDictionary *usage = [NSMutableDictionary dictionary];
        for (NSDictionary *container in entry[@"containers"]) {
            if (!complete || containers < 0 || [container[@"isExternal"] boolValue]) continue;
            NSString *identity = container[@"id"];
            int child = openat(containers, identity.fileSystemRepresentation,
                               O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
            if (child < 0) continue;
            struct stat attributes;
            if (fstat(child, &attributes) != 0) {
                close(child);
                complete = NO;
                break;
            }
            NSString *key = [NSString stringWithFormat:@"%u:%llu", (unsigned)attributes.st_dev,
                             (unsigned long long)attributes.st_ino];
            NSNumber *cached = measured[key];
            int64_t bytes = cached ? cached.longLongValue : LCMStorageDirectoryBytes(child, 0);
            close(child);
            if (!cached) {
                complete = LCMStorageAdd(&totals->containers, bytes);
                if (complete) measured[key] = @(bytes);
            }
            if (complete) usage[identity] = @(bytes);
        }
        complete = complete && [entry isEqual:LCMAppEntry(app, directory, scope, NULL)];
        close(app);
        if (complete) {
            NSMutableDictionary *row = [entry mutableCopy];
            row[@"bundleBytes"] = @(bundleBytes);
            row[@"containerBytes"] = usage;
            [rows addObject:row];
        }
    }
    if (containers >= 0) close(containers);
    if (apps >= 0) close(apps);
    close(documents);
    return complete;
}

static NSData *LCMStorageReport(NSString *home, NSString *group, NSString *temporary) {
    if (![home isAbsolutePath] || ![temporary isAbsolutePath]) return nil;
    NSURL *homeURL = [[NSURL fileURLWithPath:home isDirectory:YES] URLByResolvingSymlinksInPath];
    NSURL *privateRoot = [homeURL URLByAppendingPathComponent:@"Documents" isDirectory:YES];
    LCMStorageTotals totals = {0};
    NSMutableArray *rows = [NSMutableArray array];
    if (!LCMMeasureStorageRoot(privateRoot, @"private", &totals, rows)) return nil;
    if ([group isAbsolutePath]) {
        NSURL *groupURL = [[NSURL fileURLWithPath:group isDirectory:YES] URLByResolvingSymlinksInPath];
        NSURL *sharedRoot = [groupURL URLByAppendingPathComponent:@"LiveContainer" isDirectory:YES];
        if (![sharedRoot.path isEqual:privateRoot.path] && LCMIsDirectory(sharedRoot) &&
            !LCMMeasureStorageRoot(sharedRoot, @"shared", &totals, rows)) return nil;
    }
    int host = open(homeURL.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (host < 0) return nil;
    int64_t library = LCMStorageChildBytes(host, "Library");
    close(host);
    NSURL *tempURL = [[NSURL fileURLWithPath:temporary isDirectory:YES] URLByResolvingSymlinksInPath];
    int temp = open(tempURL.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
    if (temp < 0) return nil;
    int64_t tempBytes = LCMStorageDirectoryBytes(temp, 0);
    close(temp);
    int64_t categorized = 0;
    if (!LCMStorageAdd(&categorized, totals.bundles) || !LCMStorageAdd(&categorized, totals.containers) ||
        !LCMStorageAdd(&categorized, totals.appGroup) || !LCMStorageAdd(&categorized, totals.tweaks)) return nil;
    int64_t other = MAX(0, totals.documents - categorized);
    if (!LCMStorageAdd(&other, library) || !LCMStorageAdd(&categorized, other) ||
        !LCMStorageAdd(&categorized, tempBytes)) return nil;
    NSDictionary *report = @{
        @"version": @1, @"apps": rows,
        @"categories": @{@"bundles": @(totals.bundles), @"containers": @(totals.containers),
                          @"temporary": @(tempBytes), @"appGroup": @(totals.appGroup),
                          @"tweaks": @(totals.tweaks), @"other": @(other)}
    };
    NSData *encoded = [NSJSONSerialization dataWithJSONObject:report options:0 error:NULL];
    return encoded.length <= 1000000 ? encoded : nil;
}
