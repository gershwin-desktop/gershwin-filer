/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Written from the POSIX descriptions of the calls and the Windows API
 * reference. */

#import "GWPosix.h"
#include <winioctl.h>

/* Here the C library itself is meant. */
#undef read
#undef write

#pragma mark - Pattern matching

/* The glob rules of fnmatch(3) without flags: *, ?, bracket classes with
 * ranges and negation, and backslash escapes. */
static const char *MatchBracket(const char *p, unsigned char c, int *matched)
{
  int negate = 0;
  int found = 0;
  int first = 1;
  if (*p == '!' || *p == '^') {
    negate = 1;
    p++;
  }
  while (*p != '\0' && (*p != ']' || first)) {
    first = 0;
    unsigned char low = (unsigned char)*p;
    if (low == '\\' && p[1] != '\0') {
      p++;
      low = (unsigned char)*p;
    }
    p++;
    unsigned char high = low;
    if (*p == '-' && p[1] != '\0' && p[1] != ']') {
      p++;
      high = (unsigned char)*p;
      if (high == '\\' && p[1] != '\0') {
        p++;
        high = (unsigned char)*p;
      }
      p++;
    }
    if (c >= low && c <= high) {
      found = 1;
    }
  }
  if (*p != ']') {
    return NULL;
  }
  *matched = (found != 0) != (negate != 0);
  return p + 1;
}

static int MatchHere(const char *p, const char *s)
{
  while (*p != '\0') {
    if (*p == '*') {
      while (*p == '*') {
        p++;
      }
      if (*p == '\0') {
        return 0;
      }
      for (const char *t = s;; t++) {
        if (MatchHere(p, t) == 0) {
          return 0;
        }
        if (*t == '\0') {
          break;
        }
      }
      return FNM_NOMATCH;
    }
    if (*s == '\0') {
      return FNM_NOMATCH;
    }
    if (*p == '?') {
      p++;
      s++;
      continue;
    }
    if (*p == '[') {
      int matched = 0;
      const char *next = MatchBracket(p + 1, (unsigned char)*s, &matched);
      if (next != NULL) {
        if (!matched) {
          return FNM_NOMATCH;
        }
        p = next;
        s++;
        continue;
      }
      /* An unterminated bracket is a literal, as in the C library. */
    }
    if (*p == '\\' && p[1] != '\0') {
      p++;
    }
    if (*p != *s) {
      return FNM_NOMATCH;
    }
    p++;
    s++;
  }
  return *s == '\0' ? 0 : FNM_NOMATCH;
}

int fnmatch(const char *pattern, const char *string, int flags)
{
  if (flags != 0) {
    /* Failing here is better than matching differently from the caller's intent. */
    abort();
  }
  return MatchHere(pattern, string);
}

#pragma mark - Errors and paths

static int ErrnoOf(DWORD error)
{
  switch (error) {
    case ERROR_FILE_NOT_FOUND:
    case ERROR_PATH_NOT_FOUND:
    case ERROR_INVALID_NAME:
    case ERROR_BAD_PATHNAME:
    case ERROR_BAD_NETPATH:
    case ERROR_BAD_NET_NAME:
    case ERROR_INVALID_DRIVE:
    case ERROR_NOT_READY:
      return ENOENT;
    case ERROR_ACCESS_DENIED:
    case ERROR_PRIVILEGE_NOT_HELD:
      return EACCES;
    case ERROR_SHARING_VIOLATION:
    case ERROR_LOCK_VIOLATION:
    case ERROR_BUSY:
      return EBUSY;
    case ERROR_FILE_EXISTS:
    case ERROR_ALREADY_EXISTS:
      return EEXIST;
    case ERROR_DIR_NOT_EMPTY:
      return ENOTEMPTY;
    case ERROR_DIRECTORY:
      return ENOTDIR;
    case ERROR_NOT_SAME_DEVICE:
      return EXDEV;
    case ERROR_DISK_FULL:
    case ERROR_HANDLE_DISK_FULL:
      return ENOSPC;
    case ERROR_WRITE_PROTECT:
      return EROFS;
    case ERROR_FILENAME_EXCED_RANGE:
    case ERROR_INSUFFICIENT_BUFFER:
      return ENAMETOOLONG;
    case ERROR_TOO_MANY_OPEN_FILES:
      return EMFILE;
    case ERROR_NOT_ENOUGH_MEMORY:
    case ERROR_OUTOFMEMORY:
      return ENOMEM;
    case ERROR_CANT_RESOLVE_FILENAME:
      return ELOOP;
    case ERROR_NOT_SUPPORTED:
    case ERROR_INVALID_FUNCTION:
      return ENOTSUP;
    case ERROR_BROKEN_PIPE:
    case ERROR_NO_DATA:
      return EPIPE;
    case ERROR_INVALID_HANDLE:
      return EBADF;
    case ERROR_INVALID_PARAMETER:
      return EINVAL;
    default:
      return EIO;
  }
}

static int Fail(int code)
{
  errno = code;
  return -1;
}

static int FailWithLastError(void)
{
  return Fail(ErrnoOf(GetLastError()));
}

int GWPosixUnsupported(void)
{
  return Fail(ENOSYS);
}

/* From this length on Windows takes a path only in its literal form. */
enum { LongPath = MAX_PATH - 14 };

/* The path as Windows wants it, to be freed; NULL with errno set. */
static wchar_t *WidePath(const char *path)
{
  if (path == NULL || path[0] == '\0') {
    errno = ENOENT;
    return NULL;
  }
  int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
  wchar_t *wide = length > 0 ? malloc((size_t)length * sizeof(*wide)) : NULL;
  if (wide == NULL) {
    errno = length > 0 ? ENOMEM : EILSEQ;
    return NULL;
  }
  MultiByteToWideChar(CP_UTF8, 0, path, -1, wide, length);
  for (wchar_t *c = wide; *c != L'\0'; c++) {
    if (*c == L'/') {
      *c = L'\\';
    }
  }
  if (length < LongPath || wcsncmp(wide, L"\\\\", 2) == 0) {
    return wide;
  }
  static const wchar_t literal[] = L"\\\\?\\";
  DWORD room = GetFullPathNameW(wide, 0, NULL, NULL);
  wchar_t *full = malloc((room + 4) * sizeof(*full));
  if (full != NULL) {
    memcpy(full, literal, 4 * sizeof(*full));
    GetFullPathNameW(wide, room, full + 4, NULL);
  }
  else {
    errno = ENOMEM;
  }
  free(wide);
  return full;
}

/* Writes wide into buffer as UTF-8 with slashes; its length, or -1. */
static int NarrowPath(const wchar_t *wide, int count, char *buffer, size_t size)
{
  int length = WideCharToMultiByte(CP_UTF8, 0, wide, count, buffer, (int)size - 1, NULL, NULL);
  if (length <= 0) {
    return FailWithLastError();
  }
  buffer[length] = '\0';
  for (char *c = buffer; *c != '\0'; c++) {
    if (*c == '\\') {
      *c = '/';
    }
  }
  return length;
}

static HANDLE HandleOf(int fd)
{
  return (HANDLE)_get_osfhandle(fd);
}

/* The path of an open file or folder, without links. */
static int PathOfHandle(HANDLE handle, char *buffer, size_t size)
{
  wchar_t wide[PATH_MAX];
  DWORD length = GetFinalPathNameByHandleW(handle, wide, PATH_MAX, FILE_NAME_NORMALIZED);
  if (length == 0) {
    return FailWithLastError();
  }
  if (length >= PATH_MAX) {
    return Fail(ENAMETOOLONG);
  }
  /* The answer is in the literal form: \\?\C:\... or \\?\UNC\server\... */
  wchar_t *start = wide;
  if (wcsncmp(start, L"\\\\?\\UNC\\", 8) == 0) {
    start += 6;
    *start = L'\\';
  }
  else if (wcsncmp(start, L"\\\\?\\", 4) == 0) {
    start += 4;
  }
  return NarrowPath(start, -1, buffer, size) < 0 ? -1 : 0;
}

/* The path of name in the folder fd stands for. */
static int PathInFolder(int fd, const char *name, char *buffer, size_t size)
{
  if (fd == AT_FDCWD || name[0] == '/' || name[0] == '\\' || strchr(name, ':') != NULL) {
    return snprintf(buffer, size, "%s", name) < (int)size ? 0 : Fail(ENAMETOOLONG);
  }
  if (PathOfHandle(HandleOf(fd), buffer, size) != 0) {
    return -1;
  }
  size_t length = strlen(buffer);
  return snprintf(buffer + length, size - length, "/%s", name) < (int)(size - length)
             ? 0
             : Fail(ENAMETOOLONG);
}

/* Open to everything others do with the file meanwhile, as in Unix. */
static HANDLE OpenWide(const wchar_t *wide, DWORD access, DWORD disposition, DWORD flags)
{
  return CreateFileW(wide, access, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                     disposition, FILE_FLAG_BACKUP_SEMANTICS | flags, NULL);
}

static HANDLE OpenPath(const char *path, DWORD access, DWORD flags)
{
  wchar_t *wide = WidePath(path);
  if (wide == NULL) {
    return INVALID_HANDLE_VALUE;
  }
  HANDLE handle = OpenWide(wide, access, OPEN_EXISTING, flags);
  if (handle == INVALID_HANDLE_VALUE) {
    errno = ErrnoOf(GetLastError());
  }
  free(wide);
  return handle;
}

#pragma mark - Dates

/* Windows counts tenths of microseconds from 1601. */
static const long long UnixEpoch = 116444736000000000LL;
enum { TicksPerSecond = 10000000 };

static struct timespec TimeOf(LARGE_INTEGER ticks)
{
  long long since = ticks.QuadPart - UnixEpoch;
  long long seconds = since / TicksPerSecond;
  long long rest = since % TicksPerSecond;
  if (rest < 0) {
    rest += TicksPerSecond;
    seconds -= 1;
  }
  struct timespec time = { .tv_sec = seconds, .tv_nsec = (long)(rest * 100) };
  return time;
}

static LARGE_INTEGER TicksOf(struct timespec time)
{
  LARGE_INTEGER ticks;
  ticks.QuadPart = (long long)time.tv_sec * TicksPerSecond + time.tv_nsec / 100 + UnixEpoch;
  return ticks;
}

static int SetTimes(HANDLE handle, const struct timespec times[2])
{
  /* A zero leaves a date as it is. */
  FILE_BASIC_INFO info;
  memset(&info, 0, sizeof(info));
  info.LastAccessTime = TicksOf(times[0]);
  info.LastWriteTime = TicksOf(times[1]);
  return SetFileInformationByHandle(handle, FileBasicInfo, &info, sizeof(info))
             ? 0
             : FailWithLastError();
}

int GWPosixFutimens(int fd, const struct timespec times[2])
{
  return SetTimes(HandleOf(fd), times);
}

int GWPosixUtimensat(int fd, const char *path, const struct timespec times[2], int flags)
{
  char full[PATH_MAX];
  if (PathInFolder(fd, path, full, sizeof(full)) != 0) {
    return -1;
  }
  HANDLE handle = OpenPath(full, FILE_WRITE_ATTRIBUTES,
                           (flags & AT_SYMLINK_NOFOLLOW) ? FILE_FLAG_OPEN_REPARSE_POINT : 0);
  if (handle == INVALID_HANDLE_VALUE) {
    return -1;
  }
  int result = SetTimes(handle, times);
  CloseHandle(handle);
  return result;
}

int GWPosixMonotonicTime(struct timespec *time)
{
  LARGE_INTEGER frequency, count;
  QueryPerformanceFrequency(&frequency);
  QueryPerformanceCounter(&count);
  time->tv_sec = count.QuadPart / frequency.QuadPart;
  time->tv_nsec = (long)((count.QuadPart % frequency.QuadPart) * 1000000000LL / frequency.QuadPart);
  return 0;
}

#pragma mark - The computer

int uname(struct utsname *system)
{
  /* The native one: a program for x86-64 may run on an ARM computer. */
  SYSTEM_INFO info;
  GetNativeSystemInfo(&info);
  const char *machine = NULL;
  switch (info.wProcessorArchitecture) {
    case PROCESSOR_ARCHITECTURE_AMD64:
      machine = "x86_64";
      break;
    case PROCESSOR_ARCHITECTURE_ARM64:
      machine = "aarch64";
      break;
    default:
      errno = ENOSYS;
      return -1;
  }
  snprintf(system->machine, sizeof(system->machine), "%s", machine);
  return 0;
}

#pragma mark - What a file is

static BOOL IsLinkTag(DWORD tag)
{
  return tag == IO_REPARSE_TAG_SYMLINK || tag == IO_REPARSE_TAG_MOUNT_POINT;
}

/* Windows runs a file for its extension. */
static BOOL IsProgramName(const char *path)
{
  static const char *const extensions[] = { ".exe", ".com", ".bat", ".cmd" };
  size_t length = path != NULL ? strlen(path) : 0;
  for (size_t i = 0; length > 4 && i < sizeof(extensions) / sizeof(extensions[0]); i++) {
    if (_stricmp(path + length - 4, extensions[i]) == 0) {
      return YES;
    }
  }
  return NO;
}

static int StatHandle(HANDLE handle, const char *path, struct GWPosixStat *st)
{
  memset(st, 0, sizeof(*st));
  st->st_uid = GWPosixOnlyUser;
  st->st_gid = GWPosixOnlyUser;
  st->st_blksize = 4096;
  st->st_nlink = 1;
  DWORD type = GetFileType(handle);
  if (type != FILE_TYPE_DISK) {
    st->st_mode = (type == FILE_TYPE_PIPE ? S_IFIFO : S_IFCHR) | 0600;
    return 0;
  }
  BY_HANDLE_FILE_INFORMATION info;
  FILE_BASIC_INFO basic;
  FILE_STANDARD_INFO standard;
  if (!GetFileInformationByHandle(handle, &info) ||
      !GetFileInformationByHandleEx(handle, FileBasicInfo, &basic, sizeof(basic)) ||
      !GetFileInformationByHandleEx(handle, FileStandardInfo, &standard, sizeof(standard))) {
    return FailWithLastError();
  }
  FILE_ATTRIBUTE_TAG_INFO tag = { 0, 0 };
  if (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) {
    (void)GetFileInformationByHandleEx(handle, FileAttributeTagInfo, &tag, sizeof(tag));
  }
  BOOL folder = (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
  BOOL readOnly = !folder && (info.dwFileAttributes & FILE_ATTRIBUTE_READONLY) != 0;
  st->st_dev = info.dwVolumeSerialNumber;
  st->st_ino = ((uint64_t)info.nFileIndexHigh << 32) | info.nFileIndexLow;
  st->st_nlink = info.nNumberOfLinks;
  st->st_size = folder ? 0 : standard.EndOfFile.QuadPart;
  st->st_blocks = standard.AllocationSize.QuadPart / 512;
  st->st_atimespec = TimeOf(basic.LastAccessTime);
  st->st_mtimespec = TimeOf(basic.LastWriteTime);
  st->st_ctimespec = TimeOf(basic.ChangeTime);
  st->st_birthtimespec = TimeOf(basic.CreationTime);
  if (IsLinkTag(tag.ReparseTag)) {
    st->st_mode = S_IFLNK | 0777;
  }
  else if (folder) {
    st->st_mode = S_IFDIR | 0755;
  }
  else {
    st->st_mode = S_IFREG | (readOnly ? 0444 : 0644) | (IsProgramName(path) ? 0111 : 0);
  }
  return 0;
}

static int StatPath(const char *path, struct GWPosixStat *st, DWORD flags)
{
  HANDLE handle = OpenPath(path, FILE_READ_ATTRIBUTES, flags);
  if (handle == INVALID_HANDLE_VALUE) {
    return -1;
  }
  int result = StatHandle(handle, path, st);
  CloseHandle(handle);
  return result;
}

int GWPosixStat(const char *path, struct GWPosixStat *st)
{
  return StatPath(path, st, 0);
}

int GWPosixLstat(const char *path, struct GWPosixStat *st)
{
  return StatPath(path, st, FILE_FLAG_OPEN_REPARSE_POINT);
}

int GWPosixFstat(int fd, struct GWPosixStat *st)
{
  HANDLE handle = HandleOf(fd);
  if (handle == INVALID_HANDLE_VALUE) {
    return Fail(EBADF);
  }
  char path[PATH_MAX];
  BOOL named = GetFileType(handle) == FILE_TYPE_DISK && PathOfHandle(handle, path, PATH_MAX) == 0;
  return StatHandle(handle, named ? path : NULL, st);
}

int GWPosixFstatat(int fd, const char *name, struct GWPosixStat *st, int flags)
{
  char path[PATH_MAX];
  if (PathInFolder(fd, name, path, sizeof(path)) != 0) {
    return -1;
  }
  return StatPath(path, st, (flags & AT_SYMLINK_NOFOLLOW) ? FILE_FLAG_OPEN_REPARSE_POINT : 0);
}

/* Whether the system would let the user do that is answered by asking for
 * it: the file is opened, and nothing is done with it. */
int GWPosixAccess(const char *path, int mode)
{
  struct GWPosixStat st;
  if (GWPosixStat(path, &st) != 0) {
    return -1;
  }
  BOOL folder = S_ISDIR(st.st_mode);
  if (!folder && (mode & X_OK) && !(st.st_mode & 0100)) {
    return Fail(EACCES);
  }
  DWORD access = 0;
  if (mode & R_OK) {
    access |= folder ? FILE_LIST_DIRECTORY : FILE_READ_DATA;
  }
  if (mode & W_OK) {
    access |= folder ? (FILE_ADD_FILE | FILE_ADD_SUBDIRECTORY) : FILE_WRITE_DATA;
  }
  if (mode & X_OK) {
    access |= folder ? FILE_TRAVERSE : FILE_EXECUTE;
  }
  if (access == 0) {
    return 0;
  }
  HANDLE handle = OpenPath(path, access, 0);
  if (handle == INVALID_HANDLE_VALUE) {
    /* In use by another program, but allowed. */
    return errno == EBUSY ? 0 : -1;
  }
  CloseHandle(handle);
  return 0;
}

#pragma mark - Permissions

static int SetWritable(HANDLE handle, BOOL writable)
{
  FILE_BASIC_INFO info;
  if (!GetFileInformationByHandleEx(handle, FileBasicInfo, &info, sizeof(info))) {
    return FailWithLastError();
  }
  /* On a folder the attribute says something else to Windows. */
  if (info.FileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
    return 0;
  }
  DWORD attributes = writable ? info.FileAttributes & ~(DWORD)FILE_ATTRIBUTE_READONLY
                              : info.FileAttributes | FILE_ATTRIBUTE_READONLY;
  if (attributes == info.FileAttributes) {
    return 0;
  }
  memset(&info, 0, sizeof(info));
  /* A zero would leave the attributes as they are. */
  info.FileAttributes = attributes != 0 ? attributes : FILE_ATTRIBUTE_NORMAL;
  return SetFileInformationByHandle(handle, FileBasicInfo, &info, sizeof(info))
             ? 0
             : FailWithLastError();
}

int GWPosixFchmod(int fd, int mode)
{
  return SetWritable(HandleOf(fd), (mode & 0200) != 0);
}

int GWPosixChmod(const char *path, int mode)
{
  HANDLE handle = OpenPath(path, FILE_READ_ATTRIBUTES | FILE_WRITE_ATTRIBUTES, 0);
  if (handle == INVALID_HANDLE_VALUE) {
    return -1;
  }
  int result = SetWritable(handle, (mode & 0200) != 0);
  CloseHandle(handle);
  return result;
}

#pragma mark - Opening, reading and writing

int GWPosixOpen(const char *path, int flags, ...)
{
  BOOL reads = (flags & (O_WRONLY | O_RDWR)) != O_WRONLY;
  BOOL writes = (flags & (O_WRONLY | O_RDWR)) != 0;
  DWORD access = (reads ? GENERIC_READ : 0) | FILE_READ_ATTRIBUTES;
  if (writes) {
    access |= (flags & O_APPEND) ? FILE_APPEND_DATA | SYNCHRONIZE : GENERIC_WRITE;
  }
  DWORD disposition = OPEN_EXISTING;
  if (flags & O_CREAT) {
    disposition = (flags & O_EXCL) ? CREATE_NEW : OPEN_ALWAYS;
  }
  wchar_t *wide = WidePath(path);
  if (wide == NULL) {
    return -1;
  }
  DWORD found = GetFileAttributesW(wide);
  BOOL folder = found != INVALID_FILE_ATTRIBUTES && (found & FILE_ATTRIBUTE_DIRECTORY);
  int problem = 0;
  if (folder && writes) {
    problem = (flags & O_EXCL) ? EEXIST : EISDIR;
  }
  else if (found != INVALID_FILE_ATTRIBUTES && !folder && (flags & O_DIRECTORY)) {
    problem = ENOTDIR;
  }
  DWORD extra = (flags & O_NOFOLLOW) ? FILE_FLAG_OPEN_REPARSE_POINT : 0;
  HANDLE handle = INVALID_HANDLE_VALUE;
  if (problem == 0) {
    /* The dates are set through the same descriptor, where Windows lets us. */
    handle = OpenWide(wide, access | FILE_WRITE_ATTRIBUTES, disposition, extra);
    if (handle == INVALID_HANDLE_VALUE && GetLastError() == ERROR_ACCESS_DENIED) {
      handle = OpenWide(wide, access, disposition, extra);
    }
    if (handle == INVALID_HANDLE_VALUE) {
      problem = ErrnoOf(GetLastError());
    }
  }
  free(wide);
  if (problem != 0) {
    return Fail(problem);
  }
  FILE_ATTRIBUTE_TAG_INFO tag;
  if ((flags & O_NOFOLLOW) &&
      GetFileInformationByHandleEx(handle, FileAttributeTagInfo, &tag, sizeof(tag)) &&
      (tag.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) && IsLinkTag(tag.ReparseTag)) {
    CloseHandle(handle);
    return Fail(ELOOP);
  }
  if (writes && (flags & O_TRUNC) && !SetEndOfFile(handle)) {
    problem = ErrnoOf(GetLastError());
    CloseHandle(handle);
    return Fail(problem);
  }
  int fd = _open_osfhandle((intptr_t)handle, _O_BINARY | _O_NOINHERIT | (flags & _O_APPEND));
  if (fd < 0) {
    CloseHandle(handle);
  }
  return fd;
}

int GWPosixOpenat(int fd, const char *name, int flags)
{
  char path[PATH_MAX];
  return PathInFolder(fd, name, path, sizeof(path)) == 0 ? GWPosixOpen(path, flags) : -1;
}

FILE *GWPosixFopen(const char *path, const char *mode)
{
  wchar_t *wide = WidePath(path);
  if (wide == NULL) {
    return NULL;
  }
  /* Nothing in Filer wants line ends changed. */
  wchar_t wideMode[8];
  _snwprintf(wideMode, 8, L"%hs%ls", mode, strchr(mode, 'b') != NULL ? L"" : L"b");
  wideMode[7] = L'\0';
  FILE *file = _wfopen(wide, wideMode);
  free(wide);
  return file;
}

static BOOL IsPipe(HANDLE handle)
{
  return GetFileType(handle) == FILE_TYPE_PIPE;
}

static BOOL PipeDoesNotWait(HANDLE handle)
{
  DWORD state = 0;
  return IsPipe(handle) && GetNamedPipeHandleStateW(handle, &state, NULL, NULL, NULL, NULL, 0) &&
         (state & PIPE_NOWAIT);
}

ssize_t GWPosixRead(int fd, void *buffer, size_t size)
{
  HANDLE handle = HandleOf(fd);
  DWORD available = 0;
  if (PipeDoesNotWait(handle) && PeekNamedPipe(handle, NULL, 0, NULL, &available, NULL) &&
      available == 0) {
    return Fail(EAGAIN);
  }
  return _read(fd, buffer, (unsigned)MIN(size, (size_t)INT_MAX));
}

ssize_t GWPosixWrite(int fd, const void *buffer, size_t size)
{
  int written = _write(fd, buffer, (unsigned)MIN(size, (size_t)INT_MAX));
  /* What the C library makes of a full pipe that took nothing. */
  if (written <= 0 && size > 0 && errno == ENOSPC && PipeDoesNotWait(HandleOf(fd))) {
    return Fail(EAGAIN);
  }
  return written;
}

/* Reads or writes at offset and leaves the position of the file alone. */
static ssize_t TransferAt(int fd, void *into, const void *from, size_t size, int64_t offset)
{
  int64_t position = _lseeki64(fd, 0, SEEK_CUR);
  if (position < 0) {
    return -1;
  }
  OVERLAPPED place;
  memset(&place, 0, sizeof(place));
  place.Offset = (DWORD)offset;
  place.OffsetHigh = (DWORD)(offset >> 32);
  DWORD count = 0;
  DWORD wanted = (DWORD)MIN(size, (size_t)INT_MAX);
  BOOL done = into != NULL ? ReadFile(HandleOf(fd), into, wanted, &count, &place)
                           : WriteFile(HandleOf(fd), from, wanted, &count, &place);
  DWORD error = done ? ERROR_SUCCESS : GetLastError();
  (void)_lseeki64(fd, position, SEEK_SET);
  if (error == ERROR_HANDLE_EOF) {
    return 0;
  }
  return error == ERROR_SUCCESS ? (ssize_t)count : Fail(ErrnoOf(error));
}

ssize_t GWPosixPread(int fd, void *buffer, size_t size, int64_t offset)
{
  return TransferAt(fd, buffer, NULL, size, offset);
}

ssize_t GWPosixPwrite(int fd, const void *buffer, size_t size, int64_t offset)
{
  return TransferAt(fd, NULL, buffer, size, offset);
}

/* Windows keeps others from reading what is locked; a byte no file has
 * makes the lock the mere agreement it is in Unix. */
int GWPosixFlock(int fd, int operation)
{
  OVERLAPPED place;
  memset(&place, 0, sizeof(place));
  place.OffsetHigh = 0x7fffffff;
  HANDLE handle = HandleOf(fd);
  if (operation & LOCK_UN) {
    return UnlockFileEx(handle, 0, 1, 0, &place) ? 0 : FailWithLastError();
  }
  DWORD flags = ((operation & LOCK_EX) ? LOCKFILE_EXCLUSIVE_LOCK : 0) |
                ((operation & LOCK_NB) ? LOCKFILE_FAIL_IMMEDIATELY : 0);
  if (LockFileEx(handle, flags, 0, 1, 0, &place)) {
    return 0;
  }
  DWORD error = GetLastError();
  return Fail(error == ERROR_LOCK_VIOLATION || error == ERROR_IO_PENDING ? EAGAIN : ErrnoOf(error));
}

#pragma mark - Making, moving and removing

/* A file marked read-only can be removed and replaced in Unix. */
static void MakeRemovable(const wchar_t *wide)
{
  DWORD attributes = GetFileAttributesW(wide);
  if (attributes != INVALID_FILE_ATTRIBUTES && (attributes & FILE_ATTRIBUTE_READONLY)) {
    SetFileAttributesW(wide, attributes & ~(DWORD)FILE_ATTRIBUTE_READONLY);
  }
}

int GWPosixUnlink(const char *path)
{
  struct GWPosixStat st;
  if (GWPosixLstat(path, &st) != 0) {
    return -1;
  }
  if (S_ISDIR(st.st_mode)) {
    return Fail(EISDIR);
  }
  wchar_t *wide = WidePath(path);
  if (wide == NULL) {
    return -1;
  }
  MakeRemovable(wide);
  DWORD attributes = GetFileAttributesW(wide);
  /* A link to a folder is a kind of folder to Windows. */
  BOOL done = attributes != INVALID_FILE_ATTRIBUTES && (attributes & FILE_ATTRIBUTE_DIRECTORY)
                  ? RemoveDirectoryW(wide)
                  : DeleteFileW(wide);
  int result = done ? 0 : FailWithLastError();
  free(wide);
  return result;
}

int GWPosixRmdir(const char *path)
{
  struct GWPosixStat st;
  if (GWPosixLstat(path, &st) != 0) {
    return -1;
  }
  if (!S_ISDIR(st.st_mode)) {
    return Fail(ENOTDIR);
  }
  wchar_t *wide = WidePath(path);
  if (wide == NULL) {
    return -1;
  }
  MakeRemovable(wide);
  int result = RemoveDirectoryW(wide) ? 0 : FailWithLastError();
  free(wide);
  return result;
}

int GWPosixUnlinkat(int fd, const char *name, int flags)
{
  char path[PATH_MAX];
  if (PathInFolder(fd, name, path, sizeof(path)) != 0) {
    return -1;
  }
  return (flags & AT_REMOVEDIR) ? GWPosixRmdir(path) : GWPosixUnlink(path);
}

int GWPosixMkdir(const char *path, int mode)
{
  (void)mode;
  wchar_t *wide = WidePath(path);
  if (wide == NULL) {
    return -1;
  }
  int result = CreateDirectoryW(wide, NULL) ? 0 : FailWithLastError();
  free(wide);
  return result;
}

int GWPosixRename(const char *from, const char *to)
{
  wchar_t *wideFrom = WidePath(from);
  wchar_t *wideTo = WidePath(to);
  int result = -1;
  if (wideFrom != NULL && wideTo != NULL) {
    result = MoveFileExW(wideFrom, wideTo, MOVEFILE_REPLACE_EXISTING) ? 0 : FailWithLastError();
  }
  free(wideFrom);
  free(wideTo);
  return result;
}

int GWPosixLink(const char *from, const char *to)
{
  wchar_t *wideFrom = WidePath(from);
  wchar_t *wideTo = WidePath(to);
  int result = -1;
  if (wideFrom != NULL && wideTo != NULL) {
    result = CreateHardLinkW(wideTo, wideFrom, NULL) ? 0 : FailWithLastError();
  }
  free(wideFrom);
  free(wideTo);
  return result;
}

/* Windows wants to know whether a link leads to a folder. */
static BOOL LeadsToFolder(const char *target, const char *path)
{
  char full[PATH_MAX];
  const char *slash = strrchr(path, '/');
  BOOL relative = target[0] != '/' && target[0] != '\\' && strchr(target, ':') == NULL;
  struct GWPosixStat st;
  if (!relative || slash == NULL) {
    return GWPosixStat(target, &st) == 0 && S_ISDIR(st.st_mode);
  }
  int length = snprintf(full, sizeof(full), "%.*s/%s", (int)(slash - path), path, target);
  return length < (int)sizeof(full) && GWPosixStat(full, &st) == 0 && S_ISDIR(st.st_mode);
}

int GWPosixSymlink(const char *target, const char *path)
{
  wchar_t *wideTarget = WidePath(target);
  wchar_t *widePath = WidePath(path);
  int result = -1;
  if (wideTarget != NULL && widePath != NULL) {
    DWORD flags = SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE |
                  (LeadsToFolder(target, path) ? SYMBOLIC_LINK_FLAG_DIRECTORY : 0);
    result = CreateSymbolicLinkW(widePath, wideTarget, flags) ? 0 : FailWithLastError();
  }
  free(wideTarget);
  free(widePath);
  return result;
}

/* The answer of FSCTL_GET_REPARSE_POINT, which only the headers for
 * drivers declare: names in UTF-16, their places counted in bytes from the
 * end of the fixed part. */
typedef struct {
  DWORD tag;
  WORD length;
  WORD reserved;
  WORD substituteOffset, substituteLength;
  WORD printOffset, printLength;
} LinkHeader;

ssize_t GWPosixReadlink(const char *path, char *buffer, size_t size)
{
  HANDLE handle = OpenPath(path, FILE_READ_ATTRIBUTES, FILE_FLAG_OPEN_REPARSE_POINT);
  if (handle == INVALID_HANDLE_VALUE) {
    return -1;
  }
  union {
    LinkHeader header;
    BYTE bytes[MAXIMUM_REPARSE_DATA_BUFFER_SIZE];
  } data;
  DWORD got = 0;
  BOOL done =
      DeviceIoControl(handle, FSCTL_GET_REPARSE_POINT, NULL, 0, &data, sizeof(data), &got, NULL);
  CloseHandle(handle);
  if (!done || !IsLinkTag(data.header.tag)) {
    return Fail(EINVAL);
  }
  /* A symbolic link has a word of flags more than a mount point. */
  size_t start = sizeof(LinkHeader) + (data.header.tag == IO_REPARSE_TAG_SYMLINK ? 4 : 0);
  BOOL printed = data.header.printLength > 0;
  size_t offset = start + (printed ? data.header.printOffset : data.header.substituteOffset);
  size_t length = printed ? data.header.printLength : data.header.substituteLength;
  if (length == 0 || offset + length > got) {
    return Fail(EINVAL);
  }
  char target[PATH_MAX];
  int count = NarrowPath((const wchar_t *)(const void *)(data.bytes + offset),
                         (int)(length / sizeof(wchar_t)), target, sizeof(target));
  if (count < 0) {
    return -1;
  }
  size_t copied = MIN((size_t)count, size);
  memcpy(buffer, target, copied);
  return (ssize_t)copied;
}

char *GWPosixRealpath(const char *path, char *resolved)
{
  HANDLE handle = OpenPath(path, FILE_READ_ATTRIBUTES, 0);
  if (handle == INVALID_HANDLE_VALUE) {
    return NULL;
  }
  char *result = resolved != NULL ? resolved : malloc(PATH_MAX);
  if (result != NULL && PathOfHandle(handle, result, PATH_MAX) != 0) {
    if (resolved == NULL) {
      free(result);
    }
    result = NULL;
  }
  CloseHandle(handle);
  return result;
}

/* Fills the X's at the end of pattern and has make try the name, until one
 * was free. */
static int MakeUnique(char *pattern, int (*make)(const char *path))
{
  static const char letters[] = "abcdefghijklmnopqrstuvwxyz0123456789";
  size_t length = strlen(pattern);
  if (length < 6 || strcmp(pattern + length - 6, "XXXXXX") != 0) {
    return Fail(EINVAL);
  }
  for (int attempt = 0; attempt < 100; attempt++) {
    for (size_t i = length - 6; i < length; i++) {
      unsigned int number = 0;
      rand_s(&number);
      pattern[i] = letters[number % (sizeof(letters) - 1)];
    }
    int result = make(pattern);
    if (result >= 0 || errno != EEXIST) {
      return result;
    }
  }
  return Fail(EEXIST);
}

static int MakeFile(const char *path)
{
  return GWPosixOpen(path, O_RDWR | O_CREAT | O_EXCL, 0600);
}

static int MakeFolder(const char *path)
{
  return GWPosixMkdir(path, 0700);
}

int GWPosixMkstemp(char *pattern)
{
  return MakeUnique(pattern, MakeFile);
}

char *GWPosixMkdtemp(char *pattern)
{
  return MakeUnique(pattern, MakeFolder) == 0 ? pattern : NULL;
}

#pragma mark - Folders

struct GWPosixDirectory {
  HANDLE search;
  WIN32_FIND_DATAW found;
  BOOL hasFound; /* found is still to be handed out */
  int fd;        /* the folder itself, for dirfd */
  struct GWPosixDirectoryEntry entry;
};

GWPosixDirectory *GWPosixOpendir(const char *path)
{
  int fd = GWPosixOpen(path, O_RDONLY | O_DIRECTORY);
  if (fd < 0) {
    return NULL;
  }
  char pattern[PATH_MAX];
  GWPosixDirectory *directory = calloc(1, sizeof(*directory));
  wchar_t *wide = NULL;
  if (directory != NULL && PathInFolder(fd, "*", pattern, sizeof(pattern)) == 0) {
    wide = WidePath(pattern);
  }
  if (wide == NULL) {
    int code = directory != NULL ? errno : ENOMEM;
    free(directory);
    _close(fd);
    errno = code;
    return NULL;
  }
  directory->fd = fd;
  directory->search = FindFirstFileExW(wide, FindExInfoBasic, &directory->found,
                                       FindExSearchNameMatch, NULL, FIND_FIRST_EX_LARGE_FETCH);
  directory->hasFound = directory->search != INVALID_HANDLE_VALUE;
  DWORD error = directory->hasFound ? ERROR_SUCCESS : GetLastError();
  free(wide);
  /* An empty root has not even the entries for itself and its parent. */
  if (error != ERROR_SUCCESS && error != ERROR_FILE_NOT_FOUND) {
    GWPosixClosedir(directory);
    errno = ErrnoOf(error);
    return NULL;
  }
  return directory;
}

struct GWPosixDirectoryEntry *GWPosixReaddir(GWPosixDirectory *directory)
{
  if (directory->search == INVALID_HANDLE_VALUE) {
    return NULL;
  }
  if (!directory->hasFound && !FindNextFileW(directory->search, &directory->found)) {
    DWORD error = GetLastError();
    if (error != ERROR_NO_MORE_FILES) {
      errno = ErrnoOf(error);
    }
    return NULL;
  }
  directory->hasFound = NO;
  if (NarrowPath(directory->found.cFileName, -1, directory->entry.d_name, PATH_MAX) < 0) {
    return NULL;
  }
  return &directory->entry;
}

int GWPosixClosedir(GWPosixDirectory *directory)
{
  if (directory->search != INVALID_HANDLE_VALUE) {
    FindClose(directory->search);
  }
  _close(directory->fd);
  free(directory);
  return 0;
}

int GWPosixDirfd(GWPosixDirectory *directory)
{
  return directory->fd;
}

#pragma mark - Walks

struct GWPosixTree {
  FTSENT *current; /* the entry handed out last */
  int options;
  dev_t device;
};

static FTSENT *NewEntry(FTSENT *parent, const char *name)
{
  FTSENT *entry = calloc(1, sizeof(*entry));
  size_t room = (parent != NULL ? strlen(parent->fts_path) + 1 : 0) + strlen(name) + 1;
  char *path = malloc(room);
  if (entry == NULL || path == NULL) {
    free(entry);
    free(path);
    return NULL;
  }
  size_t before = 0;
  if (parent != NULL) {
    before = (size_t)snprintf(path, room, "%s/", parent->fts_path);
  }
  snprintf(path + before, room - before, "%s", name);
  entry->fts_path = path;
  entry->fts_name = path + before;
  entry->fts_namelen = strlen(name);
  entry->fts_parent = parent;
  entry->fts_level = parent != NULL ? parent->fts_level + 1 : 0;
  entry->fts_statp = &entry->found;
  if (GWPosixLstat(path, &entry->found) != 0) {
    entry->fts_info = FTS_NS;
  }
  else if (S_ISDIR(entry->found.st_mode)) {
    entry->fts_info = FTS_D;
  }
  else {
    entry->fts_info = S_ISLNK(entry->found.st_mode) ? FTS_SL : FTS_F;
  }
  return entry;
}

static void FreeEntry(FTSENT *entry)
{
  if (entry->directory != NULL) {
    GWPosixClosedir(entry->directory);
  }
  free(entry->fts_path);
  free(entry);
}

FTS *fts_open(char *const *paths, int options, void *order)
{
  (void)order;
  FTS *walk = calloc(1, sizeof(*walk));
  FTSENT *root = walk != NULL ? NewEntry(NULL, paths[0]) : NULL;
  if (root == NULL) {
    free(walk);
    errno = ENOMEM;
    return NULL;
  }
  walk->options = options;
  walk->device = root->found.st_dev;
  /* The first read hands the root itself out; until then it is marked. */
  root->fts_number = -1;
  walk->current = root;
  return walk;
}

/* The next entry of the open folder, or NULL when there is none. */
static FTSENT *NextIn(FTSENT *folder)
{
  struct GWPosixDirectoryEntry *found;
  while ((found = GWPosixReaddir(folder->directory)) != NULL) {
    if (strcmp(found->d_name, ".") != 0 && strcmp(found->d_name, "..") != 0) {
      return NewEntry(folder, found->d_name);
    }
  }
  return NULL;
}

FTSENT *fts_read(FTS *walk)
{
  FTSENT *last = walk->current;
  if (last == NULL) {
    return NULL;
  }
  if (last->fts_number == -1 && last->fts_level == 0) {
    last->fts_number = 0;
    return last;
  }
  FTSENT *folder = last->fts_parent;
  if (last->fts_info == FTS_D) {
    BOOL foreign = (walk->options & FTS_XDEV) && last->found.st_dev != walk->device;
    if (!last->skipped && !foreign) {
      last->directory = GWPosixOpendir(last->fts_path);
    }
    if (last->directory == NULL) {
      last->fts_info = FTS_DP;
      return last;
    }
    folder = last;
  }
  else {
    FreeEntry(last);
    walk->current = folder;
    if (folder == NULL) {
      return NULL;
    }
  }
  FTSENT *next = NextIn(folder);
  if (next == NULL) {
    folder->fts_info = FTS_DP;
    next = folder;
  }
  walk->current = next;
  return next;
}

int fts_set(FTS *walk, FTSENT *entry, int instruction)
{
  (void)walk;
  if (instruction != FTS_SKIP) {
    return Fail(EINVAL);
  }
  entry->skipped = YES;
  return 0;
}

int fts_close(FTS *walk)
{
  while (walk->current != NULL) {
    FTSENT *parent = walk->current->fts_parent;
    FreeEntry(walk->current);
    walk->current = parent;
  }
  free(walk);
  return 0;
}

#pragma mark - Volumes

/* The names Filer knows the file systems by. */
static void NameFileSystem(const wchar_t *system, char *name, size_t size)
{
  if (_wcsicmp(system, L"FAT") == 0 || _wcsicmp(system, L"FAT32") == 0) {
    snprintf(name, size, "vfat");
    return;
  }
  size_t i = 0;
  for (; system[i] != L'\0' && i + 1 < size; i++) {
    name[i] = (char)towlower(system[i]);
  }
  name[i] = '\0';
}

/* root is the root folder of the volume, with its last backslash. */
static int DescribeVolume(const wchar_t *root, struct GWPosixVolume *volume)
{
  memset(volume, 0, sizeof(*volume));
  if (NarrowPath(root, -1, volume->f_mntonname, sizeof(volume->f_mntonname)) < 0) {
    return -1;
  }
  size_t length = strlen(volume->f_mntonname);
  /* "C:" alone would be the current folder of the drive. */
  if (length > 3 && volume->f_mntonname[length - 1] == '/') {
    volume->f_mntonname[length - 1] = '\0';
  }
  snprintf(volume->f_mntfromname, sizeof(volume->f_mntfromname), "%s", volume->f_mntonname);
  if (GetDriveTypeW(root) == DRIVE_REMOTE) {
    snprintf(volume->f_fstypename, sizeof(volume->f_fstypename), "smbfs");
    return 0;
  }
  wchar_t system[MAX_PATH] = L"";
  DWORD flags = 0;
  if (!GetVolumeInformationW(root, NULL, 0, NULL, NULL, &flags, system, MAX_PATH)) {
    return FailWithLastError();
  }
  NameFileSystem(system, volume->f_fstypename, sizeof(volume->f_fstypename));
  if (flags & FILE_READ_ONLY_VOLUME) {
    volume->f_flag = ST_RDONLY;
    volume->f_flags = MNT_RDONLY;
  }
  return 0;
}

int GWPosixVolume(const char *path, struct GWPosixVolume *volume)
{
  wchar_t *wide = WidePath(path);
  if (wide == NULL) {
    return -1;
  }
  wchar_t root[PATH_MAX];
  ULARGE_INTEGER available, total, unused;
  int result = -1;
  if (!GetVolumePathNameW(wide, root, PATH_MAX) ||
      !GetDiskFreeSpaceExW(root, &available, &total, &unused)) {
    FailWithLastError();
  }
  else if (DescribeVolume(root, volume) == 0) {
    volume->f_bsize = volume->f_frsize = 4096;
    volume->f_blocks = total.QuadPart / volume->f_frsize;
    volume->f_bfree = unused.QuadPart / volume->f_frsize;
    volume->f_bavail = available.QuadPart / volume->f_frsize;
    result = 0;
  }
  free(wide);
  return result;
}

int GWPosixVolumeList(struct GWPosixVolume *list, long size, int flags)
{
  (void)flags;
  DWORD drives = GetLogicalDrives();
  long room = size / (long)sizeof(*list);
  int count = 0;
  DWORD mode = 0;
  /* A drive without a disk must not put a question on the screen. */
  SetThreadErrorMode(SEM_FAILCRITICALERRORS, &mode);
  for (int letter = 0; letter < 26; letter++) {
    if (!(drives & (1u << letter))) {
      continue;
    }
    if (list == NULL) {
      count++;
      continue;
    }
    wchar_t root[] = L"A:\\";
    root[0] = (wchar_t)(L'A' + letter);
    if (count < room && DescribeVolume(root, &list[count]) == 0) {
      count++;
    }
  }
  SetThreadErrorMode(mode, NULL);
  return count;
}

#pragma mark - People

int getpwuid_r(uid_t uid, struct passwd *entry, char *buffer, size_t size, struct passwd **found)
{
  *found = NULL;
  wchar_t name[256];
  DWORD length = 256;
  if (uid != GWPosixOnlyUser || !GetUserNameW(name, &length)) {
    return 0;
  }
  if (NarrowPath(name, -1, buffer, size) < 0) {
    return ERANGE;
  }
  static char nothing[] = "";
  entry->pw_name = entry->pw_gecos = buffer;
  entry->pw_dir = entry->pw_shell = nothing;
  entry->pw_uid = entry->pw_gid = GWPosixOnlyUser;
  *found = entry;
  return 0;
}

struct passwd *getpwuid(uid_t uid)
{
  static __thread struct passwd entry;
  static __thread char buffer[1024];
  struct passwd *found = NULL;
  return getpwuid_r(uid, &entry, buffer, sizeof(buffer), &found) == 0 ? found : NULL;
}

/* Windows files have a group only for Unix subsystems. */
int getgrgid_r(gid_t gid, struct group *entry, char *buffer, size_t size, struct group **found)
{
  (void)gid;
  (void)entry;
  (void)buffer;
  (void)size;
  *found = NULL;
  return 0;
}

#pragma mark - Processes, pipes and signals

int GWPosixPipe(int fds[2])
{
  return _pipe(fds, 65536, _O_BINARY | _O_NOINHERIT);
}

int GWPosixFcntl(int fd, int command, ...)
{
  HANDLE handle = HandleOf(fd);
  if (handle == INVALID_HANDLE_VALUE) {
    return Fail(EBADF);
  }
  va_list rest;
  va_start(rest, command);
  int value = command == F_SETFD || command == F_SETFL ? va_arg(rest, int) : 0;
  va_end(rest);
  DWORD flags = 0;
  DWORD state = (value & O_NONBLOCK) ? PIPE_NOWAIT : PIPE_WAIT;
  switch (command) {
    case F_GETFD:
      return GetHandleInformation(handle, &flags) && (flags & HANDLE_FLAG_INHERIT) ? 0 : FD_CLOEXEC;
    case F_SETFD:
      return SetHandleInformation(handle, HANDLE_FLAG_INHERIT,
                                  (value & FD_CLOEXEC) ? 0 : HANDLE_FLAG_INHERIT)
                 ? 0
                 : FailWithLastError();
    case F_GETFL:
      return PipeDoesNotWait(handle) ? O_NONBLOCK : 0;
    case F_SETFL:
      /* Only a pipe can keep its reader waiting. */
      return !IsPipe(handle) || SetNamedPipeHandleState(handle, &state, NULL, NULL)
                 ? 0
                 : FailWithLastError();
    default:
      return Fail(EINVAL);
  }
}

int GWPosixPoll(struct pollfd *fds, unsigned long count, int timeout)
{
  ULONGLONG deadline = GetTickCount64() + (timeout > 0 ? (ULONGLONG)timeout : 0);
  for (;;) {
    int ready = 0;
    for (unsigned long i = 0; i < count; i++) {
      int fd = (int)fds[i].fd;
      fds[i].revents = 0;
      if (fd < 0) {
        continue;
      }
      HANDLE handle = HandleOf(fd);
      DWORD available = 0;
      if (handle == INVALID_HANDLE_VALUE) {
        fds[i].revents = POLLNVAL;
      }
      else if (!IsPipe(handle)) {
        fds[i].revents = fds[i].events & (POLLIN | POLLOUT);
      }
      else if (!(fds[i].events & POLLIN)) {
        fds[i].revents = fds[i].events & POLLOUT;
      }
      else if (!PeekNamedPipe(handle, NULL, 0, NULL, &available, NULL)) {
        fds[i].revents = POLLHUP;
      }
      else if (available > 0) {
        fds[i].revents = fds[i].events & POLLIN;
      }
      ready += fds[i].revents != 0;
    }
    if (ready > 0 || (timeout >= 0 && GetTickCount64() >= deadline)) {
      return ready;
    }
    Sleep(10);
  }
}

int GWPosixKill(int pid, int number)
{
  DWORD access = number == 0 ? SYNCHRONIZE : PROCESS_TERMINATE;
  HANDLE process = OpenProcess(access, FALSE, (DWORD)pid);
  if (process == NULL) {
    return Fail(GetLastError() == ERROR_ACCESS_DENIED ? EPERM : ESRCH);
  }
  int result = 0;
  if (number == 0) {
    /* The object of a process outlives it while anyone holds it. */
    result = WaitForSingleObject(process, 0) == WAIT_TIMEOUT ? 0 : Fail(ESRCH);
  }
  else if (!TerminateProcess(process, 128u + (unsigned)number)) {
    result = FailWithLastError();
  }
  CloseHandle(process);
  return result;
}

static void (*volatile SignalHandlers[NSIG])(int);

/* The C library forgets a handler as it calls it. */
static void HandleSignal(int number)
{
  signal(number, HandleSignal);
  void (*handler)(int) = SignalHandlers[number];
  if (handler != NULL) {
    handler(number);
  }
}

int GWPosixSignalAction(int number, const struct GWPosixSignalAction *action,
                        struct GWPosixSignalAction *old)
{
  if (number <= 0 || number >= NSIG) {
    return Fail(EINVAL);
  }
  if (old != NULL) {
    memset(old, 0, sizeof(*old));
    old->sa_handler = SignalHandlers[number] != NULL ? SignalHandlers[number] : SIG_DFL;
  }
  if (action == NULL) {
    return 0;
  }
  BOOL ours = action->sa_handler != SIG_DFL && action->sa_handler != SIG_IGN;
  SignalHandlers[number] = ours ? action->sa_handler : NULL;
  return signal(number, ours ? HandleSignal : action->sa_handler) == SIG_ERR ? -1 : 0;
}

/* Sets name to value in the environment, or takes it out for "". */
static int PutEnvironment(const char *name, const char *value)
{
  wchar_t wideName[256];
  int room = MultiByteToWideChar(CP_UTF8, 0, value, -1, NULL, 0);
  wchar_t *wideValue = room > 0 ? malloc((size_t)room * sizeof(*wideValue)) : NULL;
  if (wideValue == NULL || MultiByteToWideChar(CP_UTF8, 0, name, -1, wideName, 256) == 0) {
    free(wideValue);
    return Fail(EINVAL);
  }
  MultiByteToWideChar(CP_UTF8, 0, value, -1, wideValue, room);
  int code = _wputenv_s(wideName, wideValue);
  free(wideValue);
  return code == 0 ? 0 : Fail(code);
}

int GWPosixSetenv(const char *name, const char *value, int overwrite)
{
  return !overwrite && getenv(name) != NULL ? 0 : PutEnvironment(name, value);
}

int GWPosixUnsetenv(const char *name)
{
  return PutEnvironment(name, "");
}

#pragma mark - The toolkit

@implementation NSFileManager (GWPosix)

- (NSString *)gwStringWithUTF8Path:(const char *)path length:(NSUInteger)length
{
  return [[NSString alloc] initWithBytes:path length:length encoding:NSUTF8StringEncoding];
}

@end
