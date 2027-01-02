/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The volume pipeline from fixture mount tables and label folders, with
 * an injected command runner: nothing is mounted or unmounted. */

#import "GWImageWrite.h"
#import "GWVolumeUsers.h"
#import "GWVolumes.h"
#import "Testing.h"
#import <AppKit/NSApplication.h>
#import <GWCoreServices/GWLeavingDisks.h>
#include <stdio.h>
#include <unistd.h>

static NSString *const LinuxTable = @"sysfs /sys sysfs rw,nosuid 0 0\n"
                                     "proc /proc proc rw 0 0\n"
                                     "/dev/nvme0n1p2 / ext4 rw,relatime 0 0\n"
                                     "tmpfs /run tmpfs rw 0 0\n"
                                     "/dev/sdb1 /media/ada/USB\\040STICK vfat rw,nosuid 0 0\n"
                                     "/dev/sdb2 /media/ada/DATA ext4 rw 0 0\n"
                                     "/dev/loop3 /media/ada/Image ext4 ro 0 0\n"
                                     "server:/export /mnt/nfs nfs4 rw 0 0\n"
                                     "ada@host:/ /home/ada/Remote fuse.sshfs rw 0 0\n"
                                     "fuseiso /home/ada/disc fuse.fuseiso ro 0 0\n"
                                     "/dev/sdc1 /run/media/ada/Win fuseblk rw 0 0\n"
                                     "/dev/sdd1 /media/stub ext4 rw 0 0\n"
                                     "# a comment\n";

/* The watcher's reading, which a change of the table starts. */
@interface GWVolumes (Watcher)
- (void)deliverFromWatcher;
- (void)handOver:(NSArray *)volumes;
@end

/* What the injected runner was asked, and what it answers. */
static NSMutableArray *commands;
static NSMutableDictionary *answers; /* tool name -> @[status, output] */

static GWCommandRunner Runner(void)
{
  return [[^int(NSString *tool, NSArray *arguments, NSString **output) {
    NSArray *answer = [answers objectForKey:[tool lastPathComponent]];
    [commands addObject:[@[ tool ] arrayByAddingObjectsFromArray:arguments]];
    if (output != NULL) {
      *output = answer != nil ? [answer objectAtIndex:1] : @"";
    }
    return answer != nil ? [[answer objectAtIndex:0] intValue] : 0;
  } copy] autorelease];
}

/* Notes among the commands when volumes are shown, and as what. */
@interface ShownVolumes : GWVolumes
@end

@implementation ShownVolumes
- (void)handOver:(NSArray *)volumes
{
  for (GWVolume *volume in volumes) {
    [commands addObject:@[ @"shown", [volume mountPoint], [volume wholeDisk] ]];
  }
}
@end

static NSString *Command(NSUInteger index)
{
  return index < [commands count] ? [[commands objectAtIndex:index] componentsJoinedByString:@" "]
                                  : nil;
}

/* Whether a command run so far holds text. */
static BOOL Ran(NSString *text)
{
  for (NSArray *command in commands) {
    if ([[command componentsJoinedByString:@" "] rangeOfString:text].location != NSNotFound) {
      return YES;
    }
  }
  return NO;
}

static void Link(NSString *directory, const char *name, const char *target)
{
  char path[1024];

  snprintf(path, sizeof(path), "%s/%s", [directory fileSystemRepresentation], name);
  symlink(target, path);
}

static GWVolume *Named(NSArray *volumes, NSString *mountPoint)
{
  for (GWVolume *volume in volumes) {
    if ([[volume mountPoint] isEqual:mountPoint]) {
      return volume;
    }
  }
  return nil;
}

/* Whether the system has the disk arbitration helper, as NextBSD does. */
static BOOL hasDiskArbitration = NO;

static GWVolumes *MakeVolumes(GWSystem system, NSString *table, NSArray *labelDirectories)
{
  GWVolumeClassifier *classifier =
      [[[GWVolumeClassifier alloc] initWithSystem:system
                                             user:@"ada"
                                 labelDirectories:labelDirectories] autorelease];
  GWVolumes *volumes = [[[GWVolumes alloc] initWithSystem:system
                                               classifier:classifier] autorelease];

  [classifier setDeviceOfPath:^long long(NSString *path) {
    /* /media/stub sits on the device of /media: a disk that went away. */
    return [path isEqual:@"/media/stub"] || [path isEqual:@"/media"] ? 7 : (long long)[path hash];
  }];
  [volumes setTableReader:^NSArray * {
    return [GWMountEntry entriesFromTable:table];
  }];
  [volumes setRunner:Runner()];
  [volumes setToolLocator:^NSString *(NSString *name) {
    if ([name isEqual:@"gw-diskarb"] && !hasDiskArbitration) {
      return nil;
    }
    return [@"/usr/sbin" stringByAppendingPathComponent:name];
  }];
  return volumes;
}

int main(void)
{
  @autoreleasepool {
    NSString *top = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    /* Shaped like /dev/disk/by-label, whose links say "../../sdb1". */
    NSString *labels = [top stringByAppendingPathComponent:@"disk/by-label"];
    NSFileManager *manager = [NSFileManager defaultManager];
    GWVolumes *volumes;
    NSArray *list;
    NSString *message;

    commands = [[NSMutableArray alloc] init];
    answers = [[NSMutableDictionary alloc] init];
    [manager createDirectoryAtPath:labels
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    /* With the C library: GNUstep's path methods may turn the backslashes
     * of label entries into separators. */
    Link(labels, "USB\\x20STICK", "/dev/sdb1");
    Link(labels, "Relative", "../../sdz1");
    Link(labels, ".Secret", "/dev/sdh1");
    Link(labels, "Caf\\xc3\\xa9", "/dev/sdb2");

    START_SET("the mount table (S-PLAT-601)")
    list = [GWMountEntry entriesFromTable:LinuxTable];
    PASS([list count] == 12, "one entry per line, comments left out");
    PASS([[[list objectAtIndex:4] mountPoint] isEqual:@"/media/ada/USB STICK"] &&
             [[[list objectAtIndex:4] device] isEqual:@"/dev/sdb1"] &&
             [[[list objectAtIndex:4] fileSystemType] isEqual:@"vfat"],
         "octal escapes in paths are undone");
    PASS([[[list objectAtIndex:8] fuseProgram] isEqual:@"sshfs"] &&
             [[[list objectAtIndex:10] fuseProgram] isEqual:@""] &&
             [[list objectAtIndex:2] fuseProgram] == nil,
         "the FUSE program is read from the type");
    PASS(GWIsPseudoFileSystem(@"proc") && GWIsPseudoFileSystem(@"devfs") &&
             !GWIsPseudoFileSystem(@"ext4") && !GWIsPseudoFileSystem(@"msdosfs"),
         "pseudo file systems of Linux and the BSDs are known");
    {
      NSArray *live = [GWMountEntry currentEntries];
      BOOL absolute = YES;
      for (GWMountEntry *entry in live) {
        absolute = absolute && [[entry mountPoint] hasPrefix:@"/"];
      }
      PASS([live count] > 0 && absolute, "the live table is read");
    }
    END_SET("the mount table (S-PLAT-601)")

    START_SET("owning mount (S-PLAT-603)")
    list = [GWMountEntry entriesFromTable:LinuxTable];
    PASS([[GWMountEntryOwningPath(@"/media/ada/USB STICK/a/b", list) device] isEqual:@"/dev/sdb1"],
         "the deepest mount point that is a directory prefix");
    PASS([[GWMountEntryOwningPath(@"/media/ada/USB STICKER", list) mountPoint] isEqual:@"/"],
         "a name that only starts like a mount point is not inside it");
    PASS([[GWMountEntryOwningPath(@"/etc", list) mountPoint] isEqual:@"/"],
         "the root owns the rest");
    END_SET("owning mount (S-PLAT-603)")

    START_SET("file systems with a Trash (S-OPS-410)")
    list = [GWMountEntry entriesFromTable:@"/dev/sdb1 /a vfat rw 0 0\n"
                                          @"tmpfs /b tmpfs rw 0 0\n"
                                          @"overlay /c overlay rw 0 0\n"
                                          @"/dev/sdc1 /d fuseblk rw 0 0\n"
                                          @"server:/x /e nfs4 rw 0 0\n"
                                          @"u@host: /f fuse.sshfs rw 0 0\n"
                                          @"proc /g proc rw 0 0\n"
                                          @"systemd-1 /h autofs rw 0 0\n"];
    NSMutableString *keeping = [NSMutableString string];
    for (GWMountEntry *entry in list) {
      if (GWMountEntryKeepsTrash(entry)) {
        [keeping appendString:[entry mountPoint]];
      }
    }
    PASS_EQUAL(keeping, @"/a/b/c/d", "disks have one, network shares and the kernel's own do not");
    END_SET("file systems with a Trash (S-OPS-410)")

    START_SET("classification (S-PLAT-601, S-PLAT-602)")
    /* Retained: each set drains its own pool. */
    volumes = [MakeVolumes(GWSystemLinux, LinuxTable, @[ labels ]) retain];
    list = [volumes currentVolumes];
    PASS(Named(list, @"/sys") == nil && Named(list, @"/run") == nil,
         "pseudo file systems are no volumes");
    PASS(Named(list, @"/media/stub") == nil,
         "a mount point on its parent's device is a stub, not a volume");
    PASS([list count] == 8, "the rest are volumes");
    {
      GWVolume *usb = Named(list, @"/media/ada/USB STICK");
      GWVolume *root = Named(list, @"/");
      PASS([usb kind] == GWVolumeKindDisk && [usb removable] && [usb ejectable] &&
               [[usb wholeDisk] isEqual:@"/dev/sdb"],
           "a USB stick under the volume folder is a removable, ejectable disk");
      PASS([root kind] == GWVolumeKindDisk && ![root removable] &&
               [[root wholeDisk] isEqual:@"/dev/nvme0n1"],
           "the root disk is internal");
    }
    PASS([Named(list, @"/media/ada/Image") kind] == GWVolumeKindImage,
         "a loop device holds an image on Linux");
    PASS([Named(list, @"/mnt/nfs") kind] == GWVolumeKindNetwork &&
             [Named(list, @"/home/ada/Remote") kind] == GWVolumeKindNetwork &&
             ![Named(list, @"/home/ada/Remote") ejectable],
         "network file systems and FUSE shares are network volumes");
    PASS([Named(list, @"/home/ada/disc") kind] == GWVolumeKindImage &&
             [Named(list, @"/home/ada/disc") removable],
         "a FUSE image is a disc wherever it is mounted");
    PASS([Named(list, @"/run/media/ada/Win") kind] == GWVolumeKindDisk &&
             [Named(list, @"/run/media/ada/Win") removable],
         "a FUSE mount that names no program is a disk, under the per-user run media folder");
    {
      /* Only a FUSE program that reaches a server makes a share; any other
       * FUSE mount (a document portal, a union of folders, a phone) is a
       * disk when a device holds it, else nothing a user mounted, so it
       * neither wears the globe nor appears on the desktop. */
      NSArray *fuse = [[[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                              user:@"ada"
                                                  labelDirectories:@[]] autorelease]
          volumesFromEntries:[GWMountEntry
                                 entriesFromTable:@"portal /run/user/1000/doc fuse.portal rw 0 0\n"
                                                   "gvfsd-fuse /run/user/1000/gvfs "
                                                   "fuse.gvfsd-fuse rw 0 0\n"
                                                   "lxcfs /var/lib/lxcfs fuse.lxcfs rw 0 0\n"
                                                   "/dev/sde1 /media/ada/Stick fuse.exfat rw 0 0\n"
                                                   "jmtpfs /media/ada/Phone fuse.jmtpfs rw 0 0\n"
                                                   "gdrive: /home/ada/Cloud fuse.rclone rw 0 0\n"
                                                   "bucket /mnt/s3 fuse.s3fs rw 0 0\n"
                                                   "ftp /mnt/ftp fuse.curlftpfs rw 0 0\n"
                                                   "//srv/x /mnt/smb cifs rw 0 0\n"
                                                   "srv:/x /mnt/bsd nfs rw 0 0\n"]];
      PASS([Named(fuse, @"/run/user/1000/doc") kind] == GWVolumeKindOther &&
               ![Named(fuse, @"/run/user/1000/doc") userMounted] &&
               [Named(fuse, @"/run/user/1000/gvfs") kind] == GWVolumeKindOther &&
               ![Named(fuse, @"/run/user/1000/gvfs") userMounted] &&
               ![Named(fuse, @"/var/lib/lxcfs") userMounted],
           "a FUSE mount of the system that reaches no server is no share and not on the desktop");
      PASS([Named(fuse, @"/media/ada/Stick") kind] == GWVolumeKindDisk &&
               [Named(fuse, @"/media/ada/Stick") ejectable],
           "a FUSE file system on a device is a disk");
      PASS([Named(fuse, @"/media/ada/Phone") kind] == GWVolumeKindOther &&
               [Named(fuse, @"/media/ada/Phone") userMounted],
           "a FUSE mount in a volume folder is on the desktop, but no share");
      PASS([Named(fuse, @"/home/ada/Cloud") kind] == GWVolumeKindNetwork &&
               [Named(fuse, @"/mnt/s3") kind] == GWVolumeKindNetwork &&
               [Named(fuse, @"/mnt/ftp") kind] == GWVolumeKindNetwork &&
               [Named(fuse, @"/mnt/smb") kind] == GWVolumeKindNetwork &&
               [Named(fuse, @"/mnt/bsd") kind] == GWVolumeKindNetwork,
           "cloud storage, FTP, SMB and NFS are shares");
    }
    PASS([Named(list, @"/media/ada/USB STICK") userMounted] &&
             [Named(list, @"/media/ada/Image") userMounted] &&
             [Named(list, @"/mnt/nfs") userMounted] && ![Named(list, @"/") userMounted],
         "removable disks, images and network shares are mounted by a user, the root is not");
    {
      GWVolumeClassifier *bsd = [[[GWVolumeClassifier alloc] initWithSystem:GWSystemFreeBSD
                                                                       user:@"ada"
                                                           labelDirectories:@[]] autorelease];
      GWMountEntry *md = [[[GWMountEntry alloc] initWithMountPoint:@"/media/img"
                                                            device:@"/dev/md0"
                                                    fileSystemType:@"cd9660"
                                                           options:@""] autorelease];
      GWMountEntry *vnd = [[[GWMountEntry alloc] initWithMountPoint:@"/Volumes/x"
                                                             device:@"/dev/vnd0a"
                                                     fileSystemType:@"ffs"
                                                            options:@""] autorelease];
      GWMountEntry *raid = [[[GWMountEntry alloc] initWithMountPoint:@"/data"
                                                              device:@"/dev/md0"
                                                      fileSystemType:@"ext4"
                                                             options:@""] autorelease];
      GWVolumeClassifier *linuxRules =
          [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                 user:@"ada"
                                     labelDirectories:@[]] autorelease];
      PASS([[bsd volumeFromEntry:md] kind] == GWVolumeKindImage &&
               [[bsd volumeFromEntry:vnd] kind] == GWVolumeKindImage,
           "md, vnd and svnd hold images on the BSDs");
      PASS([[bsd volumeFromEntry:vnd] removable], "/Volumes is a volume folder");
      PASS([[linuxRules volumeFromEntry:raid] kind] == GWVolumeKindDisk,
           "md is software RAID on Linux, a disk");
    }
    {
      /* The sidebar lists what is on a device under this user's folders,
       * and the disc images this user mounted (S-VIEW-372); the mount
       * point is judged, not the owner of the files, and a share through
       * FUSE is left out. */
      GWVolumeClassifier *rules = [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                                         user:@"ada"
                                                             labelDirectories:@[]] autorelease];
      NSArray *table =
          [GWMountEntry entriesFromTable:@"/dev/loop5 /media/ada/Mine ext4 rw 0 0\n"
                                          "/dev/loop6 /media/bob/His ext4 rw 0 0\n"
                                          "/dev/loop7 /run/media/bob/His2 ext4 rw 0 0\n"
                                          "/dev/sdb1 /media/Shared ext4 rw 0 0\n"
                                          "/dev/sdb2 /mnt/Sys ext4 rw 0 0\n"
                                          "/dev/loop9 /mnt/Loop ext4 rw 0 0\n"
                                          "fuseiso /media/ada/Disc fuse.fuseiso ro 0 0\n"
                                          "fuseiso /run/user/1000/gershwin-images/Img "
                                          "fuse.fuseiso ro 0 0\n"
                                          "fuseiso /media/bob/HisDisc fuse.fuseiso ro 0 0\n"
                                          "archivemount /run/user/1000/gershwin-images/Arc "
                                          "fuse.archivemount ro 0 0\n"
                                          "a@h:/ /media/ada/Share fuse.sshfs rw 0 0\n"];
      NSArray *volumes = [rules volumesFromEntries:table];
      PASS([Named(volumes, @"/media/ada/Mine") listedInSidebar] &&
               [Named(volumes, @"/media/Shared") listedInSidebar],
           "a volume of the user's folder and one in the shared folder are listed");
      PASS(![Named(volumes, @"/media/bob/His") listedInSidebar] &&
               [Named(volumes, @"/media/bob/His") ofAnotherUser] &&
               ![Named(volumes, @"/run/media/bob/His2") listedInSidebar],
           "another user's volume is not");
      PASS(![Named(volumes, @"/mnt/Loop") userMounted] &&
               [Named(volumes, @"/mnt/Loop") kind] == GWVolumeKindImage,
           "an image mounted outside the volume folders is a system mount, not on the desktop");
      PASS(![Named(volumes, @"/mnt/Sys") listedInSidebar],
           "a mount outside the volume folders is not");
      PASS([Named(volumes, @"/media/ada/Disc") listedInSidebar] &&
               [Named(volumes, @"/media/ada/Disc") ejectable] &&
               [Named(volumes, @"/run/user/1000/gershwin-images/Img") listedInSidebar] &&
               [Named(volumes, @"/run/user/1000/gershwin-images/Img") ejectable],
           "a disc image mounted through FUSE is listed, with an eject button");
      PASS(![Named(volumes, @"/media/bob/HisDisc") listedInSidebar],
           "another user's disc image is not");
      PASS([Named(volumes, @"/run/user/1000/gershwin-images/Arc") listedInSidebar] &&
               [Named(volumes, @"/run/user/1000/gershwin-images/Arc") ejectable] &&
               [Named(volumes, @"/run/user/1000/gershwin-images/Arc") userMounted],
           "S-OPS-707 a mounted archive is a volume on the desktop and in the sidebar, ejectable");
      PASS(![Named(volumes, @"/media/ada/Share") listedInSidebar], "a share through FUSE is not");
      {
        /* Which mounts neither the desktop nor the sidebar shows
         * (S-DESK-016). */
        NSArray *dots = [rules
            volumesFromEntries:[GWMountEntry
                                   entriesFromTable:@"/dev/loop1 /media/.hidden ext4 rw 0 0\n"
                                                     "/dev/sdf1 /media/ada/.x/In ext4 rw 0 0\n"
                                                     "a@h:/ /run/user/1000/.cloud fuse.rclone "
                                                     "rw 0 0\n"
                                                     "/dev/sdg1 /media/ada/My.Disk ext4 rw 0 0\n"]];
        PASS(![Named(dots, @"/media/ada/.x/In") isShownHidingDotFiles:YES] &&
                 ![Named(dots, @"/media/ada/.x/In") isShownHidingDotFiles:NO] &&
                 ![Named(dots, @"/media/ada/.x/In") warnsWhenRemoved],
             "a volume under a dot folder is never shown");
        PASS(![Named(dots, @"/media/.hidden") isShownHidingDotFiles:YES] &&
                 ![Named(dots, @"/run/user/1000/.cloud") isShownHidingDotFiles:YES],
             "one whose own name starts with a dot is not shown while such files are hidden");
        PASS([Named(dots, @"/media/.hidden") isShownHidingDotFiles:NO] &&
                 [Named(dots, @"/run/user/1000/.cloud") isShownHidingDotFiles:NO],
             "and is shown with them");
        PASS([Named(dots, @"/media/ada/My.Disk") isShownHidingDotFiles:YES] &&
                 [Named(volumes, @"/media/ada/Mine") isShownHidingDotFiles:YES],
             "a dot inside a name hides nothing");
      }
      PASS(GWMountPointIsOfAnotherUser(@"/media/bob/x/y", @"ada") &&
               !GWMountPointIsOfAnotherUser(@"/media/bob", @"ada") &&
               !GWMountPointIsOfAnotherUser(@"/media/ada/x", @"ada") &&
               GWMountPointIsOfAnotherUser(@"/media/adam/x", @"ada") &&
               !GWMountPointIsOfAnotherUser(@"/Volumes/bob/x", @"ada"),
           "only a folder two levels under another user's name is theirs");
    }
    PASS([GWVolumeFolders(@"ada")
             isEqual:(@[ @"/media", @"/Volumes", @"/run/media/ada", @"/media/ada" ])],
         "the volume folders in priority order");
    END_SET("classification (S-PLAT-601, S-PLAT-602)")

    START_SET("S-DESK-043 which removals alert")
    {
      GWVolumes *table = MakeVolumes(GWSystemLinux,
                                     @"/dev/nvme0n1p2 / ext4 rw 0 0\n"
                                      "/dev/sdb1 /media/ada/STICK vfat rw 0 0\n"
                                      "/dev/loop3 /media/ada/Image ext4 ro 0 0\n"
                                      "/dev/loop4 /mnt/gdx ext4 rw 0 0\n"
                                      "/dev/loop5 /tmp/test-image ext4 rw 0 0\n"
                                      "/dev/sdc1 /media/bob/STICK vfat rw 0 0\n"
                                      "/dev/loop6 /run/media/bob/Image ext4 rw 0 0\n"
                                      "/dev/sdd1 /media/ada/.cache ext4 rw 0 0\n"
                                      "fuseiso /home/ada/disc fuse.fuseiso ro 0 0\n",
                                     @[]);
      NSArray *all = [table currentVolumes];
      PASS([Named(all, @"/media/ada/STICK") warnsWhenRemoved] &&
               [Named(all, @"/media/ada/Image") warnsWhenRemoved] &&
               [Named(all, @"/home/ada/disc") warnsWhenRemoved],
           "a disk, an image or a disc the user's desktop shows alerts when it goes unejected");
      PASS(![Named(all, @"/mnt/gdx") warnsWhenRemoved] &&
               ![Named(all, @"/tmp/test-image") warnsWhenRemoved],
           "an image some program mounted outside the volume folders, never shown, does not");
      PASS(![Named(all, @"/media/bob/STICK") warnsWhenRemoved] &&
               ![Named(all, @"/run/media/bob/Image") warnsWhenRemoved],
           "nor does a volume of another user");
      PASS(![Named(all, @"/media/ada/.cache") warnsWhenRemoved] &&
               ![Named(all, @"/") warnsWhenRemoved],
           "nor a hidden mount, nor the startup disk");
    }
    END_SET("S-DESK-043 which removals alert")

    START_SET("whole disks")
    PASS([GWWholeDiskOfDevice(@"/dev/sdb1", GWSystemLinux) isEqual:@"/dev/sdb"] &&
             [GWWholeDiskOfDevice(@"/dev/nvme0n1p2", GWSystemLinux) isEqual:@"/dev/nvme0n1"] &&
             [GWWholeDiskOfDevice(@"/dev/mmcblk0p1", GWSystemLinux) isEqual:@"/dev/mmcblk0"] &&
             [GWWholeDiskOfDevice(@"/dev/sr0", GWSystemLinux) isEqual:@"/dev/sr0"] &&
             [GWWholeDiskOfDevice(@"/dev/sdb", GWSystemLinux) isEqual:@"/dev/sdb"],
         "Linux partitions");
    PASS([GWWholeDiskOfDevice(@"/dev/da0s1a", GWSystemFreeBSD) isEqual:@"/dev/da0"] &&
             [GWWholeDiskOfDevice(@"/dev/ada1p2", GWSystemFreeBSD) isEqual:@"/dev/ada1"] &&
             [GWWholeDiskOfDevice(@"/dev/cd0", GWSystemFreeBSD) isEqual:@"/dev/cd0"] &&
             [GWWholeDiskOfDevice(@"/dev/msdosfs/STICK", GWSystemFreeBSD)
                 isEqual:@"/dev/msdosfs/STICK"],
         "FreeBSD slices and GPT partitions");
    PASS([GWWholeDiskOfDevice(@"/dev/sd0i", GWSystemOpenBSD) isEqual:@"/dev/sd0"] &&
             [GWWholeDiskOfDevice(@"/dev/cd0a", GWSystemOpenBSD) isEqual:@"/dev/cd0"],
         "OpenBSD partition letters");
    END_SET("whole disks")

    START_SET("S-DESK-016 a label that starts with a dot")
    list = [MakeVolumes(GWSystemLinux, @"/dev/sdh1 /media/ada/Plain ext4 rw 0 0\n", @[ labels ])
        currentVolumes];
    PASS([[Named(list, @"/media/ada/Plain") name] isEqual:@".Secret"], "is the disk's name");
    PASS(![Named(list, @"/media/ada/Plain") isShownHidingDotFiles:YES] &&
             [Named(list, @"/media/ada/Plain") isShownHidingDotFiles:NO],
         "hides the disk with such files, wherever it is mounted");
    END_SET("S-DESK-016 a label that starts with a dot")

    START_SET("S-PLAT-616 disks of one label are numbered from 2")
    /* The system lists one device for a label: here sdt1 for "USB". */
    Link(labels, "USB", "/dev/sdt1");
    Link(labels, "Own1", "/dev/sdv1");
    Link(labels, "Own", "/dev/sdw1");
    list = [MakeVolumes(GWSystemLinux,
                        @"/dev/sdt1 /media/ada/USB vfat rw 0 0\n"
                         "/dev/sdu1 /media/ada/USB1 vfat rw 0 0\n"
                         "/dev/sdu2 /media/ada/USB2 vfat rw 0 0\n"
                         "/dev/sdu3 /media/ada/USB-2 vfat rw 0 0\n"
                         "/dev/sdu4 /media/ada/USB\\0401 vfat rw 0 0\n"
                         "/dev/sdu5 /media/ada/USB11 vfat rw 0 0\n"
                         "/dev/sdv1 /media/ada/Own1 ext4 rw 0 0\n"
                         "/dev/sdw1 /media/ada/Own ext4 rw 0 0\n"
                         "/dev/sdx1 /media/ada/disk ext4 rw 0 0\n"
                         "/dev/sdx2 /media/ada/disk1 ext4 rw 0 0\n"
                         "/dev/sdx3 /media/USB1 ext4 rw 0 0\n",
                        @[ labels ]) currentVolumes];
    PASS_EQUAL([Named(list, @"/media/ada/USB") name], @"USB", "the first has no number");
    PASS([[Named(list, @"/media/ada/USB1") name] isEqual:@"USB 2"] &&
             [[Named(list, @"/media/ada/USB2") name] isEqual:@"USB 3"] &&
             [[Named(list, @"/media/ada/USB11") name] isEqual:@"USB 12"],
         "the next are 2 and 3 where the system counts from 1");
    PASS_EQUAL([Named(list, @"/media/ada/USB 1") name], @"USB 2", "also with a space");
    PASS_EQUAL([Named(list, @"/media/ada/USB-2") name], @"USB 2",
               "and 2 where it counts from 2 after a hyphen");
    PASS_EQUAL([Named(list, @"/media/ada/Own1") name], @"Own1",
               "a disk whose label ends in a digit keeps it");
    PASS_EQUAL([Named(list, @"/media/ada/disk1") name], @"disk1",
               "folders that follow no label are not numbered anew");
    PASS_EQUAL([Named(list, @"/media/USB1") name], @"USB1", "nor is one in another folder");
    /* The label may just as well lead to the disk mounted last. */
    list = [MakeVolumes(GWSystemLinux,
                        @"/dev/sdu1 /media/ada/USB vfat rw 0 0\n"
                         "/dev/sdt1 /media/ada/USB1 vfat rw 0 0\n",
                        @[ labels ]) currentVolumes];
    PASS([[Named(list, @"/media/ada/USB") name] isEqual:@"USB"] &&
             [[Named(list, @"/media/ada/USB1") name] isEqual:@"USB 2"],
         "whichever of the two the system lists");
    END_SET("S-PLAT-616 disks of one label are numbered from 2")

    START_SET("names (S-PLAT-610)")
    PASS([GWLabelFromEntryName(@"USB\\x20STICK") isEqual:@"USB STICK"] &&
             [GWLabelFromEntryName(@"Caf\\xc3\\xa9") isEqual:@"Café"] &&
             [GWLabelFromEntryName(@"plain") isEqual:@"plain"],
         "\\xNN escapes are undone as UTF-8 bytes");
    list = [volumes currentVolumes];
    PASS([[Named(list, @"/media/ada/USB STICK") name] isEqual:@"USB STICK"] &&
             [[Named(list, @"/media/ada/DATA") name] isEqual:@"Café"],
         "a disk is named by its label, found through the link to its device");
    {
      GWVolumeClassifier *classifier =
          [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                 user:@"ada"
                                     labelDirectories:@[ labels ]] autorelease];
      PASS([[classifier labelOfDevice:[top stringByAppendingPathComponent:@"sdz1"]]
               isEqual:@"Relative"],
           "a relative link is resolved against the label folder");
    }
    PASS([[Named(list, @"/media/ada/Image") name] isEqual:@"Image"] &&
             [Named(list, @"/media/ada/Image") label] == nil,
         "without a label, by its folder");
    PASS([GWLabelDirectories(GWSystemOpenBSD) count] == 0 &&
             [GWLabelDirectories(GWSystemLinux) isEqual:@[ @"/dev/disk/by-label" ]],
         "OpenBSD has no label directory");
    Link(labels, "Later", "/dev/loop3");
    PASS([[volumes currentVolumes] count] == 8 &&
             [Named([volumes currentVolumes], @"/media/ada/Image") label] == nil,
         "labels are not read again until the table changes");
    END_SET("names (S-PLAT-610)")

    START_SET("differ")
    {
      GWVolumeClassifier *classifier =
          [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                 user:@"ada"
                                     labelDirectories:@[]] autorelease];
      NSArray *before = [classifier
          volumesFromEntries:[GWMountEntry entriesFromTable:@"/dev/sdb1 /media/a vfat rw\n"
                                                             "/dev/sdc1 /media/b vfat rw\n"]];
      NSArray *after = [classifier
          volumesFromEntries:[GWMountEntry entriesFromTable:@"/dev/sdb1 /media/a exfat rw\n"
                                                             "/dev/sdd1 /media/c vfat rw\n"]];
      GWVolumeChanges *changes = [GWVolumeChanges changesFrom:before to:after];
      PASS([[changes appeared] count] == 1 &&
               [[[[changes appeared] lastObject] mountPoint] isEqual:@"/media/c"],
           "appeared");
      PASS([[changes disappeared] count] == 1 &&
               [[[[changes disappeared] lastObject] mountPoint] isEqual:@"/media/b"],
           "disappeared");
      PASS([[changes changed] count] == 1 &&
               [[[[changes changed] lastObject] fileSystemType] isEqual:@"exfat"],
           "changed");
      PASS([[GWVolumeChanges changesFrom:after to:after] isEmpty], "no change, nothing to tell");
    }
    END_SET("differ")

    START_SET("removal record (S-PLAT-608)")
    {
      GWRemovalRecord *record = [[[GWRemovalRecord alloc] init] autorelease];
      NSDate *now = [NSDate dateWithTimeIntervalSinceReferenceDate:1000];
      [record noteUserUnmountOfPath:@"/media/a" at:now];
      PASS([record takeExpectedRemovalOfPath:@"/media/a" at:[now dateByAddingTimeInterval:5]],
           "a user unmount silences its removal alert");
      PASS(![record takeExpectedRemovalOfPath:@"/media/a" at:[now dateByAddingTimeInterval:6]],
           "exactly once");
      [record noteUserUnmountOfPath:@"/media/a" at:now];
      PASS(![record takeExpectedRemovalOfPath:@"/media/a" at:[now dateByAddingTimeInterval:31]],
           "and only for thirty seconds");
      [record noteUserUnmountOfPath:@"/media/a" at:now];
      [record noteMountOfPath:@"/media/a"];
      PASS(![record takeExpectedRemovalOfPath:@"/media/a" at:now], "a new mount resets it");
      [record noteUserUnmountOfPath:@"/media/a" at:now];
      [record noteUnmountFailedForPath:@"/media/a"];
      PASS(![record takeExpectedRemovalOfPath:@"/media/a" at:now],
           "a failed unmount does not silence a later real removal");
    }
    END_SET("removal record (S-PLAT-608)")

    START_SET("unmounts other applications announce (S-DESK-043)")
    {
      NSNotificationCenter *center = [[[NSNotificationCenter alloc] init] autorelease];
      GWVolumeClassifier *none =
          [[[GWVolumeClassifier alloc] initWithSystem:GWCurrentSystem()
                                                 user:@"ada"
                                     labelDirectories:@[]] autorelease];
      GWVolumes *listening =
          [[[GWVolumes alloc] initWithSystem:GWCurrentSystem() classifier:none] autorelease];

      [listening listenForUnmountsOn:center];
      [center postNotificationName:@"NSWorkspaceWillUnmountNotification"
                            object:nil
                          userInfo:@{ @"NSDevicePath" : @"/media/ada/USB STICK" }];
      PASS([listening.removals takeExpectedRemovalOfPath:@"/media/ada/USB STICK"
                                                      at:[NSDate date]],
           "an announced unmount is not warned about");
    }
    END_SET("unmounts other applications announce (S-DESK-043)")

    START_SET("unmount routes (S-PLAT-606)")
    list = [volumes currentVolumes];
    [commands removeAllObjects];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/USB STICK") force:NO
                          error:&message] == GWUnmountDone &&
             [commands count] == 1 && [Command(0) isEqual:@"/usr/sbin/umount /media/ada/USB STICK"],
         "the plain umount comes first, the path as one argument");
    [commands removeAllObjects];
    [answers setObject:@[ @1, @"umount: only root can unmount" ] forKey:@"umount"];
    [answers setObject:@[ @0, @"" ] forKey:@"sudo"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountDone &&
             [Command(1) isEqual:@"/usr/sbin/sudo -A /usr/sbin/umount /media/ada/DATA"],
         "then umount through the elevation tool with its askpass prompt");
    [commands removeAllObjects];
    [answers setObject:@[ @32, @"umount: /media/ada/DATA: target is busy." ] forKey:@"umount"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountBusy &&
             !Ran(@"-f /media/ada/DATA") && !Ran(@"sudo -A /usr/sbin/umount"),
         "a busy volume is not forced and not retried as root");
    [commands removeAllObjects];
    [answers removeObjectForKey:@"umount"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:YES
                          error:&message] == GWUnmountDone &&
             [Command(0) isEqual:@"/usr/sbin/umount -f /media/ada/DATA"],
         "forced only when asked");
    {
      BOOL lazy = NO;
      for (NSArray *command in commands) {
        lazy = lazy || [command containsObject:@"-l"];
      }
      PASS(!lazy, "a lazy unmount is never used");
    }
    [commands removeAllObjects];
    PASS([volumes unmountVolume:Named(list, @"/home/ada/Remote") force:NO
                          error:&message] == GWUnmountDone &&
             [Command(0) isEqual:@"/usr/sbin/fusermount3 -u /home/ada/Remote"] &&
             [commands count] == 1,
         "a FUSE volume is unmounted as its user with the FUSE tool on Linux");
    {
      GWVolumes *bsd =
          MakeVolumes(GWSystemFreeBSD, @"/dev/fuse /home/ada/R fusefs.sshfs rw\n", @[]);
      [commands removeAllObjects];
      [bsd unmountVolume:[[bsd currentVolumes] lastObject] force:NO error:&message];
      PASS([Command(0) isEqual:@"/usr/sbin/umount /home/ada/R"] && [commands count] == 1,
           "and with the plain umount on the BSDs");
    }
    [commands removeAllObjects];
    PASS([volumes unmountVolume:Named(list, @"/") force:NO error:&message] == GWUnmountRefused &&
             [commands count] == 0,
         "the root file system is refused");
    [volumes unmountVolume:Named(list, @"/media/ada/USB STICK") force:NO error:&message];
    PASS([[volumes removals] takeExpectedRemovalOfPath:@"/media/ada/USB STICK" at:[NSDate date]],
         "a user unmount is recorded (S-PLAT-608)");
    END_SET("unmount routes (S-PLAT-606)")

    START_SET("eject (S-PLAT-607)")
    list = [volumes currentVolumes];
    [commands removeAllObjects];
    [answers setObject:@[ @1, @"eject: unable to eject" ] forKey:@"eject"];
    message = nil;
    PASS([volumes ejectVolume:Named(list, @"/media/ada/USB STICK") error:&message] == GWUnmountDone,
         "a disk that refuses the eject after its volumes are unmounted is a success");
    PASS([commands count] == 4 && [Command(0) hasSuffix:@"umount /media/ada/USB STICK"] &&
             [Command(1) hasSuffix:@"umount /media/ada/DATA"] &&
             [Command(2) hasSuffix:@"zpool list -vHPL"] &&
             [Command(3) isEqual:@"/usr/sbin/eject /dev/sdb"],
         "every volume on the whole disk is unmounted first, then the disk is ejected");
    PASS([message rangeOfString:@"unable"].location != NSNotFound, "the reason is noted");
    [commands removeAllObjects];
    PASS([volumes ejectDisk:@"/dev/sde" error:&message] == GWUnmountDone &&
             [Command(1) isEqual:@"/usr/sbin/eject /dev/sde"],
         "a disk with nothing mounted can still be ejected");
    PASS([volumes ejectVolume:Named(list, @"/") error:&message] == GWUnmountRefused,
         "ejecting the root file system is refused");
    [commands removeAllObjects];
    PASS([volumes ejectDisk:@"/dev/nvme0n1" error:&message] == GWUnmountRefused &&
             [commands count] == 0,
         "and so is the disk that holds it");
    {
      GWVolumes *bsd = MakeVolumes(GWSystemFreeBSD, @"/dev/da0s1 /media/S msdosfs rw\n", @[]);
      [commands removeAllObjects];
      [bsd ejectVolume:[[bsd currentVolumes] lastObject] error:&message];
      PASS([Command(2) isEqual:@"/usr/sbin/camcontrol eject da0"],
           "FreeBSD ejects through camcontrol");
    }
    END_SET("eject (S-PLAT-607)")

    START_SET("rename (S-PLAT-611)")
    /* Root runs the helper itself, everyone else through sudo -A. */
    NSArray *elevate = geteuid() == 0 ? @[] : (@[ @"/usr/sbin/sudo", @"-A" ]);
    list = [volumes currentVolumes];
    PASS(![volumes canRenameVolume:Named(list, @"/media/ada/USB STICK")],
         "no rename without the helper");
    [volumes setRenameHelperPath:@"/bin/sh"];
    PASS([volumes canRenameVolume:Named(list, @"/media/ada/USB STICK")],
         "a labelled disk on Linux can be renamed through the helper");
    PASS(![volumes canRenameVolume:Named(list, @"/mnt/nfs")] &&
             ![volumes canRenameVolume:Named(list, @"/media/ada/Image")] &&
             ![volumes canRenameVolume:Named(list, @"/run/media/ada/Win")] &&
             ![volumes canRenameVolume:Named(list, @"/")],
         "a share, a read-only image, a FUSE disk and the startup disk cannot");
    [commands removeAllObjects];
    PASS([volumes renameVolume:Named(list, @"/media/ada/USB STICK")
                            to:@"Twelve chars"
                         error:&message] == nil &&
             [commands count] == 0 && [message length] > 0,
         "a name the file system would not take as it is is refused before anything runs");
    PASS(
        [[volumes renameVolume:Named(list, @"/media/ada/DATA")
                            to:@"\U0001F600 Ab; rm"
                         error:&message] isEqual:@"/media/ada/DATA"] &&
            [[commands lastObject] isEqual:[elevate arrayByAddingObjectsFromArray:(@[
                                                      @"/bin/sh", @"/dev/sdb2", @"\U0001F600 Ab; rm"
                                                    ])]],
        "the helper runs elevated with the name as one argument; ext stays mounted");
    PASS([[Named([volumes currentVolumes], @"/media/ada/DATA") name] isEqual:@"\U0001F600 Ab; rm"],
         "the new name shows at once");
    {
      /* FAT is unmounted for its label and the system mounts it again
       * under its new name; the helper is asked to do the same. */
      __block NSString *table = @"/dev/sdb1 /media/ada/USB\\040STICK vfat rw 0 0\n"
                                @"/dev/loop5 /media/ada/Pics ext4 rw 0 0\n";
      GWVolumes *fat = MakeVolumes(GWSystemLinux, @"", @[ labels ]);
      [fat setTableReader:^NSArray * {
        return [GWMountEntry entriesFromTable:table];
      }];
      [fat setRunner:^int(NSString *tool, NSArray *arguments, NSString **output) {
        [commands addObject:[@[ tool ] arrayByAddingObjectsFromArray:arguments]];
        table = @"/dev/sdb1 /media/ada/PHOTOS vfat rw 0 0\n";
        return 0;
      }];
      [fat setRenameHelperPath:@"/bin/sh"];
      PASS([fat canRenameVolume:Named([fat currentVolumes], @"/media/ada/Pics")],
           "a disk image mounted read-write can be renamed too");
      [commands removeAllObjects];
      PASS([[fat renameVolume:Named([fat currentVolumes], @"/media/ada/USB STICK")
                           to:@"PHOTOS"
                        error:&message] isEqual:@"/media/ada/PHOTOS"] &&
               [[commands lastObject]
                   isEqual:[elevate arrayByAddingObjectsFromArray:(@[
                                      @"/bin/sh", @"/dev/sdb1", @"PHOTOS", @"PHOTOS"
                                    ])]],
           "the folder named after the old label follows the new one");
      PASS([[fat removals] takeExpectedRemovalOfPath:@"/media/ada/USB STICK" at:[NSDate date]],
           "and its disappearance is expected, not a removal to warn about");
      [fat setToolLocator:^NSString *(NSString *name) {
        return [name isEqual:@"fatlabel"] ? nil
                                          : [@"/usr/sbin" stringByAppendingPathComponent:name];
      }];
      PASS(![fat canRenameVolume:Named([fat currentVolumes], @"/media/ada/PHOTOS")],
           "not without the file system's labelling program");
    }
    {
      GWVolumes *open = MakeVolumes(GWSystemOpenBSD, @"/dev/sd1i /media/S msdosfs rw\n", @[]);
      [open setRenameHelperPath:@"/bin/sh"];
      PASS(![open canRenameVolume:[[open currentVolumes] lastObject]],
           "not where the label cannot be read back (OpenBSD)");
    }
    END_SET("rename (S-PLAT-611)")

    START_SET("watching (S-PLAT-604, S-PLAT-612)")
    {
      __block GWVolumeChanges *seen = nil;
      __block NSUInteger calls = 0;
      __block BOOL onMain = NO;
      NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:3];
      NSDate *stopped;
      [volumes startWatching:^(GWVolumeChanges *changes, NSArray *all) {
        calls++;
        onMain = [NSThread isMainThread];
        [seen release];
        seen = [changes retain];
      }];
      /* A modal panel's run loop has its event source; a timer stands in
       * for it, since a mode with no source returns at once. */
      [[NSRunLoop currentRunLoop] addTimer:[NSTimer timerWithTimeInterval:60
                                                                   target:volumes
                                                                 selector:@selector(class)
                                                                 userInfo:nil
                                                                  repeats:NO]
                                   forMode:NSModalPanelRunLoopMode];
      while (seen == nil && [limit timeIntervalSinceNow] > 0) {
        @autoreleasepool {
          [[NSRunLoop currentRunLoop] runMode:NSModalPanelRunLoopMode
                                   beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
      }
      PASS(seen != nil && [[seen appeared] count] == 8 && onMain,
           "the first reading arrives on the main thread, also in the modal mode");
#if defined(__linux__)
      PASS([[volumes watchMechanism] isEqual:@"poll"],
           "Linux waits on the table's poll event, no timer");
#endif
      stopped = [NSDate date];
      [volumes stopWatching];
      PASS([[NSDate date] timeIntervalSinceDate:stopped] < 1.0,
           "the watcher stops at once through its pipe");
      PASS(calls == 1, "nothing is told while the table does not change");
      [seen release];
    }
    END_SET("watching (S-PLAT-604, S-PLAT-612)")

    START_SET("S-DESK-043 an unmount the command line tools announce")
    {
      GWVolumes *watched = MakeVolumes(GWSystemLinux, LinuxTable, @[]);
      NSString *file = [top stringByAppendingPathComponent:@"announced"];
      NSArray *all = [watched currentVolumes];
      __block NSArray *seen = nil;
      NSDate *limit;

      PASS_EQUAL(GWAnnouncedMountPoints(@[ @"/media/ada/DATA" ], all), @[ @"/media/ada/DATA" ],
                 "an announced mount point names its volume");
      PASS_EQUAL(GWAnnouncedMountPoints(@[ @"/dev/loop3" ], all), @[ @"/media/ada/Image" ],
                 "an announced device names the volume on it");
      PASS_EQUAL(GWAnnouncedMountPoints(@[ @"/dev/sdb" ], all),
                 (@[ @"/media/ada/USB STICK", @"/media/ada/DATA" ]),
                 "an announced disk names every volume on it");
      PASS_EQUAL(GWAnnouncedMountPoints(@[ @"/media/ada" ], all), @[],
                 "a folder holding volumes names none of them");
      PASS_EQUAL(GWUnmountAnnouncementFile, @"/tmp/.gw-umount-flag",
                 "the tools and the application meet at the file of both generations");

      [watched setAnnouncementFile:file];
      [watched startWatching:^(GWVolumeChanges *changes, NSArray *volumes) {
        [seen release];
        seen = [volumes retain];
      }];
      for (limit = [NSDate dateWithTimeIntervalSinceNow:3];
           seen == nil && [limit timeIntervalSinceNow] > 0;) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
      }
      /* The desktop and the shell services each watch for themselves. */
      GWVolumes *other = MakeVolumes(GWSystemLinux, LinuxTable, @[]);
      __block int told = 0;

      [other setAnnouncementFile:file];
      [other startWatching:^(GWVolumeChanges *changes, NSArray *volumes) {
        told++;
      }];
      for (limit = [NSDate dateWithTimeIntervalSinceNow:3];
           told == 0 && [limit timeIntervalSinceNow] > 0;) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
      }
      [@"/dev/sdb\n" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
      /* The watcher wakes for a change of the table. */
      [watched deliverFromWatcher];
      [other deliverFromWatcher];
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
      PASS([[watched removals] takeExpectedRemovalOfPath:@"/media/ada/DATA" at:[NSDate date]] &&
               [[watched removals] takeExpectedRemovalOfPath:@"/media/ada/USB STICK"
                                                          at:[NSDate date]],
           "an eject from the command line raises no removal alert for the disk's volumes");
      PASS(![[watched removals] takeExpectedRemovalOfPath:@"/media/ada/Image" at:[NSDate date]],
           "a volume it did not name still alerts when it goes");

      [watched deliverFromWatcher];
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
      PASS(![[watched removals] takeExpectedRemovalOfPath:@"/media/ada/DATA" at:[NSDate date]],
           "a watcher takes an announcement once");
      PASS([[other removals] takeExpectedRemovalOfPath:@"/media/ada/DATA" at:[NSDate date]],
           "a second watcher learns of the same announcement");
      [other stopWatching];

      [@"/media/ada/Image\n" writeToFile:file
                              atomically:NO
                                encoding:NSUTF8StringEncoding
                                   error:NULL];
      [manager setAttributes:@{ NSFileModificationDate : [NSDate dateWithTimeIntervalSinceNow:-60] }
                ofItemAtPath:file
                       error:NULL];
      [watched deliverFromWatcher];
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
      PASS(
          ![[watched removals] takeExpectedRemovalOfPath:@"/media/ada/Image" at:[NSDate date]],
          "an announcement older than thirty seconds, of an unmount that failed, silences nothing");
      [watched stopWatching];
      [seen release];
    }
    END_SET("S-DESK-043 an unmount the command line tools announce")

    START_SET("a busy volume names who uses it (S-PLAT-618)")
    list = [volumes currentVolumes];
    [answers removeAllObjects];
    [answers setObject:@[ @32, @"umount: target is busy" ] forKey:@"umount"];
    [answers setObject:@[
      @1, (@"find: '/proc/1/fd': Permission denied\n/proc/2000001/cwd\n"
           @"/proc/2000001/fd/7\n/proc/2000002/exe\n")
    ]
                forKey:@"find"];
    [volumes setProgramNamer:^NSArray *(NSArray *pids) {
      return [pids isEqual:@[ @2000001, @2000002 ]] ? @[ @"Player", @"Terminal (bash)" ] : @[];
    }];
    [commands removeAllObjects];
    message = nil;
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountBusy &&
             [message isEqual:@"It is in use by Player, Terminal (bash). Close what is open there, "
                              @"then try again."],
         "every program, once, and not the tool's own words");
    PASS(!Ran(@"sudo"), "without asking for a password");
    [answers setObject:@[ @32, @"umount: Ziel wird gerade benutzt" ] forKey:@"umount"];
    [answers setObject:@[ @32, @"umount: Ziel wird gerade benutzt" ] forKey:@"sudo"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountBusy &&
             [message rangeOfString:@"Player"].location != NSNotFound,
         "also when the system answers in another language");
    [answers setObject:@[ @32, @"umount: target is busy" ] forKey:@"umount"];
    [answers setObject:@[ @1, @"" ] forKey:@"find"];
    [answers setObject:@[ @0, @"/proc/2000001/cwd\n/proc/2000002/cwd\n" ] forKey:@"sudo"];
    [volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO error:&message];
    PASS([message rangeOfString:@"Player"].location != NSNotFound,
         "a program of another user is found as the administrator");
    [answers setObject:@[ @1, @"" ] forKey:@"sudo"];
    [volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO error:&message];
    PASS([message rangeOfString:@"no program"].location != NSNotFound,
         "a system that names nobody is said to");
    [volumes setProgramNamer:^NSArray *(NSArray *pids) {
      return GWProgramTitles(pids);
    }];
    END_SET("a busy volume names who uses it (S-PLAT-618)")

    START_SET("letting go before an unmount (S-PLAT-617)")
    {
      NSMutableArray *told = [NSMutableArray array];
      NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
      NSMutableArray *observers = [NSMutableArray array];
      for (NSString *name in @[ GWDiskWillLeaveNotification, GWDiskStaysNotification ]) {
        [observers addObject:[center addObserverForName:name
                                                 object:nil
                                                  queue:nil
                                             usingBlock:^(NSNotification *note) {
                                               [told addObject:name];
                                               [told addObject:[[note userInfo]
                                                                   objectForKey:GWDiskPathKey]];
                                             }]];
      }
      list = [volumes currentVolumes];
      [answers removeAllObjects];
      [volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO error:&message];
      NSArray *one = @[ GWDiskWillLeaveNotification, @"/media/ada/DATA" ];
      PASS([told isEqual:one] && !GWDiskIsLeaving(@"/media/ada/DATA"),
           "the application is told first, and once when the disk went");
      [told removeAllObjects];
      [answers setObject:@[ @1, @"refused" ] forKey:@"umount"];
      [answers setObject:@[ @1, @"refused" ] forKey:@"sudo"];
      [volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO error:&message];
      NSArray *both = @[
        GWDiskWillLeaveNotification, @"/media/ada/DATA", GWDiskStaysNotification, @"/media/ada/DATA"
      ];
      PASS([told isEqual:both] && !GWDiskIsLeaving(@"/media/ada/DATA"),
           "and that the disk stays when it did not");
      [answers removeAllObjects];
      for (id observer in observers) {
        [center removeObserver:observer];
      }
    }
    END_SET("letting go before an unmount (S-PLAT-617)")

    START_SET("what the unmount tools answer (S-PLAT-606)")
    list = [volumes currentVolumes];
    [answers removeAllObjects];
    [answers setObject:@[ @3, @"not a volume it manages" ] forKey:@"umount"];
    [answers setObject:@[ @3, @"not a volume it manages" ] forKey:@"sudo"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountNotManaged,
         "status 3 is a volume the tool does not manage");
    [answers setObject:@[ @1, @"refused" ] forKey:@"umount"];
    [answers setObject:@[ @1, @"refused" ] forKey:@"sudo"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountFailed &&
             [message isEqual:@"refused"],
         "status 1 is a refusal, with its reason");
    [commands removeAllObjects];
    [answers setObject:@[ @4, @"" ] forKey:@"umount"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountBusy &&
             !Ran(@"-f /media/ada/DATA"),
         "status 4 is a busy volume: the call fails and nothing is forced");
    [answers removeAllObjects];
    END_SET("what the unmount tools answer (S-PLAT-606)")

    START_SET("through the disk arbitration daemon (S-PLAT-615)")
    {
      GWVolumes *next = MakeVolumes(GWSystemFreeBSD, @"/dev/da0s1 /media/S msdosfs rw\n", @[]);
      GWVolume *stick = [[next currentVolumes] lastObject];
      hasDiskArbitration = YES;
      [answers removeAllObjects];
      [commands removeAllObjects];
      PASS([next unmountVolume:stick force:NO error:&message] == GWUnmountDone &&
               [commands count] == 1 &&
               [Command(0) isEqual:@"/usr/sbin/gw-diskarb unmount /media/S"],
           "a volume the daemon manages is unmounted through it");
      [commands removeAllObjects];
      [next unmountVolume:stick force:YES error:&message];
      PASS([commands count] == 1 &&
               [Command(0) isEqual:@"/usr/sbin/gw-diskarb unmount -f /media/S"],
           "by force as well");
      [answers setObject:@[ @1, @"refused" ] forKey:@"gw-diskarb"];
      [commands removeAllObjects];
      PASS([next unmountVolume:stick force:NO error:&message] == GWUnmountFailed &&
               [commands count] == 1 && [message isEqual:@"refused"],
           "and through nothing else when it refuses: no password is asked for");
      [answers setObject:@[ @3, @"" ] forKey:@"gw-diskarb"];
      [commands removeAllObjects];
      PASS([next unmountVolume:stick force:NO error:&message] == GWUnmountDone &&
               [commands count] == 2 && [Command(1) isEqual:@"/usr/sbin/umount /media/S"],
           "a volume it does not manage goes the way of any other");
      [commands removeAllObjects];
      PASS([next ejectDisk:@"/dev/da0" error:&message] == GWUnmountDone &&
               [Command([commands count] - 1) isEqual:@"/usr/sbin/camcontrol eject da0"],
           "so does a disk");
      [answers removeAllObjects];
      [commands removeAllObjects];
      PASS([next ejectVolume:stick error:&message] == GWUnmountDone && [commands count] == 2 &&
               [Command(1) isEqual:@"/usr/sbin/gw-diskarb eject /dev/da0"],
           "a disk it manages is ejected through it");
      hasDiskArbitration = NO;
    }
    END_SET("through the disk arbitration daemon (S-PLAT-615)")

    START_SET("a pool on a stick (S-PLAT-619)")
    {
      NSString *table = @"tank /media/tank zfs ro\ntmpfs /tmp tmpfs rw\n"
                         "/dev/da0s1 /media/S msdosfs rw\n"
                         "tank/home /media/home zfs rw\nzroot /pool zfs rw\n"
                         "scratch /media/scratch nullfs rw\n/dev/fuse /media/F fuse.exfat rw\n";
      GWVolumes *next = MakeVolumes(GWSystemFreeBSD, table, @[]);
      GWVolume *pool;
      __block int calls = 0, refusals = 0;

      [next setDiskLookupDelay:0];
      hasDiskArbitration = YES;
      [next setRunner:[[^int(NSString *tool, NSArray *arguments, NSString **output) {
              [commands addObject:[@[ tool ] arrayByAddingObjectsFromArray:arguments]];
              if ([[arguments firstObject] isEqual:@"disk"]) {
                if (calls++ < refusals) {
                  return 3;
                }
                *output = @"da0s3\n";
              }
              return 0;
            } copy] autorelease]];

      [commands removeAllObjects];
      pool = Named([next currentVolumes], @"/media/tank");
      PASS(pool.kind == GWVolumeKindOther && [commands count] == 0,
           "reading the volumes never waits for the daemon");
      [next deliverFromWatcher];
      pool = Named([next currentVolumes], @"/media/tank");
      PASS([pool.wholeDisk isEqual:@"/dev/da0"] && pool.kind == GWVolumeKindDisk && pool.ejectable,
           "the watcher learns which disk holds it");
      PASS([[next volumeAtPath:@"/media/tank"].wholeDisk isEqual:@"/dev/da0"],
           "which a path in it answers as well");
      PASS(pool.listedInSidebar && pool.warnsWhenRemoved,
           "it is in the sidebar, and is missed when it is pulled out");
      PASS(!GWVolumeCanBeFormatted(pool) && ![next canRenameVolume:pool],
           "but is not formatted or renamed as a file system on a device");
      [next deliverFromWatcher];
      [next deliverFromWatcher];
      PASS(calls == 1 &&
               [Named([next currentVolumes], @"/media/tank").wholeDisk isEqual:@"/dev/da0"] &&
               Ran(@"gw-diskarb disk /media/tank") && [commands count] == 1,
           "asked once, and only about a pool itself in a volume folder");
      [commands removeAllObjects];
      PASS([next ejectVolume:Named([next currentVolumes], @"/media/S")
                       error:&message] == GWUnmountDone &&
               Ran(@"gw-diskarb unmount /media/tank") &&
               [Command([commands count] - 1) isEqual:@"/usr/sbin/gw-diskarb eject /dev/da0"],
           "ejecting the disk unmounts it first");
      [commands removeAllObjects];
      PASS([next ejectVolume:Named([next currentVolumes], @"/media/tank")
                       error:&message] == GWUnmountDone &&
               Ran(@"gw-diskarb unmount /media/S") && Ran(@"gw-diskarb unmount /media/tank") &&
               [Command([commands count] - 1) isEqual:@"/usr/sbin/gw-diskarb eject /dev/da0"],
           "ejecting the pool ejects the stick, with what else is on it");
      [next setRunner:Runner()];
      [answers removeAllObjects];
      [answers setObject:@[ @0, @"da1s3\n" ] forKey:@"gw-diskarb"];
      [commands removeAllObjects];
      [next ejectVolume:Named([next currentVolumes], @"/media/tank") error:&message];
      PASS([Command([commands count] - 1) isEqual:@"/usr/sbin/gw-diskarb eject /dev/da1"] &&
               !Ran(@"/media/S"),
           "a stick that has got another name meanwhile is the one that is ejected");
      [answers removeAllObjects];

      ShownVolumes *shown = [[[ShownVolumes alloc]
          initWithSystem:GWSystemFreeBSD
              classifier:[[[GWVolumeClassifier alloc] initWithSystem:GWSystemFreeBSD
                                                                user:@"ada"
                                                    labelDirectories:@[]] autorelease]]
          autorelease];
      [shown setDiskLookupDelay:0];
      [shown setTableReader:^NSArray * {
        return [GWMountEntry entriesFromTable:@"tank /media/tank zfs ro\n"];
      }];
      [shown setToolLocator:[next toolLocator]];
      [shown setRunner:[next runner]];
      [answers setObject:@[ @0, @"da0s3\n" ] forKey:@"gw-diskarb"];
      [commands removeAllObjects];
      [shown deliverFromWatcher];
      PASS([commands count] == 3 && [Command(0) isEqual:@"shown /media/tank tank"] &&
               [Command(1) hasSuffix:@"disk /media/tank"] &&
               [Command(2) isEqual:@"shown /media/tank /dev/da0"],
           "volumes are shown before the daemon is asked, and again with what it said");
      [commands removeAllObjects];
      [shown deliverFromWatcher];
      PASS([commands count] == 1, "and once when there is nothing to learn");
      [answers removeAllObjects];

      next = MakeVolumes(GWSystemFreeBSD, table, @[]);
      [next setDiskLookupDelay:0];
      [next setRunner:[[^int(NSString *tool, NSArray *arguments, NSString **output) {
              if (calls++ < refusals) {
                return 3;
              }
              *output = @"da0s3\n";
              return 0;
            } copy] autorelease]];
      calls = 0;
      refusals = 2;
      [next deliverFromWatcher];
      PASS([Named([next currentVolumes], @"/media/tank").wholeDisk isEqual:@"/dev/da0"],
           "the daemon may note the disk only after the mount shows");

      next = MakeVolumes(GWSystemFreeBSD, table, @[]);
      [next setDiskLookupDelay:0];
      [next setRunner:[[^int(NSString *tool, NSArray *arguments, NSString **output) {
              calls++;
              return 3;
            } copy] autorelease]];
      calls = 0;
      [next deliverFromWatcher];
      [next deliverFromWatcher];
      PASS(calls == 5 && Named([next currentVolumes], @"/media/tank").kind == GWVolumeKindOther,
           "a pool on no disk is asked about a few times, then left alone");

      __block BOOL left = NO, letGo = NO;
      next = MakeVolumes(GWSystemFreeBSD, table, @[]);
      [next setDiskLookupDelay:0];
      [next setTableReader:^NSArray * {
        return [GWMountEntry entriesFromTable:left ? @"" : table];
      }];
      [next setRunner:[[^int(NSString *tool, NSArray *arguments, NSString **output) {
              [commands addObject:[@[ tool ] arrayByAddingObjectsFromArray:arguments]];
              if ([[arguments firstObject] isEqual:@"disk"]) {
                *output = @"da0s3\n";
                return 0;
              }
              if ([[arguments firstObject] isEqual:@"unmount"]) {
                left = YES;
              }
              return letGo ? 0 : 4;
            } copy] autorelease]];
      [next deliverFromWatcher];
      pool = Named([next currentVolumes], @"/media/tank");
      [commands removeAllObjects];
      message = nil;
      PASS([next ejectVolume:pool error:&message] == GWUnmountBusy && [message length] > 0 &&
               !Ran(@"gw-diskarb eject"),
           "a pool that is unmounted but not let go of is not said to be ejected (S-PLAT-621)");
      PASS([commands count] == 2 && !Ran(@"sudo") && !Ran(@"umount /"),
           "no password is asked for, and nobody is looked for in a folder that is gone");
      left = NO;
      letGo = YES;
      PASS([next ejectVolume:pool error:&message] == GWUnmountDone, "one that is, is");

      __block int opened = 0;
      [commands removeAllObjects];
      [next setRunner:[[^int(NSString *tool, NSArray *arguments, NSString **output) {
              [commands addObject:[@[ tool ] arrayByAddingObjectsFromArray:arguments]];
              *output = @"";
              return opened;
            } copy] autorelease]];
      PASS([next openPoolReadOnly:@"/dev/da0s3" error:&message] == GWUnmountDone &&
               [commands count] == 1 && Ran(@"gw-diskarb open-readonly /dev/da0s3"),
           "a pool is opened read-only through the daemon alone (S-PLAT-621)");
      opened = 1;
      [commands removeAllObjects];
      PASS([next openPoolReadOnly:@"/dev/da0s3" error:&message] == GWUnmountFailed &&
               [commands count] == 1,
           "and in no other way when it refuses");
      hasDiskArbitration = NO;
      [commands removeAllObjects];
      PASS([next openPoolReadOnly:@"/dev/da0s3" error:&message] == GWUnmountNotManaged &&
               [commands count] == 0,
           "a system without the daemon runs nothing");
      hasDiskArbitration = YES;

      __block BOOL fails = YES;
      next = MakeVolumes(GWSystemFreeBSD, table, @[]);
      [next setDiskLookupDelay:0];
      [next setRunner:[[^int(NSString *tool, NSArray *arguments, NSString **output) {
              calls++;
              return fails ? 14 : 0;
            } copy] autorelease]];
      calls = 0;
      [next deliverFromWatcher];
      PASS(calls == 1, "a daemon that does not answer in time is not asked again and again");

      table = @"/dev/da0s1 /media/S msdosfs rw\n/dev/da1p1 /media/U ufs rw\n"
               "/dev/cd0 /media/CD cd9660 ro\n/dev/da2s1 /media/X fuse.exfat rw\n"
               "scratch /media/scratch nullfs rw\n";
      shown = [[[ShownVolumes alloc]
          initWithSystem:GWSystemFreeBSD
              classifier:[[[GWVolumeClassifier alloc] initWithSystem:GWSystemFreeBSD
                                                                user:@"ada"
                                                    labelDirectories:@[]] autorelease]]
          autorelease];
      [shown setTableReader:^NSArray * {
        return [GWMountEntry entriesFromTable:table];
      }];
      [shown setToolLocator:[next toolLocator]];
      [shown setRunner:Runner()];
      [commands removeAllObjects];
      [shown deliverFromWatcher];
      PASS(!Ran(@"gw-diskarb") && [commands count] == 5,
           "without a pool, nothing is asked and each volume is shown once");
      for (GWVolume *volume in [shown currentVolumes]) {
        if (![[volume mountPoint] isEqual:@"/media/X"]) {
          [commands removeAllObjects];
          [shown ejectVolume:volume error:&message];
          PASS(!Ran(@"gw-diskarb disk") && !Ran(@"open-readonly"),
               "ejecting %s asks nothing about pools", [[volume mountPoint] UTF8String]);
        }
      }

      table = @"tank /media/tank zfs ro\n";
      GWVolumes *one = [GWVolumes systemVolumes], *other = [GWVolumes systemVolumes];
      for (GWVolumes *each in @[ one, other ]) {
        [each setTableReader:^NSArray * {
          return [GWMountEntry entriesFromTable:table];
        }];
        [each setToolLocator:[next toolLocator]];
        [each setRunner:Runner()];
      }
      [answers setObject:@[ @0, @"da0s3\n" ] forKey:@"gw-diskarb"];
      [one deliverFromWatcher];
      PASS([Named([other currentVolumes], @"/media/tank") listedInSidebar],
           "what the watcher learned, the sidebar's own reading knows");
      [answers removeAllObjects];

      hasDiskArbitration = NO;
      next = MakeVolumes(GWSystemLinux, table, @[]);
      [commands removeAllObjects];
      [next deliverFromWatcher];
      pool = Named([next currentVolumes], @"/media/tank");
      PASS(!Ran(@"gw-diskarb") && pool.kind == GWVolumeKindOther && !pool.ejectable &&
               pool.listedInSidebar,
           "without the helper a pool whose disk is unknown is in the sidebar, without Eject");
      [commands removeAllObjects];
      [next ejectVolume:pool error:&message];
      PASS([Command([commands count] - 1) isEqual:@"/usr/sbin/umount /media/tank"],
           "and is unmounted as before");
    }
    END_SET("a pool on a stick (S-PLAT-619)")

    START_SET("a ZFS pool without the disk arbitration daemon (S-PLAT-619)")
    {
      NSString *table = @"isos /Volumes/isos zfs rw\nisos/A /Volumes/isos/A zfs rw\nwide/Films "
                        @"/Volumes/Films zfs rw\n"
                         "tank/home /home/ada zfs rw\n/dev/sdd1 /media/ada/EFISYS vfat rw\n";
      NSString *pools = @"isos\t111G\t892M\tONLINE\t-\n\t/dev/sdd2\t112G\tONLINE\n"
                         "wide\t2T\t1G\tONLINE\t-\n\tmirror-0\t2T\tONLINE\n"
                         "\t/dev/sde1\t2T\tONLINE\n\t/dev/sdf1\t2T\tONLINE\n"
                         "bare\t1G\t1M\tONLINE\t-\n\t/dev/sdd3\t1G\tONLINE\n"
                         "filed\t1G\t1M\tONLINE\t-\n\t/var/pool.img\t1G\tONLINE\n";
      GWVolumes *next = MakeVolumes(GWSystemLinux, table, @[]);
      __block BOOL open = NO;
      GWVolume *isos, *films;

      hasDiskArbitration = NO;
      [next setRunner:[[^int(NSString *tool, NSArray *arguments, NSString **output) {
              NSArray *command = [@[ tool ] arrayByAddingObjectsFromArray:arguments];
              [commands addObject:command];
              if ([[arguments firstObject] isEqual:@"list"]) {
                *output = pools;
              }
              if (open && [command containsObject:@"export"]) {
                *output = @"cannot export 'isos': pool is busy\n";
                return 1;
              }
              return 0;
            } copy] autorelease]];
      PASS([[GWDevicesOfPools(pools) objectForKey:@"wide"]
               isEqual:(@[ @"/dev/sde1", @"/dev/sdf1" ])] &&
               [GWDevicesOfPools(@"no pools available\n") count] == 0,
           "the devices of each pool are read, without its groups");

      [next deliverFromWatcher];
      isos = Named([next currentVolumes], @"/Volumes/isos");
      films = Named([next currentVolumes], @"/Volumes/Films");
      PASS([isos.wholeDisk isEqual:@"/dev/sdd"] && isos.kind == GWVolumeKindDisk &&
               isos.ejectable && isos.listedInSidebar,
           "a pool on one disk belongs to it and is in the sidebar");
      PASS(films.kind == GWVolumeKindOther && films.listedInSidebar,
           "one on two disks belongs to neither and is in the sidebar too");
      PASS(!Named([next currentVolumes], @"/home/ada").listedInSidebar,
           "a file system of the computer itself is not");

      [commands removeAllObjects];
      PASS([next ejectVolume:isos error:&message] == GWUnmountDone &&
               Ran(@"umount /Volumes/isos") && Ran(@"umount /media/ada/EFISYS") &&
               Ran(@"zpool export isos") && Ran(@"zpool export bare") && !Ran(@"export wide") &&
               !Ran(@"export filed") &&
               [Command([commands count] - 1) isEqual:@"/usr/sbin/eject /dev/sdd"],
           "Eject closes every pool on the disk before the disk goes");
      PASS([Command(1) hasSuffix:@"umount /Volumes/isos/A"],
           "what is mounted inside another volume is unmounted first");

      open = YES;
      [commands removeAllObjects];
      PASS([next ejectVolume:isos error:&message] == GWUnmountBusy && !Ran(@"sbin/eject"),
           "a pool that cannot be closed keeps its disk");
    }
    END_SET("a ZFS pool without the disk arbitration daemon (S-PLAT-619)")

    START_SET("S-PLAT-613 what a failed eject says")
    PASS(GWEjectFailureText(GWUnmountFailed,
                            @"2026-12-22 04:00:06 SudoAskPass[1:1] noise\nsudo: no password was "
                            @"provided\nsudo: a password is required") == nil,
         "a dismissed password question says nothing");
    PASS([GWEjectFailureText(GWUnmountFailed, @"sudo: 3 incorrect password attempts")
             isEqual:@"The administrator password was not accepted."],
         "a wrong password");
    PASS([GWEjectFailureText(GWUnmountBusy, @"umount: /media/x: target is busy.")
             isEqual:@"umount: /media/x: target is busy."],
         "a busy volume: the message, which names who uses it");
    PASS([GWEjectFailureText(GWUnmountFailed, @"SudoAskPass[2] Eau+Behaviors.m: 27")
             isEqual:@"The system could not unmount it."],
         "never the tool's own output");
    END_SET("S-PLAT-613 what a failed eject says")

    START_SET("the file system type of a path (S-PLAT-603)")
    {
      NSString *type = GWFileSystemTypeOfPath(top);

      PASS(GWFileSystemTypeOfPath([top stringByAppendingPathComponent:@"gone/none"]) == nil,
           "a path that does not exist has no type");
      PASS(type == nil || ([type length] > 0 && [type isEqual:[type lowercaseString]]),
           "a type is the system's own name, in lower case, or unknown");
    }
    END_SET("the file system type of a path (S-PLAT-603)")

    [volumes release];
    [manager removeItemAtPath:top error:NULL];
  }
  return 0;
}
