/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTrash.h"
#import "GWClassicFile.h"
#import "GWDSStore.h"
#import "GWLocalization.h"
#import "GWOperation.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const GWStoreName = @".DS_Store";
static NSString *const GWOriginNameCode = @"ptbN";
static NSString *const GWOriginFolderCode = @"ptbL";

NSString *const GWDiskTrashesName = @".Trashes";

/* The path of folder from the top of the disk, without the leading slash;
 * nil when it is not on the disk. */
static NSString *PathFromTop(NSString *folder, NSString *top)
{
  if ([folder isEqual:top]) {
    return @"";
  }
  NSString *prefix = [top hasSuffix:@"/"] ? top : [top stringByAppendingString:@"/"];
  return [folder hasPrefix:prefix] ? [folder substringFromIndex:[prefix length]] : nil;
}

static NSString *RealPath(NSString *path)
{
  char resolved[PATH_MAX];
  if (realpath([path fileSystemRepresentation], resolved) == NULL) {
    return nil;
  }
  return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved
                                                                     length:strlen(resolved)];
}

static BOOL MayAddTo(NSString *folder)
{
  return access([folder fileSystemRepresentation], W_OK | X_OK) == 0;
}

@implementation GWTrash {
  uid_t _user;
}

+ (instancetype)defaultTrash
{
  return [[self alloc] initWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@".Trash"]];
}

- (instancetype)initWithPath:(NSString *)path
{
  self = [super init];
  if (self != nil) {
    _path = [[path stringByStandardizingPath] copy];
  }
  return self;
}

+ (instancetype)trashOfDisk:(NSString *)disk
{
  return [self trashOfDisk:disk user:(unsigned int)getuid()];
}

+ (instancetype)trashOfDisk:(NSString *)disk user:(unsigned int)user
{
  return [[self alloc] initWithDisk:disk user:(uid_t)user];
}

- (instancetype)initWithDisk:(NSString *)disk user:(uid_t)user
{
  NSString *trashes = [disk stringByAppendingPathComponent:GWDiskTrashesName];
  self = [self
      initWithPath:[trashes
                       stringByAppendingPathComponent:[NSString
                                                          stringWithFormat:@"%lu",
                                                                           (unsigned long)user]]];
  if (self != nil) {
    _disk = [disk copy];
    _user = user;
  }
  return self;
}

/* Whether the folder found on a disk belongs to the user.  A file system
 * without owners shows one owner for everything on it. */
- (BOOL)isOwnFolder:(const struct stat *)found
{
  struct stat top;
  return S_ISDIR(found->st_mode) &&
         (found->st_uid == _user ||
          (stat([_disk fileSystemRepresentation], &top) == 0 && found->st_uid == top.st_uid));
}

- (BOOL)exists
{
  struct stat st;
  const char *path = [_path fileSystemRepresentation];
  if (_disk == nil) {
    return stat(path, &st) == 0 && S_ISDIR(st.st_mode);
  }
  return lstat(path, &st) == 0 && [self isOwnFolder:&st];
}

- (GWTrashStanding)standing
{
  if (_disk == nil) {
    return GWTrashReady;
  }
  struct stat st;
  if (lstat([_path fileSystemRepresentation], &st) == 0) {
    if (![self isOwnFolder:&st]) {
      return GWTrashUnusable;
    }
    return MayAddTo(_path) ? GWTrashReady : GWTrashNeedsAdministrator;
  }
  NSString *trashes = [_path stringByDeletingLastPathComponent];
  if (lstat([trashes fileSystemRepresentation], &st) == 0) {
    if (!S_ISDIR(st.st_mode)) {
      return GWTrashUnusable;
    }
    return MayAddTo(trashes) ? GWTrashReady : GWTrashNeedsAdministrator;
  }
  return MayAddTo(_disk) ? GWTrashReady : GWTrashNeedsAdministrator;
}

/* A failed call leaves its reason in errno. */
- (BOOL)makeOnDisk
{
  /* Every user may add a folder of their own and none may list the others'
   * or take them away.  The mode is set again because the mask of the
   * process applies to a new folder; a file system without modes refuses
   * that, and has nothing to protect. */
  const char *trashes = [[_path stringByDeletingLastPathComponent] fileSystemRepresentation];
  const char *own = [_path fileSystemRepresentation];
  const mode_t everyone = S_ISVTX | S_IWUSR | S_IXUSR | S_IWGRP | S_IXGRP | S_IWOTH | S_IXOTH;
  struct stat st;
  if (mkdir(trashes, everyone) == 0) {
    (void)chmod(trashes, everyone);
  }
  else if (errno != EEXIST) {
    return NO;
  }
  if (lstat(trashes, &st) != 0) {
    return NO;
  }
  if (!S_ISDIR(st.st_mode)) {
    errno = ENOTDIR;
    return NO;
  }
  if (mkdir(own, S_IRWXU) == 0) {
    if (_user != geteuid() && lchown(own, _user, (gid_t)-1) != 0 && errno != EPERM) {
      return NO;
    }
  }
  else if (errno != EEXIST) {
    return NO;
  }
  if (lstat(own, &st) != 0) {
    return NO;
  }
  if (![self isOwnFolder:&st]) {
    errno = EACCES;
    return NO;
  }
  return YES;
}

- (NSString *)storePath
{
  return [_path stringByAppendingPathComponent:GWStoreName];
}

- (BOOL)ensureExists:(NSError **)error
{
  if (_disk != nil) {
    if ([self makeOnDisk]) {
      return YES;
    }
    if (error != NULL) {
      *error = [NSError errorWithDomain:NSPOSIXErrorDomain
                                   code:errno
                               userInfo:@{
                                 NSLocalizedDescriptionKey : @(strerror(errno)),
                                 NSFilePathErrorKey : _path
                               }];
    }
    return NO;
  }
  BOOL isDir = NO;
  if ([[NSFileManager defaultManager] fileExistsAtPath:_path isDirectory:&isDir] && isDir) {
    return YES;
  }
  /* Private to the user: the Trash holds what they threw away. */
  return [[NSFileManager defaultManager] createDirectoryAtPath:_path
                                   withIntermediateDirectories:YES
                                                    attributes:@{ NSFilePosixPermissions : @(0700) }
                                                         error:error];
}

- (BOOL)containsPath:(NSString *)path
{
  NSString *standard = [path stringByStandardizingPath];
  return [standard isEqual:_path] || [standard hasPrefix:[_path stringByAppendingString:@"/"]];
}

- (NSString *)renameRefusalForPath:(NSString *)path
{
  return [self containsPath:path]
             ? GWLocalized(@"An item in the Trash cannot be renamed.", @"refusal of a name")
             : nil;
}

- (NSString *)freeNameForName:(NSString *)name
{
  struct stat st;
  NSString *folder = _path;
  if (lstat([[folder stringByAppendingPathComponent:name] fileSystemRepresentation], &st) != 0) {
    return name;
  }
  return GWCopyName(name, ^BOOL(NSString *candidate) {
    struct stat cst;
    return lstat([[folder stringByAppendingPathComponent:candidate] fileSystemRepresentation],
                 &cst) == 0;
  });
}

- (NSArray *)visibleNames
{
  NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:_path error:NULL];
  NSMutableArray *visible = [NSMutableArray array];
  for (NSString *name in names) {
    /* The store and the sidecars belong to other items; they are not
     * something the user threw away (S-OPS-406). */
    if ([name isEqual:GWStoreName] || [name hasPrefix:@"._"] || GWIsClassicHelperName(name)) {
      continue;
    }
    [visible addObject:name];
  }
  return [visible sortedArrayUsingSelector:@selector(compare:)];
}

/* The same names -visibleNames lists, stopping at the first: menus ask on
 * every event, and a full Trash must not be listed for that. */
- (BOOL)isEmpty
{
  DIR *directory = opendir([_path fileSystemRepresentation]);
  if (directory == NULL) {
    return YES;
  }
  BOOL empty = YES;
  struct dirent *entry;
  while (empty && (entry = readdir(directory)) != NULL) {
    const char *name = entry->d_name;
    empty = strcmp(name, ".") == 0 || strcmp(name, "..") == 0 ||
            strcmp(name, [GWStoreName UTF8String]) == 0 || strncmp(name, "._", 2) == 0 ||
            strcmp(name, ".finf") == 0 || strcmp(name, ".rsrc") == 0;
  }
  closedir(directory);
  return empty;
}

- (NSString *)originalPathForName:(NSString *)name
{
  GWDSStore *store = [GWDSStore storeAtPath:[self storePath]];
  NSString *original = [store stringForName:name code:GWOriginNameCode];
  NSString *folder = [store stringForName:name code:GWOriginFolderCode];
  if (original == nil || folder == nil) {
    return nil;
  }
  if (_disk == nil) {
    return [[@"/" stringByAppendingString:folder] stringByAppendingPathComponent:original];
  }
  /* What a disk from elsewhere says must not lead off the disk, neither by
   * the names nor through a link on it. */
  if ([[folder pathComponents] containsObject:@".."] || [original isEqual:@".."] ||
      [original rangeOfString:@"/"].location != NSNotFound) {
    return nil;
  }
  NSString *parent = [_disk stringByAppendingPathComponent:folder];
  NSString *real = RealPath(parent);
  if (real != nil && PathFromTop(real, RealPath(_disk) ?: _disk) == nil) {
    return nil;
  }
  return [parent stringByAppendingPathComponent:original];
}

/* The folder as the store names it: from the root, or from the top of the
 * disk, which another system mounts elsewhere; without the leading slash
 * and ending in a slash.  The top itself is the empty string.  nil for a
 * folder that is not on the disk. */
- (NSString *)locationOfFolder:(NSString *)folder
{
  NSString *location = @"";
  if (_disk != nil) {
    location = PathFromTop(folder, _disk)
                   ?: PathFromTop(RealPath(folder) ?: folder, RealPath(_disk) ?: _disk);
  }
  else if ([folder length] > 1) {
    location = [folder substringFromIndex:1];
  }
  return [location length] > 0 ? [location stringByAppendingString:@"/"] : location;
}

/* Drops the records of names no longer in the Trash. */
- (void)pruneStore:(GWDSStore *)store
{
  NSSet *codes = [NSSet setWithObjects:GWOriginNameCode, GWOriginFolderCode, nil];
  for (NSString *name in [store names]) {
    if ([store recordForName:name code:GWOriginNameCode] == nil &&
        [store recordForName:name code:GWOriginFolderCode] == nil) {
      continue;
    }
    struct stat st;
    NSString *path = [_path stringByAppendingPathComponent:name];
    if (lstat([path fileSystemRepresentation], &st) != 0) {
      [store removeRecordsForName:name codes:codes];
    }
  }
}

- (BOOL)saveStore:(GWDSStore *)store
{
  if ([store isEmpty]) {
    /* An empty store is no store; do not leave one behind. */
    [[NSFileManager defaultManager] removeItemAtPath:[self storePath] error:NULL];
    return YES;
  }
  return [store writeToPath:[self storePath]];
}

/* Runs a read-modify-write of the store while holding a lock on the Trash
 * folder itself, so programs trashing at the same time do not drop each
 * other's origins (Q-A-0142).  The folder is locked rather than a lock file
 * made, so nothing extra shows in the Trash; the lock goes with the
 * program if it dies. */
- (BOOL)changeStoreLocked:(BOOL (^)(void))change
{
  int folder = open([_path fileSystemRepresentation], O_RDONLY);
  if (folder >= 0) {
    flock(folder, LOCK_EX);
  }
  BOOL changed = change();
  if (folder >= 0) {
    flock(folder, LOCK_UN);
    close(folder);
  }
  return changed;
}

- (BOOL)recordOrigins:(NSDictionary *)originalPathsByName
{
  if (_keepsOriginsUnchanged) {
    return YES;
  }
  return [self changeStoreLocked:^BOOL {
    return [self writeOrigins:originalPathsByName];
  }];
}

- (BOOL)writeOrigins:(NSDictionary *)originalPathsByName
{
  /* A store that exists but cannot be read is never replaced: it may hold
   * what another program put there (S-OPS-403). */
  GWDSStore *store = [GWDSStore storeAtPath:[self storePath]];
  if (store == nil) {
    return NO;
  }
  for (NSString *name in originalPathsByName) {
    NSString *original = [originalPathsByName objectForKey:name];
    NSString *folder = [[original stringByStandardizingPath] stringByDeletingLastPathComponent];
    NSString *location = [self locationOfFolder:folder];
    if (location == nil) {
      continue;
    }
    [store setString:[original lastPathComponent] forName:name code:GWOriginNameCode];
    [store setString:location forName:name code:GWOriginFolderCode];
  }
  [self pruneStore:store];
  return [self saveStore:store];
}

- (BOOL)pruneOrigins
{
  struct stat st;
  if (_keepsOriginsUnchanged) {
    return YES;
  }
  if (lstat([[self storePath] fileSystemRepresentation], &st) != 0) {
    return YES;
  }
  return [self changeStoreLocked:^BOOL {
    GWDSStore *store = [GWDSStore storeAtPath:[self storePath]];
    if (store == nil) {
      return NO;
    }
    [self pruneStore:store];
    return [self saveStore:store];
  }];
}

- (BOOL)canPutBackNames:(NSArray *)names
{
  if ([names count] == 0) {
    return NO;
  }
  for (NSString *name in names) {
    NSString *original = [self originalPathForName:name];
    if (original == nil) {
      return NO;
    }
    BOOL isDir = NO;
    if (![[NSFileManager defaultManager]
            fileExistsAtPath:[original stringByDeletingLastPathComponent]
                 isDirectory:&isDir] ||
        !isDir) {
      return NO;
    }
    /* A broken link at the original path still takes the name. */
    struct stat st;
    if (lstat([original fileSystemRepresentation], &st) == 0) {
      return NO;
    }
  }
  return YES;
}

@end
