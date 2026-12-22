// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The F8 menu's diagnostic report: the mod list, environment, settings and log tails, with the user name and home folder taken out.
// Built here; plugin_win.c asks the player and posts it to the developer's Google Form. Nothing is sent without that confirmation.
#ifndef TB_REPORT_H
#define TB_REPORT_H

#include <stddef.h>

// The form: one "Paragraph" question. Its id is the long one in .../forms/d/e/<ID>/viewform; the entry id from its pre-filled link.
#define REPORT_FORM_ID "1FAIpQLSd19JtT7Pa5Z0WM9qCXaU0h0mztVDn7pkpvbbvuRs38YEsdnw"
#define REPORT_ENTRY "entry.922763205"
#define REPORT_MAX 40000

size_t report_append(char *out, size_t cap, size_t len, const char *text);
// A titled section with the last maxBytes of a file, or "(not found)".
size_t report_file(char *out, size_t cap, size_t len, const char *title, const char *path, size_t maxBytes);
// A titled section with the last line of a file that contains needle (however far back), or "(none)" / "(not found)".
size_t report_last_line(char *out, size_t cap, size_t len, const char *title, const char *path, const char *needle);
// Every needle (3 characters or more) replaced, within cap.
void report_replace(char *buf, size_t cap, const char *needle, const char *rep);
// The user's name, from the home folder in cwd (/home/<name>, C:\Users\<name>, ...) and from each of users, replaced by "user".
void report_redact(char *buf, size_t cap, const char *cwd, const char *const *users, int nusers);
// The whole report (malloc'd; NULL if out of memory). wine: running under Wine/Proton.
char *report_build(int wine, const char *steamName, const char *cwd, const char *const *users, int nusers);
// The form's POST body, "entry.N=<url-encoded report>" (malloc'd), and its length.
char *report_form_body(const char *report, size_t *length);

#endif
