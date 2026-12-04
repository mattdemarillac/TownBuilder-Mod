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

## Layers

| Layer | Where | Job |
|---|---|---|
| Lua | `scripts/init/townbuilder.lua`, `scripts/townbuilder/*.lua` | All logic, settings (`config.lua`), menu (`menu.lua`), placement rules, outpost fix, notices |
| Native plugin | `native/native.c` -> `TownBuilderNative.dll` | RE_Kenshi / KenshiLib hooks: placement click, green preview, "too close" message, `canDismantle`. Fires `TownBuilder_PlacementCandidate` and `TownBuilder_ForcedPlacement`; Lua answers with `TownBuilder_setAllow` |

## How a decision flows

```
game action -> DLL hook -> Lua event (facts only) -> Lua decides -> DLL applies the answer
```

Example: the game refuses a click as "too close to a town". `native.c` fires `TownBuilder_PlacementCandidate`
with what it knows. `placement.lua` reads `config.CLICK_PLACEMENT` and calls `TownBuilder_setAllow(...)`. The DLL
places the building or does not. The setting, and the choice, never leave Lua.

## Settings and menu

- Settings live in `scripts/townbuilder/config.lua`, saved to `TownBuilder_settings.txt`.
- The in-game menu is `scripts/townbuilder/menu.lua` (KenshiLua MyGUI, F8). It only flips values in `config`.
- The native plugin has no settings page or copy of a setting.

## Meitou

Ignored. The Meitou port (`meitou/`, `meitou.json`, `TownBuilderMeitou.dll`) is left as it is and is not developed.
It cannot follow the rule above: Meitou code mods cannot reach Meitou's Lua host, so it carries its own C# rules.

## Adding a feature

1. Write it in Lua.
2. Can Lua do it with the existing hooks and bindings? Done.
3. If not, add the smallest DLL hook that exposes the missing fact or action, as an event or function. No rules.
4. Keep offsets out of the DLL: use KenshiLib exports and headers, never addresses from the exe on disk.
