#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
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

static NSDictionary *LCMReadPlist(int directory, const char *filename) {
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
    if (!data || data.length > 1000000) {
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
        if (![directory hasSuffix:@".app"] || directory.length <= 4 ||
            [directory containsString:@"\\"]) {
            continue;
        }
        int appDescriptor = openat(rootDescriptor, directory.fileSystemRepresentation,
                                   O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        if (appDescriptor < 0) {
            continue;
        }
        NSDictionary *metadata = LCMReadPlist(appDescriptor, "LCAppInfo.plist");
        id revision = metadata[@"LCPatchRevision"];
        if (![revision isKindOfClass:NSNumber.class] ||
            CFGetTypeID((__bridge CFTypeRef)revision) != CFNumberGetTypeID() ||
            !LCMAllowsVisibility(metadata)) {
            close(appDescriptor);
            continue;
        }
        NSDictionary *info = LCMReadPlist(appDescriptor, "Info.plist");
        NSDictionary *currentMetadata = LCMReadPlist(appDescriptor, "LCAppInfo.plist");
        close(appDescriptor);
        if (!info || info[@"LCPatchRevision"] || !LCMAllowsVisibility(info) || ![metadata isEqual:currentMetadata]) {
            continue;
        }
        NSString *name = LCMString(info[@"CFBundleDisplayName"]) ?: LCMString(info[@"CFBundleName"]);
        NSString *identifier = LCMString(metadata[@"LCOrignalBundleIdentifier"]) ?: LCMString(info[@"CFBundleIdentifier"]);
        NSString *version = LCMString(info[@"CFBundleShortVersionString"]) ?: LCMString(info[@"CFBundleVersion"]);
        if (name && identifier && version) {
            [apps addObject:@{@"scope": scope, @"directory": directory, @"name": name,
                              @"bundleIdentifier": identifier, @"version": version}];
        }
    }
    close(rootDescriptor);
    return YES;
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
