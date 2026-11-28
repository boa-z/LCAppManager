#import <Foundation/Foundation.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

static BOOL LCMDeveloperSideStoreGroup(NSString *group, NSString *team) {
    NSString *base = @"group.com.SideStore.SideStore";
    return [group isEqualToString:base] ||
        (team.length && [group isEqualToString:[base stringByAppendingPathExtension:team]]);
}

static NSString *LCMResetDeveloperSideStore(NSURL *group) {
    struct stat attributes;
    if (!group.isFileURL || lstat(group.fileSystemRepresentation, &attributes) != 0 ||
        !S_ISDIR(attributes.st_mode)) {
        return @"unavailable";
    }
    NSMutableArray<NSURL *> *targets = [NSMutableArray arrayWithCapacity:2];
    for (NSString *name in @[@"Database", @"Apps"]) {
        NSURL *target = [group URLByAppendingPathComponent:name];
        if (lstat(target.fileSystemRepresentation, &attributes) == 0) {
            if (!S_ISDIR(attributes.st_mode)) return @"unavailable";
            [targets addObject:target];
        } else if (errno != ENOENT) {
            return @"unavailable";
        }
    }
    for (NSURL *target in targets) {
        if (![NSFileManager.defaultManager removeItemAtURL:target error:NULL]) return @"incomplete";
    }
    return @"reset";
}

static NSString *LCMExportDeveloperFile(NSURL *source, NSString *home, BOOL directory) {
    struct stat attributes;
    if (!source.isFileURL || ![home isAbsolutePath] ||
        lstat(source.fileSystemRepresentation, &attributes) != 0 ||
        !(directory ? S_ISDIR(attributes.st_mode) : S_ISREG(attributes.st_mode))) {
        return @"unavailable";
    }
    NSURL *documents = [[NSURL fileURLWithPath:home isDirectory:YES].URLByResolvingSymlinksInPath
                        URLByAppendingPathComponent:@"Documents" isDirectory:YES];
    int descriptor = open(documents.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (descriptor < 0) {
        return @"unavailable";
    }
    NSString *name = source.lastPathComponent;
    if (fstatat(descriptor, name.fileSystemRepresentation, &attributes, AT_SYMLINK_NOFOLLOW) == 0) {
        close(descriptor);
        return @"exists";
    }
    NSString *stage = [@".LCMExport-" stringByAppendingString:NSUUID.UUID.UUIDString];
    if (mkdirat(descriptor, stage.fileSystemRepresentation, 0700) != 0) {
        close(descriptor);
        return @"failed";
    }
    NSURL *stagingURL = [documents URLByAppendingPathComponent:stage isDirectory:YES];
    NSURL *copy = [stagingURL URLByAppendingPathComponent:name isDirectory:directory];
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *result = @"failed";
    if ([files copyItemAtURL:source toURL:copy error:NULL]) {
        NSString *stagedFile = [stage stringByAppendingPathComponent:name];
        if (renameatx_np(descriptor, stagedFile.fileSystemRepresentation, descriptor, name.fileSystemRepresentation,
                         RENAME_EXCL) == 0) {
            result = @"exported";
        } else if (errno == EEXIST) {
            result = @"exists";
        }
    }
    [files removeItemAtURL:stagingURL error:NULL];
    close(descriptor);
    return result;
}
