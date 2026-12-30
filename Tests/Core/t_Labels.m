/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PREF-113: the names and colors of the labels, the user's or as they
 * come. */

#import "GWLabels.h"
#import "GWSearchCriteria.h"
#import "GWSettings.h"
#import "Testing.h"

static NSArray *SearchTitles(void)
{
  for (GWSearchCriterion *criterion in [GWSearchCriterion allCriteria]) {
    if ([criterion.identifier isEqualToString:GWSearchLabel]) {
      return criterion.choiceTitles;
    }
  }
  return nil;
}

int main(void)
{
  @autoreleasepool {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *domain = [[NSProcessInfo processInfo] processName];
    [defaults removePersistentDomainForName:domain];
    __block int told = 0;
    id token =
        [[NSNotificationCenter defaultCenter] addObserverForName:GWSettingsDidChangeNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *note) {
                                                        told += [GWLabels isToldBy:note] ? 1 : 0;
                                                      }];

    START_SET("S-PREF-113 names")
    PASS_EQUAL([GWLabels nameOfLabel:GWLabelRed], @"Red", "a label is named after its color")
    PASS_EQUAL([GWLabels nameOfLabel:GWLabelNone], @"None", "and no label None")
    [GWLabels setName:@" Urgent " ofLabel:GWLabelRed];
    PASS_EQUAL([GWLabels nameOfLabel:GWLabelRed], @"Urgent", "until the user names it")
    PASS(told == 1 && [GWLabels isChanged], "the change is told, once")
    PASS_EQUAL([SearchTitles() objectAtIndex:1], @"Urgent", "the search offers the new name")
    [GWLabels setName:@"Urgent" ofLabel:GWLabelRed];
    PASS(told == 1, "the same name again tells nothing")
    [GWLabels setName:@"" ofLabel:GWLabelRed];
    PASS_EQUAL([GWLabels nameOfLabel:GWLabelRed], @"Red", "an empty name brings the old one back")
    PASS(![GWLabels isChanged], "and nothing is stored any more")
    [defaults setObject:@{@"6" : @[ @1 ]} forKey:GWLabelNamesKey];
    PASS_EQUAL([GWLabels nameOfLabel:GWLabelRed], @"Red",
               "a stored value that is no text is ignored")
    END_SET("S-PREF-113 names")

    START_SET("S-PREF-113 colors")
    NSArray *red = [GWLabels colorOfLabel:GWLabelRed];
    [GWLabels setColor:@[ @0, @0.5, @1 ] ofLabel:GWLabelRed];
    PASS_EQUAL([GWLabels colorOfLabel:GWLabelRed], (@[ @0, @0.5, @1 ]), "a color is kept")
    [defaults setObject:@{@"6" : @[ @"0.25", @"7", @"-1" ]} forKey:GWLabelColorsKey];
    PASS_EQUAL([GWLabels colorOfLabel:GWLabelRed], (@[ @0.25, @1, @0 ]),
               "numbers stored as text are read, within 0 to 1")
    [defaults setObject:@{ @"6" : @"red" } forKey:GWLabelColorsKey];
    PASS_EQUAL([GWLabels colorOfLabel:GWLabelRed], red, "anything else is ignored")
    [GWLabels setName:@"Later" ofLabel:GWLabelBlue];
    [GWLabels restoreStandard];
    PASS(![GWLabels isChanged] && [[GWLabels nameOfLabel:GWLabelBlue] isEqual:@"Blue"],
         "all come back at once")
    END_SET("S-PREF-113 colors")

    [[NSNotificationCenter defaultCenter] removeObserver:token];
    [defaults removePersistentDomainForName:domain];
  }
  return 0;
}
