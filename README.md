# TownBuilder

Build inside town boundaries without creating a player outpost. Kenshi + RE_Kenshi + KenshiLua.

**Requires:** RE_Kenshi, KenshiLua (enable KenshiLua above TownBuilder in the launcher).

**Use:** in build mode, just place buildings with a normal click, including inside towns. The preview turns green
where the game would say "too close to another town". When you confirm, the mod moves every building into the
nearest town, deletes the outpost the game just created, and flags the town so workers take the jobs automatically.
Buildings you own in a town can be dismantled again.

**Config:** `scripts/townbuilder/domain/config.lua` — `CLICK_PLACEMENT`, `FORCE_PLACEMENT`, `FIX_OUTPOST`, `MOVE_VISUALS`, `DESTROY_OUTPOST`, `ASSIGN_BUILDERS`, `BUILDER_RANGE`,
`SHOW_TOWN_NOTICE`, `LOG_OWNERSHIP`. Log: KenshiLua mod folder `logs/KenshiLua.log` (lines tagged `[TownBuilder]`).

**Native plugin:** `TownBuilderNative.dll` (source in `native/`) covers what Lua cannot reach. See below.

## How it works

1. **Placing.** The game refuses clicks inside a town ("Can't build too close to another town"). The native plugin
   notices a click that is refused only for that reason, asks the Lua side (`TownBuilder_PlacementCandidate`), and if
   allowed places the building itself. The Lua side records where (`TownBuilder_ForcedPlacement`).
2. **Confirming.** One confirm creates one temporary "Your Outpost" holding every building you placed. Once they have
   all loaded, `adapters/kenshilua/outpost.lua` moves each building into the real town, hands the interiors to that town, and deletes the
   outpost. If any building fails to move, the outpost is left alone. If there is no town to join (open land, or a
   camp that cannot hold buildings), the outpost is kept as normal and a message says so.
3. **Dismantling.** Buildings you own in a town can be dismantled again (the game normally only allows it in outposts).

## Events (bailiff)

`scripts/townbuilder/domain/events.lua` starts game-native events (a campaign with its announcement and conversation) on real
towns where you have buildings. Each event is one readable Lua file in `scripts/townbuilder/events/`; the game data
(campaign, dialogue, conditions) is built from Lua tables at runtime by `adapters/kenshilua/records.lua` (under MeitouClient, in its data phase by `meitou/BailiffData.cs` from the same file), so there is no `.mod` to maintain. Dialogue needs the native plugin: it exposes the game's own `DialogDataManager::_createData` to Lua (`TownBuilder_createDialogue`), because no Lua binding can build a dialogue object.
Vanilla rolls never pick real towns, so vanilla towns are not raided.

**Food runs** (MeitouClient, Settings > Mods: "Food runs in towns you build in", on by default): the game gives your people no errand to fetch food from a barrel or store in another faction's town unless you own a house there, so a base built inside such a town starves beside a full barrel. With this on, a town where you have buildings counts as yours for that one rule. Nothing else about the town changes.

The **bailiff** (F8: "Town Tax Visits", off by default): the faction that owns the town sends a collector on every fifth game day
(day 5, 10, 15...), at midday, taken from the game clock so it follows your save, and only to a town where you have a Well (or its upgrades) and one of your characters is near. He visits one town a day: the one with the most of your characters in it. A message tells you where he has appeared, and his stay only runs while one of your characters is in that town. Nothing is rolled. If he cannot come that day (the faction is busy, or nobody of yours is near) the next chance is five days later; with
Developer mode on (F8) a message says why, and the log always does. Rules:

- only towns within about 10000 units of one of your characters (otherwise that visit fails)
- needs a loaded person in town who is not an enemy of yours (fogmen and animals are ignored)
- the collector is of the town's most common race
- fixed tribute by what you carry: 150 / 500 / 1500 / 3000 cats (nothing is asked under 300); refusing costs 25 relations

Adding an event means adding a file like `domain/events/bailiff.lua` and listing it in `domain/events.lua`.

## Developer debugger

With Developer mode on (F8), any Lua dropped into `TownBuilder_probe.lua` in the Kenshi folder runs inside the live game and
its output lands in `TownBuilder_probe_out.log`. `scripts/townbuilder/adapters/kenshilua/debugger.lua` is exposed there as `d`, and works on any
game object: `d.inspect(obj)` (every field and method, read live), `d.find(obj, "text")`, `d.watch(name, fn)` (logs when a value
changes), `d.snap`/`d.since` (what changed on an object), and `d.tap("Event::name")` (log every call of any KenshiLua callback
with its arguments; override callbacks are handled safely using the callback docs). It is not tied to any feature.

## Native plugin

`native/native.c` is a small KenshiLib plugin written in plain C. It is built with **mingw-w64**, not the Visual
Studio 2010 toolchain KenshiLib itself needs, because the plugin never passes a C++ object across the DLL boundary:
it only calls KenshiLib's exported functions through plain pointers (the Windows x64 calling convention is the same
for both compilers), and it talks to KenshiLua through a C struct of function pointers.

### Building

You need a mingw-w64 **C** compiler targeting x86_64 (the C++ compiler is not needed).

```
# Debian / Ubuntu (cross-compiling on Linux)
sudo apt install gcc-mingw-w64-x86-64

# Windows (MSYS2, "MINGW64" shell)
pacman -S mingw-w64-x86_64-gcc

native/build.sh        # writes TownBuilderNative.dll
```

`build.sh` runs one command, which you can also run by hand from the `native/` folder:

```
x86_64-w64-mingw32-gcc -std=gnu11 -O2 -Wall -shared -o ../TownBuilderNative.dll native.c native.def -static-libgcc
```

`native.def` exports the entry point under the C++-mangled name RE_Kenshi looks for (`?startPlugin@@YAXXZ`), mapped to
the C function `startPluginImpl`. To check a build, run `x86_64-w64-mingw32-objdump -p TownBuilderNative.dll`:
the export table must list `?startPlugin@@YAXXZ` and the only imports should be `KERNEL32.dll` and `msvcrt.dll`.

### Installing

Copy `TownBuilderNative.dll` into the mod folder next to `RE_Kenshi.json`
(`{"Plugins": ["TownBuilderNative.dll"]}`). RE_Kenshi loads it at game start; the first lines of
`TownBuilder_native.log` show whether each hook installed (`status=0` is success).

### Other Kenshi versions

The hooks are found by their mangled export names in `KenshiLib.dll`, which resolves the real addresses for the
running game, so they follow KenshiLib across versions. What is **not** version-proof: the `PreviewBuilding` field
offsets and vtable slots near the top of `native.c` (taken from KenshiLib's `Building.h` for Kenshi 1.0.65) and the
MSVC `std::string` layout used to read the message text. After a Kenshi or KenshiLib update, compare those against the
new headers before trusting a rebuild.

### What it hooks

It uses KenshiLib's own hooking, so it coexists with other plugins.

| Hook | Purpose |
|---|---|
| `PreviewBuilding::buildingPlacementUpdate` | place a click the game would refuse only because of a town; ignores clicks while the cursor is over the GUI |
| `PreviewBuilding::getPlacementResultMaterialName` | show green instead of blue/red while such a click would work |
| `GameWorld::showPlayerAMessage` (+ `_withLog`, `D`) | hide the "too close to another town" message |
| `Building::canDismantle` | allow dismantling your own buildings in towns |

The plugin only reads and decides what must be fast; the rules live in `scripts/townbuilder/domain/placement.lua`, reached
through KenshiLua events and the Kenshi adapter (a C port of the KenshiLua SDK handshake, ABI v1). If the plugin cannot connect to KenshiLua or MyGUI it logs why to
`TownBuilder_native.log` in the Kenshi folder and does nothing risky. Set `CLICK_PLACEMENT = false` in `config.lua`
to turn click placement off.
`FORCE_PLACEMENT` (off by default, also an F8 switch) places the building on a click even when the game's own final check
refuses it, once every other check (characters, floor, slope, nodes, valid ground, not blocked) has passed. Use it where a
town refuses a spot the preview shows as valid. Whenever the game's check refuses, the plugin writes the raw placement
bytes to `TownBuilder_native.log` and Lua writes the town, owner, any world-state replacement, relation and building to
`TownBuilder_trace.log`, so the diagnostic report can show why.

KenshiLib is GPLv3, so this plugin is GPLv3 too.

## MeitouClient port

The same folder also works in [MeitouClient](https://github.com/VlcekM/MeitouClient), the open-source C# reimplementation of Kenshi.
Meitou does not load RE_Kenshi plugins, so the port is a separate C# code mod that bridges to the Lua scripts:
`meitou.json` and `TownBuilderMeitou.dll` in the mod folder (source in `meitou/`). Real Kenshi ignores both files, and Meitou ignores
`RE_Kenshi.json` and `TownBuilderNative.dll`.

It uses two Harmony patches:

| Patch | Effect |
|---|---|
| `PlacementRules.TownBlock` | lifts "Can't build too close to another town." when the ghost stands inside the radius of a town the player does not own (build mode and the simulation's confirm step both call it) |
| `ConstructionSystem.TownFor` | a site placed inside a real town joins that town instead of founding a "Your Outpost" |

Meitou's built-in KenshiLua host runs `scripts/init/townbuilder.lua` too, the same domain as on the original game. The domain reaches the game only through its ports (`scripts/townbuilder/ports/`); under Meitou those are answered by `adapters/meitou.lua` over the functions the C# mod exposes in the `townbuilder` table (`meitou/MeitouAdapter.cs`): facts from a snapshot of the world, commands applied in the simulation step, and the questions (may a click place here, should a site join the town) asked through `TownBuilder_ask`. Without the Lua the mod does nothing (vanilla rules). The C# only exposes facts and applies the answers; the Settings > Mods switches feed the domain's config. See ARCHITECTURE.md.
Dismantling, builder checks and the on-screen tips are not part of the port.

Build (needs the .NET 11 SDK; it compiles against the `Meitou.References` NuGet package):

```
cd meitou
dotnet build -c Release
cp bin/Release/net11.0/TownBuilderMeitou.dll ..
```

Install: subscribe on the Workshop (or copy the folder into Kenshi's `mods/`) and enable `TownBuilder` in the Meitou launcher.
The mod logs `town block lifted at ...` and `site ... joins the town, no outpost` to Meitou's `log.txt` when it acts.
`meitou/tests/Program.cs` is a small check of the `TownBlock` patch; it has to run against the game's own assemblies. `meitou/tests/port` runs the mod's Lua in Meitou's real Lua sandbox through the C# port (`dotnet run -c Release` there, after building the mod; it copies the game's assemblies from `~/.local/share/Meitou/versions/0.27.0`, or `-p:MeitouGame=<folder>`).

## Translating

Every text the player reads is in `scripts/townbuilder/domain/lang/en.lua`. Translations ship for the languages Kenshi itself ships: `de_DE`, `es_ES`, `fr_FR`, `ja_JP`, `ko_KR`, `pt_BR`, `ru_RU` and `zh_CN`. They are first translations that no native speaker has reviewed, so corrections are welcome (a pull request on the file for your language is enough). To translate, copy it to `lang/<code>.lua` (the game's language code, for example `ru_RU`, `de_DE`, `zh_CN`) and translate the values; keep the keys and the `{1}`, `{2}` placeholders. A language file may be named by the full code or by the language alone (`de.lua` serves `de_DE` and `de_AT`). A text missing from a language shows in English. The language is the game's own: the `language=` line of `settings.cfg` on the original game, MeitouClient's language setting there (both through the port's `host.language()`). The names of the mod's records (the campaign, squad and captain) are not translated, since the event recognises its campaign by name. MeitouClient's menu labels are separate: they are set in the C# mod.

## Settings file and menu key

The F8 window saves its switches to `TownBuilder_settings.txt` in the Kenshi folder (`NAME=true|false` lines). The same file takes an optional `MENU_KEY=<OIS key code>` line to move the menu off F8, for example `MENU_KEY=67` for F9. Codes: F8 66, F9 67, F10 68, F11 87, F12 88, Insert 210, Delete 211, Home 199, End 207; letters Q 16 W 17 E 18 R 19 T 20 Y 21 U 22 I 23 O 24 P 25, A 30 S 31 D 32 F 33 G 34 H 35 J 36 K 37 L 38, Z 44 X 45 C 46 V 47 B 48 N 49 M 50. The full table is in [`osi-keycodes.md`](osi-keycodes.md). Kenshi uses most letters, so an F-key is the safe choice. The file is read at load, so the change applies after a restart or a reload of `scripts/init/townbuilder.lua`.

## Troubleshooting

Town Builder writes a breadcrumb file, `TownBuilder_trace.log`, in the Kenshi folder. Unlike the KenshiLua log it is
written line-by-line, so it survives a hard crash. If the game crashes, the **last line** of that file shows the step
it died on. Any Lua error inside the mod is caught and logged there (with a traceback) instead of crashing the game.
When reporting a bug, please send that file plus `KenshiLua.log`, and your Kenshi / RE_Kenshi / KenshiLua versions.

**Crash when opening the build menu?** Set `SHOW_TOWN_NOTICE = false` in `scripts/townbuilder/domain/config.lua`
(turns off the on-screen messages) and tell me whether it made a difference.

**Nothing places inside towns?** Open `TownBuilder_native.log` in the Kenshi folder. It should say `bridge: connected to
KenshiLua` and list each hook with `status=0`. Any other line says what is missing (for example `MyGUI mouse-focus lookup
NOT found`). Please send that file with `TownBuilder_trace.log`.

## Code layout

`scripts/init/townbuilder.lua` is only the entry point (it picks the adapter, loads the domain, starts the adapter). The code is
hexagonal (ports and adapters, see `ARCHITECTURE.md`), all under `scripts/townbuilder/`: the domain in `domain/` decides everything
and reaches the game only through the ports in `ports/`; the adapters in `adapters/` implement those ports, one per game.

| Module | Purpose |
|---|---|
| `domain/config.lua` | settings (flip a flag here) |
| `domain/log.lua` | trace file, log, on-screen messages |
| `domain/util.lua` | time and distance helpers |
| `domain/placement.lua` | the placement rules: click placement inside towns, a site inside a town joins it |
| `domain/texts.lua`, `domain/lang/` | every text the player reads (`lang/en.lua`) and the language lookup; see Translating |
| `domain/notices.lua` | the placement tip and "you are in <town>" messages |
| `domain/events.lua`, `domain/events/` | event framework and the events (the bailiff) |
| `domain/food.lua` | which towns count for the game's food-run rule (MeitouClient) |
| `domain/probe.lua` | the developer probe file (Developer mode) |
| `ports/for_*.lua` | the contracts the domain owns. Driving: `for_placing`, `for_running`. Driven: `for_reading_the_world`, `for_telling_the_player`, `for_holding_events`, `for_feeding`, `for_developing`. `ports/adapter.lua` picks the adapter |
| `adapters/hooks.lua` | crash-guarded hook registration with hot-reload bookkeeping, for the adapters |
| `adapters/kenshilua.lua`, `adapters/kenshilua/` | the original game: `placement.lua` (build-mode hooks, the native plugin's events), `outpost.lua` (the outpost fix: move the building to the real town, tell nearby Engineers to look for work again, once per unfinished building (`engineers` log lines), delete the outpost, log which game condition stops a builder (`builder-check` lines)), `towns.lua` (towns with your buildings, census), `campaigns.lua` and `records.lua` (running an event), `menu.lua` (F8), `ownership.lua`, `debugger.lua`, `describe.lua`, `state.lua`, `environment.lua` |
| `adapters/meitou.lua` | MeitouClient: the ports over the C# mod's `townbuilder` functions |
| `meitou/` | source of the MeitouClient adapter's C# half (`MeitouAdapter.cs`, `WorldSnapshotSystem.cs` the world snapshot, `TownBuilderMod.cs`, `TownForPatch.cs`, `BailiffData.cs`) |
| `native/` | source of the native plugin (`native.c`, `native.def`, `build.sh`) |
| `TownBuilderNative.dll` | the built native plugin (loaded through `RE_Kenshi.json`) |
| `meitou.json`, `TownBuilderMeitou.dll` | the MeitouClient port's manifest and built DLL |
| `tests/` | `kenshi/`: the scripts against a mock KenshiLua world (`check.sh`, run by `tools/lint.sh`) |
| `tools/` | `lint.sh`, `re/kenshi_re.py` (look inside the game's code by function name) and `probes/` (Lua snippets for the live game); see `tools/README.md` |

`.luacheckrc` and `stylua.toml` are in the repo for linting and formatting (they are not part of the Workshop upload).

## License

TownBuilder is free software, released under the **GNU General Public License v3.0 or later** (see `LICENSE`).
Copyright (C) 2026 Matthew de Marillac. If you share a modified version, please keep this notice and release your
changes under the same license.
