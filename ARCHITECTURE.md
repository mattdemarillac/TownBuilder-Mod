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
| Lua domain | `scripts/townbuilder/domain/` | The rules and settings: placement, notices, events (the bailiff), food runs, the probe. Reaches the game only through the ports |
| Lua ports | `scripts/townbuilder/ports/for_*.lua`, `ports/internal/` | The interface to the game, written on KenshiLua's API and the native plugin's `TownBuilder_*` functions and events. `internal/` is the KenshiLua code behind them (towns, campaigns, records, the outpost fix, the F8 menu) |
| Native plugin | `native/native.c` -> `TownBuilderNative.dll` | RE_Kenshi / KenshiLib hooks: placement click, green preview, "too close" message, `canDismantle`. Fires `TownBuilder_PlacementCandidate` and `TownBuilder_ForcedPlacement`; Lua answers with `TownBuilder_setAllow` |

## Ports

KenshiLua is the definition. The ports are written directly on its API, its events and the native plugin's
`TownBuilder_*` functions and events, and they take those as correct. There are no adapters in the Lua.

```
domain/  --calls-->  ports/for_*.lua  --KenshiLua API-->  original game: KenshiLua + TownBuilderNative.dll
                                                          MeitouClient:  TownBuilderMeitou.dll provides the same calls
```

| Port | Kind | What it is for |
|---|---|---|
| `for_running` | driving | game events: `tick`, `lineSaid`, `setting`; hot-reload registration |
| `for_placing` | driving | the game asks `placement` / `join`, the domain answers |
| `for_changing_settings` | driving | the F8 menu (original game) |
| `for_reading_the_world` | driven | day, placement preview, your towns, positions, census, faction busy, money, language |
| `for_telling_the_player` | driven | on-screen messages |
| `for_holding_events` | driven | prepare, start, hold an event's campaign; relations |
| `for_feeding` | driven, optional | the food-run rule, where the game offers it |
| `for_developing` | driven, optional | probe file, hot reload, records, diagnostics |

If MeitouClient cannot provide a KenshiLua call the ports use, the C# (`meitou/KenshiLuaAdapter.cs`) changes to provide
it. The Lua does not branch on the game. `tools/lint_globals.py` fails if a domain file reads a game global.

## How a decision flows

```
game action -> DLL hook -> Lua event (facts only) -> Lua decides -> DLL applies the answer
```

Example: the game refuses a click as "too close to a town". `native.c` fires `TownBuilder_PlacementCandidate`
with what it knows. `ports/internal/placement.lua` asks the domain through `for_placing`; `domain/placement.lua` reads
`config.CLICK_PLACEMENT` and answers, and the port calls `TownBuilder_setAllow(...)`. The DLL
places the building or does not. The setting, and the choice, never leave Lua.

## Tests

- `tools/lint.sh`: every script parses, every global is known, the domain reads no game global, and the scenario
  (`tests/kenshi/run.lua` against the mock KenshiLua world `tests/kenshi/mock.lua`) gives the effects in `expected.txt`.
- `tests/kenshi/unit/*.lua`: unit tests, each in a fresh mock world (`tests/kenshi/world.lua`, assertions in `t.lua`).
- `tests/coverage/run.sh`: runs the scenario and the unit tests with a line hook and fails below 100% of `scripts/`.
  `COVER_VERBOSE=1` lists the missed lines; `COVER_ONLY=<prefix>` runs only some unit tests.
- `meitou/tests/port`: the real Lua in MeitouClient's real Lua sandbox, through the mod's C#.
- `.github/workflows/test.yml` runs all of it on every push: the Lua with LuaJIT, a type check of the scripts against
  KenshiLua's published API definitions (pinned to the Workshop version), and the Meitou harness against MeitouClient's
  released assemblies for each listed version.

## Settings and menu

- Settings live in `scripts/townbuilder/domain/config.lua`, saved to `TownBuilder_settings.txt`.
- The in-game menu is `scripts/townbuilder/ports/internal/menu.lua` (KenshiLua MyGUI, F8). It only flips values in `config`.
- The native plugin has no settings page or copy of a setting.

## Adding a feature

1. Write the rule in `domain/`.
2. Does a port already give it what it needs? Done. If not, add the function to a port, written on KenshiLua's API.
3. If MeitouClient lacks that KenshiLua call, provide it in `meitou/KenshiLuaAdapter.cs`.
4. If KenshiLua lacks it too, add the smallest DLL hook that exposes the missing fact or action, as an event or function. No rules.
5. Keep offsets out of the DLL: use KenshiLib exports and headers, never addresses from the exe on disk.
