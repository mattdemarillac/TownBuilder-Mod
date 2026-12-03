# TownBuilder

Build inside town boundaries without creating a player outpost. Kenshi + RE_Kenshi + KenshiLua.

**Requires:** RE_Kenshi, KenshiLua (enable KenshiLua above TownBuilder in the launcher).

**Use:** in build mode, just place buildings with a normal click, including inside towns. The preview turns green
where the game would say "too close to another town". When you confirm, the mod moves every building into the
nearest town, deletes the outpost the game just created, and flags the town so workers take the jobs automatically.
Buildings you own in a town can be dismantled again.

**Config:** `scripts/townbuilder/config.lua` — `CLICK_PLACEMENT`, `FIX_OUTPOST`, `MOVE_VISUALS`, `DESTROY_OUTPOST`,
`SHOW_TOWN_NOTICE`, `LOG_OWNERSHIP`. Log: KenshiLua mod folder `logs/KenshiLua.log` (lines tagged `[TownBuilder]`).

**Native plugin:** `plugin/TownBuilderNative.dll` (source in `native/`) covers what Lua cannot reach. See below.

## How it works

1. **Placing.** The game refuses clicks inside a town ("Can't build too close to another town"). The native plugin
   notices a click that is refused only for that reason, asks the Lua side (`TownBuilder_PlacementCandidate`), and if
   allowed places the building itself. The Lua side records where (`TownBuilder_ForcedPlacement`).
2. **Confirming.** One confirm creates one temporary "Your Outpost" holding every building you placed. Once they have
   all loaded, `fix.lua` moves each building into the real town, hands the interiors to that town, and deletes the
   outpost. If any building fails to move, the outpost is left alone. If there is no town to join (open land, or a
   camp that cannot hold buildings), the outpost is kept as normal and a message says so.
3. **Dismantling.** Buildings you own in a town can be dismantled again (the game normally only allows it in outposts).

## Native plugin

`native/native.c` is a small KenshiLib plugin, cross-compiled for Windows x64 with mingw-w64:

```
sudo apt install gcc-mingw-w64-x86-64    # Debian/Ubuntu
native/build.sh                           # writes plugin/TownBuilderNative.dll
```

It loads through RE_Kenshi (`RE_Kenshi.json`) and uses KenshiLib's own hooking, so it coexists with other plugins.
Hooks:

| Hook | Purpose |
|---|---|
| `PreviewBuilding::buildingPlacementUpdate` | place a click the game would refuse only because of a town; ignores clicks while the cursor is over the GUI |
| `PreviewBuilding::getPlacementResultMaterialName` | show green instead of blue/red while such a click would work |
| `GameWorld::showPlayerAMessage` (+ `_withLog`, `D`) | hide the "too close to another town" message |
| `Building::canDismantle` | allow dismantling your own buildings in towns |

The plugin only reads and decides what must be fast; the rules live in `scripts/townbuilder/placement.lua`, reached
through KenshiLua events (a C port of the KenshiLua SDK handshake, ABI v1). Field offsets come from KenshiLib's
headers for Kenshi 1.0.65. If the plugin cannot connect to KenshiLua or MyGUI it logs why to
`TownBuilder_native.log` in the Kenshi folder and does nothing risky. Set `CLICK_PLACEMENT = false` in `config.lua`
to turn click placement off.

KenshiLib is GPLv3, so this plugin is GPLv3 too.

## Troubleshooting

Town Builder writes a breadcrumb file, `TownBuilder_trace.log`, in the Kenshi folder. Unlike the KenshiLua log it is
written line-by-line, so it survives a hard crash. If the game crashes, the **last line** of that file shows the step
it died on. Any Lua error inside the mod is caught and logged there (with a traceback) instead of crashing the game.
When reporting a bug, please send that file plus `KenshiLua.log`, and your Kenshi / RE_Kenshi / KenshiLua versions.

**Crash when opening the build menu?** Set `SHOW_TOWN_NOTICE = false` in `scripts/townbuilder/config.lua`
(turns off the on-screen messages) and tell me whether it made a difference.

**Nothing places inside towns?** Open `TownBuilder_native.log` in the Kenshi folder. It should say `bridge: connected to
KenshiLua` and list each hook with `status=0`. Any other line says what is missing (for example `MyGUI mouse-focus lookup
NOT found`). Please send that file with `TownBuilder_trace.log`.

## Code layout

`scripts/init/townbuilder.lua` is only the entry point. The logic is split into modules in `scripts/townbuilder/`
(loaded with `require`):

| Module | Purpose |
|---|---|
| `config.lua` | settings (flip a flag here) |
| `log.lua` | trace file, KenshiLua log, on-screen messages, crash-guarded hook registration |
| `util.lua` | helpers for times, positions and readable descriptions |
| `state.lua` | state shared between modules |
| `placement.lua` | build-mode hooks and the events from the native plugin |
| `notices.lua` | the placement tip and "you are in <town>" messages |
| `fix.lua` | the outpost fix: move the building to the real town, delete the temporary outpost |
| `ownership.lua` | quiet ownership / import logging |
| `native/` | source of the native plugin (`native.c`, `native.def`, `build.sh`) |
| `plugin/` | the built `TownBuilderNative.dll` (loaded through `RE_Kenshi.json`) |

`.luacheckrc` and `stylua.toml` are in the repo for linting and formatting (they are not part of the Workshop upload).

## License

TownBuilder is free software, released under the **GNU General Public License v3.0 or later** (see `LICENSE`).
Copyright (C) 2026 Matthew de Marillac. If you share a modified version, please keep this notice and release your
changes under the same license.
