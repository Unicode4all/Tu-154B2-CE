-- Lightweight procedures minimap for the FPLN pane.
-- Draws airport runways centered in the view and the currently selected
-- procedure at an approximate 1:500000 scale.

local gis = request("gis/init.lua")
local airport_geometry = request("main_panel/nvu/airport_geometry.lua")

local SCALE_PX_PER_KM = 2.0
local GEOMETRY_PRIORITY_HIGH = 2

local route_cache_key = nil
local route_cache = nil

local function trim_upper(value)
    return string.upper(string.match(tostring(value or ""), "^%s*(.-)%s*$") or "")
end

local function normalize_runway(value)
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

local function runway_label(value)
    return (normalize_runway(value):gsub("^RW", ""))
end

local function runway_matches(runway, airport_runway)
    runway = runway_label(runway)
    if runway == "" or not airport_runway then
        return false
    end
    return runway == runway_label(airport_runway.id1) or runway == runway_label(airport_runway.id2)
end

local function selection_key(selection)
    if not selection then
        return ""
    end
    return table.concat({
        tostring(selection.airportIcao or ""),
        tostring(selection.kind or ""),
        tostring(selection.ident or ""),
        tostring(selection.transition or ""),
        tostring(selection.runway or ""),
    }, "|")
end

local function get_route(selection)
    local key = selection_key(selection)
    if key == "" then
        route_cache_key = nil
        route_cache = nil
        return nil
    end

    if route_cache_key ~= key then
        route_cache_key = key
        route_cache = gis.buildProcedureSelection(selection, {})
    end
    return route_cache
end

local function valid_coord(lat, lon)
    return type(lat) == "number" and type(lon) == "number" and lat == lat and lon == lon
end

local function add_point(points, lat, lon)
    if valid_coord(lat, lon) then
        points[#points + 1] = { lat = lat, lon = lon }
    end
end

local function runway_center(airport)
    local points = {}
    for _, runway in ipairs(airport and airport.runways or {}) do
        add_point(points, runway.lat1, runway.lon1)
        add_point(points, runway.lat2, runway.lon2)
    end
    if #points == 0 then
        return nil, nil
    end

    local lat_sum = 0
    local lon_sum = 0
    for _, point in ipairs(points) do
        lat_sum = lat_sum + point.lat
        lon_sum = lon_sum + point.lon
    end
    return lat_sum / #points, lon_sum / #points
end

local function project(lat, lon, center_lat, center_lon, cx, cy)
    local lat_km = (lat - center_lat) * 111.32
    local lon_km = (lon - center_lon) * 111.32 * math.cos(math.rad(center_lat))
    return cx + lon_km * SCALE_PX_PER_KM, cy + lat_km * SCALE_PX_PER_KM
end

local function draw_line_clipped(x1, y1, x2, y2, color)
    sasl.gl.drawLine(x1, y1, x2, y2, color)
end

local function draw_runways(airport, selected_runway, center_lat, center_lon, cx, cy)
    local runway_color = { 0.62, 0.67, 0.70, 1 }
    local selected_color = { 0.20, 0.82, 0.92, 1 }
    for _, runway in ipairs(airport and airport.runways or {}) do
        if valid_coord(runway.lat1, runway.lon1) and valid_coord(runway.lat2, runway.lon2) then
            local x1, y1 = project(runway.lat1, runway.lon1, center_lat, center_lon, cx, cy)
            local x2, y2 = project(runway.lat2, runway.lon2, center_lat, center_lon, cx, cy)
            local color = runway_matches(selected_runway, runway) and selected_color or runway_color
            draw_line_clipped(x1, y1, x2, y2, color)
        end
    end
end

local function draw_leg_geometry(leg, center_lat, center_lon, cx, cy, color)
    local points = leg and leg.geometry and leg.geometry.points or {}
    for index = 2, #points do
        local a = points[index - 1]
        local b = points[index]
        if valid_coord(a.lat, a.lon) and valid_coord(b.lat, b.lon) then
            local x1, y1 = project(a.lat, a.lon, center_lat, center_lon, cx, cy)
            local x2, y2 = project(b.lat, b.lon, center_lat, center_lon, cx, cy)
            draw_line_clipped(x1, y1, x2, y2, color)
        end
    end
end

local function draw_route(route, center_lat, center_lon, cx, cy)
    local active_color = { 0.23, 0.90, 0.52, 1 }
    local missed_color = { 0.95, 0.72, 0.25, 1 }
    for _, leg in ipairs(route and route.legs or {}) do
        draw_leg_geometry(leg, center_lat, center_lon, cx, cy, active_color)
    end
    for _, leg in ipairs(route and route.missedApproach or {}) do
        draw_leg_geometry(leg, center_lat, center_lon, cx, cy, missed_color)
    end
end

local function draw_center_cross(cx, cy)
    local color = { 0.38, 0.46, 0.52, 0.9 }
    sasl.gl.drawLine(cx - 5, cy, cx + 5, cy, color)
    sasl.gl.drawLine(cx, cy - 5, cx, cy + 5, color)
end

function draw()
    local pos = get(position)
    local w = pos[3]
    local h = pos[4]
    local ctx = getFplnProcedureMinimapContext()
    local icao = trim_upper(ctx and ctx.airport or "")

    local frame_color = { 0.20, 0.27, 0.33, 1 }
    local bg_color = { 0.025, 0.038, 0.052, 0.90 }
    local text_color = { 0.70, 0.76, 0.82, 1 }
    local muted_color = { 0.45, 0.51, 0.57, 1 }

    sasl.gl.drawRectangle(0, 0, w, h, bg_color)
    sasl.gl.drawFrame(0, 0, w, h, frame_color)
    sasl.gl.drawText(avia_font, 8, h - 16, "1:500000", 10, false, false, TEXT_ALIGN_LEFT, muted_color)

    if icao == "" then
        sasl.gl.drawText(avia_font, w / 2, h / 2, "NO APT", 11, false, false, TEXT_ALIGN_CENTER, text_color)
        return
    end

    airport_geometry.requestAirportGeometry(icao, GEOMETRY_PRIORITY_HIGH)
    airport_geometry.pumpAirportGeometryJobs(0.0015)
    local airport, status = airport_geometry.getAirportGeometry(icao)
    if not airport or #(airport.runways or {}) == 0 then
        sasl.gl.drawText(avia_font, w / 2, h / 2, status == "pending" and "LOADING" or "NO RWY",
            11, false, false, TEXT_ALIGN_CENTER, text_color)
        sasl.gl.drawText(avia_font, 8, 8, icao, 10, false, false, TEXT_ALIGN_LEFT, muted_color)
        return
    end

    local center_lat, center_lon = runway_center(airport)
    if not center_lat then
        return
    end

    local cx = w * 0.5
    local cy = h * 0.50
    sasl.gl.setClipArea(1, 1, w - 2, h - 2)
    draw_runways(airport, ctx.runway, center_lat, center_lon, cx, cy)
    draw_route(get_route(ctx.selection), center_lat, center_lon, cx, cy)
    draw_center_cross(cx, cy)
    sasl.gl.resetClipArea()

    local selected_runway = runway_label(ctx.runway)
    local bottom_label = selected_runway ~= "" and (icao .. " RWY " .. selected_runway) or icao
    sasl.gl.drawText(avia_font, 8, 8, bottom_label, 10, false, false, TEXT_ALIGN_LEFT, text_color)
end
