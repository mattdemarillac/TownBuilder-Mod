-- Merges the hit files that hook.lua wrote and reports line coverage of scripts/.
--   luajit tests/coverage/report.lua <root> <hits file>...
-- Executable lines come from the bytecode (jit.util), so comments, blank lines and an `end` that holds no instruction do not count.
local root = arg[1]
local jutil = require("jit.util")

local hit = {}
for i = 2, #arg do
    for line in io.lines(arg[i]) do
        local path, n = line:match("^(.*)\t(%d+)$")
        hit[path] = hit[path] or {}
        hit[path][tonumber(n)] = true
    end
end

local function executable(fn, into)
    local info = jutil.funcinfo(fn)
    for pc = 1, info.bytecodes - 1 do
        local line = jutil.funcinfo(fn, pc).currentline
        if line and line > 0 then
            into[line] = true
        end
    end
    local i = -1
    while true do
        local k = jutil.funck(fn, i)
        if k == nil then
            break
        end
        if type(k) == "proto" then
            executable(k, into)
        end
        i = i - 1
    end
end

local files = {}
local p = io.popen('cd "' .. root .. '" && find scripts -name "*.lua" | sort')
for f in p:lines() do
    files[#files + 1] = f
end
p:close()

local verbose = os.getenv("COVER_VERBOSE")
local total, totalHit = 0, 0
for _, f in ipairs(files) do
    local path = root .. "/" .. f
    local lines = {}
    executable(assert(loadfile(path)), lines)
    local got = hit[path] or {}
    local missed, count, hits = {}, 0, 0
    for line in pairs(lines) do
        count = count + 1
        if got[line] then
            hits = hits + 1
        else
            missed[#missed + 1] = line
        end
    end
    table.sort(missed)
    total, totalHit = total + count, totalHit + hits
    if hits < count or verbose == "all" then
        io.write(string.format("%6.1f%%  %4d/%-4d  %s\n", 100 * hits / math.max(1, count), hits, count, f))
        if verbose and #missed > 0 then
            io.write("         missed: " .. table.concat(missed, " ") .. "\n")
        end
    end
end
io.write(string.format("coverage: %.1f%% of scripts/ (%d/%d lines)\n", 100 * totalHit / math.max(1, total), totalHit, total))
os.exit(totalHit == total and 0 or 1)
