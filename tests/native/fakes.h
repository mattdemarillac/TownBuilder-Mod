// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// Fakes for the native plugin's tests: the operating system (platform.h), KenshiLua's C ABI, malloc that can be told to fail, and a
// small check macro. The plugin's portable code (native/src/) is compiled unchanged against them.
#ifndef TB_FAKES_H
#define TB_FAKES_H

#include <stdio.h>

#include "../../native/src/kenshilua.h"

// ---- checks
extern int checks, failures;
#define CHECK(cond, what) do { checks++; if (!(cond)) { failures++; printf("FAIL  %s (%s:%d)\n", what, __FILE__, __LINE__); } } while (0)

// ---- platform
extern unsigned long fakeThread;

// ---- malloc: the nth call from now fails (0 = none)
extern int mallocFailsIn;

// ---- KenshiLua
struct lua_State {
    int args[4];                // what toBoolean reads, from index 1
    void *object;               // the last pushObject
    const char *objectType;
    int bools[8], nbools;       // pushBoolean since the last dispatch
    int nils;                   // pushNil count
    void *objects[80];          // with top > 0: the call's arguments, as testObject reads them (else it gives fakeTestObject)
    int top;
};

typedef struct {
    char name[64];
    void *object;
    const char *type;
    int nargs, bools[8], nbools;
} FakeEvent;

extern struct lua_State fakeState;
extern LuaApi fakeApi;
extern int fakeGetApiStatus, fakeInitialized, fakeRegisterStatus, fakeDispatchStatus, fakeNoState;
extern void *fakeTestObject;
extern FakeEvent fakeEvents[64];
extern int fakeEventCount;
// What the "Lua" does when an event fires (NULL: nothing, as a Lua without a handler)
extern void (*fakeHandler)(const FakeEvent *event);

LuaGetApiFn fakeFinder(void);          // KenshiLua loaded
LuaGetApiFn fakeFinderMissing(void);   // KenshiLua not loaded
void fakeReset(void);
// Calls a function the gateway registered, as the Lua would: name(a, b)
int fakeCall(const char *name, int a, int b);
// Calls a function the gateway registered with objects as its arguments: name(objects[0], ...)
int fakeCallObjects(const char *name, void *const *objects, int n);
int fakeRegistered(const char *name);

#endif
