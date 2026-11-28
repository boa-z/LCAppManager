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

static NSURL *LCMDeveloperDocuments(NSString *home) {
    if (![home isAbsolutePath]) return nil;
    return [[NSURL fileURLWithPath:home isDirectory:YES].URLByResolvingSymlinksInPath
            URLByAppendingPathComponent:@"Documents" isDirectory:YES];
}

static NSString *LCMExportDeveloperFile(NSURL *source, NSString *home, BOOL directory) {
    struct stat attributes;
    if (!source.isFileURL || ![home isAbsolutePath] ||
        lstat(source.fileSystemRepresentation, &attributes) != 0 ||
        !(directory ? S_ISDIR(attributes.st_mode) : S_ISREG(attributes.st_mode))) {
        return @"unavailable";
    }
    NSURL *documents = LCMDeveloperDocuments(home);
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

static NSString *LCMWriteDeveloperSigningFile(NSData *value, NSString *name, NSURL *documents) {
    if (!value || !documents) return @"unavailable";
    int descriptor = open(documents.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (descriptor < 0) return @"unavailable";
    struct stat attributes;
    int status = fstatat(descriptor, name.fileSystemRepresentation, &attributes, AT_SYMLINK_NOFOLLOW);
    if (status == 0 && !S_ISREG(attributes.st_mode)) {
        close(descriptor);
        return @"exists";
    }
    if (status != 0 && errno != ENOENT) {
        close(descriptor);
        return @"failed";
    }
    NSString *stage = [@".LCMExport-" stringByAppendingString:NSUUID.UUID.UUIDString];
    if (mkdirat(descriptor, stage.fileSystemRepresentation, 0700) != 0) {
        close(descriptor);
        return @"failed";
    }
    NSURL *stagingURL = [documents URLByAppendingPathComponent:stage isDirectory:YES];
    NSURL *file = [stagingURL URLByAppendingPathComponent:name];
    NSString *stagedFile = [stage stringByAppendingPathComponent:name];
    BOOL exported = [value writeToURL:file options:0 error:NULL] &&
        fchmodat(descriptor, stagedFile.fileSystemRepresentation, 0600, 0) == 0 &&
        renameat(descriptor, stagedFile.fileSystemRepresentation, descriptor, name.fileSystemRepresentation) == 0;
    [NSFileManager.defaultManager removeItemAtURL:stagingURL error:NULL];
    close(descriptor);
    return exported ? @"exported" : @"failed";
}

static NSDictionary<NSString *, NSString *> *LCMExportDeveloperCertificate(
    NSURL *profile, NSData *certificate, NSString *password, NSString *home
) {
    NSURL *documents = LCMDeveloperDocuments(home);
    NSData *encodedPassword = [password isKindOfClass:NSString.class] ? [password dataUsingEncoding:NSUTF8StringEncoding] : nil;
    return @{
        @"profile": LCMExportDeveloperFile(profile, home, NO),
        @"certificate": LCMWriteDeveloperSigningFile(certificate, @"cert.p12", documents),
        @"password": LCMWriteDeveloperSigningFile(encodedPassword, @"pass.txt", documents)
    };
}
