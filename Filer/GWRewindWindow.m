/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRewindWindow.h"
#import "GWAlert.h"
#import "GWAppDelegate.h"
#import "GWLocalization.h"
#import "GWPanelMetrics.h"
#import "GWRecentFolders.h"
#import "GWRewindRules.h"
#import "GWSystemPreferences.h"
#import <GWCore/GWCore.h>

static NSString *const FrameName = @"GWRewindWindow";

static NSButton *MakeButton(NSString *title, CGFloat width, id target, SEL action)
{
  NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, width, GWPanelButtonHeight)];
  [button setTitle:title];
  [button setBezelStyle:NSRoundedBezelStyle];
  [button setTarget:target];
  [button setAction:action];
  return button;
}

static NSTextField *MakeLabel(NSRect frame, NSString *text)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
  [label setStringValue:text];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  return label;
}

static NSTableView *MakeList(NSRect frame, NSString *heading, id owner, NSScrollView **scrollView)
{
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
  [scroll setHasVerticalScroller:YES];
  [scroll setBorderType:NSBezelBorder];
  NSTableView *table = [[NSTableView alloc] initWithFrame:[[scroll contentView] bounds]];
  NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:heading];
  [[column headerCell] setStringValue:GWLocalizedKey(heading)];
  [column setEditable:NO];
  [column setWidth:NSWidth(frame) - 24];
  [table addTableColumn:column];
  [table setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
  [table setDataSource:owner];
  [table setDelegate:owner];
  [scroll setDocumentView:table];
  *scrollView = scroll;
  return table;
}

static void RunRewindAlert(NSString *text)
{
  GWShowAlert(GWLocalized(@"Rewind", @"window and alert title"), text);
}

/* The Go menu's delegate: Recent Folders first, then the Rewind items. */
@interface GWRewindGoMenu : NSObject
@property (nonatomic, copy) NSString * (^frontFolder)(void);
@property (nonatomic, strong) NSArray *added;
@end

/* Looking for snapshots walks the folder's parents; menus ask on every
 * event, so the answers are kept until the Go menu is opened again. */
static NSString *AskedFolder;
static BOOL FolderAvailable, ScheduleAsked, ScheduleAvailable;

@implementation GWRewindGoMenu

- (void)menuNeedsUpdate:(NSMenu *)goMenu
{
  [[GWRecentFolders sharedRecentFolders] menuNeedsUpdate:goMenu];
  for (NSMenuItem *item in _added) {
    [goMenu removeItem:item];
  }
  /* Neither item is there where there are no snapshots, so the Go menu is
   * unchanged on such systems (S-VIEW-352). */
  AskedFolder = nil;
  ScheduleAsked = NO;
  BOOL rewind = [GWRewindWindow isAvailableForFolder:_frontFolder()];
  BOOL schedule = [GWRewindWindow isScheduleAvailable];
  NSMutableArray *added = [NSMutableArray array];
  if (rewind || schedule) {
    [added addObject:[NSMenuItem separatorItem]];
  }
  if (rewind) {
    [added addObject:[[NSMenuItem alloc] initWithTitle:GWLocalized(@"Rewind...", @"Go menu item")
                                                action:@selector(rewind:)
                                         keyEquivalent:@""]];
  }
  if (schedule) {
    [added addObject:[[NSMenuItem alloc]
                         initWithTitle:GWLocalized(@"Rewind Schedule...", @"Go menu item")
                                action:@selector(showRewindSchedule:)
                         keyEquivalent:@""]];
  }
  for (NSMenuItem *item in added) {
    [goMenu addItem:item];
  }
  _added = added;
}

@end

@interface GWRewindWindow () <NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation GWRewindWindow {
  NSPanel *_panel;
  NSTextField *_title;
  NSTableView *_snapshotList;
  NSTableView *_itemList;
  NSButton *_scheduleButton;
  NSProgressIndicator *_spinner;
  NSTextField *_status;
  NSButton *_showButton;
  NSButton *_restoreButton;
  NSString *_folder;
  NSArray *_snapshots;
  NSArray *_itemNames;
  /* Request numbers: a result for a folder or snapshot the window has
   * left is dropped (S-VIEW-357). */
  GWRewindRequests *_listingRequests;
  GWRewindRequests *_itemsRequests;
  GWRewindActivity *_activity;
}

static GWRewindGoMenu *GoMenuDelegate;

+ (void)attachToGoMenu:(NSMenu *)goMenu frontFolder:(NSString * (^)(void))frontFolder
{
  GoMenuDelegate = [[GWRewindGoMenu alloc] init];
  GoMenuDelegate.frontFolder = frontFolder;
  /* GNUstep marks every NSMenuDelegate method required; only
   * menuNeedsUpdate: is asked for. */
  [goMenu setDelegate:(id<NSMenuDelegate>)GoMenuDelegate];
}

+ (BOOL)isAvailableForFolder:(NSString *)folder
{
  if (folder == nil) {
    return NO;
  }
  if (![folder isEqualToString:AskedFolder]) {
    /* Asked off the main thread, for a folder on a volume that does not
     * answer; until it does, the answer is not kept. */
    id answer =
        GWAskWithin([@"rewind:" stringByAppendingString:folder], GWAskLimit, [NSNull null], ^id {
          return @(GWRewindSnapshotRoot(folder) != nil);
        });
    if (answer == [NSNull null]) {
      return NO;
    }
    AskedFolder = [folder copy];
    FolderAvailable = [answer boolValue];
  }
  return FolderAvailable;
}

+ (BOOL)isScheduleAvailable
{
  if (!ScheduleAsked) {
    ScheduleAsked = YES;
    ScheduleAvailable = [GWSystemPreferences offersPane:GWSystemPaneRewind] &&
                        GWRewindHasSchedule(NSHomeDirectory(), GWRewindJobPath);
  }
  return ScheduleAvailable;
}

+ (GWRewindWindow *)sharedWindow
{
  static GWRewindWindow *shared;
  if (shared == nil) {
    shared = [[GWRewindWindow alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _activity = [[GWRewindActivity alloc] init];
    _listingRequests = [[GWRewindRequests alloc] init];
    _itemsRequests = [[GWRewindRequests alloc] init];
    _snapshots = @[];
    _itemNames = @[];
    [self buildPanel];
  }
  return self;
}

#pragma mark - The window

- (void)buildPanel
{
  NSSize size = GWRewindContentSize();
  GWRewindFrames frames = GWRewindLayoutFrames(size);
  _panel = [[NSPanel alloc]
      initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:YES];
  [_panel setTitle:GWLocalized(@"Rewind", @"window and alert title")];
  [_panel setReleasedWhenClosed:NO];
  [_panel setHidesOnDeactivate:NO];
  [_panel setFloatingPanel:NO];
  [_panel setContentMinSize:GWRewindMinimumContentSize()];
  NSView *content = [_panel contentView];

  _title = MakeLabel(frames.title, @"");
  [_title setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
  [content addSubview:_title];

  NSScrollView *scroll = nil;
  _snapshotList = MakeList(frames.snapshots, GWLocalizedNoop(@"Snapshot", @"Rewind column title"),
                           self, &scroll);
  [scroll setAutoresizingMask:NSViewHeightSizable];
  [content addSubview:scroll];
  _itemList =
      MakeList(frames.items, GWLocalizedNoop(@"Name", @"Rewind column title"), self, &scroll);
  [_itemList setAllowsMultipleSelection:YES];
  [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [content addSubview:scroll];

  _scheduleButton = MakeButton(GWLocalized(@"Schedule...", @"button"), NSWidth(frames.schedule),
                               self, @selector(showSchedule:));
  [_scheduleButton setFrameOrigin:frames.schedule.origin];
  [content addSubview:_scheduleButton];
  _restoreButton = MakeButton(GWLocalized(@"Restore", @"button"), NSWidth(frames.restore), self,
                              @selector(restore:));
  [_restoreButton setKeyEquivalent:@"\r"];
  [_restoreButton setFrameOrigin:frames.restore.origin];
  [_restoreButton setAutoresizingMask:NSViewMinXMargin];
  [content addSubview:_restoreButton];
  _showButton = MakeButton(GWLocalized(@"Show Snapshot", @"button"), NSWidth(frames.show), self,
                           @selector(showSnapshot:));
  [_showButton setFrameOrigin:frames.show.origin];
  [_showButton setAutoresizingMask:NSViewMinXMargin];
  [content addSubview:_showButton];

  _spinner = [[NSProgressIndicator alloc] initWithFrame:frames.spinner];
  [_spinner setStyle:NSProgressIndicatorSpinningStyle];
  [_spinner setDisplayedWhenStopped:NO];
  [content addSubview:_spinner];
  _status = MakeLabel(frames.status, @"");
  [_status setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
  [_status setAutoresizingMask:NSViewWidthSizable];
  [content addSubview:_status];

  if (![_panel setFrameUsingName:FrameName]) {
    [_panel center];
  }
  [_panel setFrameAutosaveName:FrameName];
}

- (void)showFolder:(NSString *)folder
{
  _folder = [folder copy];
  _snapshots = @[];
  _itemNames = @[];
  [_itemsRequests begin];
  [_title setStringValue:[NSString stringWithFormat:GWLocalized(@"Past versions of %@",
                                                                @"Rewind: folder"),
                                                    [[NSFileManager defaultManager]
                                                        displayNameAtPath:folder]]];
  [_scheduleButton setHidden:![GWRewindWindow isScheduleAvailable]];
  [_snapshotList reloadData];
  [_itemList reloadData];
  [_activity listingStarted];
  NSUInteger request = [_listingRequests begin];
  [NSThread detachNewThreadSelector:@selector(listSnapshots:)
                           toTarget:self
                         withObject:@[ @(request), folder ]];
  [self updateControls];
  [_panel makeKeyAndOrderFront:nil];
}

- (void)showSchedule:(id)sender
{
  [GWSystemPreferences showPane:GWSystemPaneRewind];
}

- (void)updateControls
{
  BOOL snapshot = [_snapshotList selectedRow] >= 0;
  [_showButton setEnabled:snapshot];
  [_restoreButton
      setEnabled:snapshot && [_itemList numberOfSelectedRows] > 0 && !_activity.restoring];
  [_status setStringValue:_activity.status];
  if (_activity.busy) {
    [_spinner setHidden:NO];
    [_spinner startAnimation:nil];
  }
  else {
    [_spinner stopAnimation:nil];
    [_spinner setHidden:YES];
  }
}

- (GWRewindSnapshot *)selectedSnapshot
{
  NSInteger row = [_snapshotList selectedRow];
  return row >= 0 && row < (NSInteger)[_snapshots count] ? [_snapshots objectAtIndex:row] : nil;
}

#pragma mark - Background work (S-VIEW-357)

/* Looking into a snapshot can make the system mount it, which takes a
 * while with hundreds of them, so it never happens on the main thread. */
- (void)listSnapshots:(NSArray *)job
{
  @autoreleasepool {
    NSArray *found = GWRewindSnapshotsOfFolder([job objectAtIndex:1]);
    [self performSelectorOnMainThread:@selector(snapshotsListed:)
                           withObject:@[ [job objectAtIndex:0], found ]
                        waitUntilDone:NO];
  }
}

- (void)snapshotsListed:(NSArray *)result
{
  if (![_listingRequests isCurrent:[[result objectAtIndex:0] unsignedIntegerValue]]) {
    return;
  }
  _snapshots = [result objectAtIndex:1];
  [_activity listingEndedWithCount:[_snapshots count]];
  [_snapshotList reloadData];
  if ([_snapshots count] > 0) {
    [_snapshotList selectRow:0 byExtendingSelection:NO];
    [self snapshotSelectionChanged];
  }
  [self updateControls];
}

- (void)snapshotSelectionChanged
{
  _itemNames = @[];
  [_itemList deselectAll:nil];
  [_itemList reloadData];
  NSUInteger request = [_itemsRequests begin];
  GWRewindSnapshot *snapshot = [self selectedSnapshot];
  if (snapshot != nil) {
    [NSThread detachNewThreadSelector:@selector(listItems:)
                             toTarget:self
                           withObject:@[ @(request), snapshot.folderPath ]];
  }
  [self updateControls];
}

- (void)listItems:(NSArray *)job
{
  @autoreleasepool {
    NSArray *names = GWRewindItemNames([job objectAtIndex:1]);
    [self performSelectorOnMainThread:@selector(itemsListed:)
                           withObject:@[ [job objectAtIndex:0], names ]
                        waitUntilDone:NO];
  }
}

- (void)itemsListed:(NSArray *)result
{
  if (![_itemsRequests isCurrent:[[result objectAtIndex:0] unsignedIntegerValue]]) {
    return;
  }
  _itemNames = [result objectAtIndex:1];
  [_itemList reloadData];
  [self updateControls];
}

- (void)restoreItems:(NSArray *)job
{
  @autoreleasepool {
    NSString *snapshotFolder = [job objectAtIndex:0];
    NSString *folder = [job objectAtIndex:1];
    NSUInteger restored = 0;
    NSString *error = nil;
    for (NSString *name in [job objectAtIndex:2]) {
      if (GWRewindRestoreItem(name, snapshotFolder, folder, &error) == nil) {
        break;
      }
      restored++;
    }
    [self performSelectorOnMainThread:@selector(restoreEnded:)
                           withObject:@[ @(restored), error ?: [NSNull null] ]
                        waitUntilDone:NO];
  }
}

- (void)restoreEnded:(NSArray *)result
{
  [_activity restoreEndedWithCount:[[result objectAtIndex:0] unsignedIntegerValue]];
  [self updateControls];
  id error = [result objectAtIndex:1];
  if (error != [NSNull null]) {
    RunRewindAlert(error);
  }
}

#pragma mark - Actions

- (void)showSnapshot:(id)sender
{
  GWRewindSnapshot *snapshot = [self selectedSnapshot];
  if (snapshot != nil) {
    [(GWAppDelegate *)[NSApp delegate] openFolderAtPath:snapshot.folderPath newBrowser:NO];
  }
}

- (void)restore:(id)sender
{
  GWRewindSnapshot *snapshot = [self selectedSnapshot];
  NSIndexSet *rows = [_itemList selectedRowIndexes];
  if (snapshot == nil || [rows count] == 0 || _activity.restoring) {
    return;
  }
  NSMutableArray *names = [NSMutableArray array];
  for (NSUInteger row = [rows firstIndex]; row != NSNotFound;
       row = [rows indexGreaterThanIndex:row]) {
    if (row < [_itemNames count]) {
      [names addObject:[_itemNames objectAtIndex:row]];
    }
  }
  [_activity restoreStarted];
  [self updateControls];
  [NSThread detachNewThreadSelector:@selector(restoreItems:)
                           toTarget:self
                         withObject:@[ snapshot.folderPath, _folder, names ]];
}

#pragma mark - Lists

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  return (NSInteger)[table == _snapshotList ? _snapshots : _itemNames count];
}

- (id)tableView:(NSTableView *)table
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  if (table == _snapshotList) {
    return [[_snapshots objectAtIndex:row] title];
  }
  return [_itemNames objectAtIndex:row];
}

- (void)tableViewSelectionDidChange:(NSNotification *)note
{
  if ([note object] == _snapshotList) {
    [self snapshotSelectionChanged];
  }
  else {
    [self updateControls];
  }
}

@end
