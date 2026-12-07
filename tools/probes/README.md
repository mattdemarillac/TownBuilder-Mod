# Probes

Lua snippets for looking at a running game. Copy one into the Kenshi folder as `TownBuilder_probe.lua` with Developer
mode on (F8); within a couple of seconds the mod runs it, appends its output to `TownBuilder_probe_out.log` and renames
the file to `.done`. Inside a probe: `print`, `tb` (config, log, util, events), `mainBar`, `d` (the debugger) and the
game's Lua API (`getGameWorld()`, `getSharedKing()`).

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
