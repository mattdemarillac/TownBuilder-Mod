# TownBuilder

Build inside town boundaries without creating a player outpost. Kenshi + RE_Kenshi + KenshiLua.

**Requires:** RE_Kenshi, KenshiLua (enable KenshiLua above TownBuilder in the launcher).

**Use:** in build mode, hover a spot and press **Insert** to place. The mod then moves the building into the nearest
town, deletes the outpost the game just created, and flags the town so workers take the job automatically.

**Config:** top of `scripts/init/townbuilder.lua` — `PLACE_KEY` (OIS code, 210 = Insert), `FIX_OUTPOST`, `DESTROY_OUTPOST`,
`DEBUG_PLACEMENT`, `LOG_OWNERSHIP`. Log: KenshiLua mod folder `logs/KenshiLua.log` (lines tagged `[TownBuilder]`).

**Known limits:** normal clicks are still blocked by the game; only Insert placements are handled. Ownership-on-import
fix is not implemented yet (logging only). Experimental — back up saves.
