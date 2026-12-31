-- Build a snapshot of the editor route for the separate KLN SASL instance.
local M = {}
local cifp = request("gis/cifp_database.lua")
local legs = request("gis/procedure_legs.lua")
local types = { [1] = 0, [3] = 1, [2] = 2, [11] = 3, [28] = 4 }

local function upper(value)
    return (tostring(value or ""):upper():match("^%s*(.-)%s*$"))
end

local function valid(lat, lon)
    return lat and lon and math.abs(lat) <= 90 and math.abs(lon) <= 180
end

local function same(a, b)
    return a and b and a.id == b.id and math.abs(a.lat - b.lat) < 0.001 and math.abs(a.lon - b.lon) < 0.001
end

-- Merge only at a join. An intentional return to a fix later in the plan is significant.
local function join(route, group, preferGroup)
    for count = math.min(#route, #group), 1, -1 do
        local match = true
        for i = 1, count do
            if not same(route[#route - count + i], group[i]) then match = false break end
        end
        if match then
            -- A one-fix STAR can be the approach transition itself. Keep
            -- the STAR header if the approach still has fixes of its own.
            if group[1].section == "A" and #group > count and route[#route].section == "T" and
                route[#route - count] and route[#route - count].section ~= "T" then
                preferGroup = false
            end
            -- A shared fix belongs to the displayed procedure but must also
            -- survive when the KLN strips procedures for storage.
            for i = 1, count do
                local a, b = route[#route - count + i], group[i]
                local kept = preferGroup and b or a
                kept.enroute = a.enroute or b.enroute
                kept.fly = math.max(a.fly or 0, b.fly or 0)
            end
            local target = preferGroup and route or group
            for i = 1, count do table.remove(target, preferGroup and #target or 1) end
            break
        end
    end
    for _, wp in ipairs(group) do route[#route + 1] = wp end
end

local function threshold(airportId, runway, selection, section)
    if runway == "" then return end
    local airport = (selection and selection.airport) or cifp.loadAirport(airportId)
    local rwy = airport and airport.runways[runway]
    if not rwy or not valid(rwy.latitude, rwy.longitude) then return end
    return { id = runway, lat = rwy.latitude, lon = rwy.longitude, kind = 5, section = section, fly = 1 }
end

local function procedurePoints(list, section, runway)
    local result = {}
    for _, leg in ipairs(list) do
        local id, p = leg.fix, leg.endPoint
        local wp
        if runway and id == runway.id then
            wp = runway
        elseif id ~= "" and not leg.flags.openEnded then
            -- Preview extensions and fallback navaids are not the published fix.
            if not p or not valid(p.lat, p.lon) or p.ident ~= id then return nil, id end
            local raw = leg.raw
            local kind = 3
            if raw.fixSubsection == "B" or raw.fixSubsection == "N" then kind = 2
            elseif raw.fixSection == "D" then kind = 1
            elseif p.source == "runway" then kind = 5 end
            local fly = (raw.waypointDescription or ""):sub(2, 2) == "E" or leg.role == "MAPt"
            wp = { id = id, lat = p.lat, lon = p.lon, kind = kind, section = section, fly = fly and 1 or 0 }
        elseif p and p.source == "dme" and valid(p.lat, p.lon) then
            wp = { id = "", lat = p.lat, lon = p.lon, kind = 5, section = section }
        end
        if wp then
            if same(result[#result], wp) then
                if wp.fly == 1 then result[#result].fly = 1 end
            else
                result[#result + 1] = wp
            end
        end
    end
    return result
end

function M.build(plan, opts)
    local base, ctx, proc = plan.waypoints or {}, plan.procedureContext or {}, plan.procedures or {}
    if #base < 2 then return nil, "need_2_waypoints" end
    local enroute = {}
    for i, wp in ipairs(base) do
        local id, lat, lon = upper(wp.name), tonumber(wp.lat), tonumber(wp.lon)
        if not valid(lat, lon) then return nil, "missing_coords", id ~= "" and id or i end
        local kind = types[tonumber(wp.wpType)]
        if not kind and (i == 1 or i == #base) and id:match("^%u%u%u%u$") then kind = 0 end
        enroute[i] = { id = id, lat = lat, lon = lon, kind = kind or 9, section = "E", enroute = true }
    end
    local first, last = enroute[1], enroute[#enroute]
    local sid, star, app = proc.sid, proc.star, proc.approach
    local function runwayId(value, selection)
        if upper(value) == "" and selection then value = selection.runway end
        return cifp.normalizeRunway(value)
    end
    local dep = runwayId(ctx.depRunway, sid)
    local arr = runwayId(ctx.arrRunway, app or star)
    local function matches(wp, icao)
        return upper(icao) == "" or upper(icao) == wp.id
    end
    if ((sid or dep ~= "") and not matches(first, ctx.depAirport)) or
       ((star or app or arr ~= "") and not matches(last, ctx.arrAirport)) then
        return nil, "kln_airport"
    end
    local groups, names = {}, {}
    local missed = {}
    for _, slot in ipairs({ "sid", "star", "approach" }) do
        local sel = proc[slot]
        local section = slot == "approach" and "APP" or slot:upper()
        names[section], groups[section] = "", {}
        if sel then
            local apt = slot == "sid" and first or last
            if not sel.airport or not matches(apt, sel.airportIcao or sel.airport.icao) then return nil, "kln_airport" end
            apt.kind = 0
            names[section] = upper(sel.ident)
            local built = legs.buildSelection(sel, opts)
            groups[section] = built.legs
            if slot == "approach" then missed = built.missedApproach end
        end
    end
    local departure = threshold(first.id, dep, sid, sid and "S" or "E")
    local arrival = threshold(last.id, arr, app or star, app and "A" or "E")
    if dep ~= "" and not departure then return nil, "missing_coords", dep end
    if arr ~= "" and not arrival then return nil, "missing_coords", arr end
    if departure then first.kind = 0 end
    if arrival then last.kind = 0 end

    local route = { first, departure }
    local points, err = procedurePoints(groups.SID, "S", departure)
    if not points or (sid and #points == 0) then return nil, "missing_coords", err or names.SID end
    join(route, points)
    table.remove(enroute)
    table.remove(enroute, 1)
    join(route, enroute)
    points, err = procedurePoints(groups.STAR, "T", arrival)
    if not points or (star and #points == 0) then return nil, "missing_coords", err or names.STAR end
    join(route, points, true)
    points, err = procedurePoints(groups.APP, "A", arrival)
    if not points or (app and #points == 0) then return nil, "missing_coords", err or names.APP end
    join(route, points, true)
    -- For a non-precision approach the published MAP can be short of
    -- the runway. Keep the threshold outside the missed approach legs.
    local final = groups.APP[#groups.APP]
    local separateMap = final and final.role == "MAPt" and arrival and final.fix ~= arrival.id
    if arrival and not separateMap then join(route, { arrival }, true) end
    -- The KLN inserts its virtual NO WPT SEQ line at the first missed fix.
    local map = app and #route + 1 or 99
    points, err = procedurePoints(missed, "A")
    if not points then return nil, "missing_coords", err end
    join(route, points)
    if separateMap then
        arrival.section = "E"
        join(route, { arrival })
    end
    route[#route + 1] = last
    if #route > 30 then return nil, "kln_full", #route end

    local rows = { table.concat({ "FPL1", #route, names.SID, names.STAR, names.APP, map }, "|") }
    for i, wp in ipairs(route) do
        if #wp.id > 5 or not wp.id:match("^[A-Z0-9]+$") then
            wp.id, wp.kind = string.format("WPT%02d", i), 4
        end
        rows[#rows + 1] = string.format("%s%d%d%d%s|%.7f|%.7f", wp.section, wp.kind, wp.fly or 0,
            wp.enroute and 1 or 0, wp.id, wp.lat, wp.lon)
    end
    local summary = first.id .. " " .. dep .. "  -  " .. last.id .. " " .. arr
    local labels = {}
    for _, key in ipairs({ "sid", "star", "approach" }) do
        local sel = proc[key]
        if sel then
            local trans = upper(sel.transition)
            labels[#labels + 1] = sel.ident .. (trans ~= "" and "." .. trans or "")
        end
    end
    -- An explicit end marker detects a truncated final coordinate.
    return { payload = table.concat(rows, "\n") .. "\nEND", count = #route, summary = summary,
        procedures = table.concat(labels, "  ") }
end

function M.send(snapshot)
    local cmd = sasl.findCommand("custom/KLN90/crossfill")
    local data = cmd and globalPropertys("custom/KLN90/crossfill_data")
    if not data then return "kln_unavailable" end
    set(data, snapshot.payload)
    sasl.commandOnce(cmd)
    local response = get(data)
    local reply = type(response) == "string" and response:match("^([A-Z]+)!")
    if reply == "OK" then return "kln_loaded" end
    if reply == "BUSY" then return "kln_busy" end
    return "kln_failed"
end

return M
