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

## Ports and adapters

```
              core (decides)                        port                   adapters (reach the game)
 config  placement  notices  events  food  probe   host.lua  ──►  adapters/kenshi.lua + adapters/kenshi/   KenshiLua + TownBuilderNative.dll
      texts  log  util  events/bailiff.lua                    └►  adapters/meitou.lua                      TownBuilderMeitou.dll (HostPort.cs)
```

- **Core**: `scripts/townbuilder/*.lua` and `events/`, `lang/`. Every rule and setting. It never touches a game object, a KenshiLua
  binding, a native function or a C# type: only `require("townbuilder.host")`. `tools/lint.sh` fails if a core file reads a game global.
- **Port**: `scripts/townbuilder/host.lua`. The contract is written at the top of that file: events the core listens to (`tick`,
  `setting`, `lineSaid`), questions the game asks and the core answers (`placement`, `join`), facts (`day`, `playerTowns`, `census`...)
  and commands (`notify`, `startEvent`, `holdVisit`, `affectRelations`...). Ids are opaque: the core stores them and hands them back.
  `host.lua` picks the adapter: Meitou when the C# mod's `townbuilder.host()` says `"meitou"`, the original game otherwise.
- **Kenshi adapter**: `adapters/kenshi.lua` and `adapters/kenshi/`. KenshiLua hooks and bindings, the native plugin's events, the
  outpost fix, the F8 menu, records and dialogue objects, campaigns. Everything that is how the original game does it.
- **Meitou adapter**: `adapters/meitou.lua` (Lua) over `meitou/HostPort.cs` (C#). The C# exposes each port function in the
  `townbuilder` table from a snapshot of the world (`HostSystem.cs`), queues commands for the simulation step, fires
  `TownBuilder_Tick` / `TownBuilder_LineSaid` / `TownBuilder_SettingChanged`, and asks questions through the Lua function
  `TownBuilder_ask(question, towns)`.

A new feature goes in the core. If it needs something from the game the port does not offer, add it to the contract in `host.lua` and
implement it in both adapters (or make it optional: `host.setFoodTowns` is nil where the game has no such hook, and the core checks).

## Layers

| Layer | Where | Job |
|---|---|---|
| Core (Lua) | `scripts/init/townbuilder.lua`, `scripts/townbuilder/*.lua` | All logic and settings (`config.lua`): placement rules, notices, the event framework and the bailiff, food runs |
| Kenshi adapter (Lua) | `scripts/townbuilder/adapters/kenshi*` | The port for the original game; menu (`menu.lua`), outpost fix (`outpost.lua`), records, campaigns |
| Native plugin | `native/native.c` -> `TownBuilderNative.dll` | RE_Kenshi / KenshiLib hooks: placement click, green preview, "too close" message, `canDismantle`. Fires `TownBuilder_PlacementCandidate` and `TownBuilder_ForcedPlacement`; the Kenshi adapter asks the core and answers with `TownBuilder_setAllow` |
| Meitou adapter (Lua + C#) | `scripts/townbuilder/adapters/meitou.lua`, `meitou/` -> `TownBuilderMeitou.dll` | The port for MeitouClient: facts from the world, commands applied, Harmony patches that ask the core (`TownBlock`, `TownFor`, food runs) |

## Tests

- `tests/kenshi/check.sh` (run by `tools/lint.sh`): the scripts against a mock KenshiLua world; every effect on the game is compared
  with `tests/kenshi/expected.txt`. `--update` accepts a deliberate change.
- `meitou/tests/port`: the scripts in MeitouClient's real Lua sandbox (MoonSharp, Lua 5.2) through `HostPort`, with a made-up world.

## Settings and menu

- Settings live in `scripts/townbuilder/config.lua`, saved to `TownBuilder_settings.txt`.
- The in-game menu is `scripts/townbuilder/adapters/kenshi/menu.lua` (KenshiLua MyGUI, F8). It only flips values in `config`.
  MeitouClient's Settings > Mods holds them there instead, and the C# pushes each change (`setting` event).
- The native plugin has no settings page or copy of a setting.

## Adding a feature

1. Write it in the core, against the port.
2. Can the port do it? Done. If not, add it to the contract (`host.lua`) and to both adapters: in Lua where the bindings reach.
3. If an adapter's Lua cannot reach it, add the smallest DLL hook that exposes the missing fact or action, as an event or function. No rules.
4. Keep offsets out of the DLL: use KenshiLib exports and headers, never addresses from the exe on disk.
