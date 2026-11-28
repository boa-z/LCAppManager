#import <Foundation/Foundation.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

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
