#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <removefile.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const LCMDisabledSuffix = @".disabled";
static BOOL LCMWorkspaceTweakSigning;
static NSUInteger LCMWorkspaceTweakWriters;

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

#include "LCManagerTweakImport.inc"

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

static NSURL *LCMWorkspaceSigningFolder(NSData *data, NSString *home) {
    if (![data isKindOfClass:NSData.class] || data.length > 8192) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    int descriptor = LCMOpenTweakDirectory(home, request[@"path"]);
    if (descriptor < 0) {
        return nil;
    }
    char path[PATH_MAX];
    NSURL *result = fcntl(descriptor, F_GETPATH, path) == 0
        ? [NSURL fileURLWithFileSystemRepresentation:path isDirectory:YES relativeToURL:nil] : nil;
    close(descriptor);
    return result;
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

static NSData *LCMMultitaskSettingsRequest(NSData *data, NSUserDefaults *host, NSUserDefaults *shared) {
    if (![data isKindOfClass:NSData.class] || data.length > 1024 || !host) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    NSDictionary *hostKeys = @{@"autoLaunch": @"LCLaunchInMultitaskMode", @"maximized": @"LCLaunchMultitaskMaximized"};
    NSDictionary *sharedKeys = @{@"bottomWindowBar": @"LCMultitaskBottomWindowBar", @"autoEndPiP": @"LCAutoEndPiP",
                                  @"skipTerminatedScreen": @"LCSkipTerminatedScreen",
                                  @"restartTerminatedApp": @"LCRestartTerminatedApp", @"oneAppOnStage": @"LCMaxOneAppOnStage",
                                  @"hideCollapsedDock": @"LCHideCollapsedDock",
                                  @"redirectURLToHost": @"LCRedirectURLToHost"};
    NSString *modeKey = @"LCMultitaskMode";
    NSString *widthKey = @"LCDockWidth";
    id operation = request[@"operation"];
    if ([operation isEqual:@"set"]) {
        id setting = request[@"setting"];
        id value = request[@"value"];
        if (![setting isKindOfClass:NSString.class]) {
            return nil;
        }
        if (hostKeys[setting] && LCMWorkspaceBoolean(value)) {
            [host setBool:[value boolValue] forKey:hostKeys[setting]];
        } else if (shared && sharedKeys[setting] && LCMWorkspaceBoolean(value)) {
            [shared setBool:[value boolValue] forKey:sharedKeys[setting]];
        } else if (shared && [value isKindOfClass:NSNumber.class] && !LCMWorkspaceBoolean(value)) {
            double number = [value doubleValue];
            if ([setting isEqual:@"mode"] && (number == 0 || number == 1)) {
                [shared setInteger:(NSInteger)number forKey:modeKey];
            } else if ([setting isEqual:@"dockWidth"] && number >= 20 && number <= 120) {
                [shared setDouble:number forKey:widthKey];
            } else {
                return nil;
            }
        } else {
            return nil;
        }
    } else if (![operation isEqual:@"read"]) {
        return nil;
    }
    NSMutableDictionary *toggles = [NSMutableDictionary dictionary];
    for (NSString *setting in hostKeys) {
        toggles[setting] = @([host boolForKey:hostKeys[setting]]);
    }
    if (!shared) {
        return LCMWorkspaceJSON(@{@"toggles": toggles});
    }
    for (NSString *setting in sharedKeys) {
        toggles[setting] = @([shared boolForKey:sharedKeys[setting]]);
    }
    double width = [shared doubleForKey:widthKey];
    return LCMWorkspaceJSON(@{@"toggles": toggles, @"mode": @([shared integerForKey:modeKey] == 1 ? 1 : 0),
                              @"dockWidth": @(width >= 20 && width <= 120 ? width : 80)});
}

static NSData *LCMWorkspacePreferences(NSDictionary *request, NSUserDefaults *defaults, NSUserDefaults *shared,
                                      BOOL canEditStrictHiding) {
    NSDictionary *keys = @{@"frameShortcutIcons": @"LCFrameShortcutIcons",
                            @"switchWithoutAsking": @"LCSwitchAppWithoutAsking",
                            @"openWebPageWithoutAsking": @"LCOpenWebPageWithoutAsking"};
    NSDictionary *sharedKeys = @{@"dynamicColors": @"dynamicColors", @"darkModeIcon": @"darkModeIcon",
                                 @"strictHiding": @"LCStrictHiding", @"dontSignNewApps": @"LCDontSignApp"};
    if (!defaults) {
        return nil;
    }
    if ([request[@"operation"] isEqual:@"setPreference"]) {
        id preference = request[@"preference"];
        id value = request[@"value"];
        if (![preference isKindOfClass:NSString.class] || !LCMWorkspaceBoolean(value) ||
            ([preference isEqual:@"strictHiding"] && !canEditStrictHiding)) {
            return nil;
        }
        if (keys[preference]) {
            [defaults setBool:[value boolValue] forKey:keys[preference]];
        } else if (shared && sharedKeys[preference]) {
            [shared setBool:[value boolValue] forKey:sharedKeys[preference]];
        } else {
            return nil;
        }
    }
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *preference in keys) {
        values[preference] = @([defaults boolForKey:keys[preference]]);
    }
    if (shared) {
        BOOL dynamicColors = ![shared objectForKey:@"dynamicColors"] || [shared boolForKey:@"dynamicColors"];
        values[@"dynamicColors"] = @(dynamicColors);
        values[@"darkModeIcon"] = @([shared boolForKey:@"darkModeIcon"]);
        values[@"strictHiding"] = @([shared boolForKey:@"LCStrictHiding"]);
        values[@"canEditStrictHiding"] = @(canEditStrictHiding);
        values[@"dontSignNewApps"] = @([shared boolForKey:@"LCDontSignApp"]);
    }
    return LCMWorkspaceJSON(values);
}

static NSData *LCMDeveloperSettings(NSDictionary *request, NSUserDefaults *defaults, NSUserDefaults *shared) {
    if (!defaults) {
        return nil;
    }
    NSDictionary *keys = @{@"loadTweaksToSelf": @"LCLoadTweaksToSelf", @"ignoreJITOnLaunch": @"LCIgnoreJITOnLaunch",
                            @"keepSelectedWhenQuit": @"LCKeepSelectedWhenQuit", @"waitForDebugger": @"LCWaitForDebugger",
                            @"sharePrivateDataWithLiveProcess": @"LCSharePrivateDataWithLiveProcess",
                            @"disableLiveProcessWatchdog": @"BKNoWatchdogs"};
    id operation = request[@"operation"];
    if ([operation isEqual:@"setDeveloperPreference"]) {
        id setting = request[@"preference"];
        id value = request[@"value"];
        if (![setting isKindOfClass:NSString.class] || !keys[setting] || !LCMWorkspaceBoolean(value)) {
            return nil;
        }
        [defaults setBool:[value boolValue] forKey:keys[setting]];
    } else if ([operation isEqual:@"resetSymbolOffsets"]) {
        if (!shared) {
            return nil;
        }
        [shared removeObjectForKey:@"symbolOffsetCache"];
    }
    NSMutableDictionary *result = [@{@"canResetSymbolOffsets": shared ? @YES : @NO} mutableCopy];
    for (NSString *setting in keys) {
        result[setting] = @([defaults boolForKey:keys[setting]]);
    }
    return LCMWorkspaceJSON(result);
}

static NSData *LCMWorkspaceRequest(NSData *data, NSUserDefaults *defaults, NSUserDefaults *shared,
                                   NSString *home, BOOL primary, NSString *group, BOOL protectionSettingsAuthorized) {
    if (![data isKindOfClass:NSData.class] || data.length > 8192) {
        return nil;
    }
    id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![request isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    id operation = request[@"operation"];
    if ([operation isEqual:@"preferences"] || [operation isEqual:@"setPreference"]) {
        return LCMWorkspacePreferences(request, defaults, shared, primary && protectionSettingsAuthorized);
    }
    if ([operation isEqual:@"developerSettings"] || [operation isEqual:@"setDeveloperPreference"] ||
        [operation isEqual:@"resetSymbolOffsets"]) {
        return LCMDeveloperSettings(request, defaults, shared);
    }
    if ([operation isEqual:@"readEmulator"] || [operation isEqual:@"saveEmulator"]) {
        return primary ? LCMDefaultEmulatorPreference(request, shared, home, group) : nil;
    }
    if ([operation isEqual:@"capabilities"]) {
        return LCMWorkspaceJSON(@{@"managesTweaks": @(primary), @"deletesTweaks": @(primary),
                                  @"importsTweaks": @(primary), @"managesProtection": @(primary)});
    }
    BOOL hiddenPresentation = [operation isEqual:@"hiddenAppPresentation"];
    if (hiddenPresentation || [operation isEqual:@"lockedAppPresentation"]) {
        if (!primary || (hiddenPresentation && !shared)) {
            return nil;
        }
        if (hiddenPresentation && [shared boolForKey:@"LCStrictHiding"]) {
            return LCMWorkspaceJSON(@{});
        }
        NSData *catalog = LCMAppCatalog(home, group, LCMCatalogProtected);
        if (!catalog) {
            return nil;
        }
        NSDictionary *response = [NSJSONSerialization JSONObjectWithData:catalog options:0 error:NULL];
        NSUInteger count = 0;
        NSMutableArray *locked = [NSMutableArray array];
        for (NSDictionary *app in response[@"apps"]) {
            if ([app[@"isHidden"] boolValue]) {
                count++;
            } else if (!hiddenPresentation && [app[@"isLocked"] boolValue]) {
                NSMutableDictionary *preview = [app mutableCopy];
                [preview removeObjectsForKeys:@[@"containers", @"defaultContainerID"]];
                [locked addObject:preview];
            }
        }
        return hiddenPresentation ? LCMWorkspaceJSON(@{@"placeholderCount": @(count)})
                                  : LCMWorkspaceJSON(@{@"version": @1, @"apps": locked});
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
    @synchronized (NSUserDefaults.class) {
        if (LCMWorkspaceTweakSigning) {
            close(descriptor);
            return nil;
        }
        LCMWorkspaceTweakWriters++;
    }
    NSString *name = LCMTweakName(request[@"name"]);
    if ([operation isEqual:@"createTweakFolder"]) {
        success = LCMEditableTweakName(name) && ![name hasSuffix:LCMDisabledSuffix] &&
            mkdirat(descriptor, name.fileSystemRepresentation, 0700) == 0;
    } else if ([operation isEqual:@"importTweak"]) {
        success = LCMImportTweak(descriptor, name, request[@"source"]);
    } else if ([operation isEqual:@"deleteTweak"] || [operation isEqual:@"setTweakEnabled"] ||
               [operation isEqual:@"renameTweak"]) {
        struct stat attributes;
        if (LCMEditableTweakName(name) &&
            fstatat(descriptor, name.fileSystemRepresentation, &attributes, AT_SYMLINK_NOFOLLOW) == 0 &&
            (S_ISDIR(attributes.st_mode) || S_ISREG(attributes.st_mode))) {
            BOOL currentlyEnabled = ![name hasSuffix:LCMDisabledSuffix];
            NSString *destination = nil;
            if ([operation isEqual:@"deleteTweak"]) {
                success = S_ISDIR(attributes.st_mode)
                    ? removefileat(descriptor, name.fileSystemRepresentation, NULL, REMOVEFILE_RECURSIVE) == 0
                    : unlinkat(descriptor, name.fileSystemRepresentation, 0) == 0;
            } else if ([operation isEqual:@"renameTweak"]) {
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
    @synchronized (NSUserDefaults.class) {
        LCMWorkspaceTweakWriters--;
    }
    return success ? LCMWorkspaceJSON(@{@"success": @YES}) : nil;
}
