// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The plugin's own log, TownBuilder_native.log in the Kenshi folder (the F8 report includes its tail).
#ifndef TB_LOG_H
#define TB_LOG_H

#define LOG_FILE "TownBuilder_native.log"

// Keep a log bounded: if it is over maxBytes, rewrite it with only its newest keepBytes (cut at a line boundary).
void log_trim(const char *path, long maxBytes, long keepBytes);
// One line; fmt is a literal with up to three %lld.
void log_line(const char *fmt, long long a, long long b, long long c);
// One line of text as it is (text may hold anything, a % included).
void log_text(const char *prefix, const char *text);

#endif
