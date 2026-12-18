-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- infrastructure/environment.lua: the version report in the trace file; KenshiLua.version as a function (called as a
-- method or plain), and missing APIs logged as "?".
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
require("world")(root)

local environment = require("townbuilder.infrastructure.environment")

local function trace()
    local f = io.open("TownBuilder_trace.log", "r")
    local all = f and f:read("*a") or ""
    if f then f:close() end
    io.open("TownBuilder_trace.log", "w"):close()
    return all
end
local function has(all, text) return all:find(text, 1, true) ~= nil end

-- the mock's plain-string version
environment.report()
local all = trace()
t.ok(has(all, "env: lua=Lua 5.1 jit=LuaJIT"), "report: the Lua runtime")
t.ok(has(all, "env: getGameWorld=true getSharedKing="), "report: the API globals")
t.ok(has(all, "env: Kenshi version = 1.0.65"), "report: the Kenshi version")
t.ok(has(all, "env: KenshiLua version = 0.3.14-alpha"), "report: the KenshiLua version string")
t.ok(has(all, "env: BinaryVersion keys = getKenshiVersion"), "report: BinaryVersion's keys")
t.ok(has(all, "env: BinaryVersion_KenshiPlatform keys = ?"), "report: a missing table is ?")
t.ok(has(all, "env: RE_Kenshi version = ?"), "report: no RE_Kenshi")

-- version() as a method gives nothing, as a plain function the version; the Kenshi version has no getVersion
local realKenshiLua, realBinary = KenshiLua, BinaryVersion
KenshiLua = { version = function(self) if self == nil then return "plain-1.2" end return nil end }
BinaryVersion = { getKenshiVersion = function() return "raw-version" end }
RE_Kenshi = { VERSION = "re-9" }
MY_MOD_VERSION = "mod-3"
environment.report()
all = trace()
t.ok(has(all, "env: KenshiLua version = plain-1.2"), "report: version() retried without self")
t.ok(has(all, "env: Kenshi version = raw-version"), "report: a version object without getVersion is printed as is")
t.ok(has(all, "env: RE_Kenshi version = re-9"), "report: RE_Kenshi.VERSION")
t.ok(has(all, "env: global MY_MOD_VERSION = mod-3"), "report: any other *version* global")

-- version() as a method works
KenshiLua = { version = function(self) return self and "method-2" or nil end }
environment.report()
t.ok(has(trace(), "env: KenshiLua version = method-2"), "report: version() as a method")

-- version() raising both ways: no version, not the error text
KenshiLua = { version = function() error("no version here") end }
environment.report()
t.ok(not has(trace(), "no version here"), "report: version() failing both ways does not log its error as the version")

KenshiLua, BinaryVersion = realKenshiLua, realBinary
t.done()
