/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2027 Simon Peter
 */

/* The containers and allocation helpers the patched sshfs uses, in C and
 * POSIX alone.  Running out of memory ends the process. */

#ifndef GW_SSHFS_UTIL_H
#define GW_SSHFS_UTIL_H

#include <stddef.h>
#include <stdint.h>

#ifndef MIN
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#endif

void *xmalloc(size_t size);
void *xcalloc(size_t count, size_t size);
char *xstrdup(const char *s);
char *xstrndup(const char *s, size_t n);
char *xasprintf(const char *format, ...) __attribute__((format(printf, 1, 2)));
/* s with control and non-ASCII bytes written as C escapes, for messages. */
char *xescape(const char *s);

/* A hash table keyed by strings, or by the pointer value itself. */
struct table;
enum table_keys { TABLE_POINTERS, TABLE_STRINGS };
typedef void (*free_func)(void *);
typedef int (*entry_func)(void *key, void *value, void *data);

struct table *table_new(enum table_keys keys, free_func free_key,
			free_func free_value);
void table_destroy(struct table *t);
size_t table_size(const struct table *t);
void *table_lookup(const struct table *t, const void *key);
int table_find(const struct table *t, const void *key, void **value);
/* A key already present stays; the one given is freed. */
void table_insert(struct table *t, void *key, void *value);
/* A key already present is freed; the one given takes its place. */
void table_replace(struct table *t, void *key, void *value);
int table_remove(struct table *t, const void *key);
void table_remove_all(struct table *t);
void table_remove_if(struct table *t, entry_func wanted, void *data);
void table_foreach(const struct table *t, entry_func visit, void *data);
unsigned int string_hash(const char *s);

/* A growing array of pointers that owns them when given free_item. */
struct array {
	void **items;
	size_t len;
	size_t size;
	free_func free_item;
};

struct array *array_new(free_func free_item);
void array_add(struct array *a, void *item);
/* Takes the first item out; the caller owns it. */
void *array_shift(struct array *a);
void array_free(struct array *a);

#endif
