-- fpln_atis_runways.lua: runways in use as X-Plane's ATIS announces them.
--
-- X-Plane's ATC/ATIS picks the active runways from the airport's apt.dat
-- traffic flows, evaluated against the METAR (sasl.weather.getMETARForAirport):
--   1000 <name>                              flow; first fully-matching flow wins
--   1001 <station> <from> <to> <max kt>      wind rule (any one must match)
--   1002 <station> <min ceiling ft AGL>      ceiling rule
--   1003 <station> <min visibility SM>       visibility rule
--   1004 <hhmm from> <hhmm to>               UTC time rule (any one must match)
--   1100/1110 <rwy> <freq> <ops> <types> <on-course hdgs> <initial hdgs> [name]
--                                            runway in use
-- Pure library: the caller passes the raw apt.dat airport block and a METAR
-- lookup, so the self-test can run it without SASL.

local Atis = {}

-- The Tu-154 is a "jets" ATC class (MTOW well under the heavy threshold).
Atis.AIRCRAFT_TYPE = "jets"
-- Below this a METAR wind has no usable direction (00000KT, VRB).
Atis.CALM_KT = 3

local MPS_TO_KT = 1.943844
local M_PER_SM = 1609.344

local function split(line)
    local fields = {}
    for field in string.gmatch(line, "%S+") do
        fields[#fields + 1] = field
    end
    return fields
end

local function in_heading_range(value, from, to)
    value, from, to = value % 360, from % 360, to % 360
    if from <= to then
        return value >= from and value <= to
    end
    return value >= from or value <= to
end

-- "000359" -> 0, 359
local function parse_heading_range(text)
    local from, to = string.match(text or "", "^(%d%d%d)(%d%d%d)$")
    if not from then
        return nil
    end
    return { tonumber(from), tonumber(to) }
end

local function to_runway(ident)
    local number, suffix = string.match(string.upper(ident or ""), "^(%d%d?)([LRC]?)$")
    if not number then
        return nil
    end
    return string.format("RW%02d%s", tonumber(number), suffix)
end

local function parse_visibility_sm(tokens)
    for i, token in ipairs(tokens) do
        if token == "CAVOK" then
            return 10000 / M_PER_SM
        end
        local meters = string.match(token, "^(%d%d%d%d)$")
        if meters and i > 2 then
            return tonumber(meters) / M_PER_SM
        end
        local frac_n, frac_d = string.match(token, "^M?(%d)/(%d)SM$")
        if frac_n then
            -- "1 1/2SM" arrives as two tokens.
            local whole_part = string.match(tokens[i - 1] or "", "^(%d)$")
            return (tonumber(whole_part) or 0) + tonumber(frac_n) / tonumber(frac_d)
        end
        local sm = string.match(token, "^P?(%d+)SM$")
        if sm then
            return tonumber(sm)
        end
    end
    return nil
end

-- Decodes the parts of a METAR the flow rules need. Wind direction is true.
function Atis.parse_metar(text)
    if type(text) ~= "string" or not string.find(text, "%S") then
        return nil
    end
    local tokens = split(string.upper(text))
    -- Trend and remarks describe forecast/other conditions, not the current ones.
    for i, token in ipairs(tokens) do
        if token == "TEMPO" or token == "BECMG" or token == "NOSIG" or token == "RMK" then
            for j = #tokens, i, -1 do
                tokens[j] = nil
            end
            break
        end
    end
    local metar = { raw = text, ceiling_ft = math.huge }
    for _, token in ipairs(tokens) do
        if not metar.station and string.match(token, "^%u%u%u%u$") and token ~= "AUTO"
                and token ~= "METAR" and token ~= "SPECI" then
            metar.station = token
        end
        local day, hh, mm = string.match(token, "^(%d%d)(%d%d)(%d%d)Z$")
        if day then
            metar.time_hhmm = tonumber(hh) * 100 + tonumber(mm)
        end
        local dir, speed, gust, unit = string.match(token, "^(%w%w%w)(%d%d%d?)G?(%d*)(%u%u%u?)$")
        if dir and (unit == "KT" or unit == "MPS" or unit == "KMH") and not metar.wind_kt then
            local factor = unit == "MPS" and MPS_TO_KT or (unit == "KMH" and 0.539957 or 1)
            metar.wind_kt = tonumber(speed) * factor
            metar.gust_kt = gust ~= "" and tonumber(gust) * factor or nil
            metar.wind_dir = tonumber(dir)
            metar.variable = dir == "VRB"
        end
        local cover, height = string.match(token, "^(%u%u%u?)(%d%d%d)")
        if cover == "BKN" or cover == "OVC" or cover == "VV" then
            metar.ceiling_ft = math.min(metar.ceiling_ft, tonumber(height) * 100)
        end
    end
    metar.visibility_sm = parse_visibility_sm(tokens)
    if not metar.wind_kt then
        return metar.station and metar or nil
    end
    metar.calm = metar.variable or metar.wind_kt < Atis.CALM_KT
    return metar
end

-- Traffic flows from a raw apt.dat airport block (one airport).
function Atis.parse_flows(block)
    local flows = {}
    local flow
    for line in string.gmatch(block or "", "[^\r\n]+") do
        local fields = split(line)
        local code = tonumber(fields[1])
        if code == 1000 then
            flow = {
                name = table.concat(fields, " ", 2),
                wind = {}, ceiling = {}, visibility = {}, time = {}, runways = {},
            }
            flows[#flows + 1] = flow
        elseif flow and code == 1001 then
            flow.wind[#flow.wind + 1] = {
                station = fields[2],
                from = tonumber(fields[3]) or 0,
                to = tonumber(fields[4]) or 359,
                max_kt = tonumber(fields[5]) or 999,
            }
        elseif flow and code == 1002 then
            flow.ceiling[#flow.ceiling + 1] = { station = fields[2], min_ft = tonumber(fields[3]) or 0 }
        elseif flow and code == 1003 then
            flow.visibility[#flow.visibility + 1] = { station = fields[2], min_sm = tonumber(fields[3]) or 0 }
        elseif flow and code == 1004 then
            flow.time[#flow.time + 1] = { from = tonumber(fields[2]) or 0, to = tonumber(fields[3]) or 2400 }
        elseif flow and (code == 1100 or code == 1110) then
            local runway = to_runway(fields[2])
            if runway then
                local ops, types = {}, {}
                for op in string.gmatch(fields[4] or "", "[^|]+") do ops[op] = true end
                for kind in string.gmatch(fields[5] or "", "[^|]+") do types[kind] = true end
                flow.runways[#flow.runways + 1] = {
                    runway = runway,
                    ops = ops,
                    types = types,
                    course = parse_heading_range(fields[6]),
                }
            end
        elseif code == 1 or code == 16 or code == 17 then
            if #flows > 0 then
                break
            end
        end
    end
    return flows
end

local function wind_rule_matches(rule, metar)
    if not metar or not metar.wind_kt then
        return true
    end
    local speed = math.max(metar.wind_kt, metar.gust_kt or 0)
    if speed > rule.max_kt then
        return false
    end
    if metar.calm then
        return true
    end
    return in_heading_range(metar.wind_dir, rule.from, rule.to)
end

local function any(list, predicate)
    if #list == 0 then
        return true
    end
    for _, item in ipairs(list) do
        if predicate(item) then
            return true
        end
    end
    return false
end

local function all(list, predicate)
    for _, item in ipairs(list) do
        if not predicate(item) then
            return false
        end
    end
    return true
end

-- First flow whose rules all match. `metar_for(station)` returns a parsed
-- METAR (or nil when none is available; rules on it are then not limiting).
function Atis.active_flow(flows, metar_for, utc_hhmm)
    for _, flow in ipairs(flows or {}) do
        local ok = any(flow.wind, function(rule)
            return wind_rule_matches(rule, metar_for(rule.station))
        end) and all(flow.ceiling, function(rule)
            local metar = metar_for(rule.station)
            return not metar or metar.ceiling_ft >= rule.min_ft
        end) and all(flow.visibility, function(rule)
            local metar = metar_for(rule.station)
            return not metar or not metar.visibility_sm or metar.visibility_sm >= rule.min_sm
        end) and (utc_hhmm == nil or any(flow.time, function(rule)
            if rule.from <= rule.to then
                return utc_hhmm >= rule.from and utc_hhmm < rule.to
            end
            return utc_hhmm >= rule.from or utc_hhmm < rule.to
        end))
        if ok and #flow.runways > 0 then
            return flow
        end
    end
    return nil
end

local function runways_for(flow, op, aircraft_type, course_deg)
    local matching, on_course, seen = {}, {}, {}
    for _, rule in ipairs(flow.runways) do
        if rule.ops[op] and (rule.types[aircraft_type] or next(rule.types) == nil) and not seen[rule.runway] then
            seen[rule.runway] = true
            matching[#matching + 1] = rule.runway
            if course_deg and rule.course and in_heading_range(course_deg, rule.course[1], rule.course[2]) then
                on_course[#on_course + 1] = rule.runway
            end
        end
    end
    -- Departure rules can split runways by on-course heading; keep the ones
    -- serving our course when any do.
    return #on_course > 0 and on_course or matching
end

-- Runways in use at an airport. Returns nil when the airport has no traffic
-- flows (X-Plane then falls back to its own into-wind choice), else
-- { flow = name, arrivals = { "RW24C", ... }, departures = { ... } }.
-- `dep_course` is the true course to the first enroute fix, used for
-- departure runways that are split by direction.
function Atis.runways_in_use(block, metar_for, utc_hhmm, opts)
    opts = opts or {}
    local flow = Atis.active_flow(Atis.parse_flows(block), metar_for, utc_hhmm)
    if not flow then
        return nil
    end
    local aircraft_type = opts.aircraft_type or Atis.AIRCRAFT_TYPE
    return {
        flow = flow.name,
        arrivals = runways_for(flow, "arrivals", aircraft_type, nil),
        departures = runways_for(flow, "departures", aircraft_type, opts.dep_course),
    }
end

return Atis
