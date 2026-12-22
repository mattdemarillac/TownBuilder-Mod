// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
#include "fakes.h"

#include <stdlib.h>
#include <string.h>

#include "../../native/src/platform.h"

int checks = 0, failures = 0;

unsigned long fakeThread = 1;
unsigned long platform_thread_id(void) { return fakeThread; }

int mallocFailsIn = 0;
void *__real_malloc(size_t size);
void *__wrap_malloc(size_t size) {
    if (mallocFailsIn > 0 && --mallocFailsIn == 0) return NULL;
    return __real_malloc(size);
}

struct lua_State fakeState;
LuaApi fakeApi;
int fakeGetApiStatus, fakeInitialized, fakeRegisterStatus, fakeDispatchStatus, fakeNoState;
void *fakeTestObject;
FakeEvent fakeEvents[64];
int fakeEventCount;
void (*fakeHandler)(const FakeEvent *event);

static struct { char name[64]; lua_CFunction fn; } registered[16];
static int registeredCount;

static int isInitialized(void) { return fakeInitialized; }
static lua_State *getState(void) { return fakeNoState ? NULL : &fakeState; }

static int registerFunction(const char *name, lua_CFunction fn, char *error, size_t size) {
    (void)error; (void)size;
    if (fakeRegisterStatus) return fakeRegisterStatus;
    snprintf(registered[registeredCount].name, sizeof registered[0].name, "%s", name);
    registered[registeredCount++].fn = fn;
    return 0;
}

static int pushObject(lua_State *L, void *object, const char *type) {
    L->object = object;
    L->objectType = type;
    return 1;
}

static void pushBoolean(lua_State *L, int b) { L->bools[L->nbools++] = b; }
static void pushNil(lua_State *L) { L->nils++; }
static int toBoolean(lua_State *L, int index) { return L->args[index - 1]; }
static void *testObject(lua_State *L, int index, const char *type) {
    (void)type;
    if (L->top > 0) return index <= L->top ? L->objects[index - 1] : NULL;
    return fakeTestObject;
}
static int getTop(lua_State *L) { return L->top; }

static int dispatchEvent(const char *name, int nargs, char *error, size_t size) {
    FakeEvent *e = &fakeEvents[fakeEventCount++ % 64];
    snprintf(e->name, sizeof e->name, "%s", name);
    e->object = fakeState.object;
    e->type = fakeState.objectType;
    e->nargs = nargs;
    e->nbools = fakeState.nbools;
    memcpy(e->bools, fakeState.bools, sizeof e->bools);
    fakeState.nbools = 0;
    if (fakeHandler) fakeHandler(e);
    if (fakeDispatchStatus) snprintf(error, size, "a handler failed: 100%%s");
    return fakeDispatchStatus;
}

static int getApi(unsigned int version, LuaApi *out, size_t size) {
    (void)version; (void)size;
    *out = fakeApi;
    return fakeGetApiStatus;
}

LuaGetApiFn fakeFinder(void) { return getApi; }
LuaGetApiFn fakeFinderMissing(void) { return NULL; }

void fakeReset(void) {
    memset(&fakeState, 0, sizeof fakeState);
    memset(&fakeApi, 0, sizeof fakeApi);
    fakeApi.abiVersion = 1;
    fakeApi.structSize = sizeof fakeApi;
    fakeApi.isInitialized = isInitialized;
    fakeApi.getState = getState;
    fakeApi.dispatchEvent = dispatchEvent;
    fakeApi.registerFunction = registerFunction;
    fakeApi.pushObject = pushObject;
    fakeApi.pushBoolean = pushBoolean;
    fakeApi.pushNil = pushNil;
    fakeApi.toBoolean = toBoolean;
    fakeApi.testObject = testObject;
    fakeApi.getTop = getTop;
    fakeGetApiStatus = fakeRegisterStatus = fakeDispatchStatus = fakeNoState = 0;
    fakeInitialized = 1;
    fakeTestObject = NULL;
    fakeEventCount = 0;
    fakeHandler = NULL;
    registeredCount = 0;
    fakeThread = 1;
    mallocFailsIn = 0;
}

int fakeRegistered(const char *name) {
    for (int i = 0; i < registeredCount; i++) {
        if (strcmp(registered[i].name, name) == 0) return 1;
    }
    return 0;
}

int fakeCallObjects(const char *name, void *const *objects, int n) {
    fakeState.top = n;
    for (int i = 0; i < n; i++) fakeState.objects[i] = objects[i];
    int result = fakeCall(name, 0, 0);
    fakeState.top = 0;
    return result;
}

int fakeCall(const char *name, int a, int b) {
    for (int i = 0; i < registeredCount; i++) {
        if (strcmp(registered[i].name, name) == 0) {
            fakeState.args[0] = a;
            fakeState.args[1] = b;
            return registered[i].fn(&fakeState);
        }
    }
    printf("FAIL  %s is not registered\n", name);
    failures++;
    return -1;
}
