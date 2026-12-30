/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPreferencesDescriptions.h"
#import "GWLocalization.h"
#import "GWSettings.h"

@interface GWSettingDescription ()
@property (nonatomic, readwrite, copy) NSString *key;
@property (nonatomic, readwrite) GWSettingType type;
@property (nonatomic, readwrite) GWSettingStorage storage;
@property (nonatomic, readwrite, strong) id defaultValue;
@property (nonatomic, readwrite, copy) NSString *label;
@property (nonatomic, readwrite, copy) NSString *pane;
@property (nonatomic, readwrite, copy) NSString *tab;
@property (nonatomic, readwrite, copy) NSString *group;
@property (nonatomic, readwrite) double minimum;
@property (nonatomic, readwrite) double maximum;
@property (nonatomic, readwrite, copy) NSArray *stops;
@property (nonatomic, readwrite, copy) NSArray *choiceTitles;
@property (nonatomic, readwrite, copy) NSString *dependsOn;
@property (nonatomic, readwrite, copy) NSArray *rangeTitles;
@end

@implementation GWSettingDescription

- (NSUInteger)indexOfStopNearest:(double)value
{
  NSUInteger nearest = 0;
  for (NSUInteger i = 1; i < [_stops count]; i++) {
    if (fabs([[_stops objectAtIndex:i] doubleValue] - value) <
        fabs([[_stops objectAtIndex:nearest] doubleValue] - value)) {
      nearest = i;
    }
  }
  return nearest;
}

@end

NSString *const GWLiveInspectorKey = @"LiveInspector";
NSString *const GWSidebarShowsKeyPrefix = @"SidebarShows";

static GWSettingDescription *Describe(NSString *pane, NSString *key, GWSettingType type,
                                      id defaultValue, NSString *label)
{
  GWSettingDescription *d = [[GWSettingDescription alloc] init];
  d.pane = pane;
  d.key = key;
  d.type = type;
  d.defaultValue = defaultValue;
  d.label = label;
  return d;
}

/* A setting of the Advanced pane, whose rows are on tabs (S-PREF-106). */
static GWSettingDescription *Advanced(NSString *tab, NSString *key, GWSettingType type,
                                      id defaultValue, NSString *label)
{
  GWSettingDescription *d = Describe(@"Advanced", key, type, defaultValue, label);
  d.tab = tab;
  return d;
}

/* The toolkit posts its defaults notice only when it next saves the
 * defaults, so what follows the defaults (the desktop picture, the Dock)
 * would show a change late.  Posted at once after every write. */
static void AnnounceWrite(NSUserDefaults *defaults, NSString *pane, NSString *key)
{
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center postNotificationName:GWSettingsDidChangeNotification
                        object:nil
                      userInfo:@{ GWSettingsGroupKey : pane, GWSettingsKeyKey : key }];
  [center postNotificationName:NSUserDefaultsDidChangeNotification object:defaults];
}

/* The range a slider offers is exactly these values. */
static void SetStops(GWSettingDescription *d, NSArray *stops)
{
  d.stops = stops;
  d.minimum = [[stops firstObject] doubleValue];
  d.maximum = [[stops lastObject] doubleValue];
}

/* The nearest value a range of stops allows. */
static double Snapped(double value, GWSettingDescription *s)
{
  if ([s.stops count] == 0) {
    return value;
  }
  return [[s.stops objectAtIndex:[s indexOfStopNearest:value]] doubleValue];
}

/* A group is shown as its name and a colon, looked up whole (S-PREF-201). */
static NSString *const GroupCaptions[]
    __attribute__((unused)) = { GWLocalizedNoop(@"Dock:", @"group of settings"),
                                GWLocalizedNoop(@"Confirmation:", @"group of settings"),
                                GWLocalizedNoop(@"Terminal:", @"group of settings"),
                                GWLocalizedNoop(@"Get Info:", @"group of settings"),
                                GWLocalizedNoop(@"Local User:", @"group of settings"),
                                GWLocalizedNoop(@"Sections:", @"group of settings") };

@implementation GWPreferencesDescriptions

+ (NSArray *)paneNames
{
#if defined(_WIN32)
  return [self paneNamesWithDesktop:YES];
#else
  return [self paneNamesWithDesktop:NO];
#endif
}

+ (NSArray *)paneNamesWithDesktop:(BOOL)desktop
{
  NSMutableArray *names = [NSMutableArray
      arrayWithObjects:GWLocalizedNoop(@"General", @"pane of the Preferences"),
                       GWLocalizedNoop(@"Labels", @"pane of the Preferences"),
                       GWLocalizedNoop(@"Sidebar", @"pane of the Preferences"), nil];
  if (desktop) {
    [names addObject:GWLocalizedNoop(@"Desktop", @"pane of the Preferences")];
  }
  [names addObject:GWLocalizedNoop(@"Advanced", @"pane of the Preferences")];
  return names;
}

+ (NSArray *)allDescriptions
{
  static NSArray *table;
  if (table != nil) {
    return table;
  }
  NSMutableArray *t = [NSMutableArray array];
  GWSettingDescription *d;

  /* S-PREF-105 */
  [t addObject:Describe(@"General", @"SpringLoadedFolders", GWSettingBool, @YES,
                        GWLocalizedNoop(@"Spring-loaded folders and windows", @"setting"))];
  d = Describe(@"General", @"SpringLoadedFoldersDelay", GWSettingReal, @0.5,
               GWLocalizedNoop(@"Delay:", @"setting"));
  d.storage = GWSettingStoredAsText;
  d.minimum = 0.1;
  d.maximum = 2.0;
  d.rangeTitles = @[
    GWLocalizedNoop(@"Short", @"choice of a setting"),
    GWLocalizedNoop(@"Long", @"choice of a setting")
  ];
  d.dependsOn = @"SpringLoadedFolders";
  [t addObject:d];
  /* S-PREF-112: a switch for each place of the user and for each of the
   * other sections, in the sidebar's order. */
  NSArray *places = @[
    @[ @"Desktop", GWLocalizedNoop(@"Desktop", @"setting: part of the sidebar") ],
    @[ @"Home", GWLocalizedNoop(@"Home Folder", @"setting: part of the sidebar") ],
    @[ @"Applications", GWLocalizedNoop(@"Applications", @"setting: part of the sidebar") ],
    @[ @"Documents", GWLocalizedNoop(@"Documents", @"setting: part of the sidebar") ],
    @[ @"Downloads", GWLocalizedNoop(@"Downloads", @"setting: part of the sidebar") ],
    @[ @"Music", GWLocalizedNoop(@"Music", @"setting: part of the sidebar") ],
    @[ @"Pictures", GWLocalizedNoop(@"Pictures", @"setting: part of the sidebar") ],
    @[ @"Videos", GWLocalizedNoop(@"Videos", @"setting: part of the sidebar") ]
  ];
  NSArray *sections = @[
    @[ @"Domains", GWLocalizedNoop(@"Domains", @"setting: part of the sidebar") ],
    @[ @"Volumes", GWLocalizedNoop(@"Volumes", @"setting: part of the sidebar") ],
    @[ @"Shared", GWLocalizedNoop(@"Shared", @"setting: part of the sidebar") ],
    @[ @"Searches", GWLocalizedNoop(@"Searches", @"setting: part of the sidebar") ]
  ];
  for (NSArray *row in [places arrayByAddingObjectsFromArray:sections]) {
    NSString *part = [row objectAtIndex:0];
    /* Most users never need the domains: they are on the system disk too. */
    d = Describe(@"Sidebar", [GWSidebarShowsKeyPrefix stringByAppendingString:part], GWSettingBool,
                 @(![part isEqual:@"Domains"]), [row objectAtIndex:1]);
    d.group = [places containsObject:row] ? GWLocalizedNoop(@"Local User", @"group of settings")
                                          : GWLocalizedNoop(@"Sections", @"group of settings");
    [t addObject:d];
  }

  /* S-PREF-107: the Dock settings this pane offers.  No switch for single
   * click launch: an item in a window or on the desktop opens on a double
   * click, a Dock tile always on one click. */

  /* S-PREF-203: the Dock menu and the Desktop pane share these records.  The
   * choices are numbered as the stored codes. */
  d = Describe(@"Desktop", @"hidedock", GWSettingBool, @YES,
               GWLocalizedNoop(@"Show Dock", @"setting"));
  d.storage = GWSettingStoredInverted;
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  [t addObject:d];
  d = Describe(@"Desktop", @"dockposition", GWSettingChoice, @1,
               GWLocalizedNoop(@"Position:", @"setting"));
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  d.choiceTitles = @[
    GWLocalizedNoop(@"Left", @"choice of a setting"),
    GWLocalizedNoop(@"Right", @"choice of a setting"),
    GWLocalizedNoop(@"Bottom", @"choice of a setting")
  ];
  [t addObject:d];
  d = Describe(@"Desktop", @"dockstyle", GWSettingChoice, @0,
               GWLocalizedNoop(@"Style:", @"setting"));
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  d.choiceTitles = @[
    GWLocalizedNoop(@"Classic", @"choice of a setting"),
    GWLocalizedNoop(@"Modern", @"choice of a setting"),
    GWLocalizedNoop(@"3D", @"choice of a setting")
  ];
  [t addObject:d];
  d = Describe(@"Desktop", @"dockmagnification", GWSettingBool, @YES,
               GWLocalizedNoop(@"Magnification", @"setting"));
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  [t addObject:d];
  /* What the icon under the pointer grows to; the Dock reads it as a
   * number. */
  d = Describe(@"Desktop", @"docklargesize", GWSettingInteger, @96,
               GWLocalizedNoop(@"Magnified size:", @"setting"));
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  /* Chosen by marks, not continuously: the standard icon sizes above the
   * 48 of an icon at rest, each drawn sharply. */
  SetStops(d, @[ @64, @96, @128 ]);
  d.rangeTitles = @[
    GWLocalizedNoop(@"Small", @"choice of a setting"),
    GWLocalizedNoop(@"Large", @"choice of a setting")
  ];
  [t addObject:d];

  /* S-PREF-108: no switch for the status window, which is always shown. */
  NSArray *confirm = @[
    @[ @"moveConfirm", GWLocalizedNoop(@"Move", @"setting: confirm an operation") ],
    @[ @"copyConfirm", GWLocalizedNoop(@"Copy", @"setting: confirm an operation") ],
    @[ @"linkConfirm", GWLocalizedNoop(@"Link", @"setting: confirm an operation") ],
    @[ @"recycleConfirm", GWLocalizedNoop(@"Move to Trash", @"setting: confirm an operation") ],
    @[ @"duplicateConfirm", GWLocalizedNoop(@"Duplicate", @"setting: confirm an operation") ],
    @[ @"destroyConfirm",
       GWLocalizedNoop(@"Delete Immediately", @"setting: confirm an operation") ]
  ];
  for (NSArray *row in confirm) {
    /* Ticked asks; the stored true means "skip the question".  Only what
     * cannot be undone asks out of the box (S-OPS-008): a copy or move the
     * user just dragged needs no second thought. */
    NSString *key = [row objectAtIndex:0];
    d = Advanced(@"Options", key, GWSettingBool, @([key isEqual:@"destroyConfirm"]),
                 [row objectAtIndex:1]);
    d.storage = GWSettingStoredInverted;
    d.group = GWLocalizedNoop(@"Confirmation", @"group of settings");
    [t addObject:d];
  }

  /* S-INSP-501: off by default, as the old application has no live
   * Inspector; on offers File > Show Inspector. */
  d = Advanced(@"Options", GWLiveInspectorKey, GWSettingBool, @NO,
               GWLocalizedNoop(@"Inspector follows the selection", @"setting"));
  d.group = GWLocalizedNoop(@"Get Info", @"group of settings");
  [t addObject:d];

  /* S-PREF-101 */
  d = Advanced(@"Options", @"terminal_services", GWSettingBool, @NO,
               GWLocalizedNoop(@"Use Terminal service", @"setting"));
  d.group = GWLocalizedNoop(@"Terminal", @"group of settings");
  [t addObject:d];
  d = Advanced(@"Options", @"defxterm", GWSettingText, @"xterm",
               GWLocalizedNoop(@"Program:", @"setting"));
  d.group = GWLocalizedNoop(@"Terminal", @"group of settings");
  d.dependsOn = @"!terminal_services";
  [t addObject:d];
  d = Advanced(@"Options", @"defaultxtermargs", GWSettingText, @"",
               GWLocalizedNoop(@"Arguments:", @"setting"));
  d.group = GWLocalizedNoop(@"Terminal", @"group of settings");
  d.dependsOn = @"!terminal_services";
  [t addObject:d];

  /* S-PREF-106: the lists are the pane's own control. */
  [t addObject:Advanced(@"Hidden Folders", @"hiddendirs", GWSettingPathList, @[],
                        GWLocalizedNoop(@"Hidden folders:", @"setting"))];

  table = [t copy];
  return table;
}

+ (NSArray *)descriptionsForPane:(NSString *)pane
{
  NSMutableArray *found = [NSMutableArray array];
  for (GWSettingDescription *d in [self allDescriptions]) {
    if ([d.pane isEqualToString:pane]) {
      [found addObject:d];
    }
  }
  return found;
}

+ (GWSettingDescription *)descriptionForKey:(NSString *)key
{
  for (GWSettingDescription *d in [self allDescriptions]) {
    if ([d.key isEqualToString:key]) {
      return d;
    }
  }
  return nil;
}

+ (id)valueOf:(GWSettingDescription *)s in:(NSUserDefaults *)defaults
{
  id stored = [defaults objectForKey:s.key];
  switch (s.type) {
    case GWSettingBool: {
      if (![stored respondsToSelector:@selector(boolValue)]) {
        return s.defaultValue;
      }
      BOOL value = [stored boolValue];
      return @(s.storage == GWSettingStoredInverted ? !value : value);
    }
    case GWSettingInteger:
    case GWSettingReal:
    case GWSettingChoice: {
      if (![stored respondsToSelector:@selector(doubleValue)]) {
        return s.defaultValue;
      }
      /* The text form is dot-decimal whatever the locale (S-CORE-108). */
      double value = [stored doubleValue];
      if ([stored isKindOfClass:[NSString class]]) {
        /* A scanner without a locale reads the dot as the decimal mark. */
        NSScanner *scanner = [NSScanner scannerWithString:stored];
        if (![scanner scanDouble:&value]) {
          return s.defaultValue;
        }
      }
      if (s.type == GWSettingChoice) {
        NSInteger choice = (NSInteger)value;
        return (choice >= 0 && choice < (NSInteger)[s.choiceTitles count]) ? @(choice)
                                                                           : s.defaultValue;
      }
      value = Snapped(MIN(MAX(value, s.minimum), s.maximum), s);
      return s.type == GWSettingInteger ? @((NSInteger)value) : @(value);
    }
    case GWSettingText:
      return [stored isKindOfClass:[NSString class]] ? stored : s.defaultValue;
    case GWSettingPathList:
      return [stored isKindOfClass:[NSArray class]] ? stored : s.defaultValue;
  }
  return s.defaultValue;
}

+ (BOOL)setValue:(id)value of:(GWSettingDescription *)s in:(NSUserDefaults *)defaults
{
  id stored = value;
  switch (s.type) {
    case GWSettingBool:
      stored = @(s.storage == GWSettingStoredInverted ? ![value boolValue] : [value boolValue]);
      break;
    case GWSettingInteger:
    case GWSettingReal: {
      double number = Snapped(MIN(MAX([value doubleValue], s.minimum), s.maximum), s);
      if (s.storage == GWSettingStoredAsText) {
        /* Formatted without a locale, so a comma never ends up in the file. */
        stored = s.type == GWSettingInteger ? [NSString stringWithFormat:@"%ld", (long)number]
                                            : [NSString stringWithFormat:@"%.2f", number];
      }
      else {
        stored = s.type == GWSettingInteger ? @((NSInteger)number) : @(number);
      }
      break;
    }
    case GWSettingChoice:
      stored = @([value integerValue]);
      break;
    case GWSettingText: {
      NSString *text = [value description];
      NSString *trimmed =
          [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
      /* A program is one word; arguments may be empty but not blank. */
      if ([s.key isEqualToString:@"defxterm"] &&
          ([trimmed length] == 0 || [text rangeOfString:@" "].location != NSNotFound)) {
        return NO;
      }
      if ([text length] > 0 && [trimmed length] == 0) {
        return NO;
      }
      stored = text;
      break;
    }
    case GWSettingPathList:
      break;
  }
  /* The notice also fires for our own writes, so only a real change is
   * written and announced (S-DESK-046). */
  id current = [defaults objectForKey:s.key];
  if (current == stored || [current isEqual:stored]) {
    return YES;
  }
  [defaults setObject:stored forKey:s.key];
  AnnounceWrite(defaults, s.pane, s.key);
  return YES;
}

+ (NSDictionary *)defaultDesktopBackgroundColor
{
  return @{ @"red" : @0.37, @"green" : @0.40, @"blue" : @0.44, @"alpha" : @1.0 };
}

+ (NSString *)picturePathForStoredPath:(NSString *)path systemLibrary:(NSString *)library
{
  NSString *prefix = @"/System/Library/";
  if (![path hasPrefix:prefix]) {
    return path;
  }
  return [library stringByAppendingPathComponent:[path substringFromIndex:[prefix length]]];
}

+ (NSDictionary *)desktopBackgroundIn:(NSUserDefaults *)defaults
{
  NSMutableDictionary *info = [NSMutableDictionary
      dictionaryWithObjectsAndKeys:@NO, @"usebackimage", @0, @"imagestyle",
                                   [self defaultDesktopBackgroundColor], @"backcolor", nil];
  [info addEntriesFromDictionary:[defaults dictionaryForKey:@"desktopinfo"]];
  NSString *picture = [info objectForKey:@"imagepath"];
  if ([picture isKindOfClass:[NSString class]]) {
    NSString *library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSSystemDomainMask,
                                                             YES) firstObject];
    [info setObject:[self picturePathForStoredPath:picture systemLibrary:library]
             forKey:@"imagepath"];
  }
  return info;
}

+ (void)setDesktopBackground:(NSDictionary *)changes in:(NSUserDefaults *)defaults
{
  NSMutableDictionary *stored =
      [[defaults dictionaryForKey:@"desktopinfo"] mutableCopy] ?: [NSMutableDictionary dictionary];
  NSDictionary *before = [stored copy];
  [stored addEntriesFromDictionary:changes];
  if ([stored isEqual:before]) {
    return;
  }
  [defaults setObject:stored forKey:@"desktopinfo"];
  AnnounceWrite(defaults, @"Desktop", @"desktopinfo");
}

@end
