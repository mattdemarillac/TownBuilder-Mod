-- Loaded before a test (luajit -e 'dofile(".../hook.lua")' test.lua ...): records every line of scripts/ that runs, and writes
-- them to $COVER_OUT when the interpreter closes. tests/coverage/run.sh merges the files and reports.
local out = assert(os.getenv("COVER_OUT"), "COVER_OUT not set")
jit.off()
local hit = {}
local getinfo = debug.getinfo
local function hook(_, line)
    local src = getinfo(2, "S").source
    if src:find("/scripts/", 1, true) then
        local lines = hit[src]
        if lines == nil then
            lines = {}
            hit[src] = lines
        end
        lines[line] = true
    end
end
debug.sethook(hook, "l")
-- a test may set its own hook (the debugger's tap does not, but be safe): put ours back
COVER_REHOOK = function() debug.sethook(hook, "l") end
local function flush()
    debug.sethook()
    local f = assert(io.open(out, "w"))
    for src, lines in pairs(hit) do
        for line in pairs(lines) do
            f:write(src:sub(2), "\t", line, "\n")
        end
    end
    f:close()
end
COVER_FLUSH = flush
local sentinel = newproxy(true)
getmetatable(sentinel).__gc = flush
COVER_SENTINEL = sentinel
