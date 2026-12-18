-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The unit tests' assertions. Each unit/*.lua starts with
--     local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
--     local t = require("t"); local w = require("world")(root)
-- and ends with t.done(), which raises (a non-zero exit) if any check failed.
local t = { failures = 0, count = 0 }

local function report(ok, what)
    t.count = t.count + 1
    if not ok then
        t.failures = t.failures + 1
        io.stderr:write("FAIL  " .. what .. "\n")
    end
end

function t.ok(cond, what) report(cond and true or false, what) end

function t.eq(got, want, what)
    report(got == want, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")")
end

-- whether an effect line containing `text` (plain) was recorded since `from` (an index into mock.effects; default 1)
function t.effect(mock, text, from)
    for i = from or 1, #mock.effects do
        if mock.effects[i]:find(text, 1, true) then
            return true
        end
    end
    return false
end

-- whether a line of the trace file contains `text`
function t.traced(text)
    local f = io.open("TownBuilder_trace.log", "r")
    if f == nil then
        return false
    end
    local all = f:read("*a")
    f:close()
    return all:find(text, 1, true) ~= nil
end

-- fn must raise an error whose message contains `text`
function t.raises(fn, text, what)
    local ok, err = pcall(fn)
    report(not ok and tostring(err):find(text, 1, true) ~= nil, what .. " (got " .. tostring(err) .. ")")
end

function t.done()
    io.stdout:write(string.format("%s: %d checks, %d failed\n", arg[0]:match("[^/]*$"), t.count, t.failures))
    if t.failures > 0 then
        error("unit test failed", 0)
    end
end

return t
