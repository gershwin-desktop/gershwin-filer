/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Unix calls Filer is written with, for Windows.
 *
 * Only a Windows build sees this file: LocalHeaders.make has the compiler
 * include it before every source, and puts the folder include, which holds
 * the headers Windows lacks, on the search path.  Paths are UTF-8 everywhere
 * in Filer; here they become the UTF-16 Windows wants.  A call that means
 * nothing on Windows (owners, devices, FIFOs) fails with ENOSYS or does
 * nothing, as it would on a Unix file system without the feature. */

#ifndef GWPOSIX_H
#define GWPOSIX_H

/* 64-bit offsets, and rand_s; both have to be said before any header. */
#define _FILE_OFFSET_BITS 64
#define _CRT_RAND_S
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>

#include <windows.h>

/* The component headers make a macro of a word of Objective-C.  They come
 * with other libraries' headers (libjpeg's), so they are taken in here and
 * the word is given back. */
#include <shlwapi.h>
#undef interface
/* Leftovers of 16-bit Windows that are ordinary names in Filer. */
#undef near
#undef far

#include <direct.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <io.h>
#include <limits.h>
#include <process.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif

#ifdef __cplusplus
extern "C" {
#endif

#pragma mark - Files

typedef unsigned int uid_t;
typedef unsigned int gid_t;

struct GWPosixStat {
  dev_t st_dev;
  uint64_t st_ino;
  uint32_t st_mode;
  uint32_t st_nlink;
  uid_t st_uid;
  gid_t st_gid;
  dev_t st_rdev;
  int64_t st_size;
  int64_t st_blocks; /* of 512 bytes */
  int st_blksize;
  struct timespec st_atimespec, st_mtimespec, st_ctimespec, st_birthtimespec;
};

/* The names the C library gives the seconds would be macros in its own
 * structure; in ours they are the seconds of the times above. */
#undef st_atime
#undef st_mtime
#undef st_ctime
#define st_atime st_atimespec.tv_sec
#define st_mtime st_mtimespec.tv_sec
#define st_ctime st_ctimespec.tv_sec
#define st_atim st_atimespec
#define st_mtim st_mtimespec
#define major(device) (0u)
#define minor(device) ((unsigned)(device))

int GWPosixStat(const char *path, struct GWPosixStat *st);
int GWPosixLstat(const char *path, struct GWPosixStat *st);
int GWPosixFstat(int fd, struct GWPosixStat *st);
int GWPosixFstatat(int fd, const char *name, struct GWPosixStat *st, int flags);
int GWPosixOpen(const char *path, int flags, ...);
int GWPosixOpenat(int fd, const char *name, int flags);
int GWPosixUnlink(const char *path);
int GWPosixUnlinkat(int fd, const char *name, int flags);
int GWPosixRmdir(const char *path);
int GWPosixMkdir(const char *path, int mode);
int GWPosixRename(const char *from, const char *to);
int GWPosixLink(const char *from, const char *to);
int GWPosixSymlink(const char *target, const char *path);
ssize_t GWPosixReadlink(const char *path, char *buffer, size_t size);
char *GWPosixRealpath(const char *path, char *resolved);
int GWPosixAccess(const char *path, int mode);
int GWPosixChmod(const char *path, int mode);
int GWPosixFchmod(int fd, int mode);
int GWPosixFutimens(int fd, const struct timespec times[2]);
int GWPosixUtimensat(int fd, const char *path, const struct timespec times[2], int flags);
ssize_t GWPosixPread(int fd, void *buffer, size_t size, int64_t offset);
ssize_t GWPosixPwrite(int fd, const void *buffer, size_t size, int64_t offset);
int GWPosixMkstemp(char *pattern);
char *GWPosixMkdtemp(char *pattern);
FILE *GWPosixFopen(const char *path, const char *mode);
int GWPosixFlock(int fd, int operation);
ssize_t GWPosixRead(int fd, void *buffer, size_t size);
ssize_t GWPosixWrite(int fd, const void *buffer, size_t size);
int GWPosixUnsupported(void); /* fails with ENOSYS */

/* The structure and the call have one name, as in Unix. */
#undef stat
#undef lstat
#undef fstat
#define stat GWPosixStat
#define open(...) GWPosixOpen(__VA_ARGS__)
/* Without arguments: blocks in Filer have this name too. */
#define read GWPosixRead
#define lstat(path, st) GWPosixLstat((path), (st))
#define fstat(fd, st) GWPosixFstat((fd), (st))
#define fstatat(fd, name, st, flags) GWPosixFstatat((fd), (name), (st), (flags))
#define openat(fd, name, flags) GWPosixOpenat((fd), (name), (flags))
#define unlink(path) GWPosixUnlink(path)
#define unlinkat(fd, name, flags) GWPosixUnlinkat((fd), (name), (flags))
#define rmdir(path) GWPosixRmdir(path)
#define mkdir(path, mode) GWPosixMkdir((path), (mode))
#define rename(from, to) GWPosixRename((from), (to))
#define link(from, to) GWPosixLink((from), (to))
#define symlink(target, path) GWPosixSymlink((target), (path))
#define readlink(path, buffer, size) GWPosixReadlink((path), (buffer), (size))
#define realpath(path, resolved) GWPosixRealpath((path), (resolved))
#define access(path, mode) GWPosixAccess((path), (mode))
#define chmod(path, mode) GWPosixChmod((path), (mode))
#define futimens(fd, times) GWPosixFutimens((fd), (times))
#define utimensat(fd, path, times, flags) GWPosixUtimensat((fd), (path), (times), (flags))
#define pread(fd, buffer, size, offset) GWPosixPread((fd), (buffer), (size), (offset))
#define pwrite(fd, buffer, size, offset) GWPosixPwrite((fd), (buffer), (size), (offset))
#define write(fd, buffer, size) GWPosixWrite((fd), (buffer), (size))
#define mkstemp(pattern) GWPosixMkstemp(pattern)
#define mkdtemp(pattern) GWPosixMkdtemp(pattern)
#define fopen(path, mode) GWPosixFopen((path), (mode))
#define flock(fd, operation) GWPosixFlock((fd), (operation))
#define fsync(fd) _commit(fd)
#define fdatasync(fd) _commit(fd)
#define sync() ((void)0)

/* Files have no owner Filer could give away, and one permission: whether
 * they can be written to. */
#define chown(path, uid, gid) GWPosixUnsupported()
#define lchown(path, uid, gid) GWPosixUnsupported()
#define fchown(fd, uid, gid) GWPosixUnsupported()
#define fchmod(fd, mode) GWPosixFchmod((fd), (mode))
#define fchmodat(fd, path, mode, flags) GWPosixChmod((path), (mode))
#define mkfifo(path, mode) GWPosixUnsupported()
#define mknod(path, mode, device) GWPosixUnsupported()

/* Bits the C library's own flags leave free. */
#define O_CLOEXEC _O_NOINHERIT
#define O_NONBLOCK 0x01000000
#define O_NOFOLLOW 0x02000000
#define O_DIRECTORY 0x04000000
#define AT_FDCWD (-100)
#define AT_SYMLINK_NOFOLLOW 0x100
#define AT_REMOVEDIR 0x200
#define LOCK_SH 1
#define LOCK_EX 2
#define LOCK_NB 4
#define LOCK_UN 8

#define S_IFLNK 0120000
#define S_IFSOCK 0140000
#define S_ISLNK(mode) (((mode) & S_IFMT) == S_IFLNK)
#define S_ISSOCK(mode) (((mode) & S_IFMT) == S_IFSOCK)
#define S_ISUID 04000
#define S_ISGID 02000
#define S_ISVTX 01000
#ifndef S_IRGRP
#define S_IRGRP 00040
#define S_IWGRP 00020
#define S_IXGRP 00010
#define S_IRWXG 00070
#define S_IROTH 00004
#define S_IWOTH 00002
#define S_IXOTH 00001
#define S_IRWXO 00007
#endif
#ifndef PATH_MAX
#define PATH_MAX 4096
#endif

#pragma mark - Folders

typedef struct GWPosixDirectory GWPosixDirectory;
struct GWPosixDirectoryEntry {
  uint64_t d_ino;
  char d_name[PATH_MAX];
};

GWPosixDirectory *GWPosixOpendir(const char *path);
struct GWPosixDirectoryEntry *GWPosixReaddir(GWPosixDirectory *directory);
int GWPosixClosedir(GWPosixDirectory *directory);
int GWPosixDirfd(GWPosixDirectory *directory);

#define DIR GWPosixDirectory
#define dirent GWPosixDirectoryEntry
#define opendir(path) GWPosixOpendir(path)
#define readdir(directory) GWPosixReaddir(directory)
#define closedir(directory) GWPosixClosedir(directory)
#define dirfd(directory) GWPosixDirfd(directory)

/* A walk over a folder and everything in it, as fts(3): folders come
 * before (FTS_D) and after (FTS_DP) what is in them, links are not
 * followed. */
typedef struct GWPosixTreeEntry {
  int fts_info;
  int fts_level;
  long fts_number;
  char *fts_path;
  char *fts_name;
  size_t fts_namelen;
  struct GWPosixStat *fts_statp;
  struct GWPosixTreeEntry *fts_parent;
  /* Private to the walk. */
  GWPosixDirectory *directory;
  BOOL skipped;
  struct GWPosixStat found;
} FTSENT;
typedef struct GWPosixTree FTS;

enum { FTS_PHYSICAL = 1, FTS_NOCHDIR = 2, FTS_XDEV = 4 };
enum { FTS_D = 1, FTS_DP, FTS_F, FTS_SL, FTS_NS, FTS_DNR };
enum { FTS_SKIP = 1 };

/* paths holds one folder and a NULL; order must be NULL. */
FTS *fts_open(char *const *paths, int options, void *order);
FTSENT *fts_read(FTS *walk);
int fts_set(FTS *walk, FTSENT *entry, int instruction);
int fts_close(FTS *walk);

#pragma mark - Volumes

/* What statvfs tells, with the names statfs gives the rest. */
struct GWPosixVolume {
  unsigned long f_bsize, f_frsize, f_flag, f_flags;
  uint64_t f_blocks, f_bfree, f_bavail, f_files, f_ffree;
  char f_fstypename[32];
  char f_mntonname[PATH_MAX];
  char f_mntfromname[PATH_MAX];
};

int GWPosixVolume(const char *path, struct GWPosixVolume *volume);
/* The drives, as getfsstat: their number when list is NULL, else as many
 * as fit into size bytes. */
int GWPosixVolumeList(struct GWPosixVolume *list, long size, int flags);

#define statvfs GWPosixVolume
#define statfs GWPosixVolume
#define getfsstat(list, size, flags) GWPosixVolumeList((list), (size), (flags))
#define ST_RDONLY 1
#define MNT_RDONLY 1
#define MNT_NOWAIT 2

#pragma mark - People

struct passwd {
  char *pw_name, *pw_dir, *pw_gecos, *pw_shell;
  uid_t pw_uid;
  gid_t pw_gid;
};
struct group {
  char *gr_name;
  gid_t gr_gid;
};

/* Every file belongs to the person logged in, who is not the superuser. */
enum { GWPosixOnlyUser = 1000 };
#define getuid() ((uid_t)GWPosixOnlyUser)
#define geteuid() ((uid_t)GWPosixOnlyUser)
#define getgid() ((gid_t)GWPosixOnlyUser)
#define getegid() ((gid_t)GWPosixOnlyUser)

struct passwd *getpwuid(uid_t uid);
int getpwuid_r(uid_t uid, struct passwd *entry, char *buffer, size_t size, struct passwd **found);
int getgrgid_r(gid_t gid, struct group *entry, char *buffer, size_t size, struct group **found);

#pragma mark - Processes, pipes and signals

struct GWPosixSignalAction {
  void (*sa_handler)(int);
  int sa_mask;
  int sa_flags;
};

int GWPosixPipe(int fds[2]);
int GWPosixFcntl(int fd, int command, ...);
int GWPosixKill(int pid, int number);
int GWPosixSignalAction(int number, const struct GWPosixSignalAction *action,
                        struct GWPosixSignalAction *old);
int GWPosixSetenv(const char *name, const char *value, int overwrite);
int GWPosixUnsetenv(const char *name);

#define pipe(fds) GWPosixPipe(fds)
#define fcntl(...) GWPosixFcntl(__VA_ARGS__)
#define kill(pid, number) GWPosixKill((pid), (number))
#define sigaction GWPosixSignalAction
#define sigemptyset(set) (*(set) = 0)
#define setenv(name, value, overwrite) GWPosixSetenv((name), (value), (overwrite))
#define unsetenv(name) GWPosixUnsetenv(name)

#define F_GETFD 1
#define F_SETFD 2
#define F_GETFL 3
#define F_SETFL 4
#define FD_CLOEXEC 1
#define SA_RESTART 1
#define SIGTRAP 5
#define SIGKILL 9
#define SIGPIPE 13
#define SIGHUP 1
#define SIGBUS 10
#define SIGQUIT 3
#define STDIN_FILENO 0
#define STDOUT_FILENO 1
#define STDERR_FILENO 2

/* poll for pipes: winsock's own knows only sockets.  Waiting ends within
 * a hundredth of a second of the data. */
int GWPosixPoll(struct pollfd *fds, unsigned long count, int timeout);
#define poll(fds, count, timeout) GWPosixPoll((fds), (count), (timeout))
typedef unsigned long nfds_t;

/* No program is started with fork: NSTask starts them all, and the one
 * helper Unix forks for is a matter of its superuser. */
#define fork() GWPosixUnsupported()
#define execve(path, arguments, environment) GWPosixUnsupported()
#define waitpid(pid, status, options) ((void)(status), GWPosixUnsupported())
#define WIFEXITED(status) 0
#define WEXITSTATUS(status) 0
#define WIFSIGNALED(status) 0
#define WTERMSIG(status) 0
#define _SC_OPEN_MAX 1
#define sysconf(name) (_getmaxstdio())

#pragma mark - Pattern matching

/* Windows has no fnmatch(3); the glob rules of the POSIX call are in
 * GWPosix.m.  No flags are implemented, so any flag stops the program. */
#define FNM_NOMATCH 1
int fnmatch(const char *pattern, const char *string, int flags);

#pragma mark - The computer

struct utsname {
  char machine[16];
};
int uname(struct utsname *system);

#pragma mark - Time

/* The thread library's own is not linked. */
int GWPosixMonotonicTime(struct timespec *time);
#undef CLOCK_MONOTONIC
#define CLOCK_MONOTONIC 1
#define clock_gettime(clock, time) ((void)(clock), GWPosixMonotonicTime(time))

#pragma mark - Loaded code

/* Asked only for the library path of that helper. */
typedef struct {
  const char *dli_fname;
} Dl_info;
struct dl_phdr_info {
  const char *dlpi_name;
};
#define dladdr(address, info) ((void)(address), (info)->dli_fname = NULL, 0)
#define dl_iterate_phdr(callback, data) ((void)(callback), (void)(data), 0)

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__
/* The toolkit hands out paths for the system in UTF-16; Filer passes them
 * to the calls above, which take UTF-8. */
@interface NSFileManager (GWPosix)
- (NSString *)gwStringWithUTF8Path:(const char *)path length:(NSUInteger)length;
@end
#define fileSystemRepresentation UTF8String
#define stringWithFileSystemRepresentation gwStringWithUTF8Path
#endif

#endif
