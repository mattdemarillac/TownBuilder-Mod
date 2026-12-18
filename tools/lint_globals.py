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
# provided only by the Meitou build (meitou/HostPort.cs); ports/adapter.lua checks it is a table before picking the Meitou adapter
OPTIONAL.add("townbuilder")

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
dll = os.environ.get("KENSHILUA_DLL") or os.path.expanduser(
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
# The hexagonal boundary (ARCHITECTURE.md): the domain (scripts/townbuilder/domain/) and the ports (ports/) reach the game only through
# the adapter the ports are bound to. They may read the standard library, their own globals and Events (the shared table both games
# provide, used only to keep state across a hot reload), nothing that belongs to a game. ports/adapter.lua (which picks the adapter by
# the Meitou mod's `townbuilder` table) and adapters/ are outside the hexagon.
inside_ok = STD | {"Events"}
for name, where in sorted(reads.items()):
    inside = sorted(w for w in where if (w.replace(os.sep, "/").startswith("scripts/townbuilder/domain/")
                                         or w.replace(os.sep, "/").startswith("scripts/townbuilder/ports/"))
                    and not w.replace(os.sep, "/").endswith("ports/adapter.lua"))
    if inside and name not in inside_ok and name not in defined:
        bad += 1
        print("domain reads game global %-20s %s (go through a port)" % (name, ", ".join(inside)))
print("globals: %d read, %d unknown or across the port" % (len(reads), bad))
sys.exit(1 if bad else 0)
