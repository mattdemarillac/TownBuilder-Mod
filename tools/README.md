# Tools

- `re/kenshi_re.py` - look inside the game's compiled code by function name (find, disassemble, who calls what, vtables).
  Uses the address table RE_Kenshi ships for the installed game version plus the stubs in `KenshiLib.dll`; works on
  the real `RE_Kenshi/Kenshi_x64.exe`. See the header of the script. Needs `pefile` and an x86-64 `objdump`.
- `lint.sh` - pre-upload check: every Lua script parses under LuaJIT, and every global a script reads is provided by Lua,
  `KenshiLua.dll`, the native plugin or our own scripts (catches misspelled variables). Needs `luajit` and python3.
- `probes/` - Lua snippets that read the live game through Developer mode.

Examples:

    python3 tools/re/kenshi_re.py find '^AI::find.*Build'
    python3 tools/re/kenshi_re.py dis AI::findSomethingToBuild 0x200
    python3 tools/re/kenshi_re.py callers Building::ConstructionState::getNeededMats

Raw disassembly is slow going. For readable pseudo-code load `RE_Kenshi/Kenshi_x64.exe` into Ghidra and use the RVAs
this tool prints (image base `0x140000000`).
