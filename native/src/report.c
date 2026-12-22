// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
#include "report.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

size_t report_append(char *out, size_t cap, size_t len, const char *text) {
    size_t n = strlen(text);
    if (len + n >= cap) n = cap - len - 1;
    memcpy(out + len, text, n);
    out[len + n] = 0;
    return len + n;
}

size_t report_file(char *out, size_t cap, size_t len, const char *title, const char *path, size_t maxBytes) {
    char head[160];
    snprintf(head, sizeof head, "\n==== %s ====\n", title);
    len = report_append(out, cap, len, head);
    FILE *f = fopen(path, "rb");
    if (!f) return report_append(out, cap, len, "(not found)\n");
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    long start = size > (long)maxBytes ? size - (long)maxBytes : 0;
    fseek(f, start, SEEK_SET);
    size_t want = (size_t)(size - start), room = cap - len - 1;
    if (want > room) want = room;
    size_t got = fread(out + len, 1, want, f);
    fclose(f);
    out[len + got] = 0;
    return len + got;
}

size_t report_last_line(char *out, size_t cap, size_t len, const char *title, const char *path, const char *needle) {
    char head[160], line[1024], last[1024] = "";
    snprintf(head, sizeof head, "\n==== %s ====\n", title);
    len = report_append(out, cap, len, head);
    FILE *f = fopen(path, "rb");
    if (!f) return report_append(out, cap, len, "(not found)\n");
    while (fgets(line, sizeof line, f)) {
        if (strstr(line, needle)) snprintf(last, sizeof last, "%s", line);
    }
    fclose(f);
    return report_append(out, cap, len, last[0] ? last : "(none)\n");
}

void report_replace(char *buf, size_t cap, const char *needle, const char *rep) {
    size_t nl = strlen(needle), rl = strlen(rep);
    if (nl < 3) return;
    char *tmp = (char *)malloc(cap);
    if (!tmp) return;
    size_t o = 0;
    for (const char *p = buf; *p && o + rl + 1 < cap;) {
        if (strncmp(p, needle, nl) == 0) { memcpy(tmp + o, rep, rl); o += rl; p += nl; }
        else tmp[o++] = *p++;
    }
    tmp[o] = 0;
    memcpy(buf, tmp, o + 1);
    free(tmp);
}

void report_redact(char *buf, size_t cap, const char *cwd, const char *const *users, int nusers) {
    static const char *const roots[] = { "\\home\\", "/home/", "\\Users\\", "/Users/" };
    for (int i = 0; i < 4; i++) {
        const char *at = strstr(cwd, roots[i]);
        if (!at) continue;
        char name[64];
        const char *p = at + strlen(roots[i]);
        size_t n = strcspn(p, "\\/");
        if (n > 0 && n < sizeof name) { memcpy(name, p, n); name[n] = 0; report_replace(buf, cap, name, "user"); }
    }
    for (int i = 0; i < nusers; i++) {
        if (users[i]) report_replace(buf, cap, users[i], "user");
    }
}

char *report_build(int wine, const char *steamName, const char *cwd, const char *const *users, int nusers) {
    size_t cap = REPORT_MAX + 4096, len = 0;
    char *r = (char *)malloc(cap);
    if (!r) return NULL;
    char line[256];
    snprintf(line, sizeof line, "TownBuilder report\nplugin build: %s %s\nwine/proton: %s\n", __DATE__, __TIME__, wine ? "yes" : "no");
    r[0] = 0;
    len = report_append(r, cap, len, line);
    len = report_file(r, cap, len, "currentVersion.txt", "currentVersion.txt", 300);
    len = report_last_line(r, cap, len, "F8 settings (the latest in TownBuilder_trace.log)", "TownBuilder_trace.log", " settings (");
    len = report_file(r, cap, len, "TownBuilder_settings.txt", "TownBuilder_settings.txt", 2000);
    len = report_file(r, cap, len, "mods.cfg (load order)", "data/mods.cfg", 6000);
    len = report_file(r, cap, len, "TownBuilder_native.log", "TownBuilder_native.log", 9000);
    len = report_file(r, cap, len, "TownBuilder_trace.log", "TownBuilder_trace.log", 8000);
    report_file(r, cap, len, "RE_Kenshi_log.txt", "RE_Kenshi_log.txt", 8000);
    report_redact(r, cap, cwd, users, nusers);
    char *out = (char *)malloc(cap + 160);
    if (!out) return r;
    snprintf(out, cap + 160, "Steam name: %s\n%s", steamName, r);
    free(r);
    return out;
}

char *report_form_body(const char *report, size_t *length) {
    size_t n = strlen(report);
    char *body = (char *)malloc(n * 3 + 32);
    if (!body) return NULL;
    size_t o = (size_t)sprintf(body, "%s=", REPORT_ENTRY);
    for (size_t i = 0; i < n; i++) {
        unsigned char c = (unsigned char)report[i];
        if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '-' || c == '_' || c == '.' || c == '~')
            body[o++] = (char)c;
        else o += (size_t)sprintf(body + o, "%%%02X", c);
    }
    body[o] = 0;
    *length = o;
    return body;
}
