-- gis/cifp_database.lua: X-Plane per-airport CIFP procedure parser

local M = {}

local procedure_legs = request("gis/procedure_legs.lua")

local airport_cache = {}

local ROW_SID = "SID"
local ROW_STAR = "STAR"
local ROW_APPCH = "APPCH"
local ROW_RWY = "RWY"
local ROW_PRDAT = "PRDAT"

local ROUTE_TYPE_RNAV = {
    ["4"] = true,
    ["5"] = true,
    ["6"] = true,
    R = true,
    Q = true,
}

local APPROACH_PREFIX_CLASS = {
    I = "ILS",
    J = "GLS",
    L = "LOC",
    D = "VOR/DME",
    S = "VOR/DME",
    V = "VOR",
    N = "NDB",
    B = "NDB",
    R = "RNAV",
    Q = "RNP",
}

local function trim(value)
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function upper(value)
    return string.upper(trim(value))
end

local function is_blank(value)
    return trim(value) == ""
end

local function split_csv(payload)
    local fields = {}
    payload = payload or ""
    for field in string.gmatch(payload .. ",", "([^,]*),") do
        fields[#fields + 1] = trim(field)
    end
    return fields
end

local function normalize_runway(value)
    local original = upper(value)
    if original == "" then
        return ""
    end
    local had_prefix = string.match(original, "^RUNWAY") or string.match(original, "^RWY") or string.match(original, "^RW")
    value = original:gsub("^RUNWAY", "")
    value = value:gsub("^RWY", "")
    value = value:gsub("^RW", "")
    value = value:gsub("%s+", "")
    if not had_prefix and not string.match(value, "^%d%d?[LRC]?$") then
        return ""
    end
    value = value:gsub("[^0-9LRC]", "")
    if value == "" then
        return ""
    end
    return "RW" .. value
end

local function normalize_ident(value)
    return upper(value):gsub("%s+", "")
end

-- Approach idents look like TYPE + RUNWAY + optional variant, for example:
--   I05, R23, I04LZ, I01-Z, D01RZ, D01LU, B26-Y, D03-2
-- Returns the prefix letter, the normalized runway (may be "") and the variant
-- multiple-indicator (may be ""). The variant is what distinguishes an ILS "Z"
-- from an ILS "Y" to the same runway.
local function parse_approach_ident(ident)
    ident = normalize_ident(ident)
    local prefix = string.sub(ident, 1, 1)
    local rest = string.sub(ident, 2)
    local runway, remainder = string.match(rest, "^(%d%d?[LRC]?)(.*)$")
    if not runway then
        return prefix, "", ""
    end
    local variant = (remainder or ""):gsub("^%-", "")
    return prefix, normalize_runway(runway), variant
end

local function runway_from_approach_ident(ident)
    local _, runway = parse_approach_ident(ident)
    return runway
end

local function parse_numeric(value)
    value = trim(value)
    if value == "" then
        return nil
    end
    return tonumber(value)
end

local function parse_tenths(value)
    value = trim(value)
    if value == "" then
        return nil
    end
    local sign = 1
    if string.sub(value, 1, 1) == "-" then
        sign = -1
        value = string.sub(value, 2)
    elseif string.sub(value, 1, 1) == "+" then
        value = string.sub(value, 2)
    end
    local num = tonumber(value)
    if not num then
        return nil
    end
    if #value >= 3 then
        return sign * num / 10
    end
    return sign * num
end

local function parse_altitude(value)
    value = upper(value)
    if value == "" then
        return nil
    end
    local fl = string.match(value, "^FL(%d+)$")
    if fl then
        return tonumber(fl) * 100
    end
    value = value:gsub("[^%+%-0-9]", "")
    if value == "" or value == "+" or value == "-" then
        return nil
    end
    return tonumber(value)
end

local function parse_coordinate(value)
    value = upper(value)
    local hemi, deg, min, sec, frac = string.match(value, "^([NS])(%d%d)(%d%d)(%d%d)(%d*)$")
    if not hemi then
        hemi, deg, min, sec, frac = string.match(value, "^([EW])(%d%d%d)(%d%d)(%d%d)(%d*)$")
    end
    if not hemi then
        return nil
    end

    local seconds = tonumber(sec) or 0
    if frac and frac ~= "" then
        seconds = seconds + tonumber("0." .. frac)
    end

    local coord = (tonumber(deg) or 0) + (tonumber(min) or 0) / 60 + seconds / 3600
    if hemi == "S" or hemi == "W" then
        coord = -coord
    end
    return coord
end

local function line_parts(line)
    local row_code, payload = string.match(line or "", "^%s*([A-Z0-9]+)%s*:%s*(.*)$")
    if not row_code then
        return nil, nil, nil
    end

    local before_semicolon, after_semicolon = string.match(payload, "^(.-);(.*)$")
    if before_semicolon then
        payload = before_semicolon
    else
        after_semicolon = ""
    end

    return row_code, split_csv(payload), trim(after_semicolon or "")
end

local function make_empty_airport(icao, source_path)
    return {
        icao = upper(icao),
        source_path = source_path,
        row_counts = {},
        runways = {},
        runway_order = {},
        prdat = {},
        procedures = {
            SID = {},
            STAR = {},
            APPCH = {},
        },
        procedure_order = {
            SID = {},
            STAR = {},
            APPCH = {},
        },
    }
end

local function add_row_count(airport, row_code)
    airport.row_counts[row_code] = (airport.row_counts[row_code] or 0) + 1
end

local function runway_matches(filter, candidate)
    filter = normalize_runway(filter)
    candidate = normalize_runway(candidate)
    return filter == "" or candidate == "" or filter == candidate
end

local function is_transition_key_runway(key)
    return normalize_runway(key) ~= ""
end

local function segment_sort(a, b)
    local seq_a = tonumber(a.sequence) or 0
    local seq_b = tonumber(b.sequence) or 0
    if seq_a ~= seq_b then
        return seq_a < seq_b
    end
    return (a.rawLine or "") < (b.rawLine or "")
end

local function sort_segments(procedure)
    for _, segment in pairs(procedure.segments or {}) do
        table.sort(segment.legs, segment_sort)
    end
    for _, segment in pairs(procedure.initialTransitions or {}) do
        table.sort(segment.legs, segment_sort)
    end
    table.sort(procedure.commonLegs or {}, segment_sort)
    table.sort(procedure.finalLegs or {}, segment_sort)
    table.sort(procedure.missedApproachLegs or {}, segment_sort)
    table.sort(procedure.allLegs or {}, segment_sort)
end

local function refresh_classification(procedure)
    local ident = upper(procedure.ident)
    local prefix = string.sub(ident, 1, 1)
    local classification = APPROACH_PREFIX_CLASS[prefix]
    local rnav = classification == "RNAV" or classification == "RNP"

    if string.find(ident, "RNAV", 1, true) or string.find(ident, "RNP", 1, true) or string.find(ident, "FMS", 1, true) then
        rnav = true
        classification = classification or "RNAV"
    end

    for route_type in pairs(procedure.routeTypes or {}) do
        if ROUTE_TYPE_RNAV[route_type] then
            rnav = true
            classification = classification or "RNAV"
        end
    end

    if not classification then
        if procedure.kind == "APPCH" then
            classification = "APPCH"
        elseif rnav then
            classification = "RNAV"
        else
            classification = "CONVENTIONAL"
        end
    end

    if procedure.kind == ROW_APPCH then
        local _, ident_runway, variant = parse_approach_ident(procedure.ident)
        procedure.approachSuffix = variant
        if ident_runway ~= "" then
            procedure.runways[ident_runway] = true
        end
    end

    procedure.isRNAV = rnav
    procedure.classification = classification
    procedure.retroScore = M.getRetroScore(procedure)
end

local function ensure_segment(procedure, key, kind)
    key = normalize_ident(key)
    if key == "" then
        key = "_COMMON"
    end

    procedure.segments[key] = procedure.segments[key] or {
        ident = key,
        kind = kind or (is_transition_key_runway(key) and "runway" or "transition"),
        legs = {},
    }
    return procedure.segments[key]
end

local function ensure_initial_transition(procedure, key)
    key = normalize_ident(key)
    if key == "" then
        key = "_COMMON"
    end
    procedure.initialTransitions[key] = procedure.initialTransitions[key] or {
        ident = key,
        kind = "transition",
        legs = {},
    }
    return procedure.initialTransitions[key]
end

local function ensure_procedure(airport, kind, ident)
    ident = normalize_ident(ident)
    if ident == "" then
        return nil
    end

    local procedures = airport.procedures[kind]
    local procedure = procedures[ident]
    if procedure then
        return procedure
    end

    procedure = {
        kind = kind,
        ident = ident,
        airport = airport.icao,
        segments = {},
        commonLegs = {},
        initialTransitions = {},
        finalLegs = {},
        missedApproachLegs = {},
        allLegs = {},
        routeTypes = {},
        runways = {},
        transitions = {},
        source_path = airport.source_path,
        classification = "CONVENTIONAL",
        isRNAV = false,
        retroScore = 0,
    }
    procedures[ident] = procedure
    airport.procedure_order[kind][#airport.procedure_order[kind] + 1] = ident
    return procedure
end

local function make_leg_record(row_code, fields, raw_line)
    local record = {
        rowType = row_code,
        sequence = parse_numeric(fields[1]),
        routeType = normalize_ident(fields[2]),
        procedureIdent = normalize_ident(fields[3]),
        transitionIdent = normalize_ident(fields[4]),
        runway = normalize_runway(fields[4]),
        fixIdent = normalize_ident(fields[5]),
        fixRegion = normalize_ident(fields[6]),
        fixSection = normalize_ident(fields[7]),
        fixSubsection = normalize_ident(fields[8]),
        waypointDescription = trim(fields[9]),
        turnDirection = normalize_ident(fields[10]),
        pathTerminator = normalize_ident(fields[12]),
        recommendedNavaidIdent = normalize_ident(fields[14]),
        recommendedNavaidRegion = normalize_ident(fields[15]),
        recommendedNavaidSection = normalize_ident(fields[16]),
        recommendedNavaidSubsection = normalize_ident(fields[17]),
        arcRadius = parse_tenths(fields[18]),
        theta = parse_tenths(fields[19]),
        rho = parse_tenths(fields[20]),
        course = parse_tenths(fields[21]),
        distance = parse_tenths(fields[22]),
        altitudeDescriptor = normalize_ident(fields[23]),
        altitude1Raw = trim(fields[24]),
        altitude2Raw = trim(fields[25]),
        altitude1 = parse_altitude(fields[24]),
        altitude2 = parse_altitude(fields[25]),
        transitionAltitude = parse_altitude(fields[26]),
        speedLimitDescriptor = normalize_ident(fields[27]),
        speedLimit = parse_numeric(fields[28]),
        verticalAngle = parse_tenths(fields[29]),
        centerFixIdent = normalize_ident(fields[30]),
        centerFixRegion = normalize_ident(fields[31]),
        centerFixSection = normalize_ident(fields[32]),
        centerFixSubsection = normalize_ident(fields[33]),
        rawFields = fields,
        rawLine = raw_line,
    }

    record.constraints = {
        altitudeDescriptor = record.altitudeDescriptor,
        altitude1Raw = record.altitude1Raw,
        altitude2Raw = record.altitude2Raw,
        altitude1 = record.altitude1,
        altitude2 = record.altitude2,
        transitionAltitude = record.transitionAltitude,
        speedLimitDescriptor = record.speedLimitDescriptor,
        speedLimit = record.speedLimit,
        verticalAngle = record.verticalAngle,
    }

    return record
end

local function add_runway(airport, fields, extra)
    local ident = normalize_runway(fields[1])
    if ident == "" then
        ident = normalize_ident(fields[1])
    end
    if ident == "" then
        return
    end

    local extra_fields = split_csv(extra)
    local runway = {
        ident = ident,
        rawIdent = trim(fields[1]),
        fields = fields,
        extra = extra_fields,
        latitude = parse_coordinate(extra_fields[1]),
        longitude = parse_coordinate(extra_fields[2]),
        elevation = parse_numeric(extra_fields[3]),
    }

    airport.runways[ident] = runway
    airport.runway_order[#airport.runway_order + 1] = ident
end

local function add_prdat(airport, fields)
    airport.prdat[#airport.prdat + 1] = {
        sequence = parse_numeric(fields[1]),
        ident = normalize_ident(fields[2]),
        fields = fields,
    }
end

local function add_sid_star_leg(airport, kind, fields, raw_line)
    local record = make_leg_record(kind, fields, raw_line)
    local procedure = ensure_procedure(airport, kind, record.procedureIdent)
    if not procedure then
        return
    end

    procedure.routeTypes[record.routeType] = true
    procedure.allLegs[#procedure.allLegs + 1] = record

    local key = record.transitionIdent
    if key == "" then
        procedure.commonLegs[#procedure.commonLegs + 1] = record
    else
        local normalized_runway = normalize_runway(key)
        local segment = ensure_segment(procedure, key, normalized_runway ~= "" and "runway" or "transition")
        segment.legs[#segment.legs + 1] = record
        if normalized_runway ~= "" then
            procedure.runways[normalized_runway] = true
            record.runway = normalized_runway
        else
            procedure.transitions[key] = true
        end
    end
end

local function app_leg_is_missed_trigger(record)
    if string.sub(record.fixIdent or "", 1, 2) == "RW" then
        return true
    end
    -- The missed-approach-point flag is the last column of the ARINC 424 waypoint
    -- description code. Fields are trimmed on parse, so anchor to the final
    -- character instead of searching anywhere (which false-triggers on a stray
    -- 'M' and prematurely dumps final-approach legs into the missed segment).
    return string.sub(upper(record.waypointDescription or ""), -1) == "M"
end

local function add_appch_leg(airport, fields, raw_line, state)
    local record = make_leg_record(ROW_APPCH, fields, raw_line)
    local procedure = ensure_procedure(airport, ROW_APPCH, record.procedureIdent)
    if not procedure then
        return
    end

    procedure.routeTypes[record.routeType] = true
    procedure.allLegs[#procedure.allLegs + 1] = record

    local ident_runway = runway_from_approach_ident(procedure.ident)
    if ident_runway ~= "" then
        procedure.runways[ident_runway] = true
        if record.runway == "" then
            record.runway = ident_runway
        end
    end
    if record.transitionIdent ~= "" then
        procedure.transitions[record.transitionIdent] = true
    end
    if record.runway ~= "" then
        procedure.runways[record.runway] = true
    end

    local app_key = airport.icao .. ":" .. procedure.ident
    state.app_missed_started[app_key] = state.app_missed_started[app_key] or false

    if record.routeType == "A" and record.transitionIdent ~= "" then
        local segment = ensure_initial_transition(procedure, record.transitionIdent)
        segment.legs[#segment.legs + 1] = record
        return
    end

    if state.app_missed_started[app_key] then
        procedure.missedApproachLegs[#procedure.missedApproachLegs + 1] = record
        return
    end

    procedure.finalLegs[#procedure.finalLegs + 1] = record
    if app_leg_is_missed_trigger(record) then
        state.app_missed_started[app_key] = true
    end
end

local function finalize_airport(airport)
    for _, kind in ipairs({ ROW_SID, ROW_STAR, ROW_APPCH }) do
        for _, procedure in pairs(airport.procedures[kind]) do
            sort_segments(procedure)
            refresh_classification(procedure)
        end
    end
end

local function parse_lines(lines, icao, source_path)
    local airport = make_empty_airport(icao, source_path)
    local state = {
        app_missed_started = {},
    }

    for _, line in ipairs(lines) do
        local row_code, fields, extra = line_parts(line)
        if row_code then
            add_row_count(airport, row_code)
            if row_code == ROW_RWY then
                add_runway(airport, fields, extra)
            elseif row_code == ROW_PRDAT then
                add_prdat(airport, fields)
            elseif row_code == ROW_SID then
                add_sid_star_leg(airport, ROW_SID, fields, line)
            elseif row_code == ROW_STAR then
                add_sid_star_leg(airport, ROW_STAR, fields, line)
            elseif row_code == ROW_APPCH then
                add_appch_leg(airport, fields, line, state)
            end
        end
    end

    finalize_airport(airport)
    return airport
end

local function read_lines(path)
    local file = io.open(path, "r")
    if not file then
        return nil
    end

    local lines = {}
    for line in file:lines() do
        lines[#lines + 1] = line
    end
    file:close()
    return lines
end

local function path_join(...)
    local parts = { ... }
    local out = ""
    for i = 1, #parts do
        local part = tostring(parts[i] or "")
        if part ~= "" then
            if out == "" then
                out = part
            else
                local last = string.sub(out, -1)
                if last ~= "/" and last ~= "\\" then
                    out = out .. "/"
                end
                out = out .. part:gsub("^[/\\]+", "")
            end
        end
    end
    return out
end

function M.getCandidatePaths(icao, opts)
    opts = opts or {}
    icao = upper(icao)
    local filename = icao .. ".dat"
    local root = opts.xplanePath or sasl.getXPlanePath()

    return {
        path_join(root, "Custom Data", "CIFP", filename),
        path_join(root, "Resources", "default data", "CIFP", filename),
    }
end

function M.loadAirportFromPath(path, icao)
    local lines = read_lines(path)
    if not lines then
        return nil, "unable to open " .. tostring(path)
    end
    return parse_lines(lines, icao or string.match(path, "([^/\\]+)%.dat$") or "", path)
end

function M.parseAirportLines(lines, icao, source_path)
    return parse_lines(lines or {}, icao or "", source_path or "memory")
end

function M.clearCache()
    airport_cache = {}
end

function M.loadAirport(icao, opts)
    opts = opts or {}
    icao = upper(icao)
    if icao == "" then
        return nil, "empty ICAO"
    end

    if not opts.reload and airport_cache[icao] then
        return airport_cache[icao]
    end

    local errors = {}
    for _, path in ipairs(M.getCandidatePaths(icao, opts)) do
        local airport, err = M.loadAirportFromPath(path, icao)
        if airport then
            airport_cache[icao] = airport
            return airport
        end
        errors[#errors + 1] = err
    end

    return nil, table.concat(errors, "; ")
end

function M.getRetroScore(procedure)
    if not procedure then
        return 0
    end
    local ident = upper(procedure.ident)
    local prefix = string.sub(ident, 1, 1)
    local score = 50

    if procedure.isRNAV then
        score = score - 40
    end
    if procedure.kind == ROW_APPCH then
        if prefix == "I" or prefix == "L" then
            score = score + 35
        elseif prefix == "D" or prefix == "V" then
            score = score + 30
        elseif prefix == "N" or prefix == "B" then
            score = score + 25
        elseif prefix == "R" or prefix == "Q" then
            score = score - 30
        end
    elseif not procedure.isRNAV then
        score = score + 15
    end

    return score
end

local function procedure_sort(a, b)
    -- retroScore is computed once during refresh_classification; fall back to a
    -- live computation only if a procedure was not fully finalized.
    local ar = a.retroScore or M.getRetroScore(a)
    local br = b.retroScore or M.getRetroScore(b)
    if ar ~= br then
        return ar > br
    end
    if (a.ident or "") ~= (b.ident or "") then
        return (a.ident or "") < (b.ident or "")
    end
    return (a.kind or "") < (b.kind or "")
end

function M.listProcedures(airport, kind, opts)
    opts = opts or {}
    if not airport or not airport.procedures then
        return {}
    end

    kind = kind == "APP" and ROW_APPCH or upper(kind)
    local result = {}
    local procedures = airport.procedures[kind] or {}
    for _, procedure in pairs(procedures) do
        if opts.includeRNAV or not procedure.isRNAV then
            if not opts.runway or opts.runway == "" then
                result[#result + 1] = procedure
            else
                local ok = false
                local normalized = normalize_runway(opts.runway)
                for runway in pairs(procedure.runways or {}) do
                    if runway_matches(normalized, runway) then
                        ok = true
                        break
                    end
                end
                if ok or next(procedure.runways or {}) == nil then
                    result[#result + 1] = procedure
                end
            end
        end
    end

    table.sort(result, procedure_sort)
    return result
end

function M.findProcedure(airport, kind, ident, opts)
    ident = normalize_ident(ident)
    if ident == "" then
        return nil
    end

    local list = M.listProcedures(airport, kind, opts)
    for _, procedure in ipairs(list) do
        if procedure.ident == ident then
            return procedure
        end
    end
    return nil
end

local function first_key(map)
    local keys = {}
    for key in pairs(map or {}) do
        if key ~= "_COMMON" then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    return keys[1]
end

function M.resolveSelection(airport, kind, token, opts)
    opts = opts or {}
    kind = kind == "APP" and ROW_APPCH or upper(kind)
    token = normalize_ident(token)
    local ident, transition = string.match(token, "^([^%.]+)%.(.+)$")
    ident = ident or token
    transition = transition and normalize_ident(transition) or nil

    local procedure = M.findProcedure(airport, kind, ident, opts)
    if not procedure then
        return nil, "procedure not found"
    end

    local runway = normalize_runway(opts.runway)
    local transition_runway = normalize_runway(transition)
    if transition_runway ~= "" then
        runway = transition_runway
        transition = nil
    end
    if runway == "" then
        runway = first_key(procedure.runways)
    end

    -- Default to a transition when the caller did not specify one. For approaches
    -- the transition segment carries the initial-approach path (DME arcs, IAF
    -- legs), so without it the built route would drop the arcs entirely.
    if not transition or transition == "" then
        transition = first_key(procedure.transitions)
    end

    return {
        airport = airport,
        airportIcao = airport.icao,
        kind = kind,
        procedure = procedure,
        ident = procedure.ident,
        transition = transition,
        runway = runway,
        includeRNAV = opts.includeRNAV == true,
    }
end

function M.matchBareToken(airports, token, opts)
    opts = opts or {}
    token = normalize_ident(token)
    if token == "" then
        return {}
    end

    local matches = {}
    for _, item in ipairs(airports or {}) do
        local airport = item.airport or item
        local kinds = item.kinds or { ROW_SID, ROW_STAR, ROW_APPCH }
        local runway = item.runway
        for _, kind in ipairs(kinds) do
            local procedure = M.findProcedure(airport, kind, token, {
                includeRNAV = opts.includeRNAV,
                runway = runway,
            })
            if procedure then
                matches[#matches + 1] = {
                    airport = airport,
                    kind = kind,
                    procedure = procedure,
                    ident = procedure.ident,
                    runway = normalize_runway(runway),
                    transition = first_key(procedure.transitions),
                    includeRNAV = opts.includeRNAV == true,
                }
            end
        end
    end

    table.sort(matches, function(a, b)
        return procedure_sort(a.procedure, b.procedure)
    end)
    return matches
end

function M.buildSelectionGeometry(selection, opts)
    return procedure_legs.buildSelection(selection, opts)
end

M.normalizeRunway = normalize_runway
M.normalizeIdent = normalize_ident
M.parseCoordinate = parse_coordinate
M.parseApproachIdent = parse_approach_ident

return M
