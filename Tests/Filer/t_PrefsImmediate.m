/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Every control of the Preferences window takes effect as soon as it is
 * changed (S-PREF-004): no button has to be pressed to write a setting. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWPreferencesWindow.h"
#import "Testing.h"
#import <GWCore/GWCore.h>
#import <objc/runtime.h>

static id FieldOf(id object, const char *name)
{
  Ivar ivar = class_getInstanceVariable([object class], name);
  return ivar != NULL ? object_getIvar(object, ivar) : nil;
}

/* The buttons in view, inside its tab views' shown pages too. */
static void CollectButtons(NSView *view, NSMutableArray *found)
{
  for (NSView *sub in [view subviews]) {
    if ([sub isKindOfClass:[NSButton class]]) {
      [found addObject:sub];
    }
    else if ([sub isKindOfClass:[NSTabView class]]) {
      CollectButtons([[(NSTabView *)sub selectedTabViewItem] view], found);
    }
    else {
      CollectButtons(sub, found);
    }
  }
}

/* The buttons of the pane that shows. */
static NSArray *Buttons(GWPreferencesWindow *prefs)
{
  NSMutableArray *found = [NSMutableArray array];
  CollectButtons(FieldOf(prefs, "_pane"), found);
  return found;
}

/* The buttons of the pane that shows, by their titles. */
static NSArray *ButtonTitles(GWPreferencesWindow *prefs)
{
  return [Buttons(prefs) valueForKey:@"title"];
}

/* The tab view of the pane that shows, nil when it has none. */
static NSTabView *PaneTabs(GWPreferencesWindow *prefs)
{
  for (NSView *view in [FieldOf(prefs, "_pane") subviews]) {
    if ([view isKindOfClass:[NSTabView class]]) {
      return (NSTabView *)view;
    }
  }
  return nil;
}

/* Runs the main loop until the test holds, for at most five seconds. */
static BOOL Eventually(BOOL (^test)(void))
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
  while (!test() && [deadline timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  return test();
}

/* A window whose selection is one folder, as a collection tells it. */
@interface FakeCollection : NSObject
@property (nonatomic, copy) NSString *folder;
@end

@implementation FakeCollection
- (NSString *)pathOfOnlySelectedFolder
{
  return _folder;
}
@end

/* Whether the marks of slider are the same distance apart. */
static BOOL StopsEvenlySpaced(NSSlider *slider)
{
  NSInteger marks = [slider numberOfTickMarks];
  if (marks < 3) {
    return NO;
  }
  double gap = [slider tickMarkValueAtIndex:1] - [slider tickMarkValueAtIndex:0];
  for (NSInteger i = 2; i < marks; i++) {
    double next = [slider tickMarkValueAtIndex:i] - [slider tickMarkValueAtIndex:i - 1];
    if (gap <= 0 || fabs(next - gap) > 0.001) {
      return NO;
    }
  }
  return YES;
}

/* Whether moving slider to each mark in turn writes that mark's size. */
static BOOL StopsWrite(NSSlider *slider, NSArray *sizes, NSString *key)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  if ([slider numberOfTickMarks] != (NSInteger)[sizes count]) {
    return NO;
  }
  for (NSUInteger i = 0; i < [sizes count]; i++) {
    [slider setDoubleValue:[slider tickMarkValueAtIndex:i]];
    [slider sendAction:[slider action] to:[slider target]];
    if (![[defaults objectForKey:key] isEqual:[sizes objectAtIndex:i]]) {
      NSLog(@"mark %lu wrote %@", (unsigned long)i, [defaults objectForKey:key]);
      return NO;
    }
  }
  return YES;
}

int main(void)
{
  /* Nothing the window stores may reach the real home folder. */
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-prefsnow-%d-%lu", getpid(),
                                                                (unsigned long)random()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:home
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  setenv("HOME", [home fileSystemRepresentation], 1);
  setenv("GNUSTEP_USER_DEFAULTS_DIR",
         [[home stringByAppendingPathComponent:@"Defaults"] fileSystemRepresentation], 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  GWPreferencesWindow *prefs = [[GWPreferencesWindow alloc]
      initWithPanes:[GWPreferencesDescriptions paneNamesWithDesktop:YES]];
  [[prefs window] orderFront:nil];

  START_SET("S-PREF-106 the hidden folders apply as soon as the list is edited")
  [[GWSettings sharedSettings] setHiddenPaths:@[ @"/tmp/a", @"/tmp/b" ]];
  [prefs showPane:@"Advanced"];
  PASS_EQUAL([[PaneTabs(prefs) tabViewItems] valueForKey:@"label"],
             (@[ @"Options", @"Hidden Files", @"Hidden Folders" ]), "the pane's tabs");
  [PaneTabs(prefs) selectTabViewItemWithIdentifier:@"Hidden Folders"];
  NSArray *titles = ButtonTitles(prefs);
  PASS([titles containsObject:@"Add"] && [titles containsObject:@"Remove"],
       "the list has Add and Remove (%s)", [[titles description] UTF8String]);
  PASS(![titles containsObject:@"Activate changes"], "and no button to activate the changes");
  NSTableView *table = FieldOf(prefs, "_hiddenTable");
  [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
  for (NSButton *button in Buttons(prefs)) {
    if ([[button title] isEqual:@"Remove"]) {
      [button performClick:nil];
    }
  }
  PASS_EQUAL([[GWSettings sharedSettings] hiddenPaths], @[ @"/tmp/b" ],
             "Remove writes the shorter list at once");
  END_SET("S-PREF-106 the hidden folders apply as soon as the list is edited")

  START_SET("S-PREF-106 the Hidden Files tab edits the .hidden file of the folder selected last")
  NSString *box = [home stringByAppendingPathComponent:@"box"];
  [[NSFileManager defaultManager] createDirectoryAtPath:box
                            withIntermediateDirectories:NO
                                             attributes:nil
                                                  error:NULL];
  for (NSString *name in @[ @"a", @"b", @"c", @".dot" ]) {
    [[NSData data] writeToFile:[box stringByAppendingPathComponent:name] atomically:NO];
  }
  [@"a\n" writeToFile:[box stringByAppendingPathComponent:@".hidden"]
           atomically:NO
             encoding:NSUTF8StringEncoding
                error:NULL];
  [prefs showPane:@"General"];
  [prefs showPane:@"Advanced"];
  PASS_EQUAL([[PaneTabs(prefs) selectedTabViewItem] identifier], @"Hidden Folders",
             "the pane opens on the tab shown last");
  [PaneTabs(prefs) selectTabViewItemWithIdentifier:@"Hidden Files"];
  FakeCollection *collection = [[FakeCollection alloc] init];
  collection.folder = box;
  [[NSNotificationCenter defaultCenter]
      postNotificationName:@"GWItemCollectionSelectionDidChangeNotification"
                    object:collection];
  PASS_EQUAL([FieldOf(prefs, "_folderName") stringValue], @"box",
             "a folder selected in a window becomes the folder of the tab");
  NSArray *buttons = Buttons(prefs);
  NSButton *load = nil, *activate = nil;
  NSMutableArray *arrows = [NSMutableArray array];
  for (NSButton *button in buttons) {
    if ([[button title] isEqual:@"Load"]) {
      load = button;
    }
    else if ([[button title] isEqual:@"Activate changes"]) {
      activate = button;
    }
    else if ([[button title] length] == 0) {
      [arrows addObject:button];
    }
  }
  PASS(load != nil && activate != nil && [arrows count] == 2,
       "the tab has Load, Activate changes and two arrows (%s)",
       [[[buttons valueForKey:@"title"] description] UTF8String]);
  PASS(![activate isEnabled], "Activate changes waits for a change");
  NSTableView *hidden = FieldOf(prefs, "_hiddenNamesTable");
  NSTableView *shown = FieldOf(prefs, "_shownNamesTable");
  [load performClick:nil];
  PASS(Eventually(^BOOL {
         return [hidden numberOfRows] == 1 && [shown numberOfRows] == 2;
       }),
       "Load lists the hidden name and the shown ones, dot files left out");
  [shown selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
  [[arrows objectAtIndex:0] performClick:nil];
  PASS([hidden numberOfRows] == 2 && [shown numberOfRows] == 1 && [activate isEnabled],
       "the left arrow hides the selected name, and Activate changes can be pressed");
  PASS_EQUAL([NSString stringWithContentsOfFile:[box stringByAppendingPathComponent:@".hidden"]
                                       encoding:NSUTF8StringEncoding
                                          error:NULL],
             @"a\n", "nothing is written before Activate changes");
  [activate performClick:nil];
  PASS(Eventually(^BOOL {
         return [[NSString stringWithContentsOfFile:[box stringByAppendingPathComponent:@".hidden"]
                                           encoding:NSUTF8StringEncoding
                                              error:NULL] isEqual:@"a\nc\n"];
       }),
       "Activate changes writes the hidden names, one per line");
  [hidden selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
  [[arrows objectAtIndex:1] performClick:nil];
  PASS(Eventually(^BOOL {
         return [hidden numberOfRows] == 1 && [shown numberOfRows] == 2;
       }),
       "the right arrow shows the selected name again");
  END_SET("S-PREF-106 the Hidden Files tab edits the .hidden file of the folder selected last")

  START_SET("S-PREF-101 a text applies once it is entered")
  [defaults removeObjectForKey:@"terminal_services"];
  [defaults setObject:@"xterm" forKey:@"defxterm"];
  [prefs showPane:@"Advanced"];
  PASS(![ButtonTitles(prefs) containsObject:@"Set"], "the pane has no Set button");
  NSTextField *program = [FieldOf(prefs, "_controlsByKey") objectForKey:@"defxterm"];
  [program setStringValue:@"uxterm"];
  [program sendAction:[program action] to:[program target]];
  PASS_EQUAL([defaults objectForKey:@"defxterm"], @"uxterm", "Return writes the program at once");
  [program setStringValue:@"st"];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidEndEditingNotification
                                                      object:program];
  PASS_EQUAL([defaults objectForKey:@"defxterm"], @"st", "and so does leaving the field");
  END_SET("S-PREF-101 a text applies once it is entered")

  START_SET("S-PREF-101 the program field shows the default program when none is stored")
  [defaults removeObjectForKey:@"defxterm"];
  [prefs showPane:@"General"];
  [prefs showPane:@"Advanced"];
  NSTextField *program = [FieldOf(prefs, "_controlsByKey") objectForKey:@"defxterm"];
  PASS_EQUAL([program stringValue], @"xterm", "the field reads xterm as soon as the pane shows");
  END_SET("S-PREF-101 the program field shows the default program when none is stored")

  START_SET("S-PREF-004 a click on a switch counts while another setting changes")
  [defaults removeObjectForKey:GWLiveInspectorKey];
  [prefs showPane:@"Advanced"];
  [PaneTabs(prefs) selectTabViewItemWithIdentifier:@"Options"];
  NSButton *live = [FieldOf(prefs, "_controlsByKey") objectForKey:GWLiveInspectorKey];
  PASS([live state] == NSOffState, "the switch is off");
  /* A click made with the keyboard shows the switch pressed for a moment
   * before it is written, and the notice arrives meanwhile. */
  __block BOOL arrived = NO;
  id watch = [[NSNotificationCenter defaultCenter]
      addObserverForName:NSUserDefaultsDidChangeNotification
                  object:nil
                   queue:nil
              usingBlock:^(NSNotification *note) {
                arrived = arrived || ![defaults boolForKey:GWLiveInspectorKey];
              }];
  [[NSNotificationCenter defaultCenter]
      performSelector:@selector(postNotification:)
           withObject:[NSNotification notificationWithName:NSUserDefaultsDidChangeNotification
                                                    object:defaults]
           afterDelay:0];
  [live performClick:nil];
  [[NSNotificationCenter defaultCenter] removeObserver:watch];
  PASS(arrived, "another setting changes during the click");
  PASS([defaults boolForKey:GWLiveInspectorKey] && [live state] == NSOnState,
       "the click turns the setting on all the same");
  [defaults setBool:NO forKey:GWLiveInspectorKey];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification
                                                      object:defaults];
  PASS([live state] == NSOffState, "and a change of the setting made elsewhere still shows");
  END_SET("S-PREF-004 a click on a switch counts while another setting changes")

  START_SET("S-PREF-113 the names and colors of the labels apply at once")
  [prefs showPane:@"Labels"];
  NSArray *fields = FieldOf(prefs, "_labelFields");
  NSArray *wells = FieldOf(prefs, "_labelWells");
  NSButton *restore = FieldOf(prefs, "_restoreLabels");
  PASS_EQUAL([fields valueForKey:@"stringValue"],
             (@[ @"Red", @"Orange", @"Yellow", @"Green", @"Blue", @"Purple", @"Gray" ]),
             "the seven labels in the order of the Label menu");
  PASS([wells count] == 7 && ![restore isEnabled], "each with a color, and nothing to restore");
  NSTextField *red = [fields firstObject];
  [red setStringValue:@"Urgent"];
  [red sendAction:[red action] to:[red target]];
  PASS_EQUAL([GWLabels nameOfLabel:GWLabelRed], @"Urgent", "a name is written once it is entered");
  NSColorWell *well = [wells firstObject];
  [well setColor:[NSColor colorWithCalibratedRed:0 green:0 blue:1 alpha:1]];
  [well sendAction:[well action] to:[well target]];
  PASS_EQUAL([GWLabels colorOfLabel:GWLabelRed], (@[ @0, @0, @1 ]), "a color as it is chosen");
  PASS([restore isEnabled], "Restore Defaults can be pressed now");
  [restore performClick:nil];
  PASS_EQUAL([red stringValue], @"Red", "and brings the name back");
  PASS(![GWLabels isChanged] && ![restore isEnabled], "with the color");
  END_SET("S-PREF-113 the names and colors of the labels apply at once")

  START_SET("S-PREF-107 the Dock magnification slider snaps to its marks")
  [defaults removeObjectForKey:@"docklargesize"];
  [prefs showPane:@"Desktop"];
  NSSlider *magnified = [FieldOf(prefs, "_controlsByKey") objectForKey:@"docklargesize"];
  NSArray *dockSizes = @[ @64, @96, @128 ];
  PASS([magnified isKindOfClass:[NSSlider class]] && [magnified numberOfTickMarks] == 3 &&
           [magnified allowsTickMarkValuesOnly] && StopsEvenlySpaced(magnified),
       "three evenly spaced marks, the standard sizes from 64 to 128, and only they can be chosen "
       "(%ld)",
       (long)[magnified numberOfTickMarks]);
  PASS([magnified doubleValue] == [magnified tickMarkValueAtIndex:1],
       "it shows the default 96 (%g)", [magnified doubleValue]);
  PASS(StopsWrite(magnified, dockSizes, @"docklargesize"), "each mark writes its size exactly");
  END_SET("S-PREF-107 the Dock magnification slider snaps to its marks")

  [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
  [pool release];
  return 0;
}
