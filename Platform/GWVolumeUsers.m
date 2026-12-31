/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Written from the find(1), proc(5) and fstat(1) manuals. */

#import "GWVolumeUsers.h"
#import "GWApplicationWindows.h"
#import "GWLocalization.h"

#include <unistd.h>

NSString *GWVolumeUsersTool(GWSystem system)
{
  switch (system) {
    case GWSystemLinux:
      return @"find";
    case GWSystemFreeBSD:
    case GWSystemOpenBSD:
    case GWSystemNetBSD:
      return @"fstat";
    default:
      return nil;
  }
}

/* text as a find pattern that matches only itself. */
static NSString *LiteralPattern(NSString *text)
{
  NSMutableString *pattern = [NSMutableString string];
  for (NSUInteger i = 0; i < [text length]; i++) {
    NSString *character = [text substringWithRange:NSMakeRange(i, 1)];
    if ([@"\\*?[" rangeOfString:character].location != NSNotFound) {
      [pattern appendString:@"\\"];
    }
    [pattern appendString:character];
  }
  return pattern;
}

NSArray *GWVolumeUsersArguments(GWSystem system, NSString *mountPoint)
{
  if (system == GWSystemLinux) {
    /* /proc/<pid>/cwd, exe and root, and what lies in fd and map_files:
     * all links that name the file, so the disk itself is not asked. */
    NSString *pattern = LiteralPattern(mountPoint);
    return @[
      @"/proc", @"-mindepth", @"2", @"-maxdepth", @"3", @"-path", @"/proc/[0-9]*", @"(", @"-lname",
      pattern, @"-o", @"-lname", [pattern stringByAppendingString:@"/*"], @")"
    ];
  }
  /* A device is asked about as a file of its own. */
  if ([mountPoint hasPrefix:@"/dev/"]) {
    return @[ mountPoint ];
  }
  /* -m, mapped files too, is FreeBSD's alone. */
  return system == GWSystemFreeBSD ? @[ @"-m", @"-f", mountPoint ] : @[ @"-f", mountPoint ];
}

static BOOL IsNumber(NSString *text)
{
  return
      [text length] > 0 &&
      [text
          rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"]
                                      invertedSet]]
              .location == NSNotFound;
}

/* USER CMD PID FD MOUNT ...: the command may hold spaces and numbers, so the
 * process is the number in front of a descriptor and a mount point. */
static int PidInFstatLine(NSString *line)
{
  static NSSet *words;
  if (words == nil) {
    words = [[NSSet alloc]
        initWithObjects:@"wd", @"root", @"text", @"mmap", @"jail", @"tr", @"ctty", nil];
  }
  NSArray *fields =
      [[line componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
          filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
  for (NSUInteger i = 2; i + 2 < [fields count]; i++) {
    NSString *descriptor = [[fields objectAtIndex:i + 1]
        stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"*"]];
    NSString *mount = [fields objectAtIndex:i + 2];
    if (IsNumber([fields objectAtIndex:i]) &&
        ([mount hasPrefix:@"/"] || [mount isEqualToString:@"-"]) &&
        (IsNumber(descriptor) || [words containsObject:descriptor])) {
      return [[fields objectAtIndex:i] intValue];
    }
  }
  return 0;
}

NSArray *GWVolumeUsersInOutput(GWSystem system, NSString *output)
{
  NSMutableSet *pids = [NSMutableSet set];
  for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
    int pid = 0;
    if (system != GWSystemLinux) {
      pid = PidInFstatLine(line);
    }
    else if ([line hasPrefix:@"/proc/"]) {
      pid = [[line substringFromIndex:[@"/proc/" length]] intValue];
    }
    if (pid > 0) {
      [pids addObject:@(pid)];
    }
  }
  return [[pids allObjects] sortedArrayUsingSelector:@selector(compare:)];
}

/* "Terminal" for /System/Applications/Terminal.app/Terminal. */
static NSString *ApplicationOf(NSString *executable)
{
  for (NSString *part in [executable pathComponents]) {
    if ([[part pathExtension] isEqualToString:@"app"]) {
      return [part stringByDeletingPathExtension];
    }
  }
  return nil;
}

NSString *GWProgramTitle(NSString *executable, NSString *processName, NSString *owner)
{
  NSString *application = ApplicationOf(executable);
  if (application != nil) {
    return application;
  }
  NSString *program = [executable length] > 0 ? [executable lastPathComponent] : processName;
  if ([program length] == 0) {
    return nil;
  }
  application = ApplicationOf(owner);
  return application != nil ? [NSString stringWithFormat:@"%@ (%@)", application, program]
                            : program;
}

NSArray *GWProgramTitles(NSArray *pids)
{
  GWProcessTree *tree = [GWProcessTree currentTree];
  NSDictionary *names = [GWProcessTree processNamesOfUser:-1];
  /* What Filer itself was started from is the session, not the program
   * somebody works in. */
  NSMutableSet *session = [NSMutableSet set];
  for (int pid = (int)getpid(); pid > 0 && ![session containsObject:@(pid)];
       pid = [tree parentOfPid:pid]) {
    [session addObject:@(pid)];
  }
  NSMutableSet *titles = [NSMutableSet set];
  for (NSNumber *pid in pids) {
    NSString *owner = nil;
    NSMutableSet *visited = [NSMutableSet set];
    for (int above = [tree parentOfPid:[pid intValue]];
         above > 1 && owner == nil && ![session containsObject:@(above)] &&
         ![visited containsObject:@(above)];
         above = [tree parentOfPid:above]) {
      [visited addObject:@(above)];
      NSString *executable = [GWProcessTree executableOfProcess:above];
      owner = ApplicationOf(executable) != nil ? executable : nil;
    }
    NSString *title = GWProgramTitle([GWProcessTree executableOfProcess:[pid intValue]],
                                     [names objectForKey:pid], owner);
    if (title != nil) {
      [titles addObject:title];
    }
  }
  return [[titles allObjects] sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
}

static NSString *Quoted(NSArray *names)
{
  return [NSString stringWithFormat:@"\"%@\"", [names componentsJoinedByString:@"\", \""]];
}

NSString *GWVolumeBusyText(NSArray *programs, NSArray *images, NSArray *inside)
{
  if ([programs count] > 0) {
    return [NSString
        stringWithFormat:GWLocalized(@"It is in use by %@. Close what is open there, then try "
                                     @"again.",
                                     @"why a volume cannot be ejected: programs"),
                         [programs componentsJoinedByString:@", "]];
  }
  if ([images count] > 0) {
    return [NSString
        stringWithFormat:GWLocalized(@"The disk image %@ on it is still open. Eject the image "
                                     @"first, then try again.",
                                     @"why a volume cannot be ejected: images"),
                         Quoted(images)];
  }
  if ([inside count] > 0) {
    return [NSString
        stringWithFormat:GWLocalized(@"The disk %@ is mounted inside it. Eject that disk first, "
                                     @"then try again.",
                                     @"why a volume cannot be ejected: disks"),
                         Quoted(inside)];
  }
  return GWLocalized(@"The system says it is in use, but no program has anything open on it. "
                     @"Try again in a moment.",
                     @"why a volume cannot be ejected");
}
