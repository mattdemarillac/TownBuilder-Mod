#!/usr/bin/env python3
# Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
"""Flag Lua globals that nothing provides (misspelled variable names, which LuaJIT only fails on at run time).

A global is accepted if it is: part of the Lua/LuaJIT standard library; a name stored in KenshiLua.dll (the plugin that
registers the game's globals; found through $KENSHILUA_DLL or the usual Steam Workshop path); assigned by our own scripts;
a function our native plugin registers (native/native.c); or listed in OPTIONAL below (only read inside protected probes).
"""
import glob, os, re, subprocess, sys

STD = set("""_G _VERSION assert collectgarbage error getmetatable ipairs load loadfile loadstring next pairs pcall print
rawequal rawget rawset require select setmetatable tonumber tostring type unpack xpcall string table math os io debug
package coroutine jit bit module arg newproxy setfenv getfenv""".split())
# only read inside pcall'd probes in log.lua; not provided by every KenshiLua build
OPTIONAL = set("RE_Kenshi RE_KENSHI_VERSION RE_KenshiVersion BinaryVersion_KenshiPlatform".split())
# provided only by the Meitou build (meitou/LuaHostPatch.cs); init/townbuilder.lua checks `townbuilder ~= nil` first
OPTIONAL.add("townbuilder")
OPTIONAL.add("rt")  # MeitouClient's reflection table (rt.members); for_developing checks type() first
OPTIONAL.add("TownBuilder_setJoin")  # only the Meitou C# mod exposes it (meitou/LuaHostPatch.cs); the Lua checks type() first

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# KENSHILUA_API: KenshiLua's published API definitions (luals/generated/kenshilua.lua in Genpretz/KenshiLua) instead of the DLL,
# for a machine without the game (CI)
dll = os.environ.get("KENSHILUA_API") or os.environ.get("KENSHILUA_DLL") or os.path.expanduser(
    "~/.local/share/Steam/steamapps/workshop/content/233860/3817000612/plugin/KenshiLua.dll")
if not os.path.exists(dll):
    sys.exit("KenshiLua.dll not found (set KENSHILUA_DLL); cannot verify game globals")
dll_text = open(dll, "rb").read()
native = open(os.path.join(root, "native", "native.c"), encoding="utf-8", errors="replace").read()
native_names = set(re.findall(r'registerFunction\(\s*[^,]+,\s*"([A-Za-z_]\w*)"', native)) | \
    set(re.findall(r'"(TownBuilder_\w+)"', native))

def listing(path):
    return subprocess.run(["luajit", "-bl", path], capture_output=True, text=True).stdout

files = sorted(f for f in glob.glob(os.path.join(root, "scripts", "**", "*.lua"), recursive=True)
               if "statenames" not in f)
defined, reads = set(), {}
for f in files:
    for kind, name in re.findall(r'(GGET|GSET)\s+\d+\s+\d+\s+; "([^"]+)"', listing(f)):
        (defined.add(name) if kind == "GSET" else reads.setdefault(name, set()).add(os.path.relpath(f, root)))
bad = 0
for name, where in sorted(reads.items()):
    if name in STD or name in defined or name in native_names or name in OPTIONAL:
        continue
    if re.search(rb"(?<![A-Za-z0-9_])" + re.escape(name.encode()) + rb"(?![A-Za-z0-9_])", dll_text):
        continue
    bad += 1
    print("unknown global %-30s %s" % (name, ", ".join(sorted(where))))
# The layers (ARCHITECTURE.md): only ports/ and infrastructure/ reach the game. A file in domain/, application/ or shared/ may read
# the standard library and our own globals; application/ and shared/ also Events (the shared table, used only to keep state across a
# hot reload). The domain not even that: it is pure.
PURE = {"domain": False, "application": True, "shared": True}  # layer -> may read Events
for name, where in sorted(reads.items()):
    if name in STD or name in defined:
        continue
    for w in sorted(where):
        parts = w.replace(os.sep, "/").split("/")
        layer = parts[2] if len(parts) > 3 and parts[1] == "townbuilder" else None
        if layer in PURE and not (name == "Events" and PURE[layer]):
            bad += 1
            print("%s reads game global %-20s %s (go through a port)" % (layer, name, w))
print("globals: %d read, %d unknown or read outside ports/ and infrastructure/" % (len(reads), bad))
sys.exit(1 if bad else 0)
