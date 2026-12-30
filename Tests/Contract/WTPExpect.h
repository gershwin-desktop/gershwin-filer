/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* WTPExpect.h - a check of one numbered rule of the application's
 * specification (Documentation/specs) or of a known bug it must not have.
 * The number is printed with the message, so a failure names its rule. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#define WTP_RULE_HOLDS(expression, rule, format, ...) \
  PASS((expression), "%s " format, rule, ##__VA_ARGS__)
