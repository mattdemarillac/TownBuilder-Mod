# TownBuilder

Build inside town boundaries without creating a player outpost. Kenshi + RE_Kenshi + KenshiLua.

**Requires:** RE_Kenshi, KenshiLua (enable KenshiLua above TownBuilder in the launcher).

**Use:** in build mode, hover a spot and press **Insert** to place. The mod then moves the building into the nearest
town, deletes the outpost the game just created, and flags the town so workers take the job automatically.

**Config:** top of `scripts/init/townbuilder.lua` — `PLACE_KEY` (OIS code, 210 = Insert), `FIX_OUTPOST`, `DESTROY_OUTPOST`,
`DEBUG_PLACEMENT`, `LOG_OWNERSHIP`. Log: KenshiLua mod folder `logs/KenshiLua.log` (lines tagged `[TownBuilder]`).

## Troubleshooting

Town Builder writes a breadcrumb file, `TownBuilder_trace.log`, in the Kenshi folder. Unlike the KenshiLua log it is
written line-by-line, so it survives a hard crash. If the game crashes, the **last line** of that file shows the step
it died on. Any Lua error inside the mod is caught and logged there (with a traceback) instead of crashing the game.
When reporting a bug, please send that file plus `KenshiLua.log`, and your Kenshi / RE_Kenshi / KenshiLua versions.

**Changing the Insert key** (e.g. if another mod uses it): create `TownBuilder_config.txt` in the Kenshi folder containing
`PLACE_KEY=211` (OIS key code: Insert 210, Delete 211, F8 66, F9 67). Check `TownBuilder_trace.log` for the line
`env: ... PLACE_KEY=...` to confirm which key is in use.

**Crash when opening the build menu?** Set `SHOW_TOWN_NOTICE = false` near the top of `scripts/init/townbuilder.lua`
(turns off the on-screen messages) and tell me whether it made a difference.

## Code layout

`scripts/init/townbuilder.lua` is only the entry point. The logic is split into modules in `scripts/townbuilder/`
(loaded with `require`):

| Module | Purpose |
|---|---|
| `config.lua` | settings (flip a flag here) and the optional `TownBuilder_config.txt` |
| `log.lua` | trace file, KenshiLua log, on-screen messages, crash-guarded hook registration |
| `util.lua` | helpers for times, positions and readable descriptions |
| `state.lua` | state shared between modules |
| `placement.lua` | build-mode hooks and the Insert key |
| `notices.lua` | the "press Insert" tip and "you are in <town>" messages |
| `fix.lua` | the outpost fix: move the building to the real town, delete the temporary outpost |
| `ownership.lua` | quiet ownership / import logging |

`.luacheckrc` and `stylua.toml` are in the repo for linting and formatting (they are not part of the Workshop upload).

## License

TownBuilder is free software, released under the **GNU General Public License v3.0 or later** (see `LICENSE`).
Copyright (C) 2026 Matthew de Marillac. If you share a modified version, please keep this notice and release your
changes under the same license.
