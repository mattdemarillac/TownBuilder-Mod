-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
-- Who of mine is hungry, and what is each doing? (MeitouClient.) Bulk read only.
for _, c in ipairs(rt.characters({ "Name", "Medical.Hunger", "Medical.Fed", "@Task" })) do
    if c.mine then
        print(string.format("%s: hunger=%s fed=%s task=%s", tostring(c.Name), tostring(c["Medical.Hunger"]), tostring(c["Medical.Fed"]),
            tostring(c["@Task"])))
    end
end
