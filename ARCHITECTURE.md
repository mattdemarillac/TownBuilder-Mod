# Architecture

**Lua does everything. DLL code only exposes what Lua cannot do itself.**

All behaviour lives in `scripts/` (Lua): the rules, the settings, the menu, the outpost fix, the messages. A DLL
(native or Meitou C#) is a thin bridge. It gets to exist only because Lua cannot reach something, such as a hook on
the placement click, the preview colour, or `canDismantle`. It never decides anything.

## The rule

A DLL may:
- hook a game function Lua cannot hook, and fire a Lua event with the arguments;
- expose a function or value Lua cannot get (`TownBuilder_setAllow(bool)`);
- apply the answer Lua gives back, and nothing more.

A DLL must not:
- hold a setting, a flag, a threshold or a rule ("is this allowed", "is this town ours");
- read or write config, or build any UI;
- carry logic that would need a rebuild to change.

If you want to change behaviour and have to touch a DLL, the logic is in the wrong place. Move the decision to Lua and
leave the DLL asking the question.

The core idea is separation of concerns/ hexagonal architecture! Do not write separate lua code for Native and MeitouClient ever. 
If a native call from lua can't work against C# make an adapter.

## Layers

| Layer | Where | Job |
|---|---|---|
| Domain | `scripts/townbuilder/domain/` | The rules, pure: placement, visits, the events (`events/bailiff.lua`). Facts in, answers out; no game, no ports |
| Application | `scripts/townbuilder/application/` | The use cases: they drive the rules through the ports. Placement answers, notices, the event scheduler, food runs, the developer probe |
| Ports | `scripts/townbuilder/ports/for_*.lua` | The interface to the game, written on KenshiLua's API and the native plugin's `TownBuilder_*` functions and events |
| Infrastructure | `scripts/townbuilder/infrastructure/` | The KenshiLua code behind the ports: towns, census, campaigns, records, the outpost fix, the F8 menu, the debugger |
| Shared | `scripts/townbuilder/shared/` | Used by every layer: settings (`config.lua`), `log`, `texts` + `lang/`, `util` |
| Native plugin | `native/src/` -> `TownBuilderNative.dll` | RE_Kenshi / KenshiLib hooks: placement click, green preview, "too close" message, `canDismantle`. `gateway.c` lists what it registers and fires (`TownBuilder_PlacementCandidate`, `_DismantleCandidate`, ...; Lua answers with `TownBuilder_setAllow`, `_setDismantle`); `hooks.c` only applies the answers |

Each layer may require only these (`tools/lint_layers.py` fails otherwise), and only ports and infrastructure may read a game
global (`tools/lint_globals.py`):

| Layer | May require |
|---|---|
| domain | domain, shared |
| application | application, domain, ports, shared |
| ports | ports, infrastructure, shared |
| infrastructure | infrastructure, ports, shared |
| shared | shared, ports (log tells the player, texts reads the language) |

## Ports

KenshiLua is the definition. The ports are written directly on its API, its events and the native plugin's
`TownBuilder_*` functions and events, and they take those as correct. There are no adapters in the Lua.

```
application/  --calls-->  ports/for_*.lua  --KenshiLua API-->  original game: KenshiLua + TownBuilderNative.dll
     |                                                        MeitouClient:  TownBuilderMeitou.dll provides the same calls
     +--asks-->  domain/ (the rules)
```

| Port | Kind | What it is for |
|---|---|---|
| `for_running` | driving | game events: `tick`, `lineSaid`, `setting`; hot-reload registration |
| `for_placing` | driving | the game asks `placement` / `join`, the application answers with the domain's rules |
| `for_changing_settings` | driving | the F8 menu (original game) |
| `for_reading_the_world` | driven | day, placement preview, your towns, positions, census, faction busy, money, language |
| `for_telling_the_player` | driven | on-screen messages |
| `for_holding_events` | driven | prepare, start, hold an event's campaign; relations |
| `for_feeding` | driven, optional | the food-run rule, where the game offers it |
| `for_developing` | driven, optional | probe file, hot reload, records, diagnostics |

If MeitouClient cannot provide a KenshiLua call the ports use, the C# gateway (`meitou/LuaGateway.cs`) changes to provide
it. The Lua does not branch on the game.

## The native plugin

`native/src/` has the same shape: `gateway.c` is the one place that registers what the Lua can call and fires the events,
`hooks.c` hooks the game and only applies the Lua's answers, `game.c` reads the game's memory, and `plugin_win.c` is the Windows
glue (symbol lookups, hook install, the report's send). All but `plugin_win.c` is portable C, unit-tested on Linux
(`tests/native/`, 100% line coverage). `tools/lint_native.py` fails if the gateway and `tools/luals/townbuilder.lua` (its `[native]`
sections) disagree, or if it fires an event no script handles.

## The MeitouClient backend

`meitou/` is laid out so the surface it gives the Lua can be read in two files:

| Where | What |
|---|---|
| `LuaGateway.cs` | everything the Lua can call, registered here and nowhere else: KenshiLua's API where Meitou's own host lacks it, the native plugin's `TownBuilder_*` functions, MeitouClient's `townbuilder.*`, and `rt` (developer probes) |
| `LuaEvents.cs` | every event fired into the Lua (the tick, buildings loaded, dialogue lines, setting changes, the placement questions) and the answers it gives |
| `Gateway/` | the work behind the gateway's names: KenshiLua's world, campaigns and records, the language read, food-run towns, the probe, `rt` |
| `Hooks/` | the Harmony patches into the game; they only report facts to `LuaEvents` and apply its answers |
| `World/` | the simulation-side snapshot the gateway reads, and the queue its commands go through |
| `Data/` | the bailiff's records, made in Meitou's data phase from the same Lua file |

`tools/luals/townbuilder.lua` declares the same surface for the Lua side. The Meitou harness (`meitou/tests/port`) fails if
the gateway and that file disagree.

## How a decision flows

```
game action -> DLL hook -> Lua event (facts only) -> Lua decides -> DLL applies the answer
```

Example: the game refuses a click as "too close to a town". The native plugin (`hooks.c`, through `gateway.c`) fires `TownBuilder_PlacementCandidate`
with what it knows. `infrastructure/placement.lua` asks through `for_placing`; `application/placement.lua` answers with the rule in
`domain/placement.lua` and `config.CLICK_PLACEMENT`, and the port calls `TownBuilder_setAllow(...)`. The DLL
places the building or does not. The setting, and the choice, never leave Lua.

## Tests

- `tools/lint.sh`: every script parses, every global is known, the layers keep their direction, and the scenario
  (`tests/kenshi/run.lua` against the mock KenshiLua world `tests/kenshi/mock.lua`) gives the effects in `expected.txt`.
- `tests/kenshi/unit/*.lua`: unit tests, each in a fresh mock world (`tests/kenshi/world.lua`, assertions in `t.lua`); the
  domain's rules are tested without one (`domain_rules.lua`).
- `tests/coverage/run.sh`: runs the scenario and the unit tests with a line hook and fails below 100% of `scripts/`.
  `COVER_VERBOSE=1` lists the missed lines; `COVER_ONLY=<prefix>` runs only some unit tests.
- `meitou/tests/port`: the real Lua in MeitouClient's real Lua sandbox, through the mod's C#.
- `.github/workflows/test.yml` runs all of it on every push: the Lua with LuaJIT, a type check of the scripts against
  KenshiLua's published API definitions (pinned to the Workshop version), and the Meitou harness against MeitouClient's
  released assemblies for each listed version.

## Settings and menu

- Settings live in `scripts/townbuilder/shared/config.lua`, saved to `TownBuilder_settings.txt`.
- The in-game menu is `scripts/townbuilder/infrastructure/menu.lua` (KenshiLua MyGUI, F8). It only flips values in `config`.
- The native plugin has no settings page or copy of a setting.

## Adding a feature

1. Write the rule in `domain/`, pure: facts in, answer out. Test it without a world (`tests/kenshi/unit/domain_rules.lua`).
2. Write the use case in `application/`: it gets the facts from the ports and acts on the rule's answer.
3. Does a port already give it what it needs? Done. If not, add the function to a port, written on KenshiLua's API (its
   KenshiLua code in `infrastructure/`).
4. If MeitouClient lacks that KenshiLua call, provide it in `meitou/LuaGateway.cs` (the work behind it in `meitou/Gateway/`), and
   declare anything that is not KenshiLua's own in `tools/luals/townbuilder.lua`.
5. If KenshiLua lacks it too, add the smallest DLL hook that exposes the missing fact or action, as an event or function. No rules.
6. Keep offsets out of the DLL: use KenshiLib exports and headers, never addresses from the exe on disk.
