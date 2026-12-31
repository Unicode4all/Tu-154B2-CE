-- editor_tab_fpln.lua: Normal Flight Plan tab content
-- Uses property-based data binding for gui framework compatibility
-- Accesses globals: activeTab, status, normal_fpln, nvu_navplan, nvu_navplan_changed

defineProperty("contentHeight", 460)
defineProperty("headerHeight", 60)

local ROUTE_INPUT_HEIGHT = 20
local SUBTAB_HEIGHT = 28

-- Waypoint table columns, shared by the header (draw_fpln_table_header) and the rows
-- (editor_fpln_leg.lua), in row-local x from FPLN_TABLE_X0. DMS coordinates measure
-- ~62 px in DIN at row size, so lat/lon leave room for the type label and the delete column.
FPLN_TABLE_X0 = 6
FPLN_TABLE_HEADER_FONT_SIZE = 14
FPLN_TABLE_COLUMNS = {
    { id = "index",  w = 24,  label = "№",               align = TEXT_ALIGN_CENTER },
    { id = "name",   w = 82,  key = "fpln.label.wpt",   align = TEXT_ALIGN_LEFT },
    { id = "lat",    w = 100, key = "fpln.label.lat",   align = TEXT_ALIGN_LEFT },
    { id = "lon",    w = 102, key = "fpln.label.lon",   align = TEXT_ALIGN_LEFT },
    { id = "type",   w = 46,  key = "fpln.label.type",  align = TEXT_ALIGN_CENTER },
    { id = "delete", w = 24 },
}

--- Row-local x and width of a waypoint table column.
function fplnTableColumn(id)
    local x = FPLN_TABLE_X0
    for _, col in ipairs(FPLN_TABLE_COLUMNS) do
        if col.id == id then
            return x, col.w
        end
        x = x + col.w
    end
    error("unknown FPLN table column " .. tostring(id))
end

local LEG_LIST_TOP
local LEG_LIST_BOTTOM
local LEG_CLIP_X
local LEG_CLIP_W
local getMaxVisibleWaypoints
local scrollbarState = gui_scrollbar_state()
local activeProcedureSlot = "sid"
local procedure_list_mode = "procedure"
local activeRunwaySide = "dep"
local procedure_scroll_offset = 0
local PROCEDURE_LIST_TOP
local PROCEDURE_LIST_BOTTOM
local PROCEDURE_LIST_ROW_HEIGHT
local PROCEDURE_LIST_MAX_VISIBLE = 1
local PROCEDURE_MINIMAP_X
local PROCEDURE_MINIMAP_W
local PROCEDURE_MINIMAP_H
local PROC_MINIMAP_GAP

-- Create properties for FPLN tab fields
fplnProps = {
    routeString = createProperty(""),
    cruiseAlt = createProperty(""),
    useDms = createProperty(true),
    depAirport = createProperty(""),
    depRunway = createProperty(""),
    arrAirport = createProperty(""),
    arrRunway = createProperty(""),
    includeRNAV = createProperty(false),
    -- Read-only display values
    initMagvar = createProperty(""),
    fork = createProperty(""),
}
function switchFplnSubTab(subTab)
    if subTab ~= "procedures" then
        subTab = "route"
    end
    sasl.logInfo("FPLN: switchFplnSubTab called with: " .. tostring(subTab))
    sasl.logInfo("FPLN: fpln_subtab BEFORE: " .. tostring(getFplnSubtab()))
    setFplnSubtab(subTab)
    sasl.logInfo("FPLN: fpln_subtab AFTER: " .. tostring(getFplnSubtab()))
end

-- FMS filename (without extension)
fms_filename = ""
fms_browse_path = ""

-- Conversion constants
local FT_TO_M = 0.3048
local M_TO_FT = 3.28084
local gis = request("gis/init.lua")
local AutoProcedures = request("main_panel/nvu/fpln_auto_procedures.lua")
local AtisRunways = request("main_panel/nvu/fpln_atis_runways.lua")
local geodesic = request("gis/geodesic.lua")
local airdrome_planner = request("main_panel/nvu/airdrome_planner.lua")
local apt_dat = require("apt_dat")
local zulu_time_sec = globalPropertyf("sim/time/zulu_time_sec")

local function formatCruiseAltMeters(alt_ft)
    if not alt_ft then return "" end
    local alt_m = alt_ft * FT_TO_M
    return string.format("%.0f", alt_m)
end

local function parseCruiseAltInput(input)
    if not input or input == "" then return nil end
    input = string.match(input, "^%s*(.-)%s*$") or ""
    if input == "" then return nil end
    local fl = string.match(input, "^[Ff][Ll](%d+)$")
    if fl then return tonumber(fl) * 100 end
    local ft_val = string.match(input, "^(%d+)[Ff][Tt]$")
    if ft_val then return tonumber(ft_val) end
    local num = tonumber(input)
    if num then return math.floor(num * M_TO_FT + 0.5) end
    return nil
end

-- Coordinate display format (global for leg component)
function decimalToDMS(decimal, isLat)
    if decimal == nil then return "" end
    local direction
    if isLat then
        direction = decimal >= 0 and "N" or "S"
    else
        direction = decimal >= 0 and "E" or "W"
    end
    decimal = math.abs(decimal)
    local degrees = math.floor(decimal)
    local minutesDecimal = (decimal - degrees) * 60
    local minutes = math.floor(minutesDecimal)
    local seconds = (minutesDecimal - minutes) * 60
    if isLat then
        return string.format("%02d°%02d'%04.1f\"%s", degrees, minutes, seconds, direction)
    else
        return string.format("%03d°%02d'%04.1f\"%s", degrees, minutes, seconds, direction)
    end
end

function dmsTODecimal(dmsStr)
    if dmsStr == nil or dmsStr == "" then return nil end
    local deg, min, sec, dir = string.match(dmsStr, "(%d+)°(%d+)'([%d%.]+)\"([NSEW])")
    if deg and min and sec and dir then
        local decimal = tonumber(deg) + tonumber(min) / 60 + tonumber(sec) / 3600
        if dir == "S" or dir == "W" then
            decimal = -decimal
        end
        return decimal
    end
    local num = tonumber(dmsStr)
    if num then return num end
    return nil
end

function truncateCoord(value, decimals)
    if value == nil then return nil end
    local mult = 10 ^ (decimals or 4)
    return math.floor(value * mult) / mult
end

local function isVisible()
    return activeTab == "map"
end

local function isRouteVisible()
    return activeTab == "map" and getFplnSubtab and getFplnSubtab() == "route"
end

local function isProceduresVisible()
    return activeTab == "map" and getFplnSubtab and getFplnSubtab() == "procedures"
end

-- Procedure selector toggles: blue "selected" tint when active, neutral otherwise.
local function fpln_tab_button_color(is_active)
    if is_active then
        return gui_efbButtonColor("secondary")
    end
    return nil
end


local getMaxVisibleWaypoints

local function getXPlaneRoot()
    local aircraftPath = sasl.getAircraftPath()
    return aircraftPath .. "/../../"
end

local function getDefaultFMSPath()
    return getXPlaneRoot() .. "Output/FMS plans"
end

local syncFromFpln
local prev_waypoints_hash = ""

local function setNVUInitPosFromCoords(lat, lon, source)
    lat = tonumber(lat)
    lon = tonumber(lon)
    if lat == nil or lon == nil then
        return false
    end

    nvu_navplan.init_pos = { lat, lon }
    set(nvu_navplan_changed, 1)
    sasl.logDebug(string.format("FPLN: NVU init_pos set from %s %.6f, %.6f", tostring(source or "route"), lat, lon))
    return true
end

local function setNVUInitPosFromAirport(icao)
    icao = string.upper(string.match(tostring(icao or ""), "^%s*(.-)%s*$") or "")
    if icao == "" then
        return false
    end

    local ref = findNavAid(nil, icao, nil, nil, nil, NAV_AIRPORT)
    if ref == NAV_NOT_FOUND then
        return false
    end

    local _, lat, lon = getNavAidInfo(ref)
    return setNVUInitPosFromCoords(lat, lon, "departure airport " .. icao)
end

local function setNVUInitPosFromFirstWaypoint(source)
    local first = normal_fpln and normal_fpln.waypoints and normal_fpln.waypoints[1] or nil
    if type(first) ~= "table" then
        return false
    end
    return setNVUInitPosFromCoords(first.lat, first.lon, source or ("first waypoint " .. tostring(first.name or "")))
end

local function trim_upper(value)
    return string.upper(string.match(tostring(value or ""), "^%s*(.-)%s*$") or "")
end

local function ensureProcedureState()
    normal_fpln.procedureContext = normal_fpln.procedureContext or {
        depAirport = "",
        depRunway = "",
        arrAirport = "",
        arrRunway = "",
    }
    normal_fpln.procedures = normal_fpln.procedures or {
        includeRNAV = false,
        sid = nil,
        star = nil,
        approach = nil,
    }
    if normal_fpln.procedures.includeRNAV == nil then
        normal_fpln.procedures.includeRNAV = false
    end
    if fplnProps and fplnProps.includeRNAV then
        normal_fpln.procedures.includeRNAV = get(fplnProps.includeRNAV) == true
    end
    normal_fpln.procedureRoute = normal_fpln.procedureRoute or {
        legs = {},
        missedApproach = {},
        selections = {},
    }
end

local function isAirportIdent(value)
    value = trim_upper(value)
    return string.match(value, "^%u%u%u%u$") ~= nil
end

local normalizeRunway

local function parseAirportRunwayToken(value)
    value = trim_upper(value)
    local airport, runway = string.match(value, "^(%u%u%u%u)/(.+)$")
    if not airport then
        return nil, nil
    end
    runway = normalizeRunway(runway)
    if runway == "" then
        return nil, nil
    end
    return airport, runway
end

normalizeRunway = function(value)
    if gis and gis.cifp_database and gis.cifp_database.normalizeRunway then
        return gis.cifp_database.normalizeRunway(value)
    end
    local original = trim_upper(value)
    local had_prefix = string.match(original, "^RUNWAY") or string.match(original, "^RWY") or string.match(original, "^RW")
    value = original:gsub("^RUNWAY", ""):gsub("^RWY", ""):gsub("^RW", ""):gsub("%s+", "")
    if not had_prefix and not string.match(value, "^%d%d?[LRC]?$") then
        return ""
    end
    value = value:gsub("[^0-9LRC]", "")
    return value ~= "" and ("RW" .. value) or ""
end

local ils_category_by_airport_runway

local function navdataCandidates()
    local root = getXPlaneRoot()
    return {
        root .. "Resources/default data/earth_nav.dat",
        root .. "Custom Data/earth_nav.dat",
    }
end

local function fileExists(path)
    local file = io.open(path, "rb")
    if not file then
        return false
    end
    file:close()
    return true
end

local function splitWhitespace(line)
    local fields = {}
    for field in string.gmatch(line or "", "%S+") do
        fields[#fields + 1] = field
    end
    return fields
end

local function loadIlsCategoriesFromNavdata(path, target)
    local file = io.open(path, "r")
    if not file then
        return
    end

    for line in file:lines() do
        if string.match(line, "^%s*4%s") then
            local fields = splitWhitespace(line)
            local airport = trim_upper(fields[9])
            local runway = normalizeRunway(fields[11])
            local category = string.match(line, "ILS%-cat%-([IVX]+)")
            if airport ~= "" and runway ~= "" and category then
                target[airport] = target[airport] or {}
                target[airport][runway] = "CAT " .. category
            end
        end
    end

    file:close()
end

local function ensureIlsCategoryCache()
    if ils_category_by_airport_runway then
        return
    end

    ils_category_by_airport_runway = {}
    for _, path in ipairs(navdataCandidates()) do
        if fileExists(path) then
            loadIlsCategoriesFromNavdata(path, ils_category_by_airport_runway)
        end
    end
end

local function ilsCategoryForRunway(airport, runway)
    airport = trim_upper(airport)
    runway = normalizeRunway(runway)
    if airport == "" or runway == "" then
        return nil
    end

    ensureIlsCategoryCache()
    local airport_categories = ils_category_by_airport_runway[airport]
    return airport_categories and airport_categories[runway] or nil
end

local function getProcedureAirport(icao)
    icao = trim_upper(icao)
    if icao == "" then
        return nil
    end

    -- gis.loadCIFPAirport already caches parsed airports internally, so no
    -- second editor-side cache is needed (and a second one would never be
    -- invalidated if the GIS cache is cleared).
    local airport, err = gis.loadCIFPAirport(icao)
    if airport then
        return airport
    end
    sasl.logDebug("FPLN: no CIFP procedures for " .. icao .. ": " .. tostring(err))
    return nil
end

local function procedureLabel(selection, emptyText)
    if selection and selection.ident and selection.ident ~= "" then
        local label = selection.ident
        if selection.transition and selection.transition ~= "" then
            label = label .. "." .. selection.transition
        end
        if #label > 9 then
            label = selection.ident
        end
        if #label > 9 then
            label = string.sub(label, 1, 9)
        end
        return label
    end
    return emptyText
end

local function updateProcedureProperties()
    ensureProcedureState()
    local ctx = normal_fpln.procedureContext
    set(fplnProps.depAirport, ctx.depAirport or "")
    set(fplnProps.depRunway, ctx.depRunway or "")
    set(fplnProps.arrAirport, ctx.arrAirport or "")
    set(fplnProps.arrRunway, ctx.arrRunway or "")
    set(fplnProps.includeRNAV, normal_fpln.procedures.includeRNAV == true)
end

local function rebuildProcedureRoute()
    ensureProcedureState()
    normal_fpln.procedureRoute = gis.buildProcedureRoute(normal_fpln, {})
    _G.NVU_SHARED.normal_fpln = normal_fpln
    set(nvu_navplan_changed, 1)
    updateProcedureProperties()
end

local function firstLastAirportFromWaypoints()
    local first, last
    local waypoints = normal_fpln and normal_fpln.waypoints or {}
    for _, wp in ipairs(waypoints) do
        if wp and wp.name and (wp.wpType == NAV_AIRPORT or isAirportIdent(wp.name)) then
            first = first or trim_upper(wp.name)
            last = trim_upper(wp.name)
        end
    end
    return first, last
end

local function inferProcedureContextFromWaypoints()
    ensureProcedureState()
    local dep, arr = firstLastAirportFromWaypoints()
    local ctx = normal_fpln.procedureContext
    if (ctx.depAirport or "") == "" and dep then
        ctx.depAirport = dep
    end
    if (ctx.arrAirport or "") == "" and arr and arr ~= dep then
        ctx.arrAirport = arr
    end
    updateProcedureProperties()
end

local function inferProcedureContextFromTokens(tokens)
    ensureProcedureState()
    local candidates = {}
    for _, token in ipairs(tokens or {}) do
        local upper_token = trim_upper(token)
        local airport, runway = parseAirportRunwayToken(upper_token)
        if airport then
            candidates[#candidates + 1] = { airport = airport, runway = runway }
        elseif isAirportIdent(upper_token) then
            candidates[#candidates + 1] = { airport = upper_token }
        end
    end
    local ctx = normal_fpln.procedureContext
    local dep = candidates[1]
    local arr = candidates[#candidates]
    if dep then
        ctx.depAirport = dep.airport
        ctx.depRunway = dep.runway or ""
    end
    if arr and arr ~= dep and arr.airport ~= dep.airport then
        ctx.arrAirport = arr.airport
        ctx.arrRunway = arr.runway or ""
    end
    updateProcedureProperties()
end

local function clearProcedureIfContextChanged()
    ensureProcedureState()
    local ctx = normal_fpln.procedureContext
    local proc = normal_fpln.procedures
    if proc.sid and proc.sid.airportIcao ~= ctx.depAirport then
        proc.sid = nil
    end
    if proc.star and proc.star.airportIcao ~= ctx.arrAirport then
        proc.star = nil
    end
    if proc.approach and proc.approach.airportIcao ~= ctx.arrAirport then
        proc.approach = nil
    end
end

local PROCEDURE_SLOTS = {
    sid = { kind = "SID", airport = "depAirport", runway = "depRunway", empty = "SID" },
    star = { kind = "STAR", airport = "arrAirport", runway = "arrRunway", empty = "STAR" },
    approach = { kind = "APPCH", airport = "arrAirport", runway = "arrRunway", empty = "APP" },
}

local function setProcedureSelection(slot, selection, status_key)
    ensureProcedureState()
    normal_fpln.procedures[slot] = selection
    rebuildProcedureRoute()
    if selection and status_key then
        setStatusLine(t(status_key, { ident = selection.ident or "" }))
    end
end

local function resolveProcedure(slot, token)
    ensureProcedureState()
    local cfg = PROCEDURE_SLOTS[slot]
    local ctx = normal_fpln.procedureContext
    local icao = trim_upper(ctx[cfg.airport])
    if icao == "" then
        return nil, "missing_airport"
    end
    local airport = getProcedureAirport(icao)
    if not airport then
        return nil, "missing_cifp"
    end
    local selected, err = gis.resolveCIFPSelection(airport, cfg.kind, token, {
        includeRNAV = normal_fpln.procedures.includeRNAV,
        runway = ctx[cfg.runway],
    })
    if not selected and not normal_fpln.procedures.includeRNAV then
        selected, err = gis.resolveCIFPSelection(airport, cfg.kind, token, {
            includeRNAV = true,
            runway = ctx[cfg.runway],
        })
    end
    return selected, err
end

local function activeProcedureConfig()
    return PROCEDURE_SLOTS[activeProcedureSlot] or PROCEDURE_SLOTS.sid
end

local function runwayDisplay(runway)
    runway = normalizeRunway(runway)
    if runway == "" then
        return ""
    end
    return string.gsub(runway, "^RW", "")
end

local function procedureIdentRunway(procedure)
    local from_ident = string.match(tostring(procedure and procedure.ident or ""), "%d%d?[LRC]?$")
    return normalizeRunway(from_ident)
end

local function procedureSupportsRunway(selection, runway)
    if not selection or not selection.procedure then
        return true
    end

    runway = normalizeRunway(runway)
    if runway == "" then
        return true
    end

    local procedure = selection.procedure
    for procedure_runway in pairs(procedure.runways or {}) do
        if normalizeRunway(procedure_runway) == runway then
            return true
        end
    end

    local ident_runway = procedureIdentRunway(procedure)
    return ident_runway == "" or ident_runway == runway
end

local function clearProcedureIfRunwayChanged()
    ensureProcedureState()
    local ctx = normal_fpln.procedureContext
    local proc = normal_fpln.procedures
    if proc.sid and not procedureSupportsRunway(proc.sid, ctx.depRunway) then
        proc.sid = nil
    elseif proc.sid then
        proc.sid.runway = ctx.depRunway
    end
    if proc.star and not procedureSupportsRunway(proc.star, ctx.arrRunway) then
        proc.star = nil
    elseif proc.star then
        proc.star.runway = ctx.arrRunway
    end
    if proc.approach and not procedureSupportsRunway(proc.approach, ctx.arrRunway) then
        proc.approach = nil
    elseif proc.approach then
        proc.approach.runway = ctx.arrRunway
    end
end

local function getProcedureList(slot)
    ensureProcedureState()
    slot = slot or activeProcedureSlot
    local cfg = PROCEDURE_SLOTS[slot]
    local ctx = normal_fpln.procedureContext
    if not cfg then
        return {}, nil, "missing_slot"
    end

    local icao = trim_upper(ctx[cfg.airport])
    if icao == "" then
        return {}, nil, "missing_airport"
    end

    local airport = getProcedureAirport(icao)
    if not airport then
        return {}, icao, "missing_cifp"
    end

    return gis.listCIFPProcedures(airport, cfg.kind, {
        includeRNAV = normal_fpln.procedures.includeRNAV,
        runway = ctx[cfg.runway],
    }), icao, nil
end

local RUNWAY_SIDES = {
    dep = { airport = "depAirport", runway = "depRunway", kinds = { "SID" }, empty = "DEP" },
    arr = { airport = "arrAirport", runway = "arrRunway", kinds = { "STAR", "APPCH" }, empty = "ARR" },
}

local function activeRunwayConfig()
    return RUNWAY_SIDES[activeRunwaySide] or RUNWAY_SIDES.dep
end

function getFplnProcedureMinimapContext()
    ensureProcedureState()
    local ctx = normal_fpln.procedureContext or {}
    local cfg = procedure_list_mode == "runway" and activeRunwayConfig() or activeProcedureConfig()
    local slot = activeProcedureSlot
    local side = activeRunwaySide
    local airport = trim_upper(ctx[cfg.airport])
    local selection = nil
    if procedure_list_mode ~= "runway" and normal_fpln.procedures then
        selection = normal_fpln.procedures[slot]
    elseif normal_fpln.procedures then
        selection = side == "dep" and normal_fpln.procedures.sid or
            (normal_fpln.procedures.approach or normal_fpln.procedures.star)
    end

    return {
        mode = procedure_list_mode,
        slot = slot,
        side = side,
        airport = airport,
        runway = ctx[cfg.runway],
        selection = selection,
    }
end

local function getRunwayList(side)
    ensureProcedureState()
    side = side or activeRunwaySide
    local cfg = RUNWAY_SIDES[side]
    local ctx = normal_fpln.procedureContext
    if not cfg then
        return {}, nil, "missing_side"
    end

    local icao = trim_upper(ctx[cfg.airport])
    if icao == "" then
        return {}, nil, "missing_airport"
    end

    local airport = getProcedureAirport(icao)
    if not airport then
        return {}, icao, "missing_cifp"
    end

    local seen = {}
    local rows = {}
    local procedures = {}
    for _, kind in ipairs(cfg.kinds) do
        local list = gis.listCIFPProcedures(airport, kind, {
            includeRNAV = normal_fpln.procedures.includeRNAV,
        })
        for _, procedure in ipairs(list) do
            procedures[#procedures + 1] = procedure
        end
    end

    for _, procedure in ipairs(procedures) do
        local added = false
        for runway in pairs(procedure.runways or {}) do
            runway = normalizeRunway(runway)
            if runway ~= "" and not seen[runway] then
                seen[runway] = true
                rows[#rows + 1] = { rowType = "runway", runway = runway }
                added = true
            end
        end
        if not added then
            local runway = procedureIdentRunway(procedure)
            if runway ~= "" and not seen[runway] then
                seen[runway] = true
                rows[#rows + 1] = { rowType = "runway", runway = runway }
            end
        end
    end

    table.sort(rows, function(a, b)
        return runwayDisplay(a.runway) < runwayDisplay(b.runway)
    end)
    table.insert(rows, 1, { rowType = "runway", runway = "", clear = true })
    return rows, icao, nil
end

local function getTransitionList(slot)
    ensureProcedureState()
    slot = slot or activeProcedureSlot
    local cfg = PROCEDURE_SLOTS[slot]
    if not cfg then
        return {}, nil, "missing_slot"
    end
    local ctx = normal_fpln.procedureContext
    local icao = trim_upper(ctx[cfg.airport])
    if icao == "" then
        return {}, nil, "missing_airport"
    end

    local selection = normal_fpln.procedures and normal_fpln.procedures[slot]
    if not selection or not selection.procedure then
        return {}, icao, "missing_procedure"
    end

    local transitions = {}
    for transition in pairs(selection.procedure.transitions or {}) do
        transitions[#transitions + 1] = transition
    end
    table.sort(transitions)

    local rows = { { rowType = "transition", procedure = selection.procedure, transition = "", clear = true } }
    for _, transition in ipairs(transitions) do
        rows[#rows + 1] = { rowType = "transition", procedure = selection.procedure, transition = transition }
    end
    return rows, icao, nil
end

local function getProcedureRows(slot)
    ensureProcedureState()
    slot = slot or activeProcedureSlot
    if procedure_list_mode == "runway" then
        local rows, icao, err = getRunwayList(activeRunwaySide)
        return rows, icao, err, "runway"
    elseif procedure_list_mode == "transition" then
        local rows, icao, err = getTransitionList(slot)
        return rows, icao, err, "transition"
    end

    local list, icao, err = getProcedureList(slot)
    local rows = {}
    for _, procedure in ipairs(list) do
        rows[#rows + 1] = { rowType = "procedure", procedure = procedure }
    end
    return rows, icao, err, "procedure"
end

local function clampProcedureScroll()
    local rows = getProcedureRows(activeProcedureSlot)
    local maxScroll = math.max(0, #rows - PROCEDURE_LIST_MAX_VISIBLE)
    procedure_scroll_offset = math.max(0, math.min(procedure_scroll_offset, maxScroll))
end

local function setActiveProcedureSlot(slot)
    if not PROCEDURE_SLOTS[slot] then
        return
    end
    ensureProcedureState()
    inferProcedureContextFromWaypoints()
    activeProcedureSlot = slot
    procedure_list_mode = "procedure"
    procedure_scroll_offset = 0

    local rows, icao, err, mode = getProcedureRows(slot)
    if err == "missing_airport" then
        setStatusLine(t("fpln.msg.proc_airport_required"))
    elseif err == "missing_cifp" then
        setStatusLine(t("fpln.msg.proc_no_cifp", { airport = icao or "" }))
    elseif #rows == 0 then
        setStatusLine(t("fpln.msg.proc_none", { airport = icao or "" }))
    end
end

local function setActiveRunwaySelector(side)
    if not RUNWAY_SIDES[side] then
        return
    end
    ensureProcedureState()
    inferProcedureContextFromWaypoints()
    activeRunwaySide = side
    procedure_list_mode = "runway"
    procedure_scroll_offset = 0

    local rows, icao, err = getRunwayList(side)
    if err == "missing_airport" then
        setStatusLine(t("fpln.msg.proc_airport_required"))
    elseif err == "missing_cifp" then
        setStatusLine(t("fpln.msg.proc_no_cifp", { airport = icao or "" }))
    elseif #rows == 0 then
        setStatusLine(t("fpln.proc.empty_runway_list", { airport = icao or "" }))
    end
end

local function setActiveTransitionSelector(slot)
    slot = slot or activeProcedureSlot
    if not PROCEDURE_SLOTS[slot] then
        return
    end
    ensureProcedureState()
    activeProcedureSlot = slot
    procedure_list_mode = "transition"
    procedure_scroll_offset = 0

    local _, icao, err = getTransitionList(slot)
    if err == "missing_airport" then
        setStatusLine(t("fpln.msg.proc_airport_required"))
    elseif err == "missing_procedure" then
        setStatusLine(t("fpln.msg.proc_select_first"))
    end
end

local function procedureRowLabel(procedure, row_transition)
    if not procedure then
        return ""
    end

    local function sorted_runways(procedure)
        local cfg = activeProcedureConfig()
        local ctx = normal_fpln.procedureContext or {}
        local filtered = runwayDisplay(ctx[cfg.runway])
        if filtered ~= "" then
            return { filtered }
        end

        local runways = {}
        for runway in pairs(procedure.runways or {}) do
            local label = runwayDisplay(runway)
            if label ~= "" then
                runways[#runways + 1] = label
            end
        end
        table.sort(runways)

        if #runways == 0 then
            local label = runwayDisplay(procedureIdentRunway(procedure))
            if label ~= "" then
                runways[1] = label
            end
        end
        return runways
    end

    local function runway_suffix(procedure)
        local runways = sorted_runways(procedure)
        if #runways == 0 then
            return ""
        end
        return "RWY " .. table.concat(runways, "/")
    end

    if procedure.kind == "APPCH" then
        local class = procedure.classification or "APPCH"
        local parts = {}
        if class == "ILS" then
            parts[#parts + 1] = "ILS"
            local ctx = normal_fpln.procedureContext or {}
            local categories = {}
            local seen_categories = {}
            for _, runway in ipairs(sorted_runways(procedure)) do
                local category = ilsCategoryForRunway(ctx.arrAirport, runway)
                if category and not seen_categories[category] then
                    seen_categories[category] = true
                    categories[#categories + 1] = category
                end
            end
            table.sort(categories)
            if #categories > 0 then
                parts[#parts + 1] = table.concat(categories, "/")
            end
        elseif class ~= "" and class ~= "APPCH" then
            parts[#parts + 1] = class
        else
            parts[#parts + 1] = tostring(procedure.ident or "")
        end

        local runway = runway_suffix(procedure)
        local variant = procedure.approachSuffix or ""
        if runway ~= "" then
            if variant ~= "" then
                runway = runway .. " " .. variant
            end
            parts[#parts + 1] = runway
        elseif variant ~= "" then
            parts[#parts + 1] = variant
        end
        if row_transition and row_transition ~= "" then
            parts[#parts + 1] = row_transition
        end
        return table.concat(parts, ". ")
    end

    local tags = {}
    if procedure.isRNAV then
        tags[#tags + 1] = "RNAV"
    end
    local runways = runway_suffix(procedure)
    if runways ~= "" then
        tags[#tags + 1] = runways
    end
    if row_transition and row_transition ~= "" then
        tags[#tags + 1] = "TRANS " .. tostring(row_transition)
    else
        local transitions = {}
        for transition in pairs(procedure.transitions or {}) do
            transitions[#transitions + 1] = transition
        end
        table.sort(transitions)
        if #transitions > 0 then
            tags[#tags + 1] = "TRANS " .. table.concat(transitions, "/")
        end
    end
    local suffix = #tags > 0 and ("  " .. table.concat(tags, "  ")) or ""
    return tostring(procedure.ident or "") .. suffix
end

local function runwayRowLabel(row)
    if row and row.clear then
        return "ALL RWY"
    end

    local runway = runwayDisplay(row and row.runway)
    if runway == "" then
        return ""
    end

    local label = "RWY " .. runway
    if activeProcedureSlot == "approach" then
        local ctx = normal_fpln.procedureContext or {}
        local category = ilsCategoryForRunway(ctx.arrAirport, row.runway)
        if category then
            label = label .. "  " .. category
        end
    end
    return label
end

local function transitionRowLabel(row)
    if not row or row.clear then
        return t("fpln.proc.no_transition")
    end
    return tostring(row.transition or "")
end

local function transitionButtonLabel()
    local sel = normal_fpln.procedures and normal_fpln.procedures[activeProcedureSlot]
    local tr = sel and sel.transition
    if tr and tr ~= "" then
        return "TR " .. tr
    end
    return t("fpln.label.trans")
end

local function setRunwaySelection(side, runway)
    ensureProcedureState()
    local cfg = RUNWAY_SIDES[side]
    if not cfg then
        return
    end

    local ctx = normal_fpln.procedureContext
    ctx[cfg.runway] = normalizeRunway(runway)
    set(fplnProps[cfg.runway], ctx[cfg.runway])
    procedure_list_mode = "procedure"
    clearProcedureIfRunwayChanged()
    rebuildProcedureRoute()
    procedure_scroll_offset = 0
    local runway_label = runwayDisplay(ctx[cfg.runway])
    setStatusLine(t("fpln.msg.proc_runway_selected", { runway = runway_label ~= "" and runway_label or "ALL" }))
end

local function selectProcedureListRow(visible_index)
    local rows = getProcedureRows(activeProcedureSlot)
    local row = rows[procedure_scroll_offset + visible_index]
    if not row then
        return
    end

    if row.rowType == "runway" then
        setRunwaySelection(activeRunwaySide, row.runway)
        return
    end

    if row.rowType == "transition" then
        local current = normal_fpln.procedures and normal_fpln.procedures[activeProcedureSlot]
        if not current or not current.procedure then
            return
        end
        local token = current.ident
        if row.transition and row.transition ~= "" then
            token = token .. "." .. row.transition
        end
        local selected, err = resolveProcedure(activeProcedureSlot, token)
        if not selected then
            sasl.logDebug("FPLN: transition selection failed: " .. tostring(err))
            return
        end
        -- Honour an explicit "no transition" pick (final-only) instead of letting
        -- resolveSelection re-apply the default first transition.
        selected.transition = (row.transition ~= "" and row.transition) or nil
        setProcedureSelection(activeProcedureSlot, selected, "fpln.msg.proc_selected")
        clampProcedureScroll()
        return
    end

    local procedure = row.procedure
    local token = procedure.ident
    if row.transition and row.transition ~= "" then
        token = token .. "." .. row.transition
    end

    local selected, err = resolveProcedure(activeProcedureSlot, token)
    if not selected then
        sasl.logDebug("FPLN: procedure list selection failed: " .. tostring(err))
        return
    end
    setProcedureSelection(activeProcedureSlot, selected, "fpln.msg.proc_selected")
    clampProcedureScroll()
end

local function cycleProcedure(slot)
    ensureProcedureState()
    inferProcedureContextFromWaypoints()
    local cfg = PROCEDURE_SLOTS[slot]
    local ctx = normal_fpln.procedureContext
    local icao = trim_upper(ctx[cfg.airport])
    if icao == "" then
        setStatusLine(t("fpln.msg.proc_airport_required"))
        return
    end

    local airport = getProcedureAirport(icao)
    if not airport then
        setStatusLine(t("fpln.msg.proc_no_cifp", { airport = icao }))
        return
    end

    local list = gis.listCIFPProcedures(airport, cfg.kind, {
        includeRNAV = normal_fpln.procedures.includeRNAV,
        runway = ctx[cfg.runway],
    })
    if #list == 0 then
        setStatusLine(t("fpln.msg.proc_none", { airport = icao }))
        return
    end

    local current = normal_fpln.procedures[slot]
    local index = 0
    if current then
        for i, procedure in ipairs(list) do
            if procedure.ident == current.ident then
                index = i
                break
            end
        end
    end
    index = (index % #list) + 1

    local selected = gis.resolveCIFPSelection(airport, cfg.kind, list[index].ident, {
        includeRNAV = normal_fpln.procedures.includeRNAV,
        runway = ctx[cfg.runway],
    })
    setProcedureSelection(slot, selected, "fpln.msg.proc_selected")
end

local function applyProcedureContext()
    ensureProcedureState()
    local ctx = normal_fpln.procedureContext
    ctx.depAirport = trim_upper(get(fplnProps.depAirport))
    ctx.depRunway = normalizeRunway(get(fplnProps.depRunway))
    ctx.arrAirport = trim_upper(get(fplnProps.arrAirport))
    ctx.arrRunway = normalizeRunway(get(fplnProps.arrRunway))
    normal_fpln.procedures.includeRNAV = get(fplnProps.includeRNAV) == true
    clearProcedureIfContextChanged()
    clearProcedureIfRunwayChanged()
    rebuildProcedureRoute()
    procedure_scroll_offset = 0
end

local function applyExplicitProcedureToken(slot, token)
    local selected, err = resolveProcedure(slot, token)
    if not selected then
        sasl.logDebug("FPLN: procedure token " .. tostring(token) .. " not resolved: " .. tostring(err))
        return false
    end
    setProcedureSelection(slot, selected)
    return true
end

local function applyRunwayToken(token, lastSlot)
    ensureProcedureState()
    local ctx = normal_fpln.procedureContext
    local runway = normalizeRunway(token)
    if runway == "" then
        return false
    end
    if lastSlot == "star" or lastSlot == "approach" then
        ctx.arrRunway = runway
    elseif lastSlot == "sid" then
        ctx.depRunway = runway
    elseif (ctx.depRunway or "") == "" then
        ctx.depRunway = runway
    else
        ctx.arrRunway = runway
    end
    if lastSlot and normal_fpln.procedures[lastSlot] then
        normal_fpln.procedures[lastSlot].runway = runway
    end
    clearProcedureIfRunwayChanged()
    rebuildProcedureRoute()
    return true
end

local function applyAirportRunwayToken(airport, runway)
    ensureProcedureState()
    local ctx = normal_fpln.procedureContext
    airport = trim_upper(airport)
    runway = normalizeRunway(runway)
    if airport == "" or runway == "" then
        return false
    end

    if airport == ctx.arrAirport then
        ctx.arrRunway = runway
    elseif airport == ctx.depAirport then
        ctx.depRunway = runway
    elseif (ctx.depAirport or "") == "" then
        ctx.depAirport = airport
        ctx.depRunway = runway
    else
        ctx.arrAirport = airport
        ctx.arrRunway = runway
    end

    clearProcedureIfContextChanged()
    clearProcedureIfRunwayChanged()
    rebuildProcedureRoute()
    return true
end

local function selectionFromBareMatch(match)
    if not match or not match.procedure or not match.airport then
        return nil, nil
    end
    local slot = match.kind == "SID" and "sid" or (match.kind == "STAR" and "star" or "approach")
    return slot, {
        airport = match.airport,
        airportIcao = match.airport.icao,
        kind = match.kind,
        procedure = match.procedure,
        ident = match.ident,
        transition = match.transition,
        runway = match.runway,
        includeRNAV = match.includeRNAV == true or normal_fpln.procedures.includeRNAV == true,
    }
end

local function applyBareProcedureToken(token)
    ensureProcedureState()
    local ctx = normal_fpln.procedureContext
    local airports = {}
    local dep = getProcedureAirport(ctx.depAirport)
    if dep then
        airports[#airports + 1] = { airport = dep, kinds = { "SID" }, runway = ctx.depRunway }
    end
    local arr = getProcedureAirport(ctx.arrAirport)
    if arr then
        airports[#airports + 1] = { airport = arr, kinds = { "STAR", "APPCH" }, runway = ctx.arrRunway }
    end

    local matches = gis.matchCIFPBareToken(airports, token, {
        includeRNAV = normal_fpln.procedures.includeRNAV,
    })
    if #matches == 0 and not normal_fpln.procedures.includeRNAV then
        matches = gis.matchCIFPBareToken(airports, token, {
            includeRNAV = true,
        })
    end
    if #matches == 0 then
        return false
    end

    local slot, selection = selectionFromBareMatch(matches[1])
    if slot and selection then
        setProcedureSelection(slot, selection)
        if #matches > 1 then
            setStatusLine(t("fpln.msg.proc_ambiguous", { ident = token, count = #matches }))
        end
    end
    return true, slot
end

-- Automatic runway/SID/STAR/approach selection ---------------------------

local function cifpAirportPoint(airport)
    for _, ident in ipairs(airport and airport.runway_order or {}) do
        local runway = airport.runways[ident]
        if runway and runway.latitude and runway.longitude then
            return runway.latitude, runway.longitude, tonumber(runway.elevation) or 0
        end
    end
    return nil
end

-- METAR lookup for ATIS rules, memoised per AUTO run. The METAR comes from
-- X-Plane's own weather, the same source its ATIS reads.
local function metarLookup()
    local cache = {}
    return function(station)
        station = trim_upper(station)
        if cache[station] == nil then
            local text
            if sasl.weather and type(sasl.weather.getMETARForAirport) == "function" then
                local ok, value = pcall(sasl.weather.getMETARForAirport, station)
                text = ok and value or nil
            end
            cache[station] = AtisRunways.parse_metar(text) or false
        end
        return cache[station] or nil
    end
end

local function utcHhmm()
    local seconds = math.floor(tonumber(get(zulu_time_sec)) or 0) % 86400
    return math.floor(seconds / 3600) * 100 + math.floor(seconds / 60) % 60
end

-- Runways in use per ATIS, or nil when the airport has no traffic flows (or
-- the apt.dat index is still loading).
local function atisRunways(icao, metar_for, dep_course)
    icao = trim_upper(icao)
    if icao == "" then
        return nil
    end
    local ok, block = pcall(apt_dat.getAirportBlock, icao)
    if not ok or type(block) ~= "string" then
        return nil
    end
    return AtisRunways.runways_in_use(block, metar_for, utcHhmm(), { dep_course = dep_course })
end

-- True course from the departure airport to the first enroute waypoint.
local function departureCourse(airport)
    local lat, lon = cifpAirportPoint(airport)
    if not lat then
        return nil
    end
    local dep_icao = trim_upper(airport.icao)
    for _, wp in ipairs(normal_fpln.waypoints or {}) do
        if trim_upper(wp.name) ~= dep_icao and wp.lat and wp.lon then
            return geodesic.initialBearing(lat, lon, wp.lat, wp.lon)
        end
    end
    return nil
end

-- Wind at the airport, { dir = deg true, speed_ms } or nil: the METAR wind
-- (what ATIS reports), else the simulator wind at the field.
local function airportWind(airport, metar_for)
    local metar = metar_for and metar_for(airport.icao)
    if metar and metar.wind_kt then
        return { dir = not metar.calm and metar.wind_dir or nil, speed_ms = metar.wind_kt / 1.943844 }
    end
    local lat, lon, elevation_ft = cifpAirportPoint(airport)
    if not lat or not sasl.weather or type(sasl.weather.getWeatherAtLocation) ~= "function" then
        return nil
    end
    local ok, weather = pcall(sasl.weather.getWeatherAtLocation, lat, lon, elevation_ft * 0.3048)
    if not ok or type(weather) ~= "table" then
        return nil
    end
    return { dir = tonumber(weather.windDir), speed_ms = tonumber(weather.windSpeed) or 0 }
end

local function autoFixPosition(reference_lat, reference_lon)
    return function(ident, near_lat, near_lon)
        near_lat = near_lat or reference_lat
        near_lon = near_lon or reference_lon
        for _, nav_type in ipairs({ NAV_FIX, NAV_VOR, NAV_NDB }) do
            local ref = findNavAid(nil, ident, near_lat, near_lon, nil, nav_type)
            if ref and ref ~= NAV_NOT_FOUND then
                local _, lat, lon, _, _, _, id = getNavAidInfo(ref)
                if lat and lon and trim_upper(id) == ident then
                    return lat, lon
                end
            end
        end
        return nil
    end
end

local function autoSelectionLabel(selection)
    if not selection then
        return "--"
    end
    local label = selection.ident
    if selection.transition and selection.transition ~= "" then
        label = label .. "." .. selection.transition
    end
    return label
end

-- Picks runways, SID, STAR and approach (with transitions) for the loaded
-- route. Runways the crew already set are kept. With `fill_only`, procedures
-- already selected (e.g. named in the route string) are kept too; otherwise
-- every procedure slot is re-picked.
local function autoSelectProcedures(opts)
    opts = opts or {}
    ensureProcedureState()
    inferProcedureContextFromWaypoints()
    clearProcedureIfContextChanged()
    local ctx = normal_fpln.procedureContext
    local proc = normal_fpln.procedures

    local dep = getProcedureAirport(ctx.depAirport)
    local arr = getProcedureAirport(ctx.arrAirport)
    if not dep and not arr then
        if not opts.quiet then
            local icao = trim_upper(ctx.depAirport) ~= "" and ctx.depAirport or ctx.arrAirport
            setStatusLine(trim_upper(icao) ~= "" and t("fpln.msg.proc_no_cifp", { airport = icao })
                or t("fpln.msg.proc_airport_required"))
        end
        return false
    end

    local dep_runway = ctx.depRunway or ""
    local arr_runway = ctx.arrRunway or ""
    if opts.fill_only then
        dep_runway = dep_runway ~= "" and dep_runway or (proc.sid and proc.sid.runway) or ""
        arr_runway = arr_runway ~= "" and arr_runway
            or (proc.approach and proc.approach.runway) or (proc.star and proc.star.runway) or ""
    end

    local ref_lat, ref_lon = cifpAirportPoint(dep or arr)
    local metar_for = metarLookup()
    local dep_atis = dep and dep_runway == "" and atisRunways(dep.icao, metar_for, departureCourse(dep)) or nil
    local arr_atis = arr and arr_runway == "" and atisRunways(arr.icao, metar_for) or nil
    local plan = AutoProcedures.plan({
        waypoints = normal_fpln.waypoints,
        dep = dep,
        arr = arr,
        dep_runway = dep_runway,
        arr_runway = arr_runway,
        dep_wind = dep and airportWind(dep, metar_for) or nil,
        arr_wind = arr and airportWind(arr, metar_for) or nil,
        dep_atis_runways = dep_atis and dep_atis.departures or nil,
        arr_atis_runways = arr_atis and arr_atis.arrivals or nil,
        include_rnav = proc.includeRNAV == true,
        fix_position = autoFixPosition(ref_lat, ref_lon),
    })

    local function assign(slot, airport, kind, option)
        if opts.fill_only and proc[slot] then
            return
        end
        if not option then
            proc[slot] = nil
            return
        end
        proc[slot] = {
            airport = airport,
            airportIcao = airport.icao,
            kind = kind,
            procedure = option.procedure,
            ident = option.procedure.ident,
            transition = option.transition,
            runway = option.runway,
            includeRNAV = option.procedure.isRNAV == true or proc.includeRNAV == true,
        }
    end

    if plan.departure then
        ctx.depRunway = plan.departure.runway or ""
        assign("sid", dep, "SID", plan.departure.sid)
    end
    if plan.arrival then
        ctx.arrRunway = plan.arrival.runway or ""
        assign("star", arr, "STAR", plan.arrival.star)
        assign("approach", arr, "APPCH", plan.arrival.approach)
    end
    clearProcedureIfRunwayChanged()
    rebuildProcedureRoute()
    procedure_list_mode = "procedure"
    procedure_scroll_offset = 0

    if not opts.quiet then
        local function side(icao, runway, runway_source, ...)
            if trim_upper(icao) == "" then
                return "--"
            end
            local parts = { icao }
            local rwy = runwayDisplay(runway)
            parts[#parts + 1] = rwy ~= "" and ("RWY " .. rwy) or "RWY --"
            if rwy ~= "" and (runway_source == "atis" or runway_source == "wind") then
                parts[#parts] = parts[#parts] .. " (" .. t("fpln.label.rwy_source_" .. runway_source) .. ")"
            end
            for _, selection in ipairs({ ... }) do
                parts[#parts + 1] = autoSelectionLabel(selection)
            end
            return table.concat(parts, " ")
        end
        setStatusLine(t("fpln.msg.proc_auto", {
            dep = side(ctx.depAirport, ctx.depRunway,
                plan.departure and plan.departure.runway_source, proc.sid),
            arr = side(ctx.arrAirport, ctx.arrRunway,
                plan.arrival and plan.arrival.runway_source, proc.star, proc.approach),
        }))
    end
    return true
end

local function get_simbrief_service()
    if type(simbrief_service) == "table" then
        return simbrief_service
    end
    return nil
end

local function get_simbrief_state()
    local service = get_simbrief_service()
    if service and type(service.get_state) == "function" and simbrief_session then
        return service.get_state(simbrief_session)
    end
    return nil
end

local function get_simbrief_username()
    return get(simbrief_username) or ""
end

local function simbrief_error_text(error_code)
    if error_code == "username_required" then
        return t("fpln.msg.simbrief_username_required")
    end
    if error_code == "invalid_response" then
        return t("fpln.msg.simbrief_invalid_response")
    end
    if error_code == "network_unavailable" then
        return t("fpln.msg.simbrief_network_unavailable")
    end

    local message = string.match(tostring(error_code or ""), "^%s*(.-)%s*$") or ""
    if message == "" then
        message = "unknown"
    end
    return t("fpln.msg.simbrief_fetch_failed", { message = message })
end

local function simbrief_file_text()
    local state = get_simbrief_state()
    if not state then
        return nil
    end
    if state.status == "loading" then
        return t("fpln.msg.simbrief_loading")
    end
    if state.status == "error" and state.last_error ~= nil then
        return simbrief_error_text(state.last_error)
    end
    if state.status == "ready" and state.last_summary and state.last_summary ~= "" then
        return t("fpln.msg.simbrief_summary", { summary = state.last_summary })
    end
    return nil
end

local function refresh_after_simbrief_route_import()
    local hash_parts = {}
    for i, wp in ipairs(normal_fpln.waypoints or {}) do
        hash_parts[#hash_parts + 1] = string.format("%d:%s:%.6f:%.6f",
            i, wp.name or "", wp.lat or 0, wp.lon or 0)
    end
    prev_waypoints_hash = table.concat(hash_parts, "|")
    fpln_scroll_offset = 0
    if type(updateFplnViaFields) == "function" then
        updateFplnViaFields()
    end
    setNVUInitPosFromFirstWaypoint("SimBrief route origin")
    autoSelectProcedures({ fill_only = true, quiet = true })
    syncFromFpln()
    generateNVU(false)
end

local function apply_simbrief_route(payload)
    payload = type(payload) == "table" and payload or {}
    local route = payload.route
    if type(route) ~= "table" or type(route.waypoints) ~= "table" or #route.waypoints == 0 then
        sasl.logDebug("[SimBrief] apply_simbrief_route: no route payload available")
        return false, "missing_route"
    end

    local imported = {}
    for index, waypoint in ipairs(route.waypoints) do
        imported[index] = {
            name = waypoint.name,
            lat = waypoint.lat,
            lon = waypoint.lon,
            wpType = waypoint.wpType,
            altitude = waypoint.altitude,
            via = waypoint.via,
        }
        sasl.logDebug(string.format(
            "[SimBrief] apply_simbrief_route: waypoint[%d] name=%s lat=%s lon=%s wpType=%s alt=%s via=%s",
            index,
            tostring(waypoint.name),
            tostring(waypoint.lat),
            tostring(waypoint.lon),
            tostring(waypoint.wpType),
            tostring(waypoint.altitude),
            tostring(waypoint.via)
        ))
    end

    normal_fpln.waypoints = imported
    normal_fpln.routeString = route.route_string or ""
    ensureProcedureState()
    local ctx = normal_fpln.procedureContext
    local origin = route.origin or route.departure or route.departure_airport or route.orig
    local destination = route.destination or route.arrival or route.arrival_airport or route.dest
    if not origin and imported[1] and isAirportIdent(imported[1].name) then
        origin = imported[1].name
    end
    if not destination and imported[#imported] and isAirportIdent(imported[#imported].name) then
        destination = imported[#imported].name
    end
    if origin then
        ctx.depAirport = trim_upper(origin)
    end
    if destination then
        ctx.arrAirport = trim_upper(destination)
    end
    rebuildProcedureRoute()
    sasl.logDebug(string.format(
        "[SimBrief] apply_simbrief_route: wrote %d waypoints routeString=\"%s\"",
        #imported,
        tostring(normal_fpln.routeString)
    ))

    return true
end

local function handle_simbrief_import(ok, payload, state)
    if not ok then
        setStatusLine(simbrief_error_text(state and state.last_error or nil))
        return
    end

    local service = get_simbrief_service()
    if not service then
        setStatusLine(t("fpln.msg.simbrief_network_unavailable"))
        return
    end

    local route_ok = apply_simbrief_route(payload)
    local perf_ok = type(service.apply_import_to_perfload) == "function" and
        service.apply_import_to_perfload(simbrief_session, payload) or false
    local warnings = type(payload) == "table" and payload.warnings or {}
    local summary = type(payload) == "table" and payload.summary or "SimBrief"

    if route_ok then
        refresh_after_simbrief_route_import()
    end

    if (route_ok or perf_ok) and type(showSimBriefSummaryDialog) == "function" then
        showSimBriefSummaryDialog({
            payload = payload,
            route_ok = route_ok,
            perf_ok = perf_ok,
        })
    end

    if route_ok and perf_ok then
        if #warnings > 0 then
            setStatusLine(t("fpln.msg.simbrief_partial_both", { summary = summary }))
        else
            setStatusLine(t("fpln.msg.simbrief_imported", { summary = summary }))
        end
        return
    end

    if route_ok then
        setStatusLine(t("fpln.msg.simbrief_partial_perf"))
        return
    end

    if perf_ok then
        setStatusLine(t("fpln.msg.simbrief_partial_route"))
        return
    end

    setStatusLine(t("fpln.msg.simbrief_invalid_response"))
end

local function importSimBrief()
    local service = get_simbrief_service()
    if not service or type(service.fetch_latest_ofp) ~= "function" then
        setStatusLine(t("fpln.msg.simbrief_network_unavailable"))
        return
    end

    local username = get_simbrief_username()
    if string.match(username, "^%s*$") then
        setStatusLine(t("fpln.msg.simbrief_username_required"))
        return
    end

    setStatusLine(t("fpln.msg.simbrief_loading"))
    local started = service.fetch_latest_ofp(simbrief_session, username, handle_simbrief_import)
    if not started then
        local state = get_simbrief_state()
        setStatusLine(simbrief_error_text(state and state.last_error or nil))
    end
end

local function extractAiracCycleFromNavFile(navDatPath)
    local f = io.open(navDatPath, "r")
    if not f then return nil end

    local cycle = nil
    for _ = 1, 8 do
        local line = f:read("*line")
        if not line then break end
        cycle = string.match(line, "[Dd]ata%s+[Cc]ycle%s+(%d%d%d%d)")
        if cycle then break end
    end

    f:close()
    return cycle
end

local function getSimAiracCycle()
    local xplaneRoot = getXPlaneRoot()
    local navDatCandidates = {
        xplaneRoot .. "Custom Data/earth_nav.dat",
        xplaneRoot .. "Resources/default data/earth_nav.dat",
    }

    for _, navDatPath in ipairs(navDatCandidates) do
        local cycle = extractAiracCycleFromNavFile(navDatPath)
        if cycle then
            return cycle
        end
    end

    sasl.logWarning("FPLN: Could not determine sim AIRAC cycle from navdata, using 0000")
    return "0000"
end

-- Sync properties from normal_fpln
syncFromFpln = function()
    ensureProcedureState()
    set(fplnProps.routeString, normal_fpln.routeString or "")
    set(fplnProps.cruiseAlt, formatCruiseAltMeters(fpln_cruise_alt))
    set(fplnProps.initMagvar, normal_fpln.initPosMagvar and (tostring(normal_fpln.initPosMagvar) .. "°") or "")
    set(fplnProps.fork, normal_fpln.fork and (tostring(normal_fpln.fork) .. "°") or "")
    updateProcedureProperties()
end

-- Apply property changes
local function applyRouteString()
    normal_fpln.routeString = get(fplnProps.routeString)
    parseRouteString()
end

local function applyCruiseAlt()
    local alt = parseCruiseAltInput(get(fplnProps.cruiseAlt))
    if alt then
        setCruiseAltitude(alt)
    end
end

local function applyUseDms()
    fpln_use_dms = not fpln_use_dms
    set(fplnProps.useDms, fpln_use_dms)
end

local function browseFMS()
    openFileBrowser({
        extension = ".fms",
        title = t("browser.title.fms"),
        return_tab = "map",
        default_path = getDefaultFMSPath(),
        mode = "load",
        no_files_message = t("browser.msg.no_files", { extension = ".fms" }),
        on_load = function(fullPath, filename, basePath)
            local nameWithoutExt = string.gsub(filename, "%.fms$", "")
            fms_filename = nameWithoutExt
            fms_browse_path = basePath
            loadFMS()
            syncFromFpln()
        end
    })
end

local function browseFMSForSave()
    openFileBrowser({
        extension = ".fms",
        title = t("browser.title.fms_save"),
        return_tab = "map",
        default_path = fms_browse_path ~= "" and fms_browse_path or getDefaultFMSPath(),
        mode = "save",
        initial_filename = fms_filename,
        no_files_message = t("browser.msg.no_files", { extension = ".fms" }),
        on_save = function(fullPath, filename, basePath)
            local nameWithoutExt = string.gsub(filename, "%.fms$", "")
            fms_filename = nameWithoutExt
            fms_browse_path = basePath
            saveFMS()
        end
    })
end

function loadFMS()
    local fname = fms_filename ~= "" and fms_filename or "default"
    if not string.match(fname, "%.fms$") then
        fname = fname .. ".fms"
    end
    local basePath = fms_browse_path ~= "" and fms_browse_path or getDefaultFMSPath()
    local fmsPath = basePath .. "/" .. fname
    sasl.logDebug("FPLN: Loading FMS file: " .. fmsPath)

    local f = io.open(fmsPath, "r")
    if not f then
        setStatusLine(t("fpln.msg.cannot_open", { filename = fname }))
        sasl.logWarning("FPLN: Cannot open FMS file: " .. fmsPath)
        return
    end

    local content = f:read("*all")
    f:close()

    local waypoints = {}
    local lines = {}
    for line in string.gmatch(content, "[^\r\n]+") do
        table.insert(lines, line)
    end

    local i = 1
    local numEnr = 0
    local inEnroute = false
    local departure_airport = nil
    local destination_airport = nil

    while i <= #lines do
        local line = lines[i]
        local trimmed = string.match(line, "^%s*(.-)%s*$") or ""

        if trimmed == "I" or trimmed == "A" then
        elseif string.match(trimmed, "^%d+ Version") then
        elseif string.match(trimmed, "^CYCLE") then
        elseif string.match(trimmed, "^ADEP ") then
            local apt = string.match(trimmed, "^ADEP (%S+)")
            if apt then
                departure_airport = apt
                sasl.logDebug("FPLN: Departure airport: " .. apt)
            end
        elseif string.match(trimmed, "^ADES ") then
            local apt = string.match(trimmed, "^ADES (%S+)")
            if apt then
                destination_airport = apt
                sasl.logDebug("FPLN: Destination airport: " .. apt)
            end
        elseif string.match(trimmed, "^NUMENR ") then
            numEnr = tonumber(string.match(trimmed, "^NUMENR (%d+)")) or 0
            inEnroute = true
            sasl.logDebug("FPLN: Expecting " .. numEnr .. " enroute waypoints")
        elseif inEnroute and string.match(trimmed, "^%d+") then
            local wpType, ident, via, alt, lat, lon = string.match(trimmed,
                "^(%d+)%s+(%S+)%s+(%S+)%s+([%d%.%-]+)%s+([%d%.%-]+)%s+([%d%.%-]+)")
            if ident and lat and lon then
                local latNum = tonumber(lat)
                local lonNum = tonumber(lon)
                if latNum and lonNum then
                    table.insert(waypoints, {
                        name = ident,
                        lat = latNum,
                        lon = lonNum,
                        wpType = tonumber(wpType),
                        altitude = tonumber(alt),
                        via = via
                    })
                    sasl.logDebug(string.format("FPLN: Waypoint %s at %.4f, %.4f", ident, latNum, lonNum))
                end
            end
        end
        i = i + 1
    end

    if #waypoints > 0 then
        normal_fpln.waypoints = waypoints
        local names = {}
        for _, wp in ipairs(waypoints) do
            table.insert(names, wp.name)
        end
        normal_fpln.routeString = table.concat(names, " ")
        ensureProcedureState()
        local ctx = normal_fpln.procedureContext
        if departure_airport then
            ctx.depAirport = trim_upper(departure_airport)
        elseif waypoints[1] and isAirportIdent(waypoints[1].name) then
            ctx.depAirport = trim_upper(waypoints[1].name)
        end
        if destination_airport then
            ctx.arrAirport = trim_upper(destination_airport)
        elseif waypoints[#waypoints] and isAirportIdent(waypoints[#waypoints].name) then
            ctx.arrAirport = trim_upper(waypoints[#waypoints].name)
        end
        rebuildProcedureRoute()
        autoSelectProcedures({ fill_only = true, quiet = true })
        setStatusLine(t("fpln.msg.loaded_waypoints", { count = #waypoints, filename = fname }))
        sasl.logInfo("FPLN: Loaded " .. #waypoints .. " waypoints from FMS file")
        if not setNVUInitPosFromAirport(departure_airport) then
            setNVUInitPosFromFirstWaypoint("FMS first waypoint")
        end
    else
        setStatusLine(t("fpln.msg.no_waypoints", { filename = fname }))
        sasl.logWarning("FPLN: No waypoints found in FMS file")
    end
end

function saveFMS()
    if #normal_fpln.waypoints < 2 then
        setStatusLine(t("fpln.msg.need_2_waypoints_save"))
        return
    end

    local fname = fms_filename ~= "" and fms_filename or "tu154_fpln"
    if not string.match(fname, "%.fms$") then
        fname = fname .. ".fms"
    end

    local basePath = fms_browse_path ~= "" and fms_browse_path or getDefaultFMSPath()
    local fmsPath = basePath .. "/" .. fname
    sasl.logDebug("FPLN: Saving FMS file: " .. fmsPath)

    local f = io.open(fmsPath, "w")
    if not f then
        setStatusLine(t("fpln.msg.cannot_write", { filename = fname }))
        sasl.logWarning("FPLN: Cannot open FMS file for writing: " .. fmsPath)
        return
    end

    local simAiracCycle = getSimAiracCycle()
    f:write("I\n")
    f:write("1100 Version\n")
    f:write("CYCLE " .. simAiracCycle .. "\n")

    local first = normal_fpln.waypoints[1]
    local last = normal_fpln.waypoints[#normal_fpln.waypoints]

    if first.wpType == 1 or string.match(first.name, "^%u%u%u%u$") then
        f:write("ADEP " .. first.name .. "\n")
    end
    if last.wpType == 1 or string.match(last.name, "^%u%u%u%u$") then
        f:write("ADES " .. last.name .. "\n")
    end

    f:write("NUMENR " .. #normal_fpln.waypoints .. "\n")

    for i, wp in ipairs(normal_fpln.waypoints) do
        local wpType = wp.wpType or 11
        if i == 1 and string.match(wp.name, "^%u%u%u%u$") then
            wpType = 1
        elseif i == #normal_fpln.waypoints and string.match(wp.name, "^%u%u%u%u$") then
            wpType = 1
        end

        local via = (wp.via and wp.via ~= "") and wp.via or "DRCT"
        if i == 1 then
            via = "ADEP"
        elseif i == #normal_fpln.waypoints then
            via = "ADES"
        end

        local alt = wp.altitude or 0
        local lat = wp.lat or 0
        local lon = wp.lon or 0

        f:write(string.format("%d %s %s %.6f %.6f %.6f\n",
            wpType, wp.name, via, alt, lat, lon))
    end

    f:close()
    setStatusLine(t("fpln.msg.saved", { filename = fname }))
    sasl.logInfo("FPLN: Saved " .. #normal_fpln.waypoints .. " waypoints to FMS file")
end

-- Async route parsing state
local parseQueue = {}
local parseIndex = 0
local isParsingActive = false

local function processNextWaypoint()
    if parseIndex > #parseQueue then
        isParsingActive = false
        setStatusLine(t("fpln.msg.parsed_waypoints", { count = #normal_fpln.waypoints }))
        return
    end

    local token = parseQueue[parseIndex]
    local wpIndex = parseIndex

    local matches = findAllMatchingNavaids(token)

    if #matches == 0 then
        setStatusLine(t("fpln.msg.navaid_not_found", { name = token }))
        normal_fpln.waypoints[wpIndex].lat = nil
        normal_fpln.waypoints[wpIndex].lon = nil
        parseIndex = parseIndex + 1
        processNextWaypoint()
    elseif #matches == 1 then
        local nav = matches[1]
        normal_fpln.waypoints[wpIndex].lat = nav.lat
        normal_fpln.waypoints[wpIndex].lon = nav.lon
        parseIndex = parseIndex + 1
        processNextWaypoint()
    else
        setStatusLine(t("fpln.msg.multiple_matches", { name = token, count = #matches }))
        showNavaidPicker(token, matches, function(selected)
            if selected then
                normal_fpln.waypoints[wpIndex].lat = selected.lat
                normal_fpln.waypoints[wpIndex].lon = selected.lon
            else
                normal_fpln.waypoints[wpIndex].lat = nil
                normal_fpln.waypoints[wpIndex].lon = nil
            end
            parseIndex = parseIndex + 1
            processNextWaypoint()
        end)
    end
end

function parseRouteString()
    ensureProcedureState()
    normal_fpln.waypoints = {}
    local routeStr = normal_fpln.routeString or ""
    if routeStr == "" then
        setStatusLine(t("fpln.msg.no_route_string"))
        return
    end

    local rawTokens = {}
    for token in string.gmatch(routeStr, "%S+") do
        rawTokens[#rawTokens + 1] = token
    end
    inferProcedureContextFromTokens(rawTokens)

    parseQueue = {}
    local lastProcedureSlot = nil
    for _, token in ipairs(rawTokens) do
        local upperToken = trim_upper(token)
        local airportToken, runwayToken = parseAirportRunwayToken(upperToken)
        local explicitSid = string.match(upperToken, "^SID/(.+)$")
        local explicitStar = string.match(upperToken, "^STAR/(.+)$")
        local explicitApp = string.match(upperToken, "^APP/(.+)$") or string.match(upperToken, "^APPCH/(.+)$")
        local explicitRwy = string.match(upperToken, "^RWY/(.+)$") or string.match(upperToken, "^RW/(.+)$")

        if airportToken then
            applyAirportRunwayToken(airportToken, runwayToken)
            table.insert(parseQueue, airportToken)
        elseif explicitSid then
            if applyExplicitProcedureToken("sid", explicitSid) then
                lastProcedureSlot = "sid"
            end
        elseif explicitStar then
            if applyExplicitProcedureToken("star", explicitStar) then
                lastProcedureSlot = "star"
            end
        elseif explicitApp then
            if applyExplicitProcedureToken("approach", explicitApp) then
                lastProcedureSlot = "approach"
            end
        elseif explicitRwy then
            applyRunwayToken(explicitRwy, lastProcedureSlot)
        elseif upperToken == "SID" or upperToken == "STAR" or upperToken == "APP" then
            lastProcedureSlot = upperToken == "SID" and "sid" or (upperToken == "STAR" and "star" or "approach")
        else
            local appliedProcedure, procedureSlot = applyBareProcedureToken(upperToken)
            if appliedProcedure then
                lastProcedureSlot = procedureSlot or lastProcedureSlot
                -- Procedure token consumed; selected procedure is shown by the selectors and map layers.
            elseif upperToken == "DCT" or string.match(upperToken, "^[A-Z]%d+") then
                -- Skip route control tokens and airways; via fields are inferred separately.
            else
                table.insert(parseQueue, upperToken)
            end
        end
    end
    rebuildProcedureRoute()

    if #parseQueue == 0 then
        setStatusLine(t("fpln.msg.no_route_string"))
        return
    end

    for _, token in ipairs(parseQueue) do
        table.insert(normal_fpln.waypoints, {
            name = token,
            lat = nil,
            lon = nil
        })
    end

    parseIndex = 1
    isParsingActive = true
    setStatusLine(t("fpln.msg.resolving", { current = 1, total = #parseQueue }))
    processNextWaypoint()
end

function addFplnWaypoint()
    table.insert(normal_fpln.waypoints, { name = "", lat = nil, lon = nil })
    local maxScroll = math.max(0, #normal_fpln.waypoints - getMaxVisibleWaypoints())
    fpln_scroll_offset = maxScroll
    updateFplnViaFields()
    updateAll(components_static)
    updateAll(components_legs)
end

function removeFplnWaypoint()
    table.remove(normal_fpln.waypoints)
    local maxScroll = math.max(0, #normal_fpln.waypoints - getMaxVisibleWaypoints())
    if fpln_scroll_offset > maxScroll then
        fpln_scroll_offset = maxScroll
    end
    updateFplnViaFields()
end

function deleteWaypointAtIndex(index)
    if index > 0 and index <= #normal_fpln.waypoints then
        table.remove(normal_fpln.waypoints, index)
        local maxScroll = math.max(0, #normal_fpln.waypoints - getMaxVisibleWaypoints())
        if fpln_scroll_offset > maxScroll then
            fpln_scroll_offset = maxScroll
        end
        updateFplnViaFields()
    end
end

local airway_via_index = nil
local AIRWAY_ON_SEGMENT_TOL_KM = 15.0

local function buildAirwayViaIndex()
    if not gis or not gis.loadAirwayDatabase or not gis.isAirwayCacheLoaded then
        airway_via_index = nil
        return
    end

    if not gis.isAirwayCacheLoaded() then
        if gis.isAirwayCacheLoading and gis.isAirwayCacheLoading() then
            sasl.logDebug("FPLN: airway cache still loading, via tagging deferred")
            airway_via_index = nil
            return
        end
        gis.loadAirwayDatabase()
        if not gis.isAirwayCacheLoaded() then
            sasl.logDebug("FPLN: airway cache not available, via tagging deferred")
            airway_via_index = nil
            return
        end
    end

    local index = {
        direct = {},
        node_airways = {},
        airway_parent = {},
        airway_rank = {},
    }

    local function getAirwayNames(seg)
        local names = {}
        if not seg or not seg.airwayNames then return names end
        for name in seg.airwayNames:gmatch("[^%-]+") do
            if name ~= "" then
                table.insert(names, name)
            end
        end
        return names
    end

    local function ufInit(airway, node)
        if not index.airway_parent[airway] then
            index.airway_parent[airway] = {}
            index.airway_rank[airway] = {}
        end
        local parent = index.airway_parent[airway]
        if not parent[node] then
            parent[node] = node
            index.airway_rank[airway][node] = 0
        end
    end

    local function ufFind(airway, node)
        local parent = index.airway_parent[airway]
        if not parent or not parent[node] then return nil end
        local p = parent[node]
        if p ~= node then
            parent[node] = ufFind(airway, p) or p
        end
        return parent[node]
    end

    local function ufUnion(airway, a, b)
        ufInit(airway, a)
        ufInit(airway, b)
        local parent = index.airway_parent[airway]
        local rank = index.airway_rank[airway]
        local ra = ufFind(airway, a)
        local rb = ufFind(airway, b)
        if not ra or not rb or ra == rb then return end
        local ra_rank = rank[ra] or 0
        local rb_rank = rank[rb] or 0
        if ra_rank < rb_rank then
            parent[ra] = rb
        elseif ra_rank > rb_rank then
            parent[rb] = ra
        else
            parent[rb] = ra
            rank[ra] = ra_rank + 1
        end
    end

    local function addNodeAirway(node, airway)
        if not index.node_airways[node] then
            index.node_airways[node] = {}
        end
        index.node_airways[node][airway] = true
    end

    local function addSegment(seg)
        if not seg or not seg.startId or not seg.endId then return end
        local names = getAirwayNames(seg)
        if #names == 0 then return end
        local direct_key = seg.startId .. "|" .. seg.endId
        if not index.direct[direct_key] then
            index.direct[direct_key] = names[1]
            index.direct[seg.endId .. "|" .. seg.startId] = names[1]
        end

        for _, airway in ipairs(names) do
            ufUnion(airway, seg.startId, seg.endId)
            addNodeAirway(seg.startId, airway)
            addNodeAirway(seg.endId, airway)
        end
    end

    index.findRoot = ufFind

    if gis.airway_database and gis.airway_database.getHighSegments then
        for _, seg in ipairs(gis.airway_database.getHighSegments()) do
            addSegment(seg)
        end
    end
    if gis.airway_database and gis.airway_database.getLowSegments then
        for _, seg in ipairs(gis.airway_database.getLowSegments()) do
            addSegment(seg)
        end
    end

    airway_via_index = index
end

local function updateFplnViaFields()
    if not normal_fpln or not normal_fpln.waypoints or #normal_fpln.waypoints < 2 then
        return
    end

    if not airway_via_index then
        buildAirwayViaIndex()
    end
    if not airway_via_index then
        return
    end

    for i = 2, #normal_fpln.waypoints do
        local prev_wp = normal_fpln.waypoints[i - 1]
        local curr_wp = normal_fpln.waypoints[i]
        local via = nil
        if prev_wp and curr_wp and prev_wp.name and curr_wp.name then
            via = airway_via_index.direct[prev_wp.name .. "|" .. curr_wp.name]
            if not via then
                local a = prev_wp.name
                local b = curr_wp.name
                local a_airways = airway_via_index.node_airways[a]
                local b_airways = airway_via_index.node_airways[b]
                if a_airways and b_airways then
                    local candidates = {}
                    for airway, _ in pairs(a_airways) do
                        if b_airways[airway] then
                            table.insert(candidates, airway)
                        end
                    end
                    if #candidates > 1 then
                        table.sort(candidates)
                    end
                    for _, airway in ipairs(candidates) do
                        if airway_via_index.findRoot then
                            local ra = airway_via_index.findRoot(airway, a)
                            local rb = airway_via_index.findRoot(airway, b)
                            if ra and rb and ra == rb then
                                via = airway
                                break
                            end
                        end
                    end
                end
            end
        end
        if via and via ~= curr_wp.via then
            sasl.logDebug("FPLN: via " .. via .. " for leg " .. tostring(prev_wp.name) .. "->" .. tostring(curr_wp.name))
        end
        curr_wp.via = via
    end
end

_G.updateFplnViaFields = updateFplnViaFields

local function computeWaypointsHash()
    local parts = {}
    for i, wp in ipairs(normal_fpln.waypoints) do
        table.insert(parts, string.format("%d:%s:%.6f:%.6f",
            i, wp.name or "", wp.lat or 0, wp.lon or 0))
    end
    return table.concat(parts, "|")
end

function old_generateNVU(createPlan)
    createPlan = createPlan or false
    if #normal_fpln.waypoints < 2 then
        setStatusLine(t("fpln.msg.need_2_waypoints"))
        if normal_fpln.waypoints[1] then
            normal_fpln.waypoints[1].distKm = nil
            normal_fpln.waypoints[1].trueCourse = nil
            normal_fpln.waypoints[1].magTrack = nil
            normal_fpln.waypoints[1].convergence = nil
            normal_fpln.waypoints[1].gridTA = nil
            normal_fpln.waypoints[1].flightPathAngle = nil
        end
        return
    end

    for i, wp in ipairs(normal_fpln.waypoints) do
        if not wp.lat or not wp.lon then
            setStatusLine(t("fpln.msg.missing_coords", { name = (wp.name or tostring(i)) }))
            return
        end
    end

    --if createPlan then
    nvu_navplan.Legs = {}
    --end

    local truncate = function(num, dec)
        return math.floor(num * 10 ^ dec) / 10 ^ dec
    end

    sasl.logDebug("--------------- Generating NVU legs ---------------")

    local initWp = normal_fpln.waypoints[1]
    local initPosMagvar = sasl.getMagneticVariation(initWp.lat, initWp.lon)
    normal_fpln.initPosMagvar = math.floor(initPosMagvar * 100) / 100
    normal_fpln.initPosLat = initWp.lat
    normal_fpln.initPosLon = initWp.lon

    local lastWp = normal_fpln.waypoints[#normal_fpln.waypoints]

    local depAlt = initWp.altitude or 0
    local destAlt = lastWp.altitude or 0
    local cruiseAlt = fpln_cruise_alt or 35000

    local profile = calculateVerticalProfile(normal_fpln.waypoints, depAlt, cruiseAlt, destAlt)
    normal_fpln.verticalProfile = profile

    if profile.tc then
        sasl.logDebug(string.format(
            "FPLN: T/C at %.1f NM from departure (leg %d, %.1f%% into leg), alt %d ft",
            profile.tc.distance_from_dep, profile.tc.waypoint_index,
            profile.tc.offset_fraction * 100, profile.tc.altitude))
    end

    if profile.td then
        sasl.logDebug(string.format(
            "FPLN: T/D at %.1f NM to destination (leg %d, %.1f%% into leg), alt %d ft",
            profile.td.distance_to_dest, profile.td.waypoint_index,
            profile.td.offset_fraction * 100, profile.td.altitude))
    end

    local e_prev = 0
    for i = 1, #normal_fpln.waypoints - 1 do
        local wp1 = normal_fpln.waypoints[i]
        local wp2 = normal_fpln.waypoints[i + 1]

        local wpAlt1 = profile.waypoint_altitudes[i]
        local wpAlt2 = profile.waypoint_altitudes[i + 1]

        local alt1_ft = (wpAlt1 and wpAlt1.altitude) or 0
        local alt2_ft = (wpAlt2 and wpAlt2.altitude) or 0

        if wpAlt1 then
            wp1.calcAltitude = wpAlt1.altitude
            wp1.flightPhase = wpAlt1.phase
            wp1.altConstraintMet = wpAlt1.constraint_met
        end

        local avg_alt_ft = (alt1_ft + alt2_ft) / 2
        local avg_alt_m = avg_alt_ft * FT_TO_M

        local dist_km = calcDistanceSphericalAtAltitude(wp1.lat, wp1.lon, wp2.lat, wp2.lon, avg_alt_m)

        local fpa = calcFlightPathAngle(dist_km, alt1_ft, alt2_ft)

        local trueCourse = calcBearingWGS84(wp1.lat, wp1.lon, wp2.lat, wp2.lon) % 360

        local convergence = grid_convergence(initWp.lat, initWp.lon, wp1.lat, wp1.lon)
        local gridTA = (trueCourse - convergence) % 360
        gridTA = truncate(gridTA, 2)

        local magTrack = (gridTA + initPosMagvar) % 360

        sasl.logDebug(string.format(
            "NVU leg %d->%d: %.1f km, Alt %.0f ft, TC %.2f°, Conv %.2f°, GTA %.2f°, MT %.2f°, FPA %.2f°",
            i, i + 1, dist_km, avg_alt_ft, trueCourse, convergence, gridTA, magTrack, fpa))

        wp1.distKm = truncate(dist_km, 1)
        wp1.trueCourse = truncate(trueCourse, 3)
        wp1.magTrack = truncate(magTrack, 2)
        wp1.convergence = truncate(convergence, 3)
        wp1.gridTA = gridTA
        wp1.flightPathAngle = truncate(fpa, 2)
        wp1.avgAltitude = math.floor(avg_alt_ft)

        table.insert(nvu_navplan.Legs, {
            NAME = wp1.name .. "-" .. wp2.name,
            S = truncate(dist_km, 1),
            Z = 0,
            DTK = truncate(magTrack, 3),
            distKm = truncate(dist_km, 1),
            trueCourse = truncate(trueCourse, 3),
            magTrack = truncate(magTrack, 2),
            convergence = truncate(convergence, 3),
            gridTA = gridTA,
            startLat = wp1.lat,
            startLon = wp1.lon,
            endLat = wp2.lat,
            endLon = wp2.lon,
            avgAltFt = math.floor(avg_alt_ft),
            fpa = truncate(fpa, 2)
        })
    end

    local lastWpAlt = profile.waypoint_altitudes[#normal_fpln.waypoints]
    if lastWpAlt then
        lastWp.calcAltitude = lastWpAlt.altitude
        lastWp.flightPhase = lastWpAlt.phase
        lastWp.altConstraintMet = lastWpAlt.constraint_met
    end

    local finalMagVar = sasl.getMagneticVariation(lastWp.lat, lastWp.lon)
    local routeConvergence = grid_convergence(initWp.lat, initWp.lon, lastWp.lat, lastWp.lon)
    local fork = routeConvergence + math.abs(initPosMagvar) - math.abs(finalMagVar)
    normal_fpln.fork = math.floor(fork * 100) / 100
    normal_fpln.finalMagvar = math.floor(finalMagVar * 100) / 100

    sasl.logDebug(string.format(
        "FPLN: Fork = %.2f (init magvar=%.2f + convergence=%.2f - final magvar=%.2f)",
        normal_fpln.fork, initPosMagvar, routeConvergence, finalMagVar))

    local totalDistKm = 0
    for i = 1, #normal_fpln.waypoints - 1 do
        local wp = normal_fpln.waypoints[i]
        if wp.distKm then totalDistKm = totalDistKm + wp.distKm end
    end
    sasl.logDebug(string.format("FPLN: Total route distance: %.1f km", totalDistKm))

    -- Update display properties
    syncFromFpln()

    if createPlan then
        lastWp.distKm = nil
        lastWp.trueCourse = nil
        lastWp.magTrack = nil
        lastWp.convergence = nil
        lastWp.gridTA = nil
        lastWp.flightPathAngle = nil

        sasl.logDebug("---------------------------------------")

        local first = normal_fpln.waypoints[1].name or ""
        local last = normal_fpln.waypoints[#normal_fpln.waypoints].name or ""
        nvu_navplan.Name = first .. "-" .. last
        nvu_navplan.init_pos = { initWp.lat, initWp.lon }
        set(nvu_navplan_changed, 1)
        setStatusLine(t("fpln.msg.generated_legs", { count = #nvu_navplan.Legs }))
    end
end

--[[
    NVU Route Calculation based on Soviet methodology
    From: "Методика расчета элементов полета самолета Ту-154"

    Key formulas:
    ИПУнач = Initial true path angle (great circle initial bearing)
    ИПУкон = Final true path angle (great circle final bearing)
    σ = ИПУкон - ИПУнач (meridian convergence for segment)

    Вилка (Fork) = Σσ + ΔМв - ΔМп
        Where: Σσ = sum of all segment sigmas
               ΔМв = magnetic variation at departure
               ΔМп = magnetic variation at arrival

    ОЗМПУв = ИПУнач - Σσв - ΔМв (magnetic angle relative to departure, §2.3 item 11)
    ОЗМПУп = ИПУнач + Σσп - ΔМп = ОЗМПУв + Вилка

    The NVU uses ОЗМПУв as DTK since navigation is referenced to departure position.
]]

-- Take-off runway centre for the first NVU leg: the route's first waypoint is the departure
-- airport and its runway (FPLN or SID) has both ends in CIFP
local function departureRunwayCentre(firstWp)
    local ctx = normal_fpln.procedureContext or {}
    local icao = trim_upper(ctx.depAirport)
    local id = normalizeRunway(ctx.depRunway)
    if icao == "" or id == "" or trim_upper(firstWp and firstWp.name) ~= icao then
        return nil
    end
    local airport = getProcedureAirport(icao)
    local runways = airport and airport.runways or {}
    local thr, far = runways[id], runways[airdrome_planner.reciprocal(id) or ""]
    if not (thr and thr.latitude and far and far.latitude) then
        return nil
    end
    return airdrome_planner.runway_frame({ thrLat = thr.latitude, thrLon = thr.longitude,
        farLat = far.latitude, farLon = far.longitude })
end

function generateNVU(createPlan)
    createPlan = createPlan or false
    if #normal_fpln.waypoints < 2 then
        setStatusLine(t("fpln.msg.need_2_waypoints"))
        if normal_fpln.waypoints[1] then
            normal_fpln.waypoints[1].distKm = nil
            normal_fpln.waypoints[1].trueCourse = nil
            normal_fpln.waypoints[1].magTrack = nil
            normal_fpln.waypoints[1].convergence = nil
            normal_fpln.waypoints[1].gridTA = nil
            normal_fpln.waypoints[1].flightPathAngle = nil
        end
        return
    end

    for i, wp in ipairs(normal_fpln.waypoints) do
        if not wp.lat or not wp.lon then
            setStatusLine(t("fpln.msg.missing_coords", { name = (wp.name or tostring(i)) }))
            return
        end
    end

    nvu_navplan.Legs = {}

    local function truncate(num, dec)
        return math.floor(num * 10 ^ dec) / 10 ^ dec
    end

    -- Normalize angle to 0-360 range
    local function norm360(deg)
        deg = deg % 360
        if deg < 0 then deg = deg + 360 end
        return deg
    end

    -- Normalize angle to -180 to +180 range
    local function normPM180(deg)
        while deg > 180 do deg = deg - 360 end
        while deg < -180 do deg = deg + 360 end
        return deg
    end

    -- Calculate initial bearing (ИПУнач) using spherical trigonometry
    local function calcInitialBearing(lat1, lon1, lat2, lon2)
        local phi1 = math.rad(lat1)
        local phi2 = math.rad(lat2)
        local dLambda = math.rad(lon2 - lon1)

        local x = math.sin(dLambda) * math.cos(phi2)
        local y = math.cos(phi1) * math.sin(phi2) - math.sin(phi1) * math.cos(phi2) * math.cos(dLambda)

        local theta = math.atan2(x, y)
        return norm360(math.deg(theta))
    end

    local function calcFinalBearing(lat1, lon1, lat2, lon2)
        local bearing = calcInitialBearing(lat2, lon2, lat1, lon1)
        return norm360(bearing + 180)
    end

    -- Calculate great circle distance using haversine formula (returns km)
    local function calcGreatCircleDistance(lat1, lon1, lat2, lon2)
        local phi1 = math.rad(lat1)
        local phi2 = math.rad(lat2)
        local dPhi = math.rad(lat2 - lat1)
        local dLambda = math.rad(lon2 - lon1)

        local a = math.sin(dPhi / 2) ^ 2 + math.cos(phi1) * math.cos(phi2) * math.sin(dLambda / 2) ^ 2
        local c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))

        local R = 6371 -- Earth radius in km
        return R * c
    end

    sasl.logDebug("--------------- Generating NVU legs ---------------")

    -- Leg 1 starts at the take-off runway centre when the route starts at the departure
    -- airport and its runway is set: the NVU then counts from the aerodrome with Z = 0 and the
    -- PA-3 visir sits on the runway (РЛЭ §4.3.13.2.1, §4.3.13.1)
    local initWp = normal_fpln.waypoints[1]
    local runwayCentre = departureRunwayCentre(initWp)
    if runwayCentre then
        initWp = { name = initWp.name, lat = runwayCentre.lat, lon = runwayCentre.lon, altitude = initWp.altitude }
    end
    local function legStart(i)
        return i == 1 and initWp or normal_fpln.waypoints[i]
    end
    local lastWp = normal_fpln.waypoints[#normal_fpln.waypoints]

    -- ΔМв / ΔМп at departure and arrival. The Методика takes ΔМ signed, east
    -- positive (Table 1: ΔМв = +8°, ΔМп = +6°); X-Plane reports it west positive.
    local magvar_departure = -(sasl.getMagneticVariation(initWp.lat, initWp.lon) or 0)
    local magvar_arrival = -(sasl.getMagneticVariation(lastWp.lat, lastWp.lon) or 0)

    normal_fpln.initPosMagvar = truncate(magvar_departure, 2)
    normal_fpln.initPosLat = initWp.lat
    normal_fpln.initPosLon = initWp.lon
    normal_fpln.finalMagvar = truncate(magvar_arrival, 2)

    -- Vertical profile calculation
    local depAlt = initWp.altitude or 0
    local destAlt = lastWp.altitude or 0
    local cruiseAlt = fpln_cruise_alt or 35000

    local profile = calculateVerticalProfile(normal_fpln.waypoints, depAlt, cruiseAlt, destAlt)
    normal_fpln.verticalProfile = profile

    if profile.tc then
        sasl.logDebug(string.format(
            "FPLN: T/C at %.1f NM from departure (leg %d, %.1f%% into leg), alt %d ft",
            profile.tc.distance_from_dep, profile.tc.waypoint_index,
            profile.tc.offset_fraction * 100, profile.tc.altitude))
    end

    if profile.td then
        sasl.logDebug(string.format(
            "FPLN: T/D at %.1f NM to destination (leg %d, %.1f%% into leg), alt %d ft",
            profile.td.distance_to_dest, profile.td.waypoint_index,
            profile.td.offset_fraction * 100, profile.td.altitude))
    end

    -- ============================================================
    -- FIRST PASS: Calculate IPU_nach, IPU_kon, sigma for each segment
    -- ============================================================
    local segments = {}
    local total_sigma = 0
    local total_distance = 0

    for i = 1, #normal_fpln.waypoints - 1 do
        local wp1 = legStart(i)
        local wp2 = normal_fpln.waypoints[i + 1]

        local IPU_nach = calcInitialBearing(wp1.lat, wp1.lon, wp2.lat, wp2.lon)
        local IPU_kon = calcFinalBearing(wp1.lat, wp1.lon, wp2.lat, wp2.lon)
        local sigma = IPU_kon - IPU_nach

        -- Normalize sigma to ±180
        sigma = normPM180(sigma)

        local S = calcGreatCircleDistance(wp1.lat, wp1.lon, wp2.lat, wp2.lon)

        segments[i] = {
            IPU_nach = IPU_nach,
            IPU_kon = IPU_kon,
            sigma = sigma,
            S = S
        }

        total_sigma = total_sigma + sigma
        total_distance = total_distance + S

        sasl.logDebug(string.format("  Segment %d: IPU_nach=%.2fdeg, IPU_kon=%.2fdeg, sigma=%.2fdeg, S=%.1f km",
            i, IPU_nach, IPU_kon, sigma, S))
    end

    -- ============================================================
    -- Calculate prefix sums (Σσв) and suffix sums (Σσп) of sigmas
    -- ============================================================
    local prefix_sigma = {} -- Σσв for each leg (sum of sigmas BEFORE this leg)
    local suffix_sigma = {} -- Σσп for each leg (sum of sigmas FROM this leg to end)

    -- Prefix sums: Σσв[i] = σ₁ + σ₂ + ... + σ(i-1)
    local acc = 0
    for i = 1, #normal_fpln.waypoints - 1 do
        prefix_sigma[i] = acc
        acc = acc + segments[i].sigma
    end

    -- Suffix sums: Σσп[i] = σᵢ + σ(i+1) + ... + σₙ
    acc = 0
    for i = #normal_fpln.waypoints - 1, 1, -1 do
        acc = acc + segments[i].sigma
        suffix_sigma[i] = acc
    end

    -- Calculate Fork (Вилка) = Σσ + ΔМв - ΔМп
    local vilka = total_sigma + magvar_departure - magvar_arrival
    normal_fpln.fork = truncate(vilka, 2)

    sasl.logDebug(string.format("FPLN: Fork = %.2f° (total conv=%.2f + dep mag dec=%.2f - arr mag dec=%.2f)",
        vilka, total_sigma, magvar_departure, magvar_arrival))

    -- ============================================================
    -- SECOND PASS: Calculate OZIPU and OZMPU for each segment
    -- Formulas from Soviet methodology:
    --   ОЗМПУв = ИПУппм - Σσв - ΔМв  (relative to departure)
    --   ОЗМПУп = ИПУппм + Σσп - ΔМп  (relative to arrival)
    -- ============================================================
    for i = 1, #normal_fpln.waypoints - 1 do
        local wp1 = normal_fpln.waypoints[i]
        local wp2 = normal_fpln.waypoints[i + 1]
        local seg = segments[i]

        -- ОЗМПУв = ИПУнач - Σσв - ΔМв (magnetic angle relative to departure)
        local OZMPU_v = norm360(seg.IPU_nach - prefix_sigma[i] - magvar_departure)

        -- ОЗМПУп = ИПУнач + Σσп - ΔМп (magnetic angle relative to arrival)
        local OZMPU_p = norm360(seg.IPU_nach + suffix_sigma[i] - magvar_arrival)

        -- Also calculate OZIPU values (true, without magvar correction)
        local OZIPU_v = norm360(seg.IPU_nach - prefix_sigma[i])
        local OZIPU_p = norm360(seg.IPU_nach + suffix_sigma[i])

        -- Store calculated values
        seg.OZIPU_v = OZIPU_v
        seg.OZMPU_v = OZMPU_v
        seg.OZIPU_p = OZIPU_p
        seg.OZMPU_p = OZMPU_p

        -- Get altitude info from vertical profile
        local wpAlt1 = profile.waypoint_altitudes[i]
        local wpAlt2 = profile.waypoint_altitudes[i + 1]
        local alt1_ft = (wpAlt1 and wpAlt1.altitude) or 0
        local alt2_ft = (wpAlt2 and wpAlt2.altitude) or 0
        local avg_alt_ft = (alt1_ft + alt2_ft) / 2

        if wpAlt1 then
            wp1.calcAltitude = wpAlt1.altitude
            wp1.flightPhase = wpAlt1.phase
            wp1.altConstraintMet = wpAlt1.constraint_met
        end

        -- Calculate flight path angle
        local dist_nm = seg.S / 1.852 -- Convert km to NM for FPA calculation
        local fpa = calcFlightPathAngle(dist_nm, alt1_ft, alt2_ft)

        -- Grid convergence from initial position to this waypoint (for legacy compatibility)
        local convergence = grid_convergence(initWp.lat, initWp.lon, legStart(i).lat, legStart(i).lon)

        sasl.logDebug(string.format(
            "NVU leg %d: IPU=%.2f° Σσв=%.2f° Σσп=%.2f° OZMPUv=%.2f° OZMPUp=%.2f° S=%.1f km",
            i, seg.IPU_nach, prefix_sigma[i], suffix_sigma[i], OZMPU_v, OZMPU_p, seg.S))

        -- Store values in waypoint for display
        wp1.distKm = truncate(seg.S, 1)
        wp1.trueCourse = truncate(seg.IPU_nach, 2)
        wp1.magTrack = truncate(OZMPU_v, 2)      -- Use ОЗМПУв as magnetic track
        wp1.convergence = truncate(seg.sigma, 2) -- Store segment sigma as "convergence"
        wp1.gridTA = truncate(OZIPU_v, 2)        -- Store ОЗИПУв as grid track angle
        wp1.flightPathAngle = truncate(fpa, 2)
        wp1.avgAltitude = math.floor(avg_alt_ft)

        -- Additional NVU-specific values
        wp1.OZMPU_v = truncate(OZMPU_v, 2)
        wp1.OZMPU_p = truncate(OZMPU_p, 2)

        -- Create NVU leg entry
        -- DTK uses ОЗМПУв (magnetic track relative to departure) for NVU navigation
        table.insert(nvu_navplan.Legs, {
            NAME = wp1.name .. "-" .. wp2.name,
            S = truncate(seg.S, 1),
            Z = 0,
            DTK = truncate(OZMPU_v, 2), -- ОЗМПУв is the track to fly
            distKm = truncate(seg.S, 1),
            trueCourse = truncate(seg.IPU_nach, 2),
            magTrack = truncate(OZMPU_v, 2),
            convergence = truncate(seg.sigma, 2),
            gridTA = truncate(OZIPU_v, 2),
            startLat = legStart(i).lat,
            startLon = legStart(i).lon,
            endLat = wp2.lat,
            endLon = wp2.lon,
            avgAltFt = math.floor(avg_alt_ft),
            fpa = truncate(fpa, 2),
            -- Soviet method specific values
            IPU_nach = truncate(seg.IPU_nach, 2),
            IPU_kon = truncate(seg.IPU_kon, 2),
            sigma = truncate(seg.sigma, 2),
            prefix_sigma = truncate(prefix_sigma[i], 2), -- Σσв
            suffix_sigma = truncate(suffix_sigma[i], 2), -- Σσп
            OZIPU_v = truncate(OZIPU_v, 2),
            OZMPU_v = truncate(OZMPU_v, 2),
            OZIPU_p = truncate(OZIPU_p, 2),
            OZMPU_p = truncate(OZMPU_p, 2)
        })
    end

    -- Update last waypoint altitude info
    local lastWpAlt = profile.waypoint_altitudes[#normal_fpln.waypoints]
    if lastWpAlt then
        lastWp.calcAltitude = lastWpAlt.altitude
        lastWp.flightPhase = lastWpAlt.phase
        lastWp.altConstraintMet = lastWpAlt.constraint_met
    end

    sasl.logDebug(string.format("FPLN: Total route distance: %.1f km", total_distance))
    sasl.logDebug(string.format("FPLN: Total meridian convergence (Σσ): %.2f°", total_sigma))

    lastWp.distKm = nil
    lastWp.trueCourse = nil
    lastWp.magTrack = nil
    lastWp.convergence = nil
    lastWp.gridTA = nil
    lastWp.flightPathAngle = nil

    sasl.logDebug("---------------------------------------")

    local first = normal_fpln.waypoints[1].name or ""
    local last = normal_fpln.waypoints[#normal_fpln.waypoints].name or ""
    nvu_navplan.Name = first .. "-" .. last
    nvu_navplan.init_pos = { initWp.lat, initWp.lon }
    nvu_navplan.vilka = truncate(vilka, 2)
    nvu_navplan.total_sigma = truncate(total_sigma, 2)
    nvu_navplan.magvar_departure = truncate(magvar_departure, 2)
    nvu_navplan.magvar_arrival = truncate(magvar_arrival, 2)

    -- Update display properties after route-level NVU metadata is current.
    syncFromFpln()

    if createPlan then
        set(nvu_navplan_changed, 1)
        setStatusLine(t("fpln.msg.generated_legs", { count = #nvu_navplan.Legs }))
    end
end

-- XNVU-matching NVU generation (backup: generateNVU above)
function generateNVU_XNVU(createPlan)
    createPlan = createPlan or false
    if #normal_fpln.waypoints < 2 then
        setStatusLine(t("fpln.msg.need_2_waypoints"))
        if normal_fpln.waypoints[1] then
            normal_fpln.waypoints[1].distKm = nil
            normal_fpln.waypoints[1].trueCourse = nil
            normal_fpln.waypoints[1].magTrack = nil
            normal_fpln.waypoints[1].convergence = nil
            normal_fpln.waypoints[1].gridTA = nil
            normal_fpln.waypoints[1].flightPathAngle = nil
        end
        return
    end

    for i, wp in ipairs(normal_fpln.waypoints) do
        if not wp.lat or not wp.lon then
            setStatusLine(t("fpln.msg.missing_coords", { name = (wp.name or tostring(i)) }))
            return
        end
    end

    if createPlan then
        nvu_navplan.Legs = {}
    end

    local function truncate(num, dec)
        return math.floor(num * 10 ^ dec) / 10 ^ dec
    end

    local MAGVAR_SIGN = -1 -- set to -1 if X-Plane magvar sign is opposite of XNVU (east-positive)
    local DEBUG_NVU_XNVU = true
    local function getMagVar(lat, lon)
        return (sasl.getMagneticVariation(lat, lon) or 0) * MAGVAR_SIGN
    end

    nvu_navplan.calcMode = "xnvu"
    nvu_navplan.magvar_sign = MAGVAR_SIGN

    local function angleTo360(a)
        a = a % 360
        if a < 0 then a = a + 360 end
        return a
    end

    local function remainder(x, y)
        return x - y * math.floor((x / y) + 0.5)
    end

    local function calcBearing360(lat1, lon1, lat2, lon2)
        return angleTo360(calcBearing(lat1, lon1, lat2, lon2))
    end

    local function isSimilar(lat1, lon1, lat2, lon2)
        local margin = 0.0001 -- DEFAULT_WAYPOINT_MARGIN from XNVU (deg)
        return math.abs(lat1 - lat2) <= margin and math.abs(lon1 - lon2) <= margin
    end

    local function calcForkXNVU(lat1, lon1, lat2, lon2)
        if isSimilar(lat1, lon1, lat2, lon2) then
            return 0.0
        end
        local m1 = getMagVar(lat1, lon1)
        local m2 = getMagVar(lat2, lon2)
        local to = calcBearing360(lat1, lon1, lat2, lon2)
        local fr = remainder(calcBearing360(lat2, lon2, lat1, lon1) + 180.0, 360.0)
        local fork = remainder(m1 - m2 + fr - to, 360.0)
        return fork
    end

    sasl.logDebug("--------------- Generating NVU legs (XNVU) ---------------")

    local initWp = normal_fpln.waypoints[1]
    local lastWp = normal_fpln.waypoints[#normal_fpln.waypoints]

    -- Compute magnetic variation per waypoint (XNVU style)
    for _, wp in ipairs(normal_fpln.waypoints) do
        wp.magVar = getMagVar(wp.lat, wp.lon)
    end

    normal_fpln.initPosMagvar = math.floor((initWp.magVar or 0) * 100) / 100
    normal_fpln.initPosLat = initWp.lat
    normal_fpln.initPosLon = initWp.lon

    local depAlt = initWp.altitude or 0
    local destAlt = lastWp.altitude or 0
    local cruiseAlt = fpln_cruise_alt or 35000

    local profile = calculateVerticalProfile(normal_fpln.waypoints, depAlt, cruiseAlt, destAlt)
    normal_fpln.verticalProfile = profile

    if profile.tc then
        sasl.logDebug(string.format(
            "FPLN: T/C at %.1f NM from departure (leg %d, %.1f%% into leg), alt %d ft",
            profile.tc.distance_from_dep, profile.tc.waypoint_index,
            profile.tc.offset_fraction * 100, profile.tc.altitude))
    end

    if profile.td then
        sasl.logDebug(string.format(
            "FPLN: T/D at %.1f NM to destination (leg %d, %.1f%% into leg), alt %d ft",
            profile.td.distance_to_dest, profile.td.waypoint_index,
            profile.td.offset_fraction * 100, profile.td.altitude))
    end

    local routeFork = calcForkXNVU(initWp.lat, initWp.lon, lastWp.lat, lastWp.lon)
    normal_fpln.fork = math.floor(routeFork * 100) / 100

    local finalMagVar = getMagVar(lastWp.lat, lastWp.lon)
    normal_fpln.finalMagvar = math.floor(finalMagVar * 100) / 100

    sasl.logDebug(string.format(
        "FPLN: Fork = %.2f (XNVU calc_fork, init magvar=%.2f, final magvar=%.2f)",
        normal_fpln.fork, initWp.magVar or 0, finalMagVar))
    if DEBUG_NVU_XNVU then
        sasl.logDebug(string.format(
            "FPLN-XNVU: Fork raw=%.4f, initMagVar=%.4f, finalMagVar=%.4f, magvar_sign=%d",
            routeFork, initWp.magVar or 0, finalMagVar, MAGVAR_SIGN))
    end

    local totalDistKm = 0
    local Spas = 0
    local e_prev = 0

    for i = 1, #normal_fpln.waypoints - 1 do
        local wp1 = normal_fpln.waypoints[i]
        local wp2 = normal_fpln.waypoints[i + 1]

        local wpAlt1 = profile.waypoint_altitudes[i]
        local wpAlt2 = profile.waypoint_altitudes[i + 1]

        local alt1_ft = (wpAlt1 and wpAlt1.altitude) or 0
        local alt2_ft = (wpAlt2 and wpAlt2.altitude) or 0

        if wpAlt1 then
            wp1.calcAltitude = wpAlt1.altitude
            wp1.flightPhase = wpAlt1.phase
            wp1.altConstraintMet = wpAlt1.constraint_met
        end

        local avg_alt_ft = (alt1_ft + alt2_ft) / 2

        local dist_km = calcDistanceSpherical(wp1.lat, wp1.lon, wp2.lat, wp2.lon)
        local dist_nm = dist_km / 1.852
        local fpa = calcFlightPathAngle(dist_nm, alt1_ft, alt2_ft)

        if isSimilar(wp1.lat, wp1.lon, wp2.lat, wp2.lon) then
            wp1.trueCourse = 0
            wp1.magTrack = 0
            wp1.convergence = 0
            wp1.gridTA = 0
            wp1.distKm = 0
            wp1.flightPathAngle = 0
            wp1.avgAltitude = math.floor(avg_alt_ft)

            table.insert(nvu_navplan.Legs, {
                NAME = wp1.name .. "-" .. wp2.name,
                S = 0,
                Z = 0,
                DTK = 0,
                distKm = 0,
                trueCourse = 0,
                magTrack = 0,
                convergence = 0,
                gridTA = 0,
                startLat = wp1.lat,
                startLon = wp1.lon,
                endLat = wp2.lat,
                endLon = wp2.lon,
                avgAltFt = math.floor(avg_alt_ft),
                fpa = 0,
                calcMode = "xnvu"
            })
        else
            local ipu = calcBearing360(wp1.lat, wp1.lon, wp2.lat, wp2.lon) -- True course
            local mpu = angleTo360(ipu - (wp1.magVar or 0))                -- Magnetic course

            local ozmpuv = angleTo360(ipu - (initWp.magVar or 0))
            ozmpuv = angleTo360(ozmpuv + e_prev)
            local e = calcBearing360(initWp.lat, initWp.lon, wp2.lat, wp2.lon) -
                (calcBearing360(wp2.lat, wp2.lon, initWp.lat, initWp.lon) - 180)
            e_prev = e
            local ozmpup = angleTo360(ozmpuv + routeFork)

            wp1.trueCourse = truncate(ipu, 3)
            wp1.magTrack = truncate(mpu, 2)
            wp1.convergence = truncate(e_prev, 3)
            wp1.gridTA = truncate(ozmpuv, 2)
            wp1.distKm = truncate(dist_km, 1)
            wp1.flightPathAngle = truncate(fpa, 2)
            wp1.avgAltitude = math.floor(avg_alt_ft)

            if DEBUG_NVU_XNVU then
                local ipu_raw = calcBearing(wp1.lat, wp1.lon, wp2.lat, wp2.lon)
                sasl.logDebug(string.format(
                    "FPLN-XNVU leg %d: WPT1(%.6f,%.6f) WPT2(%.6f,%.6f) IPUraw=%.6f IPU=%.3f MPU=%.3f OZMPUv=%.3f OZMPUp=%.3f e_prev=%.3f e_next=%.3f",
                    i,
                    wp1.lat or 0, wp1.lon or 0,
                    wp2.lat or 0, wp2.lon or 0,
                    ipu_raw, ipu, mpu, ozmpuv, ozmpup,
                    (wp1.convergence or 0), e_prev))
            end

            table.insert(nvu_navplan.Legs, {
                NAME = wp1.name .. "-" .. wp2.name,
                S = truncate(dist_km, 1),
                Z = 0,
                DTK = truncate(ozmpuv, 3),
                distKm = truncate(dist_km, 1),
                trueCourse = truncate(ipu, 3),
                magTrack = truncate(mpu, 2),
                convergence = truncate(e_prev, 3),
                gridTA = truncate(ozmpuv, 2),
                startLat = wp1.lat,
                startLon = wp1.lon,
                endLat = wp2.lat,
                endLon = wp2.lon,
                avgAltFt = math.floor(avg_alt_ft),
                fpa = truncate(fpa, 2),
                calcMode = "xnvu"
            })
        end

        totalDistKm = totalDistKm + (wp1.distKm or 0)
        wp1.Spas = Spas
        Spas = Spas + (wp1.distKm or 0)
        wp1.S = wp1.distKm or 0
        wp1.LPT = 5
    end

    local lastWpAlt = profile.waypoint_altitudes[#normal_fpln.waypoints]
    if lastWpAlt then
        lastWp.calcAltitude = lastWpAlt.altitude
        lastWp.flightPhase = lastWpAlt.phase
        lastWp.altConstraintMet = lastWpAlt.constraint_met
    end

    lastWp.S = 0
    lastWp.Spas = Spas
    lastWp.Srem = 0

    local remaining = Spas
    for i = 1, #normal_fpln.waypoints - 1 do
        local wp = normal_fpln.waypoints[i]
        wp.Srem = remaining
        remaining = remaining - (wp.S or 0)
    end

    sasl.logDebug(string.format("FPLN: Total route distance: %.1f km", totalDistKm))

    -- Update display properties
    syncFromFpln()

    if createPlan then
        lastWp.distKm = nil
        lastWp.trueCourse = nil
        lastWp.magTrack = nil
        lastWp.convergence = nil
        lastWp.gridTA = nil
        lastWp.flightPathAngle = nil

        sasl.logDebug("---------------------------------------")

        local first = normal_fpln.waypoints[1].name or ""
        local last = normal_fpln.waypoints[#normal_fpln.waypoints].name or ""
        nvu_navplan.Name = first .. "-" .. last
        nvu_navplan.init_pos = { initWp.lat, initWp.lon }
        set(nvu_navplan_changed, 1)
        setStatusLine(t("fpln.msg.generated_legs", { count = #nvu_navplan.Legs }))
    end
end

function update()
    local current_hash = computeWaypointsHash()
    if current_hash ~= prev_waypoints_hash then
        prev_waypoints_hash = current_hash
        generateNVU()
        updateFplnViaFields()
    end

    if not editorUiActive then return end
    syncFromFpln()

    updateAll(components_static)
    updateAll(components_legs)
end

function onMouseDown(component, x, y, button)
    if not isVisible() then return false end
    if button ~= MB_LEFT then return false end
    if isProceduresVisible() then
        local p = get(position)
        local panel_w = p[3]
        local list_right = PROCEDURE_MINIMAP_X - PROC_MINIMAP_GAP
        local rows = getProcedureRows(activeProcedureSlot)
        if #rows > PROCEDURE_LIST_MAX_VISIBLE then
            local scrollbarX = list_right - 13
            if x >= scrollbarX and x <= scrollbarX + 12 and y >= PROCEDURE_LIST_TOP and y <= PROCEDURE_LIST_BOTTOM then
                local relY = y - PROCEDURE_LIST_TOP
                local newOffset = gui_scrollbar_offsetForClick(relY, PROCEDURE_LIST_BOTTOM - PROCEDURE_LIST_TOP,
                    #rows, PROCEDURE_LIST_MAX_VISIBLE, "vertical")
                procedure_scroll_offset = math.floor(newOffset + 0.5)
                clampProcedureScroll()
                return true
            end
        end

        if x >= 4 and x <= list_right - 14 and y >= PROCEDURE_LIST_TOP and y <= PROCEDURE_LIST_BOTTOM then
            local row = math.floor((PROCEDURE_LIST_BOTTOM - y) / PROCEDURE_LIST_ROW_HEIGHT) + 1
            if row >= 1 and row <= PROCEDURE_LIST_MAX_VISIBLE then
                selectProcedureListRow(row)
                return true
            end
        end
        return false
    end
    if not isRouteVisible() then return false end

    local totalWaypoints = #normal_fpln.waypoints
    local maxVisible = getMaxVisibleWaypoints()
    if totalWaypoints <= maxVisible then return false end

    local pos = get(position)
    local w = pos[3]
    local scrollbarX = w - 15
    local scrollbarY = LEG_LIST_TOP
    local scrollbarHeight = maxVisible * FPLN_LEG_HEIGHT
    local scrollbarWidth = 12

    if x >= scrollbarX and x <= scrollbarX + scrollbarWidth and y >= scrollbarY and y <= scrollbarY + scrollbarHeight then
        local relY = y - scrollbarY
        local thumbPos, thumbHeight = gui_scrollbar_thumbPos(fpln_scroll_offset, scrollbarHeight, totalWaypoints,
            maxVisible, 20, "vertical")
        if relY >= thumbPos and relY <= thumbPos + thumbHeight then
            gui_scrollbar_startDrag(scrollbarState, relY, fpln_scroll_offset)
        else
            local newOffset = gui_scrollbar_offsetForClick(relY, scrollbarHeight, totalWaypoints, maxVisible, "vertical")
            fpln_scroll_offset = math.floor(newOffset + 0.5)
        end
        return true
    end

    return false
end

function onMouseMove(component, x, y, button)
    if not isVisible() then return false end
    if not scrollbarState.dragging then return false end

    local totalWaypoints = #normal_fpln.waypoints
    local maxVisible = getMaxVisibleWaypoints()
    if totalWaypoints <= maxVisible then
        gui_scrollbar_stopDrag(scrollbarState)
        return false
    end

    local scrollbarHeight = maxVisible * FPLN_LEG_HEIGHT
    local relY = y - LEG_LIST_TOP
    local newOffset = gui_scrollbar_dragOffset(scrollbarState, relY, scrollbarHeight, totalWaypoints, maxVisible, 20,
        "vertical")
    if newOffset ~= nil then
        fpln_scroll_offset = math.floor(newOffset + 0.5)
    end
    return true
end

function onMouseUp(component, x, y, button)
    if button == MB_LEFT and scrollbarState.dragging then
        gui_scrollbar_stopDrag(scrollbarState)
        return true
    end
    return false
end

function onMouseWheel(component, x, y, button, parentX, parentY, value)
    if not isVisible() then return false end

    if isProceduresVisible() then
        local rows = getProcedureRows(activeProcedureSlot)
        local maxScroll = math.max(0, #rows - PROCEDURE_LIST_MAX_VISIBLE)
        if value > 0 then
            procedure_scroll_offset = math.max(0, procedure_scroll_offset - 1)
        elseif value < 0 then
            procedure_scroll_offset = math.min(maxScroll, procedure_scroll_offset + 1)
        end
        return true
    end

    if not isRouteVisible() then return false end

    local maxScroll = math.max(0, #normal_fpln.waypoints - getMaxVisibleWaypoints())

    if value > 0 then
        fpln_scroll_offset = math.max(0, fpln_scroll_offset - 1)
    elseif value < 0 then
        fpln_scroll_offset = math.min(maxScroll, fpln_scroll_offset + 1)
    end

    return true
end

local pos = get(position)
local width = pos[3]
local height = pos[4]
local PANEL_PADDING = 4
local TAB_STRIP_HEIGHT = 22
local TAB_STRIP_Y = height - TAB_STRIP_HEIGHT
local TAB_BUTTON_W = math.floor((width - PANEL_PADDING * 2 - 4) / 2)
local ROUTE_INPUT_Y = TAB_STRIP_Y - ROUTE_INPUT_HEIGHT - 5
local ACTION_BUTTON_HEIGHT = 24
local ACTION_ROW_1_Y = ROUTE_INPUT_Y - ACTION_BUTTON_HEIGHT - 6
local ACTION_ROW_2_Y = ACTION_ROW_1_Y - ACTION_BUTTON_HEIGHT - 6
local ROUTE_STATUS_HEIGHT = 18
local ROUTE_STATUS_GAP = 5
local ROUTE_STATUS_Y = ACTION_ROW_2_Y - ROUTE_STATUS_GAP - ROUTE_STATUS_HEIGHT
local PROC_ROW_HEIGHT = 22
local PROC_FIELD_ROW_1_Y = TAB_STRIP_Y - PROC_ROW_HEIGHT - 8
local PROC_FIELD_ROW_2_Y = PROC_FIELD_ROW_1_Y - PROC_ROW_HEIGHT - 7
local PROC_SLOT_ROW_Y = PROC_FIELD_ROW_2_Y - PROC_ROW_HEIGHT - 10
local PROC_LIST_HEADER_Y = PROC_SLOT_ROW_Y - 30
PROC_MINIMAP_GAP = 6
local BOTTOM_BUTTONS_HEIGHT = 0

-- Header for leg list (table-like column labels)
local LEG_HEADER_HEIGHT = 22
-- The visible leg list occupies the area between these Y values
LEG_LIST_TOP = BOTTOM_BUTTONS_HEIGHT + 2
LEG_LIST_BOTTOM = ROUTE_STATUS_Y - ROUTE_STATUS_GAP - LEG_HEADER_HEIGHT
LEG_CLIP_X = 4
LEG_CLIP_W = width - 8
PROCEDURE_LIST_TOP = BOTTOM_BUTTONS_HEIGHT + 2
PROCEDURE_LIST_BOTTOM = PROC_LIST_HEADER_Y - 2
PROCEDURE_LIST_ROW_HEIGHT = 22
PROCEDURE_LIST_MAX_VISIBLE = math.max(1, math.floor((PROCEDURE_LIST_BOTTOM - PROCEDURE_LIST_TOP) / PROCEDURE_LIST_ROW_HEIGHT))
PROCEDURE_MINIMAP_W = 142
PROCEDURE_MINIMAP_X = width - PANEL_PADDING - PROCEDURE_MINIMAP_W
PROCEDURE_MINIMAP_H = PROCEDURE_LIST_BOTTOM - PROCEDURE_LIST_TOP + LEG_HEADER_HEIGHT

local buttons_pos = {}
local function actionRow(y, names)
    local pitch = (width - PANEL_PADDING * 2 + 4) / #names
    for i, name in ipairs(names) do
        local x = math.floor((i - 1) * pitch)
        buttons_pos[name] = { PANEL_PADDING + x, y, math.floor(i * pitch) - x - 4, ACTION_BUTTON_HEIGHT }
    end
end
actionRow(ACTION_ROW_1_Y, { "button_browse", "button_save_fms", "button_simbrief", "button_kln" })
actionRow(ACTION_ROW_2_Y, { "button_add_wpt", "button_remove_wpt", "button_generate_nvu" })

local Kln = request("main_panel/nvu/fpln_kln.lua")
local function crossfillKln()
    local snapshot, err, detail = Kln.build(normal_fpln)
    if not snapshot then
        setStatusLine(t("fpln.msg." .. err, { name = detail, count = detail }))
        return
    end
    local message = { t("fpln.msg.kln_confirm", { count = snapshot.count }), snapshot.summary }
    if snapshot.procedures ~= "" then
        message[#message + 1] = snapshot.procedures
        message[#message + 1] = t("fpln.msg.kln_fixes")
    end
    showMessageBox({
        title = "KLN-90B", msgType = "confirm", message = table.concat(message, "\n"),
        onConfirm = function()
            local ok, result = pcall(Kln.send, snapshot)
            if not ok then
                sasl.logWarning("KLN crossfill failed: " .. tostring(result))
                result = "kln_failed"
            end
            setStatusLine(t("fpln.msg." .. result, { count = snapshot.count }))
        end,
    })
end

getMaxVisibleWaypoints = function()
    return math.max(1, math.floor((LEG_LIST_BOTTOM - LEG_LIST_TOP) / FPLN_LEG_HEIGHT))
end

local function draw_fpln_table_header(panel_width)
    local theme = type(getTheme) == "function" and getTheme() or nil
    local colors = theme and theme.colors or {}
    local divider_color = (colors.line and colors.line.subtle) or { 0.14, 0.18, 0.23, 1 }
    local label_color = (colors.textPalette and colors.textPalette.secondary) or { 0.72, 0.76, 0.82, 1 }
    local table_x = 4
    local table_w = math.max(0, panel_width - 23)
    local header_y = LEG_LIST_BOTTOM
    local row_area_h = math.max(0, LEG_LIST_BOTTOM - LEG_LIST_TOP)
    local base_x = 5 -- rows are placed at x = 5 (see editor_fpln_leg instances)
    local header_font = FPLN_TABLE_HEADER_FONT_SIZE

    gui_efbTableFrame(table_x, LEG_LIST_TOP, table_w, header_y + LEG_HEADER_HEIGHT, LEG_HEADER_HEIGHT)

    -- Hairline under each occupied row only; empty rows stay plain inset.
    local visible_rows = math.min(getMaxVisibleWaypoints(), #(normal_fpln and normal_fpln.waypoints or {}) - fpln_scroll_offset)
    for i = 1, visible_rows do
        local row_y = LEG_LIST_BOTTOM - i * FPLN_LEG_HEIGHT
        if row_y > LEG_LIST_TOP then
            gui_efbTableRowDivider(table_x + 1, row_y, table_w - 2)
        end
    end

    local text_y = header_y + (LEG_HEADER_HEIGHT - header_font) / 2 + 3
    local x = base_x + FPLN_TABLE_X0
    for i, col in ipairs(FPLN_TABLE_COLUMNS) do
        local label = col.label or (col.key and t(col.key))
        if label then
            -- Same 3 px inset as the cell values (gui_textfield), so labels sit over their data.
            local text_x = x + col.w / 2
            if col.align == TEXT_ALIGN_LEFT then
                text_x = x + 3
            elseif col.align == TEXT_ALIGN_RIGHT then
                text_x = x + col.w - 3
            end
            sasl.gl.drawText(avia_font, text_x, text_y, label, header_font, false, false,
                col.align or TEXT_ALIGN_CENTER, label_color)
        end
        x = x + col.w
        if i < #FPLN_TABLE_COLUMNS then
            -- Column dividers only in the header row; the body is separated by row hairlines.
            sasl.gl.drawLine(x, header_y + 4, x, header_y + LEG_HEADER_HEIGHT - 4, divider_color)
        end
    end
end

local function draw_procedure_list(panel_width)
    local theme = type(getTheme) == "function" and getTheme() or nil
    local colors = theme and theme.colors or {}
    local label_color = (colors.textPalette and colors.textPalette.secondary) or { 0.72, 0.76, 0.82, 1 }
    local value_color = (colors.textPalette and colors.textPalette.primary) or { 0.88, 0.92, 0.95, 1 }
    local table_x = 4
    local table_w = math.max(0, PROCEDURE_MINIMAP_X - PROC_MINIMAP_GAP - table_x)
    local list_h = math.max(0, PROCEDURE_LIST_BOTTOM - PROCEDURE_LIST_TOP)
    local rows, icao, err, mode = getProcedureRows(activeProcedureSlot)
    local cfg = mode == "runway" and activeRunwayConfig() or activeProcedureConfig()

    clampProcedureScroll()
    gui_efbTableFrame(table_x, PROCEDURE_LIST_TOP, table_w, PROC_LIST_HEADER_Y + LEG_HEADER_HEIGHT, LEG_HEADER_HEIGHT)
    local title_key = mode == "runway" and "fpln.proc.runway_title"
        or (mode == "transition" and "fpln.proc.transition_title" or "fpln.proc.list_title")
    sasl.gl.drawText(avia_font, table_x + 10, PROC_LIST_HEADER_Y + 6,
        t(title_key, { kind = cfg.empty, airport = icao or "----" }), 12, false, false,
        TEXT_ALIGN_LEFT, label_color)

    if err == "missing_airport" then
        sasl.gl.drawText(avia_font, table_x + 10, PROCEDURE_LIST_BOTTOM - 34, t("fpln.proc.empty_airport"),
            12, false, false, TEXT_ALIGN_LEFT, label_color)
    elseif err == "missing_procedure" then
        sasl.gl.drawText(avia_font, table_x + 10, PROCEDURE_LIST_BOTTOM - 34, t("fpln.proc.empty_transition"),
            12, false, false, TEXT_ALIGN_LEFT, label_color)
    elseif err == "missing_cifp" then
        sasl.gl.drawText(avia_font, table_x + 10, PROCEDURE_LIST_BOTTOM - 34,
            t("fpln.proc.empty_cifp", { airport = icao or "----" }), 12, false, false, TEXT_ALIGN_LEFT, label_color)
    elseif #rows == 0 then
        sasl.gl.drawText(avia_font, table_x + 10, PROCEDURE_LIST_BOTTOM - 34,
            t(mode == "runway" and "fpln.proc.empty_runway_list" or "fpln.proc.empty_list", { airport = icao or "----" }),
            12, false, false, TEXT_ALIGN_LEFT, label_color)
    end

    if #rows > PROCEDURE_LIST_MAX_VISIBLE then
        sasl.gl.drawText(avia_font, table_x + table_w - 10, PROC_LIST_HEADER_Y + 6,
            string.format("%d-%d / %d", procedure_scroll_offset + 1,
                math.min(procedure_scroll_offset + PROCEDURE_LIST_MAX_VISIBLE, #rows), #rows),
            10, false, false, TEXT_ALIGN_RIGHT, label_color)

        local scrollbarX = table_x + table_w - 13
        local scrollbarHeight = list_h
        sasl.gl.drawRectangle(scrollbarX, PROCEDURE_LIST_TOP, 12, scrollbarHeight, getColor("line.subtle"))
        local thumbPos, thumbHeight = gui_scrollbar_thumbPos(procedure_scroll_offset, scrollbarHeight, #rows,
            PROCEDURE_LIST_MAX_VISIBLE, 20, "vertical")
        sasl.gl.drawRectangle(scrollbarX + 1, PROCEDURE_LIST_TOP + thumbPos, 10, thumbHeight, getColor("line.primary"))
    end

    local current = normal_fpln.procedures and normal_fpln.procedures[activeProcedureSlot] or nil
    for i = 1, PROCEDURE_LIST_MAX_VISIBLE do
        local row = rows[procedure_scroll_offset + i]
        local procedure = row and row.procedure or nil
        local y = PROCEDURE_LIST_BOTTOM - i * PROCEDURE_LIST_ROW_HEIGHT
        if y >= PROCEDURE_LIST_TOP then
            local is_current = false
            if current and procedure and current.ident == procedure.ident then
                if row.rowType == "transition" then
                    is_current = (current.transition or "") == (row.transition or "")
                else
                    is_current = (not row.transition or row.transition == "" or current.transition == row.transition)
                end
            end
            -- Current procedure: flat elevated fill (design 11.2); others: hairline below.
            if is_current then
                sasl.gl.drawRectangle(table_x + 1, y, table_w - 2, PROCEDURE_LIST_ROW_HEIGHT,
                    getColor("base.panelElevated"))
            end
            if row and y > PROCEDURE_LIST_TOP then
                gui_efbTableRowDivider(table_x + 1, y, table_w - 2)
            end
            if row then
                local label
                if row.rowType == "runway" then
                    label = runwayRowLabel(row)
                elseif row.rowType == "transition" then
                    label = transitionRowLabel(row)
                else
                    label = procedureRowLabel(procedure, row.transition)
                end
                sasl.gl.drawText(avia_font, table_x + 10, y + 6, label,
                    12, false, false, TEXT_ALIGN_LEFT, value_color)
            end
        end
    end
end

function draw()
    if not isVisible() then return end

    if not isRouteVisible() and not isProceduresVisible() then
        drawAll(components_static)
        return
    end

    local pos = get(position)
    local w = pos[3]

    if isRouteVisible() then
        local totalWaypoints = #normal_fpln.waypoints
        local maxVisible = getMaxVisibleWaypoints()
        if totalWaypoints > maxVisible then
        local scrollbarX = w - 15
        local scrollbarY = LEG_LIST_TOP
        local scrollbarHeight = maxVisible * FPLN_LEG_HEIGHT

        sasl.gl.drawRectangle(scrollbarX, scrollbarY, 12, scrollbarHeight, getColor("line.subtle"))

        local thumbPos, thumbHeight = gui_scrollbar_thumbPos(fpln_scroll_offset, scrollbarHeight, totalWaypoints,
            maxVisible, 20, "vertical")
        sasl.gl.drawRectangle(scrollbarX + 1, scrollbarY + thumbPos, 10, thumbHeight, getColor("line.primary"))

        end
    end

    drawAll(components_static)

    if isRouteVisible() then
        -- Flat tabs: one line.primary rule under the strip (design 7.2).
        sasl.gl.drawRectangle(PANEL_PADDING, TAB_STRIP_Y - 2, w - PANEL_PADDING * 2, 1, getColor("line.primary"))
        draw_fpln_table_header(w)
        local totalWaypoints = #normal_fpln.waypoints
        local maxVisible = getMaxVisibleWaypoints()
        if totalWaypoints > maxVisible then
            -- Visible range, right-aligned in the header cell above the (unlabelled) × column.
            sasl.gl.drawText(avia_font, w - 25, LEG_LIST_BOTTOM + 7,
                string.format("%d-%d / %d", fpln_scroll_offset + 1,
                    math.min(fpln_scroll_offset + maxVisible, totalWaypoints), totalWaypoints),
                11, false, false, TEXT_ALIGN_RIGHT, getColor("textPalette.muted"))
        end
        sasl.gl.setClipArea(LEG_CLIP_X, LEG_LIST_TOP, LEG_CLIP_W, LEG_LIST_BOTTOM - LEG_LIST_TOP)
        drawAll(components_legs)
        sasl.gl.resetClipArea()
    elseif isProceduresVisible() then
        sasl.gl.drawRectangle(PANEL_PADDING, TAB_STRIP_Y - 2, w - PANEL_PADDING * 2, 1, getColor("line.primary"))
        draw_procedure_list(w)
    end
end

components_static = {
    gui_button {
        position = { PANEL_PADDING, TAB_STRIP_Y, TAB_BUTTON_W, TAB_STRIP_HEIGHT },
        text = function() return t("fpln.subtab.route") end,
        flat = true,
        selected = function() return getFplnSubtab() == "route" end,
        textColor = function() return gui_efbTabTextColor(getFplnSubtab() == "route") end,
        visible = isVisible,
        onMouseClick = function()
            switchFplnSubTab("route")
        end,
    },
    gui_button {
        position = { PANEL_PADDING + TAB_BUTTON_W + 4, TAB_STRIP_Y, TAB_BUTTON_W, TAB_STRIP_HEIGHT },
        text = function() return t("fpln.subtab.procedures") end,
        flat = true,
        selected = function() return getFplnSubtab() == "procedures" end,
        textColor = function() return gui_efbTabTextColor(getFplnSubtab() == "procedures") end,
        visible = isVisible,
        onMouseClick = function()
            inferProcedureContextFromWaypoints()
            switchFplnSubTab("procedures")
            setActiveProcedureSlot(activeProcedureSlot)
        end,
    },
    -- Route string input (using property)
    gui_textfield {
        position = { PANEL_PADDING, ROUTE_INPUT_Y, width - PANEL_PADDING * 2, ROUTE_INPUT_HEIGHT },
        data = fplnProps.routeString,
        onSetData = applyRouteString,
        label = function() return t("fpln.label.route") end,
        inputType = "string",
        max_length = 256,
        visible = isRouteVisible,
    },
    -- DMS format toggle (using property)
    gui_switch {
        position = { width - 74, ROUTE_STATUS_Y, 68, ROUTE_STATUS_HEIGHT },
        data = fplnProps.useDms,
        label = function() return t("fpln.label.dms") end,
        visible = isRouteVisible,
    },
    gui_textfield {
        position = { PANEL_PADDING, PROC_FIELD_ROW_1_Y, 80, PROC_ROW_HEIGHT },
        data = fplnProps.depAirport,
        onSetData = applyProcedureContext,
        label = function() return t("fpln.label.dep") end,
        inputType = "string",
        max_length = 4,
        visible = isProceduresVisible,
    },
    gui_button {
        position = { PANEL_PADDING + 86, PROC_FIELD_ROW_1_Y, 70, PROC_ROW_HEIGHT },
        text = function()
            local runway = runwayDisplay(get(fplnProps.depRunway))
            return runway ~= "" and ("RWY " .. runway) or t("fpln.label.rwy")
        end,
        color = function() return fpln_tab_button_color(activeRunwaySide == "dep" and procedure_list_mode == "runway") end,
        visible = isProceduresVisible,
        onMouseClick = function() setActiveRunwaySelector("dep") end,
    },
    gui_button {
        position = { PANEL_PADDING + 162, PROC_FIELD_ROW_1_Y, 118, PROC_ROW_HEIGHT },
        text = function() return procedureLabel(normal_fpln.procedures and normal_fpln.procedures.sid, "SID") end,
        color = function() return fpln_tab_button_color(activeProcedureSlot == "sid") end,
        visible = isProceduresVisible,
        onMouseClick = function() setActiveProcedureSlot("sid") end,
    },
    gui_button {
        position = { PANEL_PADDING + 286, PROC_FIELD_ROW_1_Y, 96, PROC_ROW_HEIGHT },
        text = function() return transitionButtonLabel() end,
        color = function() return fpln_tab_button_color(procedure_list_mode == "transition") end,
        visible = isProceduresVisible,
        onMouseClick = function() setActiveTransitionSelector(activeProcedureSlot) end,
    },
    gui_textfield {
        position = { PANEL_PADDING, PROC_FIELD_ROW_2_Y, 80, PROC_ROW_HEIGHT },
        data = fplnProps.arrAirport,
        onSetData = applyProcedureContext,
        label = function() return t("fpln.label.arr") end,
        inputType = "string",
        max_length = 4,
        visible = isProceduresVisible,
    },
    gui_button {
        position = { PANEL_PADDING + 86, PROC_FIELD_ROW_2_Y, 70, PROC_ROW_HEIGHT },
        text = function()
            local runway = runwayDisplay(get(fplnProps.arrRunway))
            return runway ~= "" and ("RWY " .. runway) or t("fpln.label.rwy")
        end,
        color = function()
            return fpln_tab_button_color(activeRunwaySide == "arr" and procedure_list_mode == "runway")
        end,
        visible = isProceduresVisible,
        onMouseClick = function()
            setActiveRunwaySelector("arr")
        end,
    },
    gui_button {
        position = { PANEL_PADDING + 162, PROC_FIELD_ROW_2_Y, 118, PROC_ROW_HEIGHT },
        text = function() return procedureLabel(normal_fpln.procedures and normal_fpln.procedures.star, "STAR") end,
        color = function() return fpln_tab_button_color(activeProcedureSlot == "star") end,
        visible = isProceduresVisible,
        onMouseClick = function() setActiveProcedureSlot("star") end,
    },
    gui_button {
        position = { PANEL_PADDING + 286, PROC_FIELD_ROW_2_Y, 96, PROC_ROW_HEIGHT },
        text = function() return procedureLabel(normal_fpln.procedures and normal_fpln.procedures.approach, "APP") end,
        color = function() return fpln_tab_button_color(activeProcedureSlot == "approach") end,
        visible = isProceduresVisible,
        onMouseClick = function() setActiveProcedureSlot("approach") end,
    },
    gui_switch {
        position = { PANEL_PADDING, PROC_SLOT_ROW_Y, 90, PROC_ROW_HEIGHT },
        data = fplnProps.includeRNAV,
        onSetData = applyProcedureContext,
        label = function() return t("fpln.label.include_rnav") end,
        visible = isProceduresVisible,
    },
    gui_button {
        position = { PANEL_PADDING + 96, PROC_SLOT_ROW_Y, 90, PROC_ROW_HEIGHT },
        text = function() return t("fpln.btn.proc_auto") end,
        color = gui_efbButtonColor("primary"),
        visible = isProceduresVisible,
        onMouseClick = function() autoSelectProcedures() end,
    },
    editor_fpln_procedure_minimap {
        position = { PROCEDURE_MINIMAP_X, PROCEDURE_LIST_TOP, PROCEDURE_MINIMAP_W, PROCEDURE_MINIMAP_H },
        visible = isProceduresVisible,
    },
    -- Bottom action buttons
    gui_button {
        position = buttons_pos["button_add_wpt"],
        text = function() return t("fpln.btn.add_wpt") end,
        visible = isRouteVisible,
        onMouseClick = addFplnWaypoint,
    },
    gui_button {
        position = buttons_pos["button_remove_wpt"],
        text = function() return t("fpln.btn.remove_wpt") end,
        color = gui_efbButtonColor("destructive"),
        visible = isRouteVisible,
        onMouseClick = removeFplnWaypoint,
    },
    gui_button {
        position = buttons_pos["button_generate_nvu"],
        text = function() return t("fpln.btn.generate_nvu") end,
        color = gui_efbButtonColor("primary"), -- the panel's output action
        visible = isRouteVisible,
        onMouseClick = function() generateNVU(true) end,
    },
    gui_button {
        position = buttons_pos["button_browse"],
        text = function() return t("fpln.btn.browse") end,
        visible = isRouteVisible,
        onMouseClick = browseFMS,
    },
    gui_button {
        position = buttons_pos["button_save_fms"],
        text = function() return t("fpln.btn.save_fms") end,
        visible = isRouteVisible,
        onMouseClick = browseFMSForSave,
    },
    gui_label {
        position = { 4, ROUTE_STATUS_Y, width - 86, ROUTE_STATUS_HEIGHT },
        text = function()
            local simbrief_text = simbrief_file_text()
            if simbrief_text ~= nil and simbrief_text ~= "" then
                return simbrief_text
            end
            if fms_filename ~= "" then
                local pathInfo = ""
                if fms_browse_path ~= "" and fms_browse_path ~= getDefaultFMSPath() then
                    local shortPath = string.match(fms_browse_path, "[^/\\]+[/\\][^/\\]+$") or fms_browse_path
                    pathInfo = " [" .. shortPath .. "]"
                end
                return t("fpln.msg.file", { filename = fms_filename .. ".fms" }) .. pathInfo
            else
                return t("fpln.msg.no_file")
            end
        end,
        size = 9,
        color = function() return getColor("textPalette.muted") end,
        visible = isRouteVisible,
    },
    gui_button {
        position = buttons_pos["button_kln"],
        text = function() return t("fpln.btn.kln") end,
        visible = isRouteVisible,
        enabled = function() return not isParsingActive end,
        onMouseClick = crossfillKln,
    },
    gui_button {
        position = buttons_pos["button_simbrief"],
        text = function()
            local state = get_simbrief_state()
            if state and state.status == "loading" then
                return t("fpln.btn.simbrief_loading")
            end
            return t("fpln.btn.simbrief")
        end,
        enabled = function()
            local state = get_simbrief_state()
            return not (state and state.status == "loading")
        end,
        visible = isRouteVisible,
        onMouseClick = importSimBrief,
    },
}

-- Dynamically add FPLN waypoint rows (virtual scrolling)
local LEG_START_Y = LEG_LIST_BOTTOM - FPLN_LEG_HEIGHT
components_legs = {}
for i = 1, getMaxVisibleWaypoints() do
    local visibleIndex = i
    local yPos = LEG_START_Y - (i - 1) * FPLN_LEG_HEIGHT
    table.insert(components_legs, editor_fpln_leg {
        position = { 5, yPos, width - 20, FPLN_LEG_HEIGHT },
        legData = function()
            local actualIndex = visibleIndex + fpln_scroll_offset
            return normal_fpln.waypoints[actualIndex]
        end,
        legIndex = function()
            return visibleIndex + fpln_scroll_offset
        end,
        legLast = function()
            local actualIndex = visibleIndex + fpln_scroll_offset
            return actualIndex == #normal_fpln.waypoints
        end,
        visible = function()
            local actualIndex = visibleIndex + fpln_scroll_offset
            return isRouteVisible() and normal_fpln.waypoints[actualIndex] ~= nil
        end,
    })
end

components = {}
for _, component in ipairs(components_static) do
    table.insert(components, component)
end
for _, component in ipairs(components_legs) do
    table.insert(components, component)
end
