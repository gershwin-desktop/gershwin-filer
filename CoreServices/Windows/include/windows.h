/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The system's header, once: included again (libjpeg's headers do that) it
 * leaves a macro named interface behind, and no @interface compiles after
 * it. */
#ifndef _INC_WINDOWS
#include_next <windows.h>
#endif
