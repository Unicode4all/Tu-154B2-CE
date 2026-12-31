-- FPL 0 only. Resolve metadata on copies so the planner's coordinates and
-- fly-over flags never overwrite the KLN navigation/user database.
local M = {}
local sections = { S = "SID", T = "STAR", A = "APP" }

local function waypoint(id, kind, lat, lon, fly, lookup, distance)
    id = string.format("%-5s", id)
    local wp = { USR = 1, name1 = "ZZZZZ", country = " " }
    if kind ~= 5 and kind ~= 4 then
        local hits = lookup(id, kind, 0, 5, 0, lat, lon)
        local match = hits[1]
        if hits.length > 0 and distance(lat, lon, match.lat, match.lon) < (kind == 0 and 5 or 1) then
            for key, value in pairs(match) do wp[key] = value end
            kind = match.types
        elseif kind == 0 then
            wp.elev, wp.LRWY, wp.surface, wp.freqlen, wp.RWYs = "_____", "_____", "___", 0, 0
        else
            kind = 4 -- plan-local supplemental waypoint
        end
    end
    wp.ident, wp.types, wp.lat, wp.lon, wp.flyo = id, kind, lat, lon, fly
    return wp
end

function M.decode(payload, lookup, distance)
    local count, sid, star, app, map, body = payload:match(
        "^FPL1|(%d+)|([%w%-]*)|([%w%-]*)|([%w%-]*)|(%d+)\n(.-)\nEND")
    count, map = tonumber(count), tonumber(map)
    if not count or count < 2 or count > 30 then return end
    local plan = { length = count, SIDident = sid, STARident = star, APPident = app, APPMAP = map,
        SIDstart = 99, SIDend = 99, STARstart = 99, STARend = 99, APPstart = 99, APPend = 99 }
    local i = 0
    for row in (body .. "\n"):gmatch("([^\n]*)\n") do
        i = i + 1
        local tag, kind, fly, keep, id, lat, lon = row:match(
            "^([ESTA])([0123459])([01])([01])([A-Z0-9]+)|([%d%.%-]+)|([%d%.%-]+)$")
        lat, lon = tonumber(lat), tonumber(lon)
        if not id or #id > 5 or i > count or not lat or not lon or math.abs(lat) > 90 or math.abs(lon) > 180 then return end
        local section = sections[tag]
        if section then
            if i == 1 or i == count then return end
            if plan[section .. "start"] == 99 then plan[section .. "start"] = i
            elseif plan[section .. "end"] ~= i - 1 then return end
            plan[section .. "end"] = i
        end
        plan[i] = waypoint(id, tonumber(kind), lat, lon, tonumber(fly), lookup, distance)
        plan[i].keepEnroute = section and keep == "1" or nil
    end
    if i ~= count then return end
    for _, section in pairs(sections) do
        local apt = section == "SID" and plan[1] or plan[count]
        local present = plan[section .. "start"] < 50
        if present ~= (plan[section .. "ident"] ~= "") or (present and apt.types ~= 0) then return end
        plan[section .. "APT"] = present and apt or {}
    end
    if app == "" then
        if map ~= 99 then return end
    elseif map <= plan.APPstart or map > plan.APPend + 1 then return end
    plan[count + 1] = { ident = "     " }
    return plan
end

function M.register(lookup, distance, apply)
    local data = createGlobalPropertys("custom/KLN90/crossfill_data", "")
    local cmd = sasl.createCommand("custom/KLN90/crossfill", "Load FPL 0 from the Tu-154 FPLN planner")
    sasl.registerCommandHandler(cmd, 0, function(phase)
        if phase ~= 0 then return false end
        local ok, plan = pcall(M.decode, get(data), lookup, distance)
        if not ok then sasl.logWarning("KLN crossfill: " .. tostring(plan)) end
        set(data, (ok and plan and apply(plan) or "ERROR") .. "!")
        return false
    end)
end

return M
