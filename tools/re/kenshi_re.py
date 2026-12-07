#!/usr/bin/env python3
# Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
"""Look inside Kenshi's compiled code by function name.

RE_Kenshi ships an address table for each game version (RE_Kenshi/RVAs/<Platform>_<version>.br: a plain array of
32-bit RVAs). KenshiLib.dll exports one tiny stub per named game function; each stub is `jmp [table slot]`, so the
stub's slot number is the function's index in that table. Name -> slot -> RVA gives the true address of any named
function in the installed game, with no symbols needed. Calls inside the game go through incremental-link thunks
(`jmp rel32`), which this follows.

Needs: python3 with `pefile`, and an x86-64 objdump (x86_64-w64-mingw32-objdump, or objdump).

  kenshi_re.py find REGEX              list named functions matching REGEX with their RVAs
  kenshi_re.py dis TARGET [SIZE]       disassemble (TARGET = hex RVA or a unique name part), calls named
  kenshi_re.py callers TARGET          every function that calls TARGET (through thunks too)
  kenshi_re.py vtable RVA [SLOTS]      read a vtable in .rdata, resolve each slot to its real function
  kenshi_re.py export                  print "RVA<TAB>Class::name" for every named function (feeds tools/ghidra)

Options: --game DIR (default $KENSHI_DIR or the usual Steam path), --table NAME (default Steam_1.0.65).
"""
import argparse, bisect, os, re, shutil, struct, subprocess, sys

try:
    import pefile
except ImportError:
    sys.exit("needs pefile: pip install pefile")

DEFAULT_GAME = os.environ.get("KENSHI_DIR") or os.path.expanduser("~/.local/share/Steam/steamapps/common/Kenshi")
IMAGE_BASE = 0x140000000


class Game:
    def __init__(self, game, table):
        self.exe_path = os.path.join(game, "RE_Kenshi", "Kenshi_x64.exe")
        self.pe = pefile.PE(self.exe_path, fast_load=True)
        text = [s for s in self.pe.sections if s.Name.startswith(b".text")][0]
        self.text, self.text_rva = text.get_data(), text.VirtualAddress
        pdata = [s for s in self.pe.sections if s.Name.startswith(b".pdata")][0].get_data()
        self.func_end = {}
        for i in range(0, len(pdata) - 11, 12):
            begin, end, _ = struct.unpack_from("<III", pdata, i)
            if begin:
                self.func_end[begin] = end
        self.func_starts = sorted(self.func_end)
        # name -> rva
        rva_path = os.path.join(game, "RE_Kenshi", "RVAs", table + ".br")
        raw = open(rva_path, "rb").read()
        rvas = struct.unpack("<%di" % (len(raw) // 4), raw)
        dll = pefile.PE(os.path.join(game, "KenshiLib.dll"))
        image = dll.get_memory_mapped_image()
        stubs = []
        for sym in dll.DIRECTORY_ENTRY_EXPORT.symbols:
            if not sym.name:
                continue
            head = image[sym.address:sym.address + 6]
            if head[:2] == b"\xff\x25":  # jmp qword ptr [rip+disp32]
                slot = sym.address + 6 + struct.unpack("<i", head[2:6])[0]
                stubs.append((sym.name.decode(), slot))
        first = min(slot for _, slot in stubs)
        self.names = {}  # rva -> [names]
        self.by_name = {}
        for name, slot in stubs:
            index = (slot - first) // 8
            if index < len(rvas):
                self.names.setdefault(rvas[index], []).append(name)
                self.by_name[name] = rvas[index]

    def thunk_target(self, rva):
        offset = rva - self.text_rva
        if 0 <= offset < len(self.text) - 5 and self.text[offset] == 0xE9:
            return rva + 5 + struct.unpack_from("<i", self.text, offset + 1)[0]
        return None

    def name_of(self, rva):
        if rva in self.names:
            return self.pretty(self.names[rva][0])
        target = self.thunk_target(rva)
        if target is not None:
            if target in self.names:
                return self.pretty(self.names[target][0]) + " (thunk)"
            return "thunk->%x" % target
        return None

    @staticmethod
    def pretty(mangled):
        """?findSomethingToBuild@AI@@QEAAM... -> AI::findSomethingToBuild"""
        head = re.sub(r"@@[A-Z0-9_$?].*", "", mangled).lstrip("?")
        return "::".join(reversed(head.split("@")))

    def resolve(self, target):
        if re.fullmatch(r"(0x)?[0-9a-fA-F]+", target) and not target.isalpha():
            return int(target, 16)
        hits = {rva for name, rva in self.by_name.items() if re.search(target, self.pretty(name))}
        if not hits:
            sys.exit("no function matches " + target)
        if len(hits) > 1:
            print("several match, using the first (use a hex RVA to be exact):", file=sys.stderr)
            for rva in sorted(hits)[:10]:
                print("  %x %s" % (rva, self.name_of(rva)), file=sys.stderr)
        return sorted(hits)[0]

    def disassemble(self, start, size):
        objdump = shutil.which("x86_64-w64-mingw32-objdump") or shutil.which("objdump")
        if not objdump:
            sys.exit("needs an x86-64 capable objdump")
        out = subprocess.run([objdump, "-D", "-M", "intel", "--start-address=%d" % (IMAGE_BASE + start),
                              "--stop-address=%d" % (IMAGE_BASE + start + size), self.exe_path],
                             capture_output=True, text=True).stdout.split("\n")
        for line in out:
            m = re.match(r"\s*([0-9a-f]+):\t[0-9a-f ]+\t(.*)", line)
            if not m:
                continue
            address, ins = int(m.group(1), 16) - IMAGE_BASE, m.group(2).strip()
            note = ""
            c = re.match(r"call\s+0x([0-9a-f]+)", ins)
            if c:
                target = int(c.group(1), 16) - IMAGE_BASE
                note = "   ; " + (self.name_of(target) or "sub_%x" % target)
            print("%x: %s%s" % (address, ins, note))

    def callers(self, target):
        wanted = {target}
        for i in range(len(self.text) - 5):
            if self.text[i] == 0xE9 and self.text_rva + i + 5 + struct.unpack_from("<i", self.text, i + 1)[0] == target:
                wanted.add(self.text_rva + i)
        found = {}
        for i in range(len(self.text) - 5):
            if self.text[i] == 0xE8 and self.text_rva + i + 5 + struct.unpack_from("<i", self.text, i + 1)[0] in wanted:
                site = self.text_rva + i
                j = bisect.bisect_right(self.func_starts, site) - 1
                found.setdefault(self.func_starts[j] if j >= 0 else None, site)
        return found


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--game", default=DEFAULT_GAME)
    ap.add_argument("--table", default="Steam_1.0.65")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("find").add_argument("regex")
    d = sub.add_parser("dis"); d.add_argument("target"); d.add_argument("size", nargs="?", default="0x200")
    sub.add_parser("callers").add_argument("target")
    sub.add_parser("export")
    v = sub.add_parser("vtable"); v.add_argument("rva"); v.add_argument("slots", nargs="?", type=int, default=8)
    args = ap.parse_args()
    game = Game(args.game, args.table)
    if args.cmd == "find":
        for rva in sorted(game.names):
            for name in game.names[rva]:
                if re.search(args.regex, game.pretty(name)):
                    print("%x %s" % (rva, game.pretty(name)))
    elif args.cmd == "dis":
        start = game.resolve(args.target)
        size = int(args.size, 0)
        print("; %s at %x" % (game.name_of(start), start))
        game.disassemble(start, size)
    elif args.cmd == "callers":
        target = game.resolve(args.target)
        print("; callers of %s at %x" % (game.name_of(target), target))
        for func, site in sorted(game.callers(target).items(), key=lambda x: x[1]):
            print("  call at %x in %s" % (site, ("%x %s" % (func, game.name_of(func) or "") if func else "?")))
    elif args.cmd == "export":
        for rva in sorted(game.names):
            print("%x\t%s" % (rva, game.pretty(game.names[rva][0])))
    elif args.cmd == "vtable":
        base = int(args.rva, 16)
        data = game.pe.get_data(base, args.slots * 8)
        for i in range(args.slots):
            ptr = struct.unpack_from("<Q", data, i * 8)[0]
            if ptr < IMAGE_BASE:
                print("+%02x  %#x (not a code pointer)" % (i * 8, ptr)); continue
            rva = ptr - IMAGE_BASE
            real = game.thunk_target(rva) or rva
            print("+%02x  %x -> %x %s" % (i * 8, rva, real, game.name_of(real) or ""))


if __name__ == "__main__":
    main()
