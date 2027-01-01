/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2027 Simon Peter
 */

#include "util.h"

#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void *checked(void *p)
{
	if (p == NULL) {
		fprintf(stderr, "sshfs: out of memory\n");
		abort();
	}
	return p;
}

void *xmalloc(size_t size)
{
	return checked(malloc(size ? size : 1));
}

void *xcalloc(size_t count, size_t size)
{
	return checked(calloc(count ? count : 1, size ? size : 1));
}

char *xstrdup(const char *s)
{
	return checked(strdup(s));
}

char *xstrndup(const char *s, size_t n)
{
	return checked(strndup(s, n));
}

char *xasprintf(const char *format, ...)
{
	va_list args;
	char *result;
	int length;

	va_start(args, format);
	length = vsnprintf(NULL, 0, format, args);
	va_end(args);
	if (length < 0)
		checked(NULL);
	result = xmalloc((size_t) length + 1);
	va_start(args, format);
	vsnprintf(result, (size_t) length + 1, format, args);
	va_end(args);
	return result;
}

char *xescape(const char *s)
{
	static const char plain[] = "\b\f\n\r\t\v\\\"";
	static const char letter[] = "bfnrtv\\\"";
	char *result = xmalloc(strlen(s) * 4 + 1);
	char *d = result;

	for (; *s; s++) {
		unsigned char c = (unsigned char) *s;
		const char *known = strchr(plain, c);

		if (known != NULL) {
			*d++ = '\\';
			*d++ = letter[known - plain];
		} else if (c < ' ' || c >= 0x7f) {
			d += sprintf(d, "\\%03o", c);
		} else {
			*d++ = (char) c;
		}
	}
	*d = '\0';
	return result;
}

struct entry {
	struct entry *next;
	void *key;
	void *value;
};

struct table {
	enum table_keys keys;
	free_func free_key;
	free_func free_value;
	struct entry **buckets;
	size_t nbuckets; /* a power of two */
	size_t count;
};

unsigned int string_hash(const char *s)
{
	unsigned int hash = 5381;

	for (; *s; s++)
		hash = hash * 33 + (unsigned char) *s;
	return hash;
}

static size_t hash_of(const struct table *t, const void *key)
{
	if (t->keys == TABLE_STRINGS)
		return string_hash(key);
	/* Request ids and user ids count up, so the low bits spread them. */
	return (size_t) (uintptr_t) key;
}

/* The link that points at the entry of key, or the end of its chain. */
static struct entry **link_of(const struct table *t, const void *key)
{
	struct entry **link = &t->buckets[hash_of(t, key) & (t->nbuckets - 1)];

	while (*link != NULL) {
		const void *other = (*link)->key;

		if (other == key ||
		    (t->keys == TABLE_STRINGS && strcmp(other, key) == 0))
			break;
		link = &(*link)->next;
	}
	return link;
}

struct table *table_new(enum table_keys keys, free_func free_key,
			free_func free_value)
{
	struct table *t = xcalloc(1, sizeof(*t));

	t->keys = keys;
	t->free_key = free_key;
	t->free_value = free_value;
	t->nbuckets = 16;
	t->buckets = xcalloc(t->nbuckets, sizeof(*t->buckets));
	return t;
}

static void grow(struct table *t)
{
	size_t n = t->nbuckets * 2;
	struct entry **buckets = xcalloc(n, sizeof(*buckets));
	size_t i;

	for (i = 0; i < t->nbuckets; i++) {
		struct entry *e = t->buckets[i];

		while (e != NULL) {
			struct entry *next = e->next;
			size_t slot = hash_of(t, e->key) & (n - 1);

			e->next = buckets[slot];
			buckets[slot] = e;
			e = next;
		}
	}
	free(t->buckets);
	t->buckets = buckets;
	t->nbuckets = n;
}

static void store(struct table *t, void *key, void *value, int keep_new_key)
{
	struct entry **link = link_of(t, key);
	struct entry *e = *link;

	if (e != NULL) {
		void *old_value = e->value;
		void *spare = keep_new_key ? e->key : key;

		if (keep_new_key)
			e->key = key;
		e->value = value;
		if (t->free_key != NULL && spare != e->key)
			t->free_key(spare);
		if (t->free_value != NULL && old_value != value)
			t->free_value(old_value);
		return;
	}
	e = xmalloc(sizeof(*e));
	e->next = NULL;
	e->key = key;
	e->value = value;
	*link = e;
	if (++t->count > t->nbuckets)
		grow(t);
}

void table_insert(struct table *t, void *key, void *value)
{
	store(t, key, value, 0);
}

void table_replace(struct table *t, void *key, void *value)
{
	store(t, key, value, 1);
}

size_t table_size(const struct table *t)
{
	return t->count;
}

int table_find(const struct table *t, const void *key, void **value)
{
	struct entry *e = *link_of(t, key);

	if (e == NULL)
		return 0;
	if (value != NULL)
		*value = e->value;
	return 1;
}

void *table_lookup(const struct table *t, const void *key)
{
	void *value = NULL;

	table_find(t, key, &value);
	return value;
}

static void drop(struct table *t, struct entry **link)
{
	struct entry *e = *link;

	*link = e->next;
	t->count--;
	if (t->free_key != NULL)
		t->free_key(e->key);
	if (t->free_value != NULL)
		t->free_value(e->value);
	free(e);
}

int table_remove(struct table *t, const void *key)
{
	struct entry **link = link_of(t, key);

	if (*link == NULL)
		return 0;
	drop(t, link);
	return 1;
}

void table_remove_if(struct table *t, entry_func wanted, void *data)
{
	size_t i;

	for (i = 0; i < t->nbuckets; i++) {
		struct entry **link = &t->buckets[i];

		while (*link != NULL) {
			if (wanted((*link)->key, (*link)->value, data))
				drop(t, link);
			else
				link = &(*link)->next;
		}
	}
}

static int every_entry(void *key, void *value, void *data)
{
	(void) key;
	(void) value;
	(void) data;
	return 1;
}

void table_remove_all(struct table *t)
{
	table_remove_if(t, every_entry, NULL);
}

void table_foreach(const struct table *t, entry_func visit, void *data)
{
	size_t i;

	for (i = 0; i < t->nbuckets; i++) {
		struct entry *e;

		for (e = t->buckets[i]; e != NULL; e = e->next)
			visit(e->key, e->value, data);
	}
}

void table_destroy(struct table *t)
{
	table_remove_all(t);
	free(t->buckets);
	free(t);
}

struct array *array_new(free_func free_item)
{
	struct array *a = xcalloc(1, sizeof(*a));

	a->free_item = free_item;
	return a;
}

void array_add(struct array *a, void *item)
{
	if (a->len == a->size) {
		a->size = a->size ? a->size * 2 : 16;
		a->items = checked(realloc(a->items,
					   a->size * sizeof(*a->items)));
	}
	a->items[a->len++] = item;
}

void *array_shift(struct array *a)
{
	void *first;

	if (a->len == 0)
		return NULL;
	first = a->items[0];
	memmove(a->items, a->items + 1, --a->len * sizeof(*a->items));
	return first;
}

void array_free(struct array *a)
{
	size_t i;

	if (a->free_item != NULL) {
		for (i = 0; i < a->len; i++)
			a->free_item(a->items[i]);
	}
	free(a->items);
	free(a);
}
