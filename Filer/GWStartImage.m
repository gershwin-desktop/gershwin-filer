/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The boot file names the ISO image the loader starts from. The loader can
 * not change a file's size, so the file is always 512 bytes long, the image
 * path on its first line and line breaks after it. The same checks as the
 * update offer of AppImageUpdate (AUBootChoice) decide whether an image can
 * be that start image: an El Torito boot catalog with a UEFI boot image for
 * the running machine, on the same volume as the boot file. The checks are
 * kept here, not shared, so that Filer has no dependency on another
 * application. */

#import "GWStartImage.h"
#import <GWCore/GWCore.h>
#import "GWAlert.h"
#import "GWLocalization.h"
#import <fcntl.h>
#import <string.h>
#import <sys/stat.h>
#import <sys/utsname.h>
#import <unistd.h>

static NSString *const StartImageBootFile = @"/boot/isoboot.default";
static const NSUInteger StartImageFileSize = 512;

/* ISO 9660 sectors are 2048 bytes. The volume descriptors start at sector 16,
 * and the boot record, if any, is one of them. */
static const unsigned long long ISOSectorSize = 2048;
static const unsigned long long ISOFirstDescriptorSector = 16;
static const unsigned long long ISOLastDescriptorSector = 48;

/* The El Torito catalog: a validation entry, then section headers and section
 * entries of 32 bytes each. */
static const unsigned char ElToritoSectionHeaderMore = 0x90;
static const unsigned char ElToritoSectionHeaderLast = 0x91;
static const unsigned char ElToritoBootable = 0x88;
static const unsigned char ElToritoPlatformEFI = 0xEF;
static const NSUInteger ElToritoEntrySize = 32;

/* The machine field of a PE file's COFF header, for the machines UEFI boots. */
static const unsigned int PEMachineX86_64 = 0x8664;
static const unsigned int PEMachineAArch64 = 0xAA64;

static NSData *readISOAt(NSFileHandle *file, unsigned long long offset, NSUInteger length)
{
  [file seekToFileOffset:offset];
  NSData *data = [file readDataOfLength:length];
  return [data length] == length ? data : nil;
}

static unsigned long long littleEndian32(const unsigned char *bytes)
{
  return (unsigned long long)bytes[0] | ((unsigned long long)bytes[1] << 8)
         | ((unsigned long long)bytes[2] << 16) | ((unsigned long long)bytes[3] << 24);
}

static unsigned int littleEndian16(const unsigned char *bytes)
{
  return bytes[0] | (bytes[1] << 8);
}

/* The sector of the El Torito boot catalog, 0 when the image has none. */
static unsigned long long bootCatalogSector(NSFileHandle *file)
{
  for (unsigned long long sector = ISOFirstDescriptorSector; sector < ISOLastDescriptorSector;
       sector++) {
    NSData *descriptor = readISOAt(file, sector * ISOSectorSize, ISOSectorSize);
    if (descriptor == nil) {
      return 0;
    }
    const unsigned char *bytes = [descriptor bytes];
    /* 255 ends the volume descriptors. */
    if (bytes[0] == 255) {
      return 0;
    }
    if (bytes[0] == 0 && memcmp(bytes + 1, "CD001", 5) == 0
        && memcmp(bytes + 7, "EL TORITO SPECIFICATION", 23) == 0) {
      return littleEndian32(bytes + 71);
    }
  }
  return 0;
}

/* The catalog's sector, nil when the image has no catalog or it is damaged. */
static NSData *bootCatalog(NSFileHandle *file)
{
  unsigned long long sector = bootCatalogSector(file);
  NSData *catalog = sector != 0 ? readISOAt(file, sector * ISOSectorSize, ISOSectorSize) : nil;
  if (catalog == nil) {
    return nil;
  }
  /* The validation entry: header 1, key 0x55 0xAA, and its sixteen
   * little-endian words add up to zero. */
  const unsigned char *bytes = [catalog bytes];
  if (bytes[0] != 1 || bytes[30] != 0x55 || bytes[31] != 0xAA) {
    return nil;
  }
  unsigned int sum = 0;
  for (NSUInteger i = 0; i < ElToritoEntrySize; i += 2) {
    sum += littleEndian16(bytes + i);
  }
  return (sum & 0xFFFF) == 0 ? catalog : nil;
}

/* The machine a PE file is built for, nil when it is not a PE file of one. */
static NSString *machineOfPEImage(NSFileHandle *file, unsigned long long sector)
{
  NSData *image = readISOAt(file, sector * ISOSectorSize, ISOSectorSize);
  if (image == nil) {
    return nil;
  }
  const unsigned char *bytes = [image bytes];
  if (bytes[0] != 'M' || bytes[1] != 'Z') {
    return nil;
  }
  unsigned long long header = littleEndian32(bytes + 0x3C);
  if (header + 6 > ISOSectorSize || memcmp(bytes + header, "PE\0\0", 4) != 0) {
    return nil;
  }
  switch (littleEndian16(bytes + header + 4)) {
    case PEMachineX86_64:
      return @"x86_64";
    case PEMachineAArch64:
      return @"aarch64";
    default:
      return nil;
  }
}

/* The machine the UEFI boot images of the image are built for, nil when
 * there are none or they name more than one. */
static NSString *machineOfBootImages(NSString *path)
{
  NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
  NSData *catalog = file != nil ? bootCatalog(file) : nil;
  if (catalog == nil) {
    [file closeFile];
    return nil;
  }
  /* The validation entry's platform applies to the default entry; every
   * section header names the platform of the entries after it. */
  const unsigned char *bytes = [catalog bytes];
  unsigned char platform = bytes[1];
  NSString *machine = nil;
  for (NSUInteger entry = ElToritoEntrySize; entry + ElToritoEntrySize <= ISOSectorSize;
       entry += ElToritoEntrySize) {
    const unsigned char *item = bytes + entry;
    if (item[0] == ElToritoSectionHeaderMore || item[0] == ElToritoSectionHeaderLast) {
      platform = item[1];
      continue;
    }
    if (item[0] != ElToritoBootable || platform != ElToritoPlatformEFI) {
      continue;
    }
    NSString *found = machineOfPEImage(file, littleEndian32(item + 8));
    if (found == nil || (machine != nil && ![machine isEqualToString:found])) {
      [file closeFile];
      return nil;
    }
    machine = found;
  }
  [file closeFile];
  return machine;
}

static NSString *runningMachine(void)
{
  struct utsname system;
  if (uname(&system) != 0) {
    return nil;
  }
  /* FreeBSD reports the x86-64 machine as amd64. */
  NSString *machine = [NSString stringWithUTF8String:system.machine];
  if ([machine isEqualToString:@"amd64"]) {
    return @"x86_64";
  }
  if ([machine isEqualToString:@"arm64"]) {
    return @"aarch64";
  }
  return machine;
}

static BOOL hasBootCatalog(NSString *path)
{
  NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
  BOOL found = file != nil && bootCatalog(file) != nil;
  [file closeFile];
  return found;
}

/* Whether the image can be the start image: an ISO image for the running
 * machine with a boot catalog, on the volume of the boot file. Reads the
 * image, so it is asked only when a menu is built. */
static BOOL offersStartImage(NSString *path)
{
  if (![[[path pathExtension] lowercaseString] isEqualToString:@"iso"]) {
    return NO;
  }
  NSString *machine = machineOfBootImages(path);
  if (machine == nil || ![machine isEqualToString:runningMachine()]) {
    return NO;
  }
  if (!hasBootCatalog(path)) {
    return NO;
  }
  struct stat image;
  struct stat boot;
  if (stat([path fileSystemRepresentation], &image) != 0
      || stat([StartImageBootFile fileSystemRepresentation], &boot) != 0) {
    return NO;
  }
  /* The loader finds the image only on the volume its boot file is on. */
  return image.st_dev == boot.st_dev;
}

/* The image path as seen from the top of its own partition, with a slash. */
static NSString *pathFromTopOfVolume(NSString *path)
{
  NSString *full = [path stringByStandardizingPath];
  NSString *directory = [full stringByDeletingLastPathComponent];
  struct stat volume;
  if (stat([directory fileSystemRepresentation], &volume) != 0) {
    return nil;
  }
  /* A partition boundary is where the device number changes going up. */
  for (;;) {
    NSString *parent = [directory stringByDeletingLastPathComponent];
    if ([parent isEqualToString:directory]) {
      break;
    }
    struct stat up;
    if (stat([parent fileSystemRepresentation], &up) != 0 || up.st_dev != volume.st_dev) {
      break;
    }
    directory = parent;
  }
  if ([directory isEqualToString:@"/"]) {
    return full;
  }
  return [full substringFromIndex:[directory length]];
}

/* The boot file's contents for the image, nil when the path does not fit. */
static NSData *startImageContents(NSString *path)
{
  NSString *line = pathFromTopOfVolume(path);
  NSData *bytes = line != nil ? [line dataUsingEncoding:NSUTF8StringEncoding] : nil;
  if (bytes == nil || [bytes length] + 1 > StartImageFileSize
      || [line rangeOfString:@"\n"].location != NSNotFound) {
    return nil;
  }
  NSMutableData *data = [NSMutableData dataWithLength:StartImageFileSize];
  memset([data mutableBytes], '\n', StartImageFileSize);
  memcpy([data mutableBytes], [bytes bytes], [bytes length]);
  return data;
}

@implementation GWStartImage
{
  NSMutableSet *_running;
}

+ (instancetype)shared
{
  static GWStartImage *shared = nil;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self) {
    _running = [NSMutableSet set];
  }
  return self;
}

+ (NSMenuItem *)menuItemForPaths:(NSArray *)paths
{
  if ([paths count] != 1 || !offersStartImage([paths firstObject])) {
    return nil;
  }
  NSMenuItem *item = [[NSMenuItem alloc]
      initWithTitle:GWLocalized(@"Start Up From This Image", @"context menu item of an ISO image")
             action:@selector(setStartImage:)
      keyEquivalent:@""];
  [item setTarget:[self shared]];
  [item setRepresentedObject:[paths firstObject]];
  return item;
}

- (void)setStartImage:(NSMenuItem *)sender
{
  NSString *path = [sender representedObject];
  NSArray *command = GWAdministratorCommandWithArguments([[NSBundle mainBundle] executablePath],
                                                         @[ @"--set-start-image", path ]);
  if (command == nil) {
    GWShowAlert(GWLocalized(@"The start image could not be set.", @"alert title"),
                GWLocalized(@"Setting the start image needs administrator rights.", @"alert"));
    return;
  }
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:[command firstObject]];
  [task setArguments:[command subarrayWithRange:NSMakeRange(1, [command count] - 1)]];
  [task setStandardError:[NSPipe pipe]];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(taskEnded:)
                                               name:NSTaskDidTerminateNotification
                                             object:task];
  [_running addObject:task];
  @try {
    [task launch];
  }
  @catch (NSException *exception) {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:task];
    [_running removeObject:task];
    GWShowAlert(GWLocalized(@"The start image could not be set.", @"alert title"),
                [exception reason]);
  }
}

- (void)taskEnded:(NSNotification *)note
{
  NSTask *task = [note object];
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSTaskDidTerminateNotification
                                                object:task];
  [_running removeObject:task];
  /* The same rule as an administrator operation: a refused password was
   * told by the password prompt, a helper that ran and failed says what it
   * wrote when it wrote anything. */
  int status = [task terminationStatus];
  if (GWElevatedEndForExitStatus(status) != GWElevatedEndFailed) {
    return;
  }
  NSData *written = [[[task standardError] fileHandleForReading] readDataToEndOfFile];
  NSString *text = [[[NSString alloc] initWithData:written encoding:NSUTF8StringEncoding]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  BOOL said = status != GWElevatedHelperFailedStatus && [text length] > 0;
  GWShowAlert(GWLocalized(@"The start image could not be set.", @"alert title"),
              said ? text
                   : GWLocalized(@"The image must be on the same disk as the boot files, and it must start this computer.",
                                 @"alert"));
}

@end

int GWStartImageHelperMain(const char *path)
{
  @autoreleasepool {
    /* Only through the elevation tool, which names the user it acts for; an
     * image of another user is not taken, as for the lock helper. */
    const int failed = GWElevatedHelperFailedStatus;
    const char *invoker = getenv("SUDO_UID");
    if (geteuid() != 0 || invoker == NULL || path == NULL) {
      return failed;
    }
    char *end = NULL;
    unsigned long uid = strtoul(invoker, &end, 10);
    if (end == invoker || *end != '\0') {
      return failed;
    }
    struct stat image;
    if (stat(path, &image) != 0 || !S_ISREG(image.st_mode) || image.st_uid != (uid_t)uid) {
      return failed;
    }
    NSString *imagePath = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path
                                                                                      length:strlen(path)];
    if (!offersStartImage(imagePath)) {
      return failed;
    }
    NSData *contents = startImageContents(imagePath);
    if (contents == nil) {
      return failed;
    }
    /* The boot file is changed in place, so its owner and mode stay; a link
     * in its place is not followed. */
    int fd = open([StartImageBootFile fileSystemRepresentation], O_WRONLY | O_NOFOLLOW);
    if (fd < 0) {
      return failed;
    }
    struct stat boot;
    int result = failed;
    if (fstat(fd, &boot) == 0 && S_ISREG(boot.st_mode)
        && pwrite(fd, [contents bytes], StartImageFileSize, 0) == (ssize_t)StartImageFileSize
        && ftruncate(fd, StartImageFileSize) == 0 && fsync(fd) == 0) {
      result = 0;
    }
    close(fd);
    return result;
  }
}
