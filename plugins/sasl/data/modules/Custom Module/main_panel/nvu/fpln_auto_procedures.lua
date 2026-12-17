-- fpln_auto_procedures.lua: automatic runway / SID / STAR / approach selection
-- for the loaded flight plan.
--
-- Pure library over parsed CIFP airports (gis/cifp_database.lua). The caller
-- supplies the route waypoints, both CIFP airports, the simulator wind and an
-- optional fix-position resolver; nothing here touches SASL.
--
-- Selection rules:
--   * Runway: a runway the crew already chose is kept. Otherwise the runways
--     in use per ATIS (fpln_atis_runways.lua) are the candidates; only when
--     the airport has no ATIS traffic flows are all runways considered. Among
--     candidates: most into-wind, plus a bonus when a procedure connects it to
--     the route (and, for arrival, by approach type: ILS/LOC > VOR/NDB > other).
--   * SID: the one (and enroute transition) whose exit fix is on the route,
--     skipping the fewest route waypoints. SimBrief `via` naming the SID wins
--     ties. Without a connecting SID, the exit fix nearest the first enroute
--     waypoint is used.
--   * STAR: mirrored — entry fix on the route, fewest route waypoints skipped.
--   * Approach: best type for the runway, then the transition that starts at
--     (or contains) the STAR's last fix.
--   * Conventional procedures are preferred unless RNAV is enabled; an RNAV
--     one is still taken when it is the only one that connects to the route.

local Auto = {}

Auto.CALM_WIND_MS = 1.5
Auto.TAILWIND_LIMIT_MS = 5
Auto.DEP_CONNECT_BONUS = 2
Auto.DEP_ANY_SID_BONUS = 0.5
Auto.ARR_STAR_CONNECT_BONUS = 1
Auto.ARR_APP_CONNECT_BONUS = 0.5
Auto.APPROACH_BONUS = {
    ILS = 3, LOC = 3,
    VOR = 1.5, ["VOR/DME"] = 1.5, NDB = 1.5,
    GLS = 0.5, APPCH = 0.5,
    RNAV = 1, RNP = 1,
}

local EARTH_RADIUS_KM = 6371
-- Distance stand-in when a fix position cannot be resolved.
local UNKNOWN_DIST_KM = 1e6

local function upper(value)
    return string.upper(string.match(tostring(value or ""), "^%s*(.-)%s*$") or "")
end

local function distance_km(lat1, lon1, lat2, lon2)
    if not (lat1 and lon1 and lat2 and lon2) then
        return nil
    end
    local p1, p2 = math.rad(lat1), math.rad(lat2)
    local a = math.sin((p2 - p1) / 2) ^ 2
        + math.cos(p1) * math.cos(p2) * math.sin(math.rad(lon2 - lon1) / 2) ^ 2
    return 2 * EARTH_RADIUS_KM * math.asin(math.min(1, math.sqrt(a)))
end

local function bearing_deg(lat1, lon1, lat2, lon2)
    local p1, p2 = math.rad(lat1), math.rad(lat2)
    local dl = math.rad(lon2 - lon1)
    local y = math.sin(dl) * math.cos(p2)
    local x = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl)
    return math.deg(math.atan2(y, x)) % 360
end

-- "RW06L" -> 6, "L"
local function runway_parts(runway)
    local number, suffix = string.match(upper(runway), "^RW(%d%d?)([LRCB]?)$")
    return tonumber(number), suffix or ""
end

local function reciprocal_runway(runway)
    local number, suffix = runway_parts(runway)
    if not number then
        return nil
    end
    local swap = { L = "R", R = "L" }
    return string.format("RW%02d%s", (number + 17) % 36 + 1, swap[suffix] or suffix)
end

-- True runway heading from the two CIFP thresholds; falls back to the
-- runway number (magnetic, close enough for picking into-wind).
function Auto.runway_heading(airport, runway)
    local this_end = airport and airport.runways and airport.runways[runway]
    local other = airport and airport.runways and airport.runways[reciprocal_runway(runway) or ""]
    if this_end and other and this_end.latitude and other.latitude then
        return bearing_deg(this_end.latitude, this_end.longitude, other.latitude, other.longitude)
    end
    local number = runway_parts(runway)
    return number and (number * 10) % 360 or nil
end

function Auto.headwind(airport, runway, wind)
    local speed = wind and tonumber(wind.speed_ms) or 0
    local direction = wind and tonumber(wind.dir)
    local heading = Auto.runway_heading(airport, runway)
    if not direction or not heading or speed < Auto.CALM_WIND_MS then
        return 0
    end
    local headwind = speed * math.cos(math.rad(direction - heading))
    return math.floor(headwind * 2 + 0.5) / 2
end

local function sorted_keys(map, skip)
    local keys = {}
    for key in pairs(map or {}) do
        if key ~= skip then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    return keys
end

local function runway_order(airport)
    if airport and airport.runway_order and #airport.runway_order > 0 then
        return airport.runway_order
    end
    return sorted_keys(airport and airport.runways)
end

local function serves_runway(procedure, runway)
    if runway == "" or next(procedure.runways or {}) == nil then
        return true
    end
    if procedure.runways[runway] then
        return true
    end
    -- "RW06B" (both parallels) is stored as RW06.
    local number = runway_parts(runway)
    return number ~= nil and procedure.runways[string.format("RW%02d", number)] == true
end

local function runway_segment(procedure, runway)
    if runway == "" then
        return nil
    end
    local segments = procedure.segments or {}
    local number = runway_parts(runway)
    local both = number and string.format("RW%02dB", number)
    local seg = segments[runway] or (both and segments[both])
    return seg and seg.legs or nil
end

local function append_fixes(out, legs)
    for _, leg in ipairs(legs or {}) do
        local ident = upper(leg.fixIdent)
        if ident ~= "" and not string.match(ident, "^RW%d") and out[#out] ~= ident then
            out[#out + 1] = ident
        end
    end
    return out
end

local function as_set(list)
    local set = {}
    for _, item in ipairs(list) do
        set[item] = true
    end
    return set
end

-- Lexicographic compare of two key arrays; true when a ranks before b.
local function key_less(a, b)
    for i = 1, math.max(#a, #b) do
        local x, y = a[i], b[i]
        if x ~= y then
            if x == nil then return true end
            if y == nil then return false end
            return x < y
        end
    end
    return false
end

local function best_of(candidates)
    local best
    for _, candidate in ipairs(candidates) do
        if not best or key_less(candidate.key, best.key) then
            best = candidate
        end
    end
    return best
end

-- Enroute part of the route: airports at either end are dropped.
function Auto.enroute_points(waypoints, dep_icao, arr_icao)
    local points = {}
    local list = waypoints or {}
    for index, wp in ipairs(list) do
        local name = upper(wp and wp.name)
        local is_end = (index == 1 and name == dep_icao) or (index == #list and name == arr_icao)
        if name ~= "" and not is_end then
            points[#points + 1] = {
                name = name,
                lat = tonumber(wp.lat),
                lon = tonumber(wp.lon),
                via = upper(wp.via),
            }
        end
    end
    return points
end

local function via_names(points)
    local names = {}
    for _, point in ipairs(points) do
        if point.via ~= "" then
            names[point.via] = true
        end
    end
    return names
end

local function fix_pos(ctx, ident, near)
    if not ctx.fix_position or not ident or ident == "" then
        return nil, nil
    end
    return ctx.fix_position(ident, near and near.lat, near and near.lon)
end

-- One SID or STAR option: procedure + transition for a runway.
local function terminal_option(ctx, kind, procedure, transition, runway)
    local fixes = {}
    local segment = transition and procedure.segments[transition] and procedure.segments[transition].legs
    if kind == "SID" then
        append_fixes(fixes, runway_segment(procedure, runway))
        append_fixes(fixes, procedure.commonLegs)
        append_fixes(fixes, segment)
    else
        append_fixes(fixes, segment)
        append_fixes(fixes, procedure.commonLegs)
        append_fixes(fixes, runway_segment(procedure, runway))
    end
    if #fixes == 0 then
        append_fixes(fixes, procedure.allLegs)
    end
    if #fixes == 0 then
        return nil
    end

    local route = ctx.enroute
    local path = as_set(fixes)
    local junction = kind == "SID" and fixes[#fixes] or fixes[1]
    local index
    if kind == "SID" then
        for i = 1, #route do
            if route[i].name == junction then index = i break end
        end
    else
        for i = #route, 1, -1 do
            if route[i].name == junction then index = i break end
        end
    end

    local skipped, dist = 0, 0
    if index then
        local from, to = 1, index - 1
        if kind ~= "SID" then
            from, to = index + 1, #route
        end
        for i = from, to do
            if not path[route[i].name] then
                skipped = skipped + 1
            end
        end
    else
        local anchor = kind == "SID" and route[1] or route[#route]
        local lat, lon = fix_pos(ctx, junction, anchor)
        dist = (anchor and distance_km(lat, lon, anchor.lat, anchor.lon)) or UNKNOWN_DIST_KM
    end

    local rnav_blocked = procedure.isRNAV and not ctx.include_rnav
    return {
        procedure = procedure,
        transition = transition,
        runway = runway,
        fixes = fixes,
        junction = junction,
        end_fix = fixes[#fixes],
        connected = index ~= nil,
        skipped = skipped,
        dist = dist,
        key = {
            index and 0 or 1,
            rnav_blocked and 1 or 0,
            ctx.via[procedure.ident] and 0 or 1,
            skipped,
            dist,
            -(procedure.retroScore or 0),
            #fixes,
            procedure.ident,
            transition or "",
        },
    }
end

function Auto.best_terminal(ctx, airport, kind, runway)
    local candidates = {}
    for _, ident in ipairs(airport and airport.procedure_order and airport.procedure_order[kind] or {}) do
        local procedure = airport.procedures[kind][ident]
        if procedure and serves_runway(procedure, runway) then
            local transitions = sorted_keys(procedure.transitions)
            if #transitions == 0 then
                transitions = { false }
            end
            for _, transition in ipairs(transitions) do
                local option = terminal_option(ctx, kind, procedure, transition or nil, runway)
                if option then
                    candidates[#candidates + 1] = option
                end
            end
        end
    end
    local best = best_of(candidates)
    -- Nothing joins the route and no position to judge by: picking one would
    -- be a guess, so leave the slot for the crew.
    if best and not best.connected and best.dist >= UNKNOWN_DIST_KM then
        return nil
    end
    return best
end

-- Best approach to `runway`, joined from `from_fix` (the STAR end, or the
-- last enroute waypoint when there is no STAR).
function Auto.best_approach(ctx, airport, runway, from_fix, from_point)
    local candidates = {}
    for _, ident in ipairs(airport and airport.procedure_order and airport.procedure_order.APPCH or {}) do
        local procedure = airport.procedures.APPCH[ident]
        if procedure and runway ~= "" and procedure.runways and procedure.runways[runway] then
            local finals = as_set(append_fixes({}, procedure.finalLegs))
            local options = sorted_keys(procedure.initialTransitions, "_COMMON")
            options[#options + 1] = false
            for _, transition in ipairs(options) do
                local connected, dist = false, 0
                local first_fix
                if transition then
                    local fixes = append_fixes({}, procedure.initialTransitions[transition].legs)
                    first_fix = fixes[1] or transition
                    connected = from_fix ~= nil and (transition == from_fix or as_set(fixes)[from_fix] == true)
                else
                    connected = from_fix ~= nil and finals[from_fix] == true
                end
                if not connected then
                    if transition then
                        local lat, lon = fix_pos(ctx, first_fix, from_point)
                        dist = (from_point and distance_km(lat, lon, from_point.lat, from_point.lon)) or 1e5
                    else
                        -- Straight-in without a transition only when nothing joins.
                        dist = 2e5
                    end
                end
                local rnav_blocked = procedure.isRNAV and not ctx.include_rnav
                candidates[#candidates + 1] = {
                    procedure = procedure,
                    transition = transition or nil,
                    runway = runway,
                    connected = connected,
                    key = {
                        rnav_blocked and 1 or 0,
                        -(procedure.retroScore or 0),
                        connected and 0 or 1,
                        dist,
                        -- Z is the primary variant (I28LZ before I28LY).
                        -(string.byte(procedure.approachSuffix or "") or 0),
                        procedure.ident,
                        transition or "~",
                    },
                }
            end
        end
    end
    return best_of(candidates)
end

local function tailwind_penalty(headwind)
    return headwind < -Auto.TAILWIND_LIMIT_MS and 100 or 0
end

-- Candidate runways and where they came from: crew > ATIS > all.
local function candidate_runways(airport, fixed_runway, atis_runways)
    if fixed_runway ~= "" then
        return { fixed_runway }, "crew"
    end
    if atis_runways and #atis_runways > 0 then
        return atis_runways, "atis"
    end
    return runway_order(airport), "wind"
end

local function plan_departure(ctx, airport, fixed_runway, wind, atis_runways)
    local runways, source = candidate_runways(airport, fixed_runway, atis_runways)
    local best, best_score
    for _, runway in ipairs(runways) do
        local sid = Auto.best_terminal(ctx, airport, "SID", runway)
        local headwind = Auto.headwind(airport, runway, wind)
        local score = headwind - tailwind_penalty(headwind)
            + (sid and (sid.connected and Auto.DEP_CONNECT_BONUS or Auto.DEP_ANY_SID_BONUS) or 0)
        if not best_score or score > best_score then
            best, best_score = { runway = runway, sid = sid, headwind = headwind, runway_source = source }, score
        end
    end
    return best
end

local function plan_arrival(ctx, airport, fixed_runway, wind, atis_runways)
    local runways, source = candidate_runways(airport, fixed_runway, atis_runways)
    local last_enroute = ctx.enroute[#ctx.enroute]
    local best, best_score
    for _, runway in ipairs(runways) do
        local star = Auto.best_terminal(ctx, airport, "STAR", runway)
        local from_fix = star and star.end_fix or (last_enroute and last_enroute.name)
        local from_point = last_enroute
        if star then
            local lat, lon = fix_pos(ctx, star.end_fix, last_enroute)
            if lat then
                from_point = { lat = lat, lon = lon }
            end
        end
        local approach = Auto.best_approach(ctx, airport, runway, from_fix, from_point)
        local headwind = Auto.headwind(airport, runway, wind)
        local app_class = approach and approach.procedure.classification or nil
        local score = headwind - tailwind_penalty(headwind)
            + (approach and (Auto.APPROACH_BONUS[app_class] or 0) or 0)
            + (star and star.connected and Auto.ARR_STAR_CONNECT_BONUS or 0)
            + (approach and approach.connected and Auto.ARR_APP_CONNECT_BONUS or 0)
        if not best_score or score > best_score then
            best, best_score = {
                runway = runway, star = star, approach = approach, headwind = headwind,
                runway_source = source,
            }, score
        end
    end
    return best
end

-- opts = {
--   waypoints = normal_fpln.waypoints,
--   dep = cifp airport | nil, arr = cifp airport | nil,
--   dep_runway = "RW06C" | "", arr_runway = "",
--   dep_wind = { dir = deg true, speed_ms = n } | nil, arr_wind = ...,
--   dep_atis_runways = { "RW24C", ... } | nil, arr_atis_runways = ...,
--   include_rnav = bool,
--   fix_position = function(ident, near_lat, near_lon) -> lat, lon (optional),
-- }
-- Returns { departure = { runway, runway_source, sid, headwind }, arrival = {
-- runway, runway_source, star, approach, headwind } }; runway_source is
-- "crew" | "atis" | "wind"; sid/star/approach are { procedure, transition,
-- runway, connected } or nil.
function Auto.plan(opts)
    opts = opts or {}
    local dep_icao = upper(opts.dep and opts.dep.icao)
    local arr_icao = upper(opts.arr and opts.arr.icao)
    local enroute = Auto.enroute_points(opts.waypoints, dep_icao, arr_icao)
    local ctx = {
        enroute = enroute,
        via = via_names(enroute),
        include_rnav = opts.include_rnav == true,
        fix_position = opts.fix_position,
    }
    local result = {}
    if opts.dep then
        result.departure = plan_departure(ctx, opts.dep, upper(opts.dep_runway), opts.dep_wind,
            opts.dep_atis_runways)
    end
    if opts.arr then
        result.arrival = plan_arrival(ctx, opts.arr, upper(opts.arr_runway), opts.arr_wind,
            opts.arr_atis_runways)
    end
    return result
end

return Auto
