/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The reference store engine of Tests/Core/Interop, built into the tests
 * that write a store before the application reads it or look into one it
 * wrote.  It is not the application's own engine, so the two check each
 * other. */

#include "DSStoreReference.m"
