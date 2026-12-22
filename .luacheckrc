-- luacheck config for TownBuilder (KenshiLua runs LuaJIT 2.1 = Lua 5.1 semantics).
std = "luajit"
max_line_length = 120
-- Globals KenshiLua provides to mod scripts.
read_globals = {
    "Events", "KenshiLua", "BinaryVersion", "BinaryVersion_KenshiPlatform", "RE_Kenshi",
    "getGameWorld", "getSharedKing",
    -- registered by TownBuilderNative.dll (native/src/gateway.c)
    "TownBuilder_setAllow", "TownBuilder_setDismantle", "TownBuilder_createDialogue", "TownBuilder_getDialogue",
    "TownBuilder_setFoodTowns",
    -- possible version globals probed by log.lua
    "RE_KENSHI_VERSION", "RE_KenshiVersion",
}
-- Mod-level `self`/unused hook arguments are part of the callback signatures.
unused_args = false
