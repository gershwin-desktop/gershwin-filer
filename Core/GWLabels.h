/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The name and the color of each label, as the user chose them in the
 * Labels pane or as they come (S-PREF-113).  An item stores its label's
 * number only, so other systems show their own name and color for it. */

#import "GWItem.h"
#import <Foundation/Foundation.h>

/* The settings, dictionaries by the label's number as text; a label the
 * user did not change is not in them. */
extern NSString *const GWLabelNamesKey;
extern NSString *const GWLabelColorsKey;

@interface GWLabels : NSObject
/* The user's name for the label, else its color's name in the user's
 * language; "None" for no label. */
+ (NSString *)nameOfLabel:(GWLabel)label;
+ (NSString *)standardNameOfLabel:(GWLabel)label;
/* An empty name, or the standard one, brings the standard name back. */
+ (void)setName:(NSString *)name ofLabel:(GWLabel)label;
/* Red, green and blue, NSNumbers from 0 to 1. */
+ (NSArray *)colorOfLabel:(GWLabel)label;
+ (void)setColor:(NSArray *)color ofLabel:(GWLabel)label;
/* Whether any label has a name or a color of the user's. */
+ (BOOL)isChanged;
+ (void)restoreStandard;
/* Whether the settings notice tells of a changed name or color. */
+ (BOOL)isToldBy:(NSNotification *)settingsNotice;
@end
