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

The Lua domain is the hexagon. It owns the ports: contracts named for what they are for (Cockburn's `for_doing_something`). Adapters
sit outside it, one per game, named for the technology they drive. Dependencies point inward: an adapter may require the domain, the
domain never requires an adapter.

```
 scripts/townbuilder/
   domain/      the hexagon        config placement notices events (+ events/bailiff) food probe texts (+ lang/) log util
   ports/       owned by domain    driving: for_placing  for_running
                                   driven:  for_reading_the_world  for_telling_the_player  for_holding_events  for_feeding  for_developing
                                   adapter.lua binds them to the running game
   adapters/    outside            kenshilua.lua + kenshilua/   ->  KenshiLua + TownBuilderNative.dll
                                   meitou.lua                   ->  TownBuilderMeitou.dll (MeitouAdapter.cs)
 scripts/init/townbuilder.lua      composition root: picks the adapter, loads the domain, starts the adapter
```

- **Domain** (`domain/`): every rule and setting. It never touches a game object, a KenshiLua binding, a native function or a C# type,
  only `require("townbuilder.ports.for_*")`. `tools/lint.sh` fails if a domain or port file reads a game global.
- **Driving ports** (the game drives the domain): `for_placing` (questions the game asks and the domain answers: `placement`,
  `join`), `for_running` (`tick`, `setting`, `lineSaid`).
- **Driven ports** (the domain drives the game): `for_reading_the_world` (`day`, `playerTowns`, `census`...),
  `for_telling_the_player` (`notify`), `for_holding_events` (`startEvent`, `holdVisit`, `affectRelations`...), and the optional
  `for_feeding` (`setFoodTowns`) and `for_developing` (the probe). An optional function is nil on a game that cannot do it, and the
  domain checks. Ids are opaque: the domain stores them and hands them back. Each port file documents its functions.
- **KenshiLua adapter** (`adapters/kenshilua.lua`, `adapters/kenshilua/`): KenshiLua hooks and bindings, the native plugin's
  events, the outpost fix, the F8 menu, records and dialogue objects, campaigns. Lua, but outside the hexagon: it is how the original
  game is made to do what the domain decided.
- **Meitou adapter** (`adapters/meitou.lua` over `meitou/MeitouAdapter.cs`): the C# exposes each port function in the
  `townbuilder` table from a snapshot of the world (`WorldSnapshotSystem.cs`), queues commands for the simulation step, fires
  `TownBuilder_Tick` / `TownBuilder_LineSaid` / `TownBuilder_SettingChanged`, and asks questions through the Lua function
  `TownBuilder_ask(question, towns)`.

## Layers

| Layer | Where | Job |
|---|---|---|
| Domain (Lua) | `scripts/townbuilder/domain/` | All logic and settings (`config.lua`): placement rules, notices, the event framework and the bailiff, food runs |
| Ports (Lua) | `scripts/townbuilder/ports/` | The contracts the domain owns; `adapter.lua` picks the adapter |
| KenshiLua adapter (Lua) | `scripts/townbuilder/adapters/kenshilua*` | The ports on the original game; menu (`menu.lua`), outpost fix (`outpost.lua`), records, campaigns |
| Native plugin | `native/native.c` -> `TownBuilderNative.dll` | RE_Kenshi / KenshiLib hooks: placement click, green preview, "too close" message, `canDismantle`. Fires `TownBuilder_PlacementCandidate` and `TownBuilder_ForcedPlacement`; the KenshiLua adapter asks the domain and answers with `TownBuilder_setAllow` |
| Meitou adapter (Lua + C#) | `scripts/townbuilder/adapters/meitou.lua`, `meitou/` -> `TownBuilderMeitou.dll` | The ports on MeitouClient: facts from the world, commands applied, Harmony patches that ask the domain (`TownBlock`, `TownFor`, food runs) |

## How a decision flows

```
game action -> adapter (DLL hook) -> driving port (facts only) -> domain decides -> adapter applies the answer
```

Example: the game refuses a click as "too close to a town". `native.c` fires `TownBuilder_PlacementCandidate`
with what it knows. The KenshiLua adapter asks the domain through the driving port `for_placing`; `domain/placement.lua`
answers from `config.CLICK_PLACEMENT`; the adapter calls `TownBuilder_setAllow(...)`. The DLL places the building or does
not. Under MeitouClient the `TownBlock` patch asks the same question through `TownBuilder_ask("placement", towns)`. The
setting, and the choice, never leave the domain.

## Tests

- `tests/kenshi/check.sh` (run by `tools/lint.sh`): the scripts against a mock KenshiLua world; every effect on the game is compared
  with `tests/kenshi/expected.txt`. `--update` accepts a deliberate change.
- `meitou/tests/port`: the scripts in MeitouClient's real Lua sandbox (MoonSharp, Lua 5.2) through `MeitouAdapter`, with a made-up world.

## Settings and menu

- Settings live in `scripts/townbuilder/domain/config.lua`, saved to `TownBuilder_settings.txt`.
- The in-game menu is `scripts/townbuilder/adapters/kenshilua/menu.lua` (KenshiLua MyGUI, F8). It only flips values in `config`.
  MeitouClient's Settings > Mods holds them there instead, and the C# pushes each change (`setting` event).
- The native plugin has no settings page or copy of a setting.

## Adding a feature

1. Write it in the domain, against the ports.
2. Can the ports do it? Done. If not, add the function to the port it belongs to (or a new `for_*` port) and to both adapters: in
   Lua where the bindings reach.
3. If an adapter's Lua cannot reach it, add the smallest DLL hook that exposes the missing fact or action, as an event or function. No rules.
4. Keep offsets out of the DLL: use KenshiLib exports and headers, never addresses from the exe on disk.
