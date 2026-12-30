/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLabels.h"
#import "GWLocalization.h"
#import "GWSettings.h"

NSString *const GWLabelNamesKey = @"LabelNames";
NSString *const GWLabelColorsKey = @"LabelColors";

static NSString *KeyOf(GWLabel label)
{
  return [NSString stringWithFormat:@"%d", (int)label];
}

static NSDictionary *Stored(NSString *setting)
{
  return [[NSUserDefaults standardUserDefaults] dictionaryForKey:setting];
}

/* Writes one label's entry, or takes it out for nil. */
static void Store(NSString *setting, GWLabel label, id value)
{
  NSMutableDictionary *entries =
      [NSMutableDictionary dictionaryWithDictionary:Stored(setting) ?: @{}];
  id before = [entries objectForKey:KeyOf(label)];
  if (before == value || [before isEqual:value]) {
    return;
  }
  if (value == nil) {
    [entries removeObjectForKey:KeyOf(label)];
  }
  else {
    [entries setObject:value forKey:KeyOf(label)];
  }
  [[GWSettings sharedSettings] setValues:@{ setting : entries } forGroup:GWSettingsGroupViews];
}

@implementation GWLabels

+ (NSString *)standardNameOfLabel:(GWLabel)label
{
  static NSString *const names[] = {
    GWLocalizedNoop(@"None", @"label color"),  GWLocalizedNoop(@"Gray", @"label color"),
    GWLocalizedNoop(@"Green", @"label color"), GWLocalizedNoop(@"Purple", @"label color"),
    GWLocalizedNoop(@"Blue", @"label color"),  GWLocalizedNoop(@"Yellow", @"label color"),
    GWLocalizedNoop(@"Red", @"label color"),   GWLocalizedNoop(@"Orange", @"label color")
  };
  return GWLocalizedKey(names[label & 7]);
}

+ (NSString *)nameOfLabel:(GWLabel)label
{
  id name = [Stored(GWLabelNamesKey) objectForKey:KeyOf(label)];
  return [name isKindOfClass:[NSString class]] && [name length] > 0
             ? name
             : [self standardNameOfLabel:label];
}

+ (void)setName:(NSString *)name ofLabel:(GWLabel)label
{
  NSString *text = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  BOOL standard = [text length] == 0 || [text isEqualToString:[self standardNameOfLabel:label]];
  Store(GWLabelNamesKey, label, standard ? nil : text);
}

+ (NSArray *)colorOfLabel:(GWLabel)label
{
  static NSArray *standard;
  if (standard == nil) {
    standard = @[
      @[ @0, @0, @0 ], @[ @0.6, @0.6, @0.6 ], @[ @0.4, @0.8, @0.2 ], @[ @0.7, @0.4, @0.8 ],
      @[ @0.3, @0.5, @1.0 ], @[ @1.0, @0.9, @0.2 ], @[ @1.0, @0.3, @0.3 ], @[ @1.0, @0.6, @0.2 ]
    ];
  }
  id stored = [Stored(GWLabelColorsKey) objectForKey:KeyOf(label)];
  if ([stored isKindOfClass:[NSArray class]] && [stored count] == 3) {
    NSMutableArray *color = [NSMutableArray array];
    /* Numbers written by the `defaults` tool are texts. */
    for (id part in stored) {
      double value = [part respondsToSelector:@selector(doubleValue)] ? [part doubleValue] : 0;
      [color addObject:@(MAX(0, MIN(1, value)))];
    }
    return color;
  }
  return [standard objectAtIndex:label & 7];
}

+ (void)setColor:(NSArray *)color ofLabel:(GWLabel)label
{
  if (![color isEqual:[self colorOfLabel:label]]) {
    Store(GWLabelColorsKey, label, color);
  }
}

+ (BOOL)isChanged
{
  return [Stored(GWLabelNamesKey) count] > 0 || [Stored(GWLabelColorsKey) count] > 0;
}

+ (void)restoreStandard
{
  for (NSString *setting in @[ GWLabelNamesKey, GWLabelColorsKey ]) {
    [[GWSettings sharedSettings] setValues:@{ setting : @{} } forGroup:GWSettingsGroupViews];
  }
}

+ (BOOL)isToldBy:(NSNotification *)settingsNotice
{
  NSString *key = [[settingsNotice userInfo] objectForKey:GWSettingsKeyKey];
  return [key isEqual:GWLabelNamesKey] || [key isEqual:GWLabelColorsKey];
}

@end
