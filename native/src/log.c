// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
#include "log.h"

#include <stdio.h>
#include <stdlib.h>

void log_trim(const char *path, long maxBytes, long keepBytes) {
    FILE *f = fopen(path, "rb");
    long size;
    char *buf;
    size_t got, skip = 0;
    if (!f) return;
    if (fseek(f, 0, SEEK_END) != 0 || (size = ftell(f)) <= maxBytes) { fclose(f); return; }
    buf = (char *)malloc((size_t)keepBytes + 1);
    if (!buf || fseek(f, size - keepBytes, SEEK_SET) != 0) { free(buf); fclose(f); return; }
    got = fread(buf, 1, (size_t)keepBytes, f);
    fclose(f);
    while (skip < got && buf[skip] != '\n') skip++;
    if (skip < got) skip++;
    f = fopen(path, "wb");
    if (f) { fwrite(buf + skip, 1, got - skip, f); fclose(f); }
    free(buf);
}

void log_line(const char *fmt, long long a, long long b, long long c) {
    FILE *f = fopen(LOG_FILE, "a");
    if (!f) return;
    fprintf(f, fmt, a, b, c);
    fputc('\n', f);
    fclose(f);
}

void log_text(const char *prefix, const char *text) {
    FILE *f = fopen(LOG_FILE, "a");
    if (!f) return;
    fprintf(f, "%s%s\n", prefix, text);
    fclose(f);
}
