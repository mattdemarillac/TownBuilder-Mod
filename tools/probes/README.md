# Probes

Lua snippets for looking at a running game. Copy one into the Kenshi folder as `TownBuilder_probe.lua` with Developer
mode on (F8); within a couple of seconds the mod runs it, appends its output to `TownBuilder_probe_out.log` and renames
the file to `.done`. Inside a probe: `print`, `tb` (config, log, util, events), `mainBar`, `d` (the debugger) and the
game's Lua API (`getGameWorld()`, `getSharedKing()`).

Under MeitouClient it is the same: turn on "Developer mode" in Settings > Mods, and put `TownBuilder_probe.lua` in the
mod's folder (next to `TownBuilderMeitou.dll`); the output goes to `TownBuilder_probe_out.log` there. Meitou's Lua is Lua 5.2
(MoonSharp) with no `os` or `debug`, so avoid those in a probe; the game objects are the adapter's, not the real ones.

Under MeitouClient a probe can also walk the live backend through `rt` (meitou/Reflect.cs): `rt.world()`, `rt.population()`,
`rt.static("Full.Type.Name")`; `h.Member` reads a property or field (private ones too), `h:Method(args)` calls a method, `h[1]` indexes
a list or array, `rt.items(h)` lists a collection, `rt.members(h)` names what an object has, `dump(h, depth)` prints an object. `eating.lua`
is an example. It reads the live world without a lock. Every reflection failure is a Lua error, so `pcall` catches it; the frame hook
also catches anything else, so a probe cannot take the game down. Do not loop over every character or building one reflection call at a time
(Meitou's Lua stops a call after 600k instructions): use the bulk reads, which do the loop in C#: `rt.characters({"Name", "Medical.Hunger",
"@Task"})` (one row per living character, `@` reads the tick state, `slot` and `mine` are added) and `rt.pluck(collection, {paths})`.

Things learned the hard way:

- A set is iterated with `for item in pairs(set)`, not `for _, item in pairs(set)` (the value is just `true`).
- `Events.TownBuilder_events` is the live events module; `require("townbuilder.events")` can return a stale copy after a hot reload.
- A town from the town list is a plain object: `getNearestWithinItsRadius(pos, true):isTown()` gives a Town.
- A character's tasks: `character:getAI():getTaskSystem()` (goal string, `isPathImpossible`, orders, jobs).
- `Inventory:countItems` does not see items in a backpack; `character:hasItem(item)` does.
- Lua cannot write `obj:method and x`; wrap calls in `pcall` and compare values separately.

| File | What it shows |
|---|---|
| `builder_state.lua` | why nobody is building: goals, job targets, unfinished buildings, materials carried |
