// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// KenshiLua's C ABI (include/KenshiLua.h in Genpretz/KenshiLua, ABI version 1): what KenshiLua_GetApi fills in.
#ifndef TB_KENSHILUA_H
#define TB_KENSHILUA_H

#include <stddef.h>

typedef struct lua_State lua_State;
typedef int (*lua_CFunction)(lua_State *L);

#pragma pack(push, 8)
typedef struct {
    const char *name;
    lua_CFunction function;
} LuaReg;

typedef struct {
    unsigned int abiVersion;
    unsigned int structSize;
    int (*isInitialized)(void);
    lua_State *(*getState)(void);
    const char *(*getVersion)(void);
    int (*getVersionMajor)(void);
    int (*getVersionMinor)(void);
    int (*getVersionPatch)(void);
    int (*runScript)(const char *, char *, size_t);
    int (*runString)(const char *, const char *, char *, size_t);
    int (*dispatchEvent)(const char *, int, char *, size_t);
    int (*registerFunction)(const char *, lua_CFunction, char *, size_t);
    int (*registerModule)(const char *, lua_CFunction, char *, size_t);
    int (*pushObject)(lua_State *, void *, const char *);
    void *(*checkObject)(lua_State *, int, const char *);
    void *(*testObject)(lua_State *, int, const char *);
    int (*resolveScriptPath)(const char *, char *, size_t);
    void (*logInfo)(const char *);
    void (*logWarning)(const char *);
    void (*logError)(const char *);
    void (*logDebug)(const char *);
    void (*pushNil)(lua_State *);
    void (*pushNumber)(lua_State *, double);
    void (*pushInteger)(lua_State *, ptrdiff_t);
    void (*pushString)(lua_State *, const char *);
    void (*pushLString)(lua_State *, const char *, size_t);
    void (*pushBoolean)(lua_State *, int);
    double (*toNumber)(lua_State *, int);
    ptrdiff_t (*toInteger)(lua_State *, int);
    int (*toBoolean)(lua_State *, int);
    const char *(*toLString)(lua_State *, int, size_t *);
    int (*type)(lua_State *, int);
    int (*getTop)(lua_State *);
    void (*setTop)(lua_State *, int);
    void (*newTable)(lua_State *);
    void (*pushCFunction)(lua_State *, lua_CFunction);
    void (*pushValue)(lua_State *, int);
    void (*getField)(lua_State *, int, const char *);
    void (*setField)(lua_State *, int, const char *);
    void (*getGlobal)(lua_State *, const char *);
    void (*setGlobal)(lua_State *, const char *);
    void (*registerFunctions)(lua_State *, const LuaReg *);
} LuaApi;
#pragma pack(pop)

typedef int (*LuaGetApiFn)(unsigned int requestedVersion, LuaApi *outApi, size_t outApiSize);

#endif
