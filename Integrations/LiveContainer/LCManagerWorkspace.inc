#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const LCMDisabledSuffix = @".disabled";

static NSData *LCMWorkspaceJSON(id value) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
    return data.length <= 1000000 ? data : nil;
}

static NSString *LCMTweakName(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] ||
        [value hasPrefix:@"."] || [value containsString:@"/"] || [value containsString:@"\\"] ||
        [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
        [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 240) {
        return nil;
    }
    return value;
}

static BOOL LCMEditableTweakName(NSString *name) {
    return name && [name caseInsensitiveCompare:@"TweakLoader.dylib"] != NSOrderedSame &&
        [name caseInsensitiveCompare:@"TweakLoader.dylib.disabled"] != NSOrderedSame;
}

static int LCMOpenTweakDirectory(NSString *home, id path) {
    if (![home isAbsolutePath] || ![path isKindOfClass:NSArray.class] || [path count] > 12) {
        return -1;
    }
    NSURL *root = [[NSURL fileURLWithPath:home isDirectory:YES] URLByResolvingSymlinksInPath];
    int descriptor = open(root.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    for (id component in [@[@"Documents", @"Tweaks"] arrayByAddingObjectsFromArray:path]) {
        if (descriptor < 0) {
            return -1;
        }
        NSString *name = LCMTweakName(component);
        int next = name ? openat(descriptor, name.fileSystemRepresentation,
                                 O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW) : -1;
        close(descriptor);
        descriptor = next;
    }
    return descriptor;
}

static NSArray *LCMListTweaks(int descriptor) {
    int copy = dup(descriptor);
    if (copy < 0) {
        return nil;
    }
    DIR *directory = fdopendir(copy);
    if (!directory) {
        close(copy);
        return nil;
    }
    NSMutableArray *items = [NSMutableArray array];
    struct dirent *entry;
    errno = 0;
    while ((entry = readdir(directory))) {
        NSString *name = LCMTweakName([NSString stringWithUTF8String:entry->d_name]);
        struct stat attributes;
        if (name && fstatat(descriptor, entry->d_name, &attributes, AT_SYMLINK_NOFOLLOW) == 0 &&
            (S_ISDIR(attributes.st_mode) || S_ISREG(attributes.st_mode))) {
            BOOL enabled = ![name hasSuffix:LCMDisabledSuffix];
            NSString *title = enabled ? name : [name substringToIndex:name.length - LCMDisabledSuffix.length];
            NSString *kind = S_ISDIR(attributes.st_mode) ? ([title hasSuffix:@".framework"] ? @"framework" : @"folder")
                                                        : ([title hasSuffix:@".dylib"] ? @"library" : @"file");
            [items addObject:@{@"id": name, @"name": title, @"kind": kind, @"enabled": @(enabled),
                               @"editable": @(LCMEditableTweakName(name))}];
        }
        errno = 0;
    }
    int readError = errno;
    closedir(directory);
    return readError ? nil : items;
}

static BOOL LCMWorkspaceBoolean(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

static NSData *LCMWorkspacePreferences(NSDictionary *request, NSUserDefaults *defaults) {
    NSDictionary *keys = @{@"frameShortcutIcons": @"LCFrameShortcutIcons",
                            @"switchWithoutAsking": @"LCSwitchAppWithoutAsking",
                            @"openWebPageWithoutAsking": @"LCOpenWebPageWithoutAsking"};
    if (!defaults) {
        return nil;
    }
    if ([request[@"operation"] isEqual:@"setPreference"]) {
        id preference = request[@"preference"];
        NSString *key = [preference isKindOfClass:NSString.class] ? keys[preference] : nil;
        id value = request[@"value"];
        if (!key || !LCMWorkspaceBoolean(value)) {
            return nil;
        }
        [defaults setBool:[value boolValue] forKey:key];
    }
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *preference in keys) {
        values[preference] = @([defaults boolForKey:keys[preference]]);
    }
    return LCMWorkspaceJSON(values);
}

static NSData *LCMWorkspaceRequest(NSData *data, NSUserDefaults *defaults, NSString *home, BOOL primary) {
    if (![data isKindOfClass:NSData.class] || data.length > 8192) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    id operation = request[@"operation"];
    if ([operation isEqual:@"preferences"] || [operation isEqual:@"setPreference"]) {
        return LCMWorkspacePreferences(request, defaults);
    }
    if ([operation isEqual:@"capabilities"]) {
        return LCMWorkspaceJSON(@{@"managesTweaks": @(primary)});
    }
    if (!primary) {
        return nil;
    }
    int descriptor = LCMOpenTweakDirectory(home, request[@"path"]);
    if (descriptor < 0) {
        return nil;
    }
    BOOL success = NO;
    if ([operation isEqual:@"listTweaks"]) {
        NSArray *items = LCMListTweaks(descriptor);
        close(descriptor);
        return items ? LCMWorkspaceJSON(items) : nil;
    }
    NSString *name = LCMTweakName(request[@"name"]);
    if ([operation isEqual:@"createTweakFolder"]) {
        success = LCMEditableTweakName(name) && ![name hasSuffix:LCMDisabledSuffix] &&
            mkdirat(descriptor, name.fileSystemRepresentation, 0700) == 0;
    } else if ([operation isEqual:@"setTweakEnabled"] || [operation isEqual:@"renameTweak"]) {
        struct stat attributes;
        if (LCMEditableTweakName(name) &&
            fstatat(descriptor, name.fileSystemRepresentation, &attributes, AT_SYMLINK_NOFOLLOW) == 0 &&
            (S_ISDIR(attributes.st_mode) || S_ISREG(attributes.st_mode))) {
            BOOL currentlyEnabled = ![name hasSuffix:LCMDisabledSuffix];
            NSString *destination = nil;
            if ([operation isEqual:@"renameTweak"]) {
                NSString *newName = LCMTweakName(request[@"newName"]);
                if (LCMEditableTweakName(newName) && ![newName hasSuffix:LCMDisabledSuffix]) {
                    destination = currentlyEnabled ? newName : [newName stringByAppendingString:LCMDisabledSuffix];
                }
            } else if (LCMWorkspaceBoolean(request[@"value"])) {
                BOOL enable = [request[@"value"] boolValue];
                if (enable == currentlyEnabled) {
                    destination = name;
                } else {
                    destination = enable ? [name substringToIndex:name.length - LCMDisabledSuffix.length]
                                         : [name stringByAppendingString:LCMDisabledSuffix];
                }
            }
            if (LCMEditableTweakName(LCMTweakName(destination))) {
                success = [name isEqualToString:destination] ||
                    renameatx_np(descriptor, name.fileSystemRepresentation, descriptor,
                                 destination.fileSystemRepresentation, RENAME_EXCL) == 0;
            }
        }
    }
    close(descriptor);
    return success ? LCMWorkspaceJSON(@{@"success": @YES}) : nil;
}
