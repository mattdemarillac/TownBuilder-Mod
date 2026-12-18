#!/usr/bin/env python3
"""The direction of the layers in scripts/townbuilder/ (ARCHITECTURE.md): which layer each file may require.

  domain/          domain, shared                      the rules: pure
  application/     application, domain, ports, shared  the use cases: drive the rules through the ports
  ports/           ports, infrastructure, shared       the interface to the game, written on KenshiLua
  infrastructure/  infrastructure, ports, shared       the KenshiLua code behind the ports
  shared/          shared, ports                       settings, log, texts, util (log tells the player and texts reads the
                                                       language through a port)

A require is found by its module name in a string ("townbuilder.<layer>." ...), so a name built at run time from such a prefix counts.
scripts/init/townbuilder.lua is the entry point: it may load anything.
"""
import os
import re
import sys

ALLOWED = {
    "domain": {"domain", "shared"},
    "application": {"application", "domain", "ports", "shared"},
    "ports": {"ports", "infrastructure", "shared"},
    "infrastructure": {"infrastructure", "ports", "shared"},
    "shared": {"shared", "ports"},
}
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts", "townbuilder")
pattern = re.compile(r"""["']townbuilder\.([a-z_]+)[."']""")
bad = 0
count = 0
for layer in sorted(os.listdir(root)):
    folder = os.path.join(root, layer)
    if not os.path.isdir(folder):
        continue
    if layer not in ALLOWED:
        bad += 1
        print("layers: unknown layer folder scripts/townbuilder/%s" % layer)
        continue
    for base, _, files in os.walk(folder):
        for name in sorted(files):
            if not name.endswith(".lua"):
                continue
            path = os.path.join(base, name)
            rel = os.path.relpath(path, os.path.join(root, "..", ".."))
            for number, line in enumerate(open(path, encoding="utf-8"), 1):
                code = line.split("--", 1)[0]
                for target in pattern.findall(code):
                    count += 1
                    if target not in ALLOWED[layer]:
                        bad += 1
                        print("layers: %s:%d: %s may not require %s" % (rel, number, layer, target))
print("layers: %d requires, %d against the direction" % (count, bad))
sys.exit(1 if bad else 0)
