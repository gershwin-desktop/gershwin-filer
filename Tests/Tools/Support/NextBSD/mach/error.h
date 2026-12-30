/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The error codes of NextBSD, as t_DiskRequest.m needs them. */

#ifndef _MACH_ERROR_H_
#define _MACH_ERROR_H_

#define err_system(x) (((x) & 0x3f) << 26)
#define err_sub(x) (((x) & 0xfff) << 14)
#define err_get_code(err) ((unsigned long)((err) & 0x3fff))
#define err_kern err_system(0x0)

#endif
