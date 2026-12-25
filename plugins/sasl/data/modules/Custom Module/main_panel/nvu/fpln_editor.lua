-- Standalone NVU flight plan editor
-- Main container for the tabbed flight plan editor

-- Load GUI framework
include("gui/gui_init.lua")
local FlightPlanDistance = request("main_panel/nvu/fpln_distance.lua")

defineProperty("embeddedMode", false)
local embedded_mode = true

-- Layout constants (shared with tab components via globals)
FPLN_DEFAULT_WIDTH = 1800
FPLN_DEFAULT_HEIGHT = 900
HEADER_HEIGHT = 44     -- Compact sub-tab strip
FOOTER_HEIGHT = 34
CONTENT_TOP_MARGIN = 0 -- Space for route input field on FPLN tab

-- Leg row configuration (globals for tab components)
-- Visible rows (determines window size and scroll behavior)
MAX_VISIBLE_NVU_LEGS = 32
MAX_VISIBLE_FPLN_WAYPOINTS = 32
NVU_LEG_HEIGHT = 20
FPLN_LEG_HEIGHT = 20
BUTTON_ROW_OFFSET = -30

-- Scroll offsets (global for tab components)
nvu_scroll_offset = 0
fpln_scroll_offset = 0
fpln_use_dms = true
-- Desired cruise altitude (feet, default FL350)
fpln_cruise_alt = 35000
setCruiseAltitude = function(altitude)
    fpln_cruise_alt = altitude
end
-- Fixed window height (decoupled from visible row counts)
--fpln_editor_size = fpln_editor_size or createProperty({ FPLN_DEFAULT_WIDTH, FPLN_DEFAULT_HEIGHT })
if not fpln_editor_size then
    fpln_editor_size = createProperty({ FPLN_DEFAULT_WIDTH, FPLN_DEFAULT_HEIGHT })
end
_G.NVU_SHARED = _G.NVU_SHARED or {}
if not nvu_navplan then
    nvu_navplan = _G.NVU_SHARED.navplan or {
        Name = "",
        ShortDesc = "",
        LongDesc = "",
        init_pos = nil,
        Legs = {},
    }
    _G.NVU_SHARED.navplan = nvu_navplan
end
if not nvu_navplan_changed then
    _G.NVU_SHARED.navplan_changed = _G.NVU_SHARED.navplan_changed or createProperty(1)
    nvu_navplan_changed = _G.NVU_SHARED.navplan_changed
end
if not PA3 then
    PA3 = _G.NVU_SHARED.PA3 or {
        Configuration = {
            Visibility = {
                NDBs = true,
                VORs = true,
                APTs = true,
                FIXes = false,
                RSBNs = true,
                Airways_High = false,
                Airways_Low = false,
            },
        },
    }
    _G.NVU_SHARED.PA3 = PA3
end
PA3.Configuration = PA3.Configuration or {}
PA3.Configuration.Visibility = PA3.Configuration.Visibility or {
    NDBs = true,
    VORs = true,
    APTs = true,
    FIXes = false,
    RSBNs = true,
    Airways_High = false,
    Airways_Low = false,
}
if not getPA3Visibility then
    function getPA3Visibility(key)
        return PA3 and PA3.Configuration and PA3.Configuration.Visibility and PA3.Configuration.Visibility[key]
    end
end
if not setPA3Visibility then
    function setPA3Visibility(key, value)
        PA3.Configuration.Visibility[key] = value == true
    end
end
local initial_size = get(fpln_editor_size)
local init_w = (initial_size and initial_size[1]) or FPLN_DEFAULT_WIDTH
local init_h = (initial_size and initial_size[2]) or FPLN_DEFAULT_HEIGHT
contentHeight = init_h - HEADER_HEIGHT - FOOTER_HEIGHT
font = avia_font
-- Shared state (globals for tab components)
filename = ""
activeTab = "map"

-- FPLN sub-tab state (exposed via functions to ensure global access)
local _fpln_subtab = "route"
function setFplnSubtab(tab)
    if tab ~= "procedures" then
        tab = "route"
    end
    _fpln_subtab = tab
end

function getFplnSubtab()
    return _fpln_subtab
end

-- Make functions globally accessible for all subcomponents
_G.setFplnSubtab = setFplnSubtab
_G.getFplnSubtab = getFplnSubtab

load_nvu_plan = nil

-- Normal flight plan data structure
normal_fpln = _G.NVU_SHARED.normal_fpln or {
    routeString = "",
    waypoints = {},
    procedureContext = {
        depAirport = "",
        depRunway = "",
        arrAirport = "",
        arrRunway = "",
    },
    procedures = {
        includeRNAV = false,
        sid = nil,
        star = nil,
        approach = nil,
    },
    procedureRoute = {
        legs = {},
        missedApproach = {},
        selections = {},
    },
}
_G.NVU_SHARED.normal_fpln = normal_fpln
_G.normal_fpln = normal_fpln

defineProperty("active_fpln_dist", globalPropertyi("tu154b2/custom/payload/active_fpln_dist"))

local function publish_active_flight_plan_distance()
    set(active_fpln_dist, FlightPlanDistance.from_waypoints(normal_fpln.waypoints) or 0)
end

-- Dependencies
json = require("json")
include("nav_funcs")
include("i18n/i18n.lua")
simbrief_service = request("main_panel/nvu/simbrief_service.lua")
simbrief_session = {}
simbrief_username = createProperty("")
include("vertical_profile")

-- Custom type for RSBN beacons (not in X-Plane navdata)
NAV_RSBN = 100

-- Navaid types to search (era-appropriate for Tu-154)
local NAVAID_TYPES = { NAV_VOR, NAV_NDB, NAV_AIRPORT, NAV_FIX }

-- resolveWaypointCoords is defined in nav_funcs.lua (shared with moving_map)

-- Find ALL matching navaids for an identifier (across all types)
-- Returns a table of matches with full details for user disambiguation
-- Only returns EXACT ID matches (case-insensitive)
function findAllMatchingNavaids(name)
    if not name or name == "" then return {} end

    name = string.upper(string.match(name, "^%s*(.-)%s*$") or name)
    if name == "" then return {} end

    local matches = {}
    local typeNames = {
        [NAV_AIRPORT] = "Airport",
        [NAV_VOR] = "VOR",
        [NAV_NDB] = "NDB",
        [NAV_FIX] = "FIX"
    }

    for _, navType in ipairs(NAVAID_TYPES) do
        local ref
        if navType == NAV_AIRPORT then
            ref = findNavAid(nil, name, nil, nil, nil, navType)
        else
            ref = findNavAid(name, name, nil, nil, nil, navType)
        end

        if ref ~= NAV_NOT_FOUND then
            local nType, lat, lon, alt, freq, heading, id, navName, hasDME = getNavAidInfo(ref)
            if lat and lon and id and string.upper(id) == name then
                local displayName = navName or ""

                table.insert(matches, {
                    type = nType,
                    typeName = typeNames[nType] or "Unknown",
                    lat = lat,
                    lon = lon,
                    altitude = alt or 0,
                    frequency = freq or 0,
                    id = id,
                    name = displayName,
                    hasDME = hasDME or false
                })
                sasl.logDebug(string.format("FPLN: Found %s '%s' at %.4f, %.4f",
                    typeNames[nType] or "Unknown", id, lat, lon))
            end
        end
    end

    sasl.logDebug(string.format("FPLN: findAllMatchingNavaids('%s') found %d exact matches", name, #matches))
    return matches
end

-- Make translation function globally accessible
_G.t = t

-- Status line state (exposed via function to avoid local copy issue)
local _status_line = ""
function setStatusLine(text)
    _status_line = text
end

function getStatusLine()
    return _status_line
end

-- Make functions globally accessible for subcomponents
_G.setStatusLine = setStatusLine
_G.getStatusLine = getStatusLine

-- ============================================
-- NAVAID PICKER API (for duplicate navaid disambiguation)
-- ============================================
navaid_picker_state = {
    active = false,
    matches = {},      -- Array of navaid objects from findAllMatchingNavaids()
    selectedIndex = 1, -- Currently highlighted row (1-based)
    scrollOffset = 0,  -- Scroll position
    callback = nil,    -- Function to call with selected navaid (or nil on cancel)
    originalName = ""  -- The identifier being resolved
}

-- Show the navaid picker dialog
-- name: waypoint identifier being resolved
-- matches: array of navaid objects from findAllMatchingNavaids()
-- callback: function(selected) called when user selects (nil if cancelled)
function showNavaidPicker(name, matches, callback)
    navaid_picker_state = {
        active = true,
        matches = matches,
        selectedIndex = 1,
        scrollOffset = 0,
        callback = callback,
        originalName = name
    }
end

_G.showNavaidPicker = showNavaidPicker

-- Tab switching function (global for tab components)
function switchTab(tabName)
    activeTab = tabName
end

-- ============================================
-- FILE BROWSER API (defined here so tabs can use it)
-- ============================================
file_browser_config = {
    extension = ".fms",
    title = "Select File",
    return_tab = "map",
    default_path = "",
    mode = "load",         -- "load" or "save"
    initial_filename = "", -- Initial filename for save mode
    on_load = nil,
    on_save = nil,
    no_files_message = "No files found",
}

browse_path = ""

file_browser_state = {
    active = false
}

function openFileBrowser(config)
    file_browser_config.extension = config.extension or ".fms"
    file_browser_config.title = config.title or "Select File"
    file_browser_config.return_tab = config.return_tab or "fpln"
    file_browser_config.default_path = config.default_path or ""
    file_browser_config.mode = config.mode or "load"
    file_browser_config.initial_filename = config.initial_filename or ""
    file_browser_config.on_load = config.on_load
    file_browser_config.on_save = config.on_save
    file_browser_config.no_files_message = config.no_files_message or
        ("No " .. file_browser_config.extension .. " files found")
    browse_path = file_browser_config.default_path
    setStatusLine("Loading...")
    file_browser_state.active = true
end

-- ============================================
-- MESSAGE BOX API (modal alerts and confirmations)
-- ============================================
message_box_state = {
    active = false,
    title = "",
    message = "",
    msgType = "info", -- "info", "warning", "error", "confirm"
    onConfirm = nil,
    onCancel = nil,
}

-- Show a modal message box
-- config.title: dialog title string
-- config.message: message body text (may contain newlines)
-- config.msgType: "info", "warning", "error", or "confirm" (default "info")
--   "confirm" shows OK + Cancel buttons; all others show OK only
-- config.onConfirm: optional callback when OK/Yes is clicked
-- config.onCancel: optional callback when Cancel/No is clicked (confirm only)
function showMessageBox(config)
    message_box_state.active = true
    message_box_state.title = config.title or ""
    message_box_state.message = config.message or ""
    message_box_state.msgType = config.msgType or "info"
    message_box_state.onConfirm = config.onConfirm
    message_box_state.onCancel = config.onCancel
end

_G.showMessageBox = showMessageBox

simbrief_summary_state = {
    active = false,
    title = "",
    lines = {},
}

local function simbrief_summary_trim(value)
    if type(value) ~= "string" then
        return ""
    end
    return string.match(value, "^%s*(.-)%s*$") or ""
end

local function simbrief_summary_join(parts, sep)
    local items = {}
    for _, part in ipairs(parts or {}) do
        local text = simbrief_summary_trim(part)
        if text ~= "" then
            items[#items + 1] = text
        end
    end
    return table.concat(items, sep or " ")
end

local function simbrief_summary_ellipsis(value, max_len)
    local text = simbrief_summary_trim(value)
    max_len = math.max(8, tonumber(max_len) or 64)
    if #text <= max_len then
        return text
    end
    return string.sub(text, 1, max_len - 3) .. "..."
end

local function simbrief_summary_warning_text(code)
    local mapping = {
        missing_route = "fpln.simbrief.warning.missing_route",
        missing_perfload = "fpln.simbrief.warning.missing_perfload",
        missing_alternate = "fpln.simbrief.warning.missing_alternate",
        missing_alternate_altitude = "fpln.simbrief.warning.missing_alternate_altitude",
        pax_clamped = "fpln.simbrief.warning.pax_clamped",
        cargo_clamped = "fpln.simbrief.warning.cargo_clamped",
    }
    local key = mapping[code]
    if key then
        return t(key)
    end
    return tostring(code)
end

local function simbrief_summary_row(label, value)
    return {
        label = label or "",
        value = value or "",
    }
end

local function simbrief_summary_append_wrapped(lines, prefix, text, max_len, continuation_prefix)
    local cleaned = simbrief_summary_trim(text)
    if cleaned == "" then
        return
    end

    local width = math.max(16, tonumber(max_len) or 72)
    local first_prefix = prefix or ""
    local next_prefix = continuation_prefix or string.rep(" ", #first_prefix)
    local current = first_prefix

    for token in string.gmatch(cleaned, "%S+") do
        local candidate = current == first_prefix and (current .. token) or (current .. " " .. token)
        if #candidate <= width then
            current = candidate
        else
            if simbrief_summary_trim(current) ~= "" then
                lines[#lines + 1] = current
            end
            current = next_prefix .. token
        end
    end

    if simbrief_summary_trim(current) ~= "" then
        lines[#lines + 1] = current
    end
end

local function showSimBriefSummaryDialog(config)
    local payload = type(config) == "table" and config.payload or {}
    local route = type(payload.route) == "table" and payload.route or {}
    local perfload = type(payload.perfload) == "table" and payload.perfload or {}
    local flight = type(payload.flight) == "table" and payload.flight or {}
    local warnings = type(payload.warnings) == "table" and payload.warnings or {}
    local route_ok = config and config.route_ok == true
    local perf_ok = config and config.perf_ok == true

    local pax_total = (tonumber(perfload.zone_1) or 0) + (tonumber(perfload.zone_2) or 0) +
        (tonumber(perfload.zone_4) or 0) + (tonumber(perfload.zone_5) or 0) + (tonumber(perfload.zone_6) or 0)
    local cargo_total = (tonumber(perfload.cargo_1) or 0) + (tonumber(perfload.cargo_2) or 0)
    local fuel_total = tonumber(perfload.target_total_fuel) or tonumber(perfload.requested_total_fuel) or 0
    local route_string = simbrief_summary_trim(route.route_string or "")

    local flight_ident = simbrief_summary_join({
        flight.airline,
        flight.flight_number,
    }, "")

    local flight_line = simbrief_summary_join({
        flight_ident,
        simbrief_summary_join({
            flight.origin,
            flight.destination,
        }, " -> "),
    }, "  ")

    local alternate_text = simbrief_summary_trim(flight.alternate)
    if alternate_text == "" then
        alternate_text = t("fpln.simbrief.value.none")
    end

    local warning_lines = {}
    for _, warning in ipairs(warnings) do
        warning_lines[#warning_lines + 1] = simbrief_summary_warning_text(warning)
    end

    local lines = {
        tostring(payload.summary or "SimBrief"),
    }

    if flight_line ~= "" then
        lines[#lines + 1] = flight_line
    end

    lines[#lines + 1] = ""
    lines[#lines + 1] = route_ok and t("fpln.simbrief.status.route_ok") or t("fpln.simbrief.status.route_missing")
    lines[#lines + 1] = perf_ok and t("fpln.simbrief.status.perf_ok") or t("fpln.simbrief.status.perf_missing")
    lines[#lines + 1] = ""
    lines[#lines + 1] = t("fpln.simbrief.label.route") .. ": " .. simbrief_summary_join({
        flight.origin,
        flight.destination,
    }, " -> ")
    lines[#lines + 1] = t("fpln.simbrief.label.alternate") .. ": " .. alternate_text
    lines[#lines + 1] = t("fpln.simbrief.label.waypoints") .. ": " .. tostring(#(route.waypoints or {}))
    lines[#lines + 1] = t("fpln.simbrief.label.main_fl") .. ": " .. tostring(perfload.main_fl or "--")
    lines[#lines + 1] = t("fpln.simbrief.label.main_dist") .. ": " .. tostring(perfload.main_dist or "--")
    lines[#lines + 1] = t("fpln.simbrief.label.alt_dist") .. ": " .. tostring(perfload.alt_dist or "--")
    lines[#lines + 1] = t("fpln.simbrief.label.pax") .. ": " .. tostring(pax_total)
    lines[#lines + 1] = t("fpln.simbrief.label.cargo") .. ": " .. tostring(cargo_total)
    lines[#lines + 1] = t("fpln.simbrief.label.fuel_total") .. ": " .. tostring(math.floor(fuel_total + 0.5))
    lines[#lines + 1] = t("fpln.simbrief.label.taxi_fuel") .. ": " .. tostring(perfload.taxi_fuel or "--")
    lines[#lines + 1] = t("fpln.simbrief.label.pax_split") .. ": " .. string.format(
        "1:%d 2:%d 4:%d 5:%d 6:%d",
        tonumber(perfload.zone_1) or 0,
        tonumber(perfload.zone_2) or 0,
        tonumber(perfload.zone_4) or 0,
        tonumber(perfload.zone_5) or 0,
        tonumber(perfload.zone_6) or 0
    )
    lines[#lines + 1] = t("fpln.simbrief.label.cargo_split") .. ": " .. string.format(
        "1:%d 2:%d",
        tonumber(perfload.cargo_1) or 0,
        tonumber(perfload.cargo_2) or 0
    )
    lines[#lines + 1] = t("fpln.simbrief.label.tank_plan") .. ": " .. string.format(
        "1:%d 4:%d 2L:%d 2R:%d 3L:%d 3R:%d",
        tonumber(perfload.tank_1) or 0,
        tonumber(perfload.tank_4) or 0,
        tonumber(perfload.tank_2L) or 0,
        tonumber(perfload.tank_2R) or 0,
        tonumber(perfload.tank_3L) or 0,
        tonumber(perfload.tank_3R) or 0
    )

    if route_string ~= "" then
        lines[#lines + 1] = ""
        simbrief_summary_append_wrapped(
            lines,
            t("fpln.simbrief.label.route_preview") .. ": ",
            route_string,
            78
        )
    end

    lines[#lines + 1] = ""
    if #warning_lines > 0 then
        lines[#lines + 1] = t("fpln.simbrief.label.warnings", { count = #warning_lines })
        for _, line in ipairs(warning_lines) do
            lines[#lines + 1] = "- " .. line
        end
    else
        lines[#lines + 1] = t("fpln.simbrief.label.clean_import")
    end

    sasl.logDebug(string.format(
        "[SimBrief] showSimBriefSummaryDialog title=%s line_count=%d",
        tostring(t("fpln.simbrief.dialog.title")),
        #lines
    ))

    simbrief_summary_state.title = t("fpln.simbrief.dialog.title")
    simbrief_summary_state.lines = lines
    simbrief_summary_state.active = true
end

_G.showSimBriefSummaryDialog = showSimBriefSummaryDialog

-- Add search path for editor components
addSearchPath(moduleDirectory .. "/Custom Module/main_panel/nvu/editor")

defineProperty("vn_state", globalPropertyi("tu154b2/custom/nvu/vn/state"))

-- Content area dimensions for tab components
local tabContentHeight = contentHeight
local tabContentY = FOOTER_HEIGHT
local DOCK_WIDTH = 430
local DOCK_GAP = 12
local DOCK_RIGHT_PAD = 12
local DOCK_HEIGHT = tabContentHeight
local ROUTE_PANEL_HEIGHT = math.floor(DOCK_HEIGHT * 0.45)
local NVU_PANEL_HEIGHT = DOCK_HEIGHT - ROUTE_PANEL_HEIGHT - DOCK_GAP
local theme = getTheme()
local PANEL_TITLE_HEIGHT = theme.titleBarHeight or 20
local TAB_BAR_PAD_X = 24
local TAB_BAR_Y = init_h - HEADER_HEIGHT + 6
local TAB_HEIGHT = 32
local TAB_GAP = 12
local TAB_MAP_WIDTH = 112
local TAB_PA3_WIDTH = 152
local TAB_VN_WIDTH = 134

pos_background = createProperty({ 0, 0, init_w, init_h })
pos_tab_map = createProperty({ TAB_BAR_PAD_X, TAB_BAR_Y, TAB_MAP_WIDTH, TAB_HEIGHT })
pos_tab_pa3 = createProperty({ TAB_BAR_PAD_X + TAB_MAP_WIDTH + TAB_GAP, TAB_BAR_Y, TAB_PA3_WIDTH, TAB_HEIGHT })
pos_tab_vn = createProperty({
    TAB_BAR_PAD_X + TAB_MAP_WIDTH + TAB_PA3_WIDTH + TAB_GAP * 2,
    TAB_BAR_Y,
    TAB_VN_WIDTH,
    TAB_HEIGHT,
})
pos_nvu_panel = createProperty({ init_w - DOCK_WIDTH - DOCK_RIGHT_PAD, tabContentY, DOCK_WIDTH,
    NVU_PANEL_HEIGHT })
pos_nvu_panel_content = createProperty({ 0, 0, DOCK_WIDTH, NVU_PANEL_HEIGHT - PANEL_TITLE_HEIGHT })
pos_fpln_map = createProperty({ 0, tabContentY, init_w - DOCK_WIDTH - DOCK_RIGHT_PAD, DOCK_HEIGHT })
pos_route_panel = createProperty({ init_w - DOCK_WIDTH - DOCK_RIGHT_PAD,
    tabContentY + NVU_PANEL_HEIGHT + DOCK_GAP, DOCK_WIDTH, ROUTE_PANEL_HEIGHT })
pos_route_panel_content = createProperty({ 0, 0, DOCK_WIDTH, ROUTE_PANEL_HEIGHT - PANEL_TITLE_HEIGHT })
pos_pa3 = createProperty({ 0, tabContentY, init_w, tabContentHeight })
pos_vn = createProperty({ 0, tabContentY, init_w, tabContentHeight })
pos_vertical = createProperty({ 0, tabContentY, init_w - DOCK_WIDTH - DOCK_RIGHT_PAD, tabContentHeight })
pos_filebrowser = createProperty({ 0, 0, init_w, init_h })
pos_navaid_picker = createProperty({ 0, 0, init_w, init_h })
pos_simbrief_summary = createProperty({ 0, 0, init_w, init_h })
pos_message_box = createProperty({ 0, 0, init_w, init_h })

local last_size = { init_w, init_h }

local function logSet(name, vals)
    if not vals then
        sasl.logInfo("FPLN applyLayout set " .. name .. " = nil")
        return
    end
    sasl.logInfo(string.format("FPLN applyLayout set %s = {%.1f, %.1f, %.1f, %.1f}",
        name, vals[1] or 0, vals[2] or 0, vals[3] or 0, vals[4] or 0))
end

local function applyLayout(w, h)
    sasl.logInfo(string.format(
        "FPLN applyLayout: w=%d h=%d content=%d dockH=%d routeH=%d nvuH=%d",
        w,
        h,
        h - HEADER_HEIGHT - FOOTER_HEIGHT,
        (h - HEADER_HEIGHT - FOOTER_HEIGHT),
        math.floor((h - HEADER_HEIGHT - FOOTER_HEIGHT) * 0.45),
        (h - HEADER_HEIGHT - FOOTER_HEIGHT) - math.floor((h - HEADER_HEIGHT - FOOTER_HEIGHT) * 0.45) -
        DOCK_GAP
    ))
    contentHeight = h - HEADER_HEIGHT - FOOTER_HEIGHT
    tabContentHeight = contentHeight
    tabContentY = FOOTER_HEIGHT
    DOCK_HEIGHT = tabContentHeight
    ROUTE_PANEL_HEIGHT = math.floor(DOCK_HEIGHT * 0.45)
    NVU_PANEL_HEIGHT = DOCK_HEIGHT - ROUTE_PANEL_HEIGHT - DOCK_GAP

    local v
    v = { 0, 0, w, h }
    logSet("pos_background", v)
    set(pos_background, v)
    local tab_y = h - HEADER_HEIGHT + 6
    v = { TAB_BAR_PAD_X, tab_y, TAB_MAP_WIDTH, TAB_HEIGHT }
    logSet("pos_tab_map", v)
    set(pos_tab_map, v)
    v = { TAB_BAR_PAD_X + TAB_MAP_WIDTH + TAB_GAP, tab_y, TAB_PA3_WIDTH, TAB_HEIGHT }
    logSet("pos_tab_pa3", v)
    set(pos_tab_pa3, v)
    v = { TAB_BAR_PAD_X + TAB_MAP_WIDTH + TAB_PA3_WIDTH + TAB_GAP * 2, tab_y, TAB_VN_WIDTH, TAB_HEIGHT }
    logSet("pos_tab_vn", v)
    set(pos_tab_vn, v)

    v = { w - DOCK_WIDTH - DOCK_RIGHT_PAD, tabContentY, DOCK_WIDTH, NVU_PANEL_HEIGHT }
    logSet("pos_nvu_panel", v)
    set(pos_nvu_panel, v)
    v = { 0, 0, DOCK_WIDTH, NVU_PANEL_HEIGHT - PANEL_TITLE_HEIGHT }
    logSet("pos_nvu_panel_content", v)
    set(pos_nvu_panel_content, v)

    v = { 0, tabContentY, w - DOCK_WIDTH - DOCK_RIGHT_PAD, DOCK_HEIGHT }
    logSet("pos_fpln_map", v)
    set(pos_fpln_map, v)

    v = { w - DOCK_WIDTH - DOCK_RIGHT_PAD, tabContentY + NVU_PANEL_HEIGHT + DOCK_GAP,
        DOCK_WIDTH, ROUTE_PANEL_HEIGHT }
    logSet("pos_route_panel", v)
    set(pos_route_panel, v)
    v = { 0, 0, DOCK_WIDTH, ROUTE_PANEL_HEIGHT - PANEL_TITLE_HEIGHT }
    logSet("pos_route_panel_content", v)
    set(pos_route_panel_content, v)

    v = { 0, tabContentY, w, tabContentHeight }
    logSet("pos_pa3", v)
    set(pos_pa3, v)
    v = { 0, tabContentY, w, tabContentHeight }
    logSet("pos_vn", v)
    set(pos_vn, v)
    v = { 0, tabContentY, w - DOCK_WIDTH - DOCK_RIGHT_PAD, tabContentHeight }
    logSet("pos_vertical", v)
    set(pos_vertical, v)
    v = { 0, 0, w, h }
    logSet("pos_filebrowser", v)
    set(pos_filebrowser, v)
    v = { 0, 0, w, h }
    logSet("pos_navaid_picker", v)
    set(pos_navaid_picker, v)
    v = { 0, 0, w, h }
    logSet("pos_simbrief_summary", v)
    set(pos_simbrief_summary, v)
    v = { 0, 0, w, h }
    logSet("pos_message_box", v)
    set(pos_message_box, v)
end

local function isMapTabVisible()
    return activeTab == "map"
end

local function isPa3TabVisible()
    return activeTab == "pa3"
end

local function isVnTabVisible()
    return activeTab == "vn"
end

local function editor_accent_color()
    local theme = type(getTheme) == "function" and getTheme() or nil
    return (theme and theme.colors and theme.colors.value)
        or ((W8 and W8.ACCENT) or { 0.153, 0.565, 0.820, 1 })
end

local function theme_color(path, fallback)
    if type(getColor) == "function" then
        local color = getColor(path)
        if color then
            return color
        end
    end
    return fallback
end

local function editor_tab_button_color(is_active)
    local base = theme_color("base.panelInner", { 0.059, 0.082, 0.110, 1 })
    if is_active then
        return editor_accent_color()
    end
    return base
end

local function editor_tab_text_color(is_active)
    if is_active then
        return theme_color("textPalette.primary", { 0.902, 0.922, 0.945, 1 })
    end
    return theme_color("textPalette.secondary", { 0.655, 0.690, 0.741, 1 })
end

local function draw_editor_shell()
    local pos = get(pos_background)
    local width = pos[3]
    local height = pos[4]
    local divider = theme_color("line.primary", { 0.184, 0.227, 0.275, 1 })
    local subtle = theme_color("line.subtle", { 0.122, 0.153, 0.200, 1 })

    sasl.gl.drawRectangle(0, FOOTER_HEIGHT, width, 1, divider)
    sasl.gl.setClipArea(8, 0, width - 318, FOOTER_HEIGHT)
    sasl.gl.drawText(avia_font, 10, 10, getStatusLine() or "", 14, false, false,
        TEXT_ALIGN_LEFT, editor_tab_text_color(true))
    sasl.gl.resetClipArea()
    sasl.gl.drawRectangle(0, height - HEADER_HEIGHT, width, 1, divider)
    sasl.gl.drawRectangle(0, height - HEADER_HEIGHT - 1, width, 1, subtle)
end

components = {
    -- Background (using gui framework)
    gui_background {
        position = pos_background,
        alpha = embedded_mode and 1 or 0.9,
        showFrame = not embedded_mode,
        frameMargin = embedded_mode and 0 or 5,
        headerHeight = embedded_mode and 0 or 30,
        footerHeight = FOOTER_HEIGHT,
    },

    gui_textfield {
        position = { init_w - 300, 5, 290, 24 },
        label = "SimBrief",
        data = simbrief_username,
        inputType = "string",
        max_length = 64,
    },

    -- ===== TAB BUTTONS (using gui framework) =====
    gui_button {
        position = pos_tab_map,
        text = function() return t("tab.map") end,
        color = function()
            return editor_tab_button_color(activeTab == "map")
        end,
        textColor = function()
            return editor_tab_text_color(activeTab == "map")
        end,
        fontSize = 13,
        onMouseClick = function()
            switchTab("map")
        end
    },
    gui_button {
        position = pos_tab_pa3,
        text = function() return t("tab.pa3") end,
        color = function()
            return editor_tab_button_color(activeTab == "pa3")
        end,
        textColor = function()
            return editor_tab_text_color(activeTab == "pa3")
        end,
        fontSize = 13,
        onMouseClick = function()
            switchTab("pa3")
        end
    },
    gui_button {
        position = pos_tab_vn,
        text = function() return t("tab.vn") end,
        color = function()
            return editor_tab_button_color(activeTab == "vn")
        end,
        textColor = function()
            return editor_tab_text_color(activeTab == "vn")
        end,
        fontSize = 13,
        onMouseClick = function()
            switchTab("vn")
        end
    },

    -- ===== TAB CONTENT COMPONENTS =====
    gui_panel {
        position = pos_nvu_panel,
        title = gui_utf8Upper(t("tab.nvu")), -- CAPS section title (design 4.3)
        visible = isMapTabVisible,
        components = {
            editor_tab_nvu {
                position = pos_nvu_panel_content,
            },
        },
    },
    editor_tab_fpln_map {
        position = pos_fpln_map,
        -- Drawn into its own FBO; the map throttles its redraws itself. No SASL fpsLimit:
        -- its frame counter is off by one, so at 60 fps a limit of 30 or 50 redraws only
        -- every 4th or 3rd frame (15 / 20 fps). See updateMapDrawThrottle (fpln_map/render.lua).
        fbo = true,
        visible = isMapTabVisible,
    },
    gui_panel {
        position = pos_route_panel,
        title = gui_utf8Upper(t("tab.fpln")),
        visible = isMapTabVisible,
        components = {
            editor_tab_fpln {
                position = pos_route_panel_content,
            },
        },
    },
    editor_tab_pa3 {
        position = pos_pa3,
        visible = isPa3TabVisible,
    },
    editor_tab_virtual_navigator {
        position = pos_vn,
        visible = isVnTabVisible,
    },
    -- File browser modal overlay
    editor_tab_filebrowser {
        position = pos_filebrowser,
    },

    -- Navaid picker modal
    editor_navaid_picker {
        position = pos_navaid_picker,
    },

    -- SimBrief summary modal
    editor_simbrief_summary {
        position = pos_simbrief_summary,
    },

    -- Message box modal (highest z-order, renders on top of everything)
    gui_modal {
        position = pos_message_box,
        state = message_box_state,
        width = 420,
        height = 200,
        title = function() return message_box_state.title end,
        okText = function()
            if message_box_state.msgType == "confirm" then
                return t("msgbox.btn.yes")
            end
            return "OK"
        end,
        cancelText = function()
            if message_box_state.msgType == "confirm" then
                return t("msgbox.btn.no")
            end
            return nil
        end,
        renderContent = function(_state, x, y, w, h)
            local message = tostring(message_box_state.message or "")
            if message == "" then
                message = "[empty message]"
            end
            local contentX = tonumber(x) or 0
            local contentY = tonumber(y) or 0
            local contentH = tonumber(h) or 120
            -- Message type color
            local msgColor = { 0.9, 0.9, 0.9, 1 }
            if message_box_state.msgType == "error" then
                msgColor = { 1, 0.5, 0.4, 1 }
            elseif message_box_state.msgType == "warning" then
                msgColor = { 1, 0.85, 0.4, 1 }
            end
            -- Draw message text (supports newlines via multiple drawText calls)
            local lines = {}
            for line in (message .. "\n"):gmatch("([^\n]*)\n") do
                table.insert(lines, line)
            end
            local lineHeight = 16
            local maxLines = math.max(1, math.floor((contentH - 8) / lineHeight))
            local startY = contentY + contentH - lineHeight
            for i = 1, math.min(#lines, maxLines) do
                local line = lines[i]
                sasl.gl.drawText(avia_font, contentX + 15, startY - (i - 1) * lineHeight,
                    line, 13, false, false, TEXT_ALIGN_LEFT, msgColor)
            end
        end,
        onConfirm = function(state)
            if state and state.onConfirm then
                state.onConfirm()
            end
        end,
        onCancel = function(state)
            if state and state.onCancel then
                state.onCancel()
            end
        end,
    },
}

-- Explicitly draw all components (ensures all tabs are rendered)
function draw()
    drawAll(components)
    draw_editor_shell()
end

-- SASL updates hidden windows too. Give focused fields one last update on close.
local wasVisible = false
editorUiActive = false

function update()
    local windowVisible = isEditorWindowVisible()
    PA3.previewOpen = windowVisible and isPa3TabVisible()
    editorUiActive = windowVisible or wasVisible
    wasVisible = windowVisible

    publish_active_flight_plan_distance()
    local current_size = get(fpln_editor_size)
    if current_size and (current_size[1] ~= last_size[1] or current_size[2] ~= last_size[2]) then
        last_size[1] = current_size[1]
        last_size[2] = current_size[2]
        applyLayout(current_size[1], current_size[2])
    end
    updateAll(components)
end

function onModuleInit()
    -- Load default flightplan (loadFPLN is defined in editor_tab_nvu)
    local loadPlan = rawget(_G, "load_nvu_plan")
    if type(loadPlan) == "function" then
        loadPlan()
    end
end
