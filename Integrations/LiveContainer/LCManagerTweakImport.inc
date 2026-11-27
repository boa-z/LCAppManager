#include <mach-o/fat.h>
#include <mach-o/loader.h>
#include <sys/mman.h>

static BOOL LCMPrepareTweakSlice(void *bytes, size_t size) {
    struct mach_header_64 *header = bytes;
    if (size < sizeof(*header) || header->magic != MH_MAGIC_64 ||
        header->cputype != CPU_TYPE_ARM64 || header->filetype != MH_DYLIB ||
        header->sizeofcmds > size - sizeof(*header)) {
        return NO;
    }
    const char *paths[] = {"@executable_path/../../Tweaks", "@loader_path"};
    BOOL present[2] = {NO, NO};
    size_t firstContent = size;
    size_t cursor = sizeof(*header);
    size_t commandsEnd = cursor + header->sizeofcmds;
    for (uint32_t index = 0; index < header->ncmds; index++) {
        if (commandsEnd - cursor < sizeof(struct load_command)) {
            return NO;
        }
        struct load_command *command = (struct load_command *)((char *)bytes + cursor);
        size_t length = command->cmdsize;
        if (length < sizeof(*command) || length % 8 || length > commandsEnd - cursor) {
            return NO;
        }
        if (command->cmd == LC_SEGMENT_64) {
            struct segment_command_64 *segment = (struct segment_command_64 *)command;
            if (length < sizeof(*segment) || segment->nsects > (length - sizeof(*segment)) / sizeof(struct section_64) ||
                segment->fileoff > size || segment->filesize > size - segment->fileoff) {
                return NO;
            }
            if (segment->filesize && segment->fileoff) {
                firstContent = MIN(firstContent, (size_t)segment->fileoff);
            }
            struct section_64 *sections = (struct section_64 *)(segment + 1);
            for (uint32_t sectionIndex = 0; sectionIndex < segment->nsects; sectionIndex++) {
                struct section_64 section = sections[sectionIndex];
                uint32_t type = section.flags & SECTION_TYPE;
                if (!section.size || type == S_ZEROFILL || type == S_GB_ZEROFILL || type == S_THREAD_LOCAL_ZEROFILL) {
                    continue;
                }
                if (section.offset < commandsEnd || section.offset > size || section.size > size - section.offset) {
                    return NO;
                }
                firstContent = MIN(firstContent, (size_t)section.offset);
            }
        } else if (command->cmd == LC_RPATH) {
            struct rpath_command *rpath = (struct rpath_command *)command;
            if (length < sizeof(*rpath) || rpath->path.offset < sizeof(*rpath) || rpath->path.offset >= length) {
                return NO;
            }
            const char *text = (char *)rpath + rpath->path.offset;
            if (!memchr(text, 0, length - rpath->path.offset)) {
                return NO;
            }
            for (size_t pathIndex = 0; pathIndex < 2; pathIndex++) {
                present[pathIndex] = present[pathIndex] || strcmp(paths[pathIndex], text) == 0;
            }
        }
        cursor += length;
    }
    if (cursor != commandsEnd || firstContent == size || firstContent < commandsEnd) {
        return NO;
    }
    size_t lengths[2] = {0, 0};
    size_t additional = 0;
    for (size_t index = 0; index < 2; index++) {
        if (!present[index]) {
            lengths[index] = (sizeof(struct rpath_command) + strlen(paths[index]) + 8) & ~(size_t)7;
            additional += lengths[index];
        }
    }
    if (additional > firstContent - commandsEnd || additional > UINT32_MAX - header->sizeofcmds) {
        return NO;
    }
    unsigned char *padding = (unsigned char *)bytes + commandsEnd;
    for (size_t index = 0; index < additional; index++) {
        if (padding[index] != 0) {
            return NO;
        }
    }
    for (size_t index = 0; index < 2; index++) {
        if (lengths[index]) {
            struct rpath_command *rpath = (struct rpath_command *)((char *)bytes + cursor);
            rpath->cmd = LC_RPATH;
            rpath->cmdsize = (uint32_t)lengths[index];
            rpath->path.offset = sizeof(*rpath);
            memcpy((char *)rpath + sizeof(*rpath), paths[index], strlen(paths[index]) + 1);
            header->ncmds++;
            header->sizeofcmds += rpath->cmdsize;
            cursor += lengths[index];
        }
    }
    return YES;
}

static BOOL LCMPrepareTweakImage(void *bytes, size_t size) {
    if (size < sizeof(struct fat_header)) {
        return NO;
    }
    struct fat_header *header = bytes;
    if (header->magic != FAT_CIGAM) {
        return LCMPrepareTweakSlice(bytes, size);
    }
    uint32_t count = CFSwapInt32BigToHost(header->nfat_arch);
    if (!count || count > 32 || count > (size - sizeof(*header)) / sizeof(struct fat_arch)) {
        return NO;
    }
    size_t minimum = sizeof(*header) + count * sizeof(struct fat_arch);
    struct fat_arch *arches = (struct fat_arch *)(header + 1);
    BOOL prepared = NO;
    for (uint32_t index = 0; index < count; index++) {
        size_t offset = CFSwapInt32BigToHost(arches[index].offset);
        size_t length = CFSwapInt32BigToHost(arches[index].size);
        if (offset < minimum || offset % 8 || offset > size || !length || length > size - offset) {
            return NO;
        }
        for (uint32_t previous = 0; previous < index; previous++) {
            size_t previousOffset = CFSwapInt32BigToHost(arches[previous].offset);
            size_t previousEnd = previousOffset + CFSwapInt32BigToHost(arches[previous].size);
            if (offset < previousEnd && previousOffset < offset + length) {
                return NO;
            }
        }
        if (CFSwapInt32BigToHost((uint32_t)arches[index].cputype) == CPU_TYPE_ARM64) {
            if (!LCMPrepareTweakSlice((char *)bytes + offset, length)) {
                return NO;
            }
            prepared = YES;
        }
    }
    return prepared;
}

static BOOL LCMPrepareTweakBinary(NSURL *url) {
    int binary = open(url.fileSystemRepresentation, O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (binary < 0) {
        return NO;
    }
    struct stat attributes;
    BOOL prepared = NO;
    if (fstat(binary, &attributes) == 0 && S_ISREG(attributes.st_mode) && attributes.st_nlink == 1 &&
        attributes.st_size >= (off_t)sizeof(struct mach_header_64) && (uintmax_t)attributes.st_size <= SIZE_MAX) {
        size_t size = (size_t)attributes.st_size;
        void *bytes = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, binary, 0);
        if (bytes != MAP_FAILED) {
            prepared = LCMPrepareTweakImage(bytes, size) && msync(bytes, size, MS_SYNC) == 0;
            munmap(bytes, size);
        }
    }
    close(binary);
    return prepared;
}

static BOOL LCMRegularTweakTree(NSURL *root) {
    __block BOOL valid = YES;
    NSDirectoryEnumerator *entries = [NSFileManager.defaultManager enumeratorAtURL:root includingPropertiesForKeys:nil
        options:0 errorHandler:^BOOL(__unused NSURL *url, __unused NSError *error) {
            valid = NO;
            return NO;
        }];
    if (!entries) {
        return NO;
    }
    for (NSURL *entry in entries) {
        struct stat attributes;
        if (lstat(entry.fileSystemRepresentation, &attributes) != 0 ||
            (!S_ISDIR(attributes.st_mode) && !S_ISREG(attributes.st_mode))) {
            return NO;
        }
    }
    return valid;
}

static BOOL LCMImportTweak(int destination, NSString *name, id sourcePath) {
    BOOL framework = [name hasSuffix:@".framework"];
    if (!LCMEditableTweakName(name) || (!framework && ![name hasSuffix:@".dylib"]) ||
        ![sourcePath isKindOfClass:NSString.class] || ![sourcePath isAbsolutePath] ||
        [sourcePath rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) {
        return NO;
    }
    NSURL *source = [NSURL fileURLWithPath:sourcePath isDirectory:framework];
    struct stat attributes;
    if (![source.pathExtension isEqualToString:name.pathExtension] ||
        lstat(source.path.fileSystemRepresentation, &attributes) != 0 ||
        !(framework ? S_ISDIR(attributes.st_mode) : S_ISREG(attributes.st_mode)) ||
        (framework && !LCMRegularTweakTree(source))) {
        return NO;
    }
    NSString *stage = [@".lcm-import-" stringByAppendingString:NSUUID.UUID.UUIDString];
    if (mkdirat(destination, stage.fileSystemRepresentation, 0700) != 0) {
        return NO;
    }
    int staging = openat(destination, stage.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    BOOL success = NO;
    char path[PATH_MAX];
    if (staging >= 0 && fcntl(staging, F_GETPATH, path) == 0) {
        NSURL *stageURL = [NSURL fileURLWithFileSystemRepresentation:path isDirectory:YES relativeToURL:nil];
        NSURL *item = [stageURL URLByAppendingPathComponent:name isDirectory:framework];
        if ([NSFileManager.defaultManager copyItemAtURL:source toURL:item error:NULL]) {
            NSURL *binary = item;
            if (framework) {
                binary = nil;
                if (LCMRegularTweakTree(item)) {
                    NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:[item URLByAppendingPathComponent:@"Info.plist"]];
                    NSString *executable = LCMTweakName(info[@"CFBundleExecutable"]);
                    if (executable) {
                        binary = [item URLByAppendingPathComponent:executable isDirectory:NO];
                    }
                }
            }
            if (binary && LCMPrepareTweakBinary(binary)) {
                success = renameatx_np(staging, name.fileSystemRepresentation, destination,
                                       name.fileSystemRepresentation, RENAME_EXCL) == 0;
            }
        }
    }
    if (staging >= 0) {
        close(staging);
    }
    removefileat(destination, stage.fileSystemRepresentation, NULL, REMOVEFILE_RECURSIVE);
    return success;
}
