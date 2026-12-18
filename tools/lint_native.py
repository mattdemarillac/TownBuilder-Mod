#!/usr/bin/env python3
# Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
"""The native plugin's gateway (native/src/gateway.c) against the Lua side:
  - the functions it registers (its FUNCTIONS table) are exactly those tools/luals/townbuilder.lua declares in its [native] sections
  - every event it fires has a handler in scripts/ (on("<event>", ...))
The same contract meitou/tests/port checks for MeitouClient's gateway."""
import glob
import os
import re
import sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
gateway = open(os.path.join(root, "native", "src", "gateway.c"), encoding="utf-8").read()
registered = set(re.findall(r'\{\s*"(\w+)",\s*\w+\s*\}', gateway))
fired = set(re.findall(r'\bfire\(\s*"(\w+)"', gateway))

declared, ours = set(), False
for line in open(os.path.join(root, "tools", "luals", "townbuilder.lua"), encoding="utf-8"):
    section = re.match(r"^-- -{10,} (\[([^\]]*)\])?", line)
    if section:
        ours = "native" in [tag.strip() for tag in (section.group(2) or "").split(",")]
        continue
    name = re.match(r"^function (\w+)\(|^(\w+) = nil", line)
    if ours and name:
        declared.add(name.group(1) or name.group(2))

handled = set()
for f in glob.glob(os.path.join(root, "scripts", "**", "*.lua"), recursive=True):
    handled |= set(re.findall(r'\bon\(\s*"(TownBuilder_\w+)"', open(f, encoding="utf-8").read()))

bad = 0
for name in sorted(registered - declared):
    print(f"native: {name} is registered but not declared in tools/luals/townbuilder.lua [native]"); bad += 1
for name in sorted(declared - registered):
    print(f"native: {name} is declared [native] but the gateway does not register it"); bad += 1
for name in sorted(fired - handled):
    print(f"native: the gateway fires {name} but no script handles it"); bad += 1
if not registered or not fired:
    print("native: found no functions or no events in native/src/gateway.c"); bad += 1
print(f"native: {len(registered)} functions, {len(fired)} events, {bad} against the contract")
sys.exit(1 if bad else 0)
