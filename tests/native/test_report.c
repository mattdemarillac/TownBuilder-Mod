// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The F8 report (native/src/report.c), the log (log.c) and the game-memory reads (game.c). Runs in a scratch folder (run.sh).
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "../../native/src/game.h"
#include "../../native/src/log.h"
#include "../../native/src/report.h"
#include "fakes.h"

static void writeFile(const char *path, const char *text) {
    FILE *f = fopen(path, "wb");
    fputs(text, f);
    fclose(f);
}

static char *readFile(const char *path) {
    static char buf[300000];
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    size_t n = fread(buf, 1, sizeof buf - 1, f);
    fclose(f);
    buf[n] = 0;
    return buf;
}

static void log_(void) {
    remove(LOG_FILE);
    log_line("one %lld %lld %lld", 1, 2, 3);
    log_text("two: ", "100% sure");
    CHECK(strcmp(readFile(LOG_FILE), "one 1 2 3\ntwo: 100% sure\n") == 0, "log lines are appended (text as it is)");

    log_trim("missing.log", 10, 5);
    log_trim(LOG_FILE, 1000, 10);
    CHECK(strlen(readFile(LOG_FILE)) == 25, "a log under the limit is left alone");
    log_trim(LOG_FILE, 10, 16); // the tail starts mid-line (at the end of the first): the partial line is dropped
    CHECK(strcmp(readFile(LOG_FILE), "two: 100% sure\n") == 0, "a log over it keeps its newest whole lines");
    writeFile("nolines.log", "abcdefghijklmnopqrstuvwxyz");
    log_trim("nolines.log", 10, 5);
    CHECK(strcmp(readFile("nolines.log"), "") == 0, "...none, if the tail holds no line break");
    writeFile("big.log", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\nbb\n");
    mallocFailsIn = 1;
    log_trim("big.log", 10, 5);
    CHECK(strlen(readFile("big.log")) == 34, "out of memory: the log is left alone");

    remove(LOG_FILE);
    mkdir(LOG_FILE, 0700);  // the log cannot be opened
    log_line("lost", 0, 0, 0);
    log_text("lost", "");
    rmdir(LOG_FILE);
    CHECK(readFile(LOG_FILE) == NULL, "a log that cannot be opened: nothing written, nothing breaks");
}

static void report(void) {
    char buf[64] = "";
    size_t len = report_append(buf, sizeof buf, 0, "hello ");
    len = report_append(buf, sizeof buf, len, "world");
    CHECK(strcmp(buf, "hello world") == 0 && len == 11, "append");
    len = report_append(buf, 16, len, "and much more");
    CHECK(len == 15 && strcmp(buf, "hello worldand ") == 0, "append stops at the end of the buffer");

    writeFile("section.txt", "0123456789");
    char out[64] = "";
    len = report_file(out, sizeof out, 0, "S", "section.txt", 4);
    CHECK(strcmp(out, "\n==== S ====\n6789") == 0, "a file section holds the file's tail");
    len = report_file(out, 20, 0, "S", "section.txt", 100);
    CHECK(len == 19 && strcmp(out, "\n==== S ====\n012345") == 0, "...cut to what fits");
    report_file(out, sizeof out, 0, "M", "missing.txt", 100);
    CHECK(strcmp(out, "\n==== M ====\n(not found)\n") == 0, "a missing file says so");

    writeFile("trace.log", "x settings (start): A=true\nother\ny settings (changed in the F8 menu): A=false\nlast\n");
    report_last_line(out, sizeof out, 0, "S", "trace.log", " settings (");
    CHECK(strcmp(out, "\n==== S ====\ny settings (changed in the F8 menu): A=false\n") == 0, "the latest settings line from the trace");
    report_last_line(out, sizeof out, 0, "S", "section.txt", " settings (");
    CHECK(strcmp(out, "\n==== S ====\n(none)\n") == 0, "none in the file: says so");
    report_last_line(out, sizeof out, 0, "S", "missing.txt", " settings (");
    CHECK(strcmp(out, "\n==== S ====\n(not found)\n") == 0, "no file: says so");

    char text[128] = "C:\\Users\\alice\\Kenshi alice /home/alice/x ab";
    report_replace(text, sizeof text, "ab", "user");
    CHECK(strstr(text, " ab") != NULL, "a needle under 3 characters is not replaced");
    mallocFailsIn = 1;
    report_replace(text, sizeof text, "alice", "user");
    CHECK(strstr(text, "alice") != NULL, "out of memory: nothing replaced");
    report_replace(text, sizeof text, "alice", "user");
    CHECK(strcmp(text, "C:\\Users\\user\\Kenshi user /home/user/x ab") == 0, "replaced everywhere");

    char long_[200] = "x";
    report_redact(long_, sizeof long_, "/home/aVeryLongNameThatIsLongerThanSixtyFourCharactersAndSoNotTakenForAUserNameAtAll/k", NULL, 0);
    CHECK(strcmp(long_, "x") == 0, "a home folder name that long is not taken for a user name");
    char r[256] = "bob at C:\\Users\\bob\\Kenshi, carol, dave";
    const char *users[] = { "carol", NULL, "dave" };
    report_redact(r, sizeof r, "C:\\Users\\bob\\Games\\Kenshi", users, 3);
    CHECK(strcmp(r, "user at C:\\Users\\user\\Kenshi, user, user") == 0, "the home folder's name and the user names are taken out");

    writeFile("TownBuilder_settings.txt", "CLICK_PLACEMENT=true at /home/erin/kenshi\n");
    char *built = report_build(1, "Erin", "/home/erin/kenshi", NULL, 0);
    CHECK(strncmp(built, "Steam name: Erin\nTownBuilder report", 34) == 0, "the report starts with the Steam name");
    CHECK(strstr(built, "wine/proton: yes") && strstr(built, "/home/user/kenshi") && !strstr(built, "erin"), "...and is redacted");
    CHECK(strstr(built, "==== mods.cfg (load order) ====\n(not found)") != NULL, "...with every section");
    free(built);
    built = report_build(0, "Erin", "", NULL, 0);
    CHECK(strstr(built, "wine/proton: no") != NULL, "not under Wine");
    free(built);
    mallocFailsIn = 1;
    CHECK(report_build(0, "Erin", "", NULL, 0) == NULL, "out of memory: no report");
    mallocFailsIn = 2; // the report, then the copy with the Steam name (nothing to redact: no mallocs between)
    built = report_build(0, "Erin", "", NULL, 0);
    CHECK(built && strncmp(built, "TownBuilder report", 18) == 0, "...for the Steam name line: the report without it");
    free(built);

    size_t length = 0;
    char *body = report_form_body("a b&c~", &length);
    CHECK(strcmp(body, REPORT_ENTRY "=a%20b%26c~") == 0 && length == strlen(body), "the form body is URL-encoded");
    free(body);
    mallocFailsIn = 1;
    CHECK(report_form_body("x", &length) == NULL, "out of memory: no body");
}

static void game_(void) {
    _Alignas(8) unsigned char p[0x100] = { 0 };
    p[PB_CHARACTERS_OK] = p[PB_FLOOR_OK] = p[PB_SLOPE_OK] = p[PB_NODES_OK] = p[PB_VALID_GROUND] = 1;
    CHECK(preview_other_checks_pass(p) && !preview_inside_town(p), "the other checks pass; not in a town");
    CHECK(preview_collision_only(p) == 0, "collision flag down but not indoors-ok: not collision-only");
    p[PB_INDOORS_OK] = 1;
    CHECK(preview_collision_only(p) == 1, "collision flag down, indoors ok: collision-only");
    char text[200];
    preview_describe(p, text, sizeof text);
    CHECK(strcmp(text, "inTown=0 coll=0 chars=1 floor=1 indoors=1 slope=1 nodes=1 blocked=0 ground=1") == 0, "the flags described");

    struct { _Alignas(8) char buf[16]; unsigned long long size, capacity; } s = { "", 0, 15 };
    CHECK(!msvc_string_copy(NULL, text, sizeof text) && !msvc_string_copy(&s, text, sizeof text), "no string, an empty one: nothing");
    const char *heap = "a heap string, longer than sixteen";
    memcpy(s.buf, &heap, sizeof heap);
    s.size = strlen(heap);
    s.capacity = s.size;
    CHECK(msvc_string_copy(&s, text, sizeof text) && strcmp(text, heap) == 0, "a long string is read from the heap");
    CHECK(!msvc_string_copy(&s, text, 8), "one that does not fit: nothing");
}

void test_report(void) {
    log_();
    report();
    game_();
}
