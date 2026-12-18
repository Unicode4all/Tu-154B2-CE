-- editor_tab_vertical.lua: Vertical Profile tab for FPLN editor
-- Displays altitude profile along the route graphically
-- Uses Tu-154B-2 climb performance tables from flight manual
-- Uses property-based data binding for gui framework compatibility

-- Define properties (must be before any get() calls)
--defineProperty("position", { 0, 0, 100, 100 })
defineProperty("contentHeight", 320)
defineProperty("headerHeight", 60)

-- Create properties for unit switches
verticalProps = {
    useMeters = createProperty(true),  -- false = feet, true = meters
    useKm = createProperty(true),      -- false = NM, true = km
    useMkr = createProperty(true),     -- true = MKr mode, false = MD mode
}

-- Local variables for compatibility with existing code
local use_meters = true
local use_km = true
local climb_mode = "mkr"

-- Aircraft weight dataref (kg)
local aircraft_weight_kg = globalPropertyf("sim/flightmodel/weight/m_total")

-- Get current aircraft weight in tons
local function getAircraftWeightTons()
    local weight_kg = get(aircraft_weight_kg) or 90000
    return weight_kg / 1000
end

-- Conversion constants
local FT_TO_M = 0.3048
local M_TO_FT = 3.28084
local NM_TO_KM = 1.852
local KM_TO_NM = 0.539957

-- Layout constants
local MARGIN_LEFT = 55
local MARGIN_RIGHT = 15
local MARGIN_TOP = 5
local MARGIN_BOTTOM = 35
local LEGEND_HEIGHT = 20
local CONTROLS_HEIGHT = 28
local INFO_PANEL_WIDTH = 180
local INFO_PANEL_HEIGHT = 85

-- Colors
local COLOR_BACKGROUND = { 0.12, 0.14, 0.18, 1 }
local COLOR_GRID = { 0.3, 0.3, 0.35, 0.5 }
local COLOR_GRID_MAJOR = { 0.4, 0.4, 0.45, 0.7 }
local COLOR_AXIS = { 0.6, 0.6, 0.6, 1 }
local COLOR_AXIS_TEXT = { 0.7, 0.7, 0.7, 1 }
local COLOR_CLIMB = { 0.2, 0.7, 0.3, 1 }
local COLOR_CRUISE = { 0.3, 0.5, 0.9, 1 }
local COLOR_DESCENT = { 0.9, 0.6, 0.2, 1 }
local COLOR_TC_TD = { 1, 0.8, 0.2, 1 }
local COLOR_WAYPOINT = { 0.8, 0.8, 0.8, 1 }
local COLOR_CONSTRAINT = { 1, 0.4, 0.4, 1 }
local COLOR_INFO_PANEL_BG = { 0.15, 0.18, 0.22, 0.95 }
local COLOR_INFO_PANEL_BORDER = { 0.3, 0.4, 0.5, 0.8 }
local COLOR_INFO_LABEL = { 0.6, 0.6, 0.65, 1 }
local COLOR_INFO_VALUE = { 0.9, 0.95, 1.0, 1 }
local COLOR_INFO_HEADER = { 0.7, 0.85, 0.9, 1 }

-- Check if tab is visible
local function isVisible()
    local subtab = getFplnSubtab()
    return activeTab == "map" and subtab == "vertical"
end

-- Format altitude label
local function formatAltLabel(alt_ft)
    if use_meters then
        local m = alt_ft * FT_TO_M
        if m >= 1000 then
            return string.format("%.1fkm", m / 1000)
        else
            return string.format("%dm", math.floor(m))
        end
    else
        if alt_ft >= 10000 then
            return string.format("FL%03d", math.floor(alt_ft / 100))
        else
            return string.format("%d", math.floor(alt_ft))
        end
    end
end

-- Format distance label
local function formatDistLabel(dist_nm)
    if use_km then
        return string.format("%d", math.floor(dist_nm * NM_TO_KM))
    else
        return string.format("%d", math.floor(dist_nm))
    end
end

-- Calculate cumulative distances for waypoints (in NM)
local function calculateDistances(waypoints)
    local distances = { 0 }
    local cumulative = 0

    for i = 1, #waypoints - 1 do
        local wp1 = waypoints[i]
        local wp2 = waypoints[i + 1]
        if wp1.lat and wp1.lon and wp2.lat and wp2.lon then
            local dist = calcGeodesicDistance(wp1.lat, wp1.lon, wp2.lat, wp2.lon)
            cumulative = cumulative + dist
        end
        distances[i + 1] = cumulative
    end

    return distances
end

-- Convert distance to screen X coordinate
local function distanceToX(dist_nm, max_dist, graph_x, graph_w)
    if max_dist <= 0 then return graph_x end
    return graph_x + (dist_nm / max_dist) * graph_w
end

-- Convert altitude to screen Y coordinate
local function altitudeToY(alt_ft, min_alt, max_alt, graph_y, graph_h)
    if max_alt <= min_alt then return graph_y end
    local normalized = (alt_ft - min_alt) / (max_alt - min_alt)
    return graph_y + normalized * graph_h
end

-- Draw grid lines
local function drawGrid(graph_x, graph_y, graph_w, graph_h, min_alt, max_alt, max_dist)
    -- Horizontal grid lines (altitude)
    local alt_range = max_alt - min_alt
    local alt_step = 5000
    if alt_range > 30000 then
        alt_step = 10000
    elseif alt_range < 15000 then
        alt_step = 2500
    end

    local first_alt = math.ceil(min_alt / alt_step) * alt_step
    for alt = first_alt, max_alt, alt_step do
        local y = altitudeToY(alt, min_alt, max_alt, graph_y, graph_h)
        local is_major = (alt % 10000) == 0
        local color = is_major and COLOR_GRID_MAJOR or COLOR_GRID
        sasl.gl.drawLine(graph_x, y, graph_x + graph_w, y, color)

        -- Altitude label
        local label = formatAltLabel(alt)
        if avia_font then
            sasl.gl.drawText(avia_font, graph_x - 5, y - 5, label, 9, false, false, TEXT_ALIGN_RIGHT, COLOR_AXIS_TEXT)
        end
    end

    -- Vertical grid lines (distance)
    local dist_step = 50
    if max_dist > 500 then
        dist_step = 100
    elseif max_dist < 200 then
        dist_step = 25
    end

    for dist = 0, max_dist, dist_step do
        local x = distanceToX(dist, max_dist, graph_x, graph_w)
        sasl.gl.drawLine(x, graph_y, x, graph_y + graph_h, COLOR_GRID)

        -- Distance label
        if avia_font then
            sasl.gl.drawText(avia_font, x, graph_y - 12, formatDistLabel(dist), 9, false, false, TEXT_ALIGN_CENTER,
                COLOR_AXIS_TEXT)
        end
    end
end

-- Draw the altitude profile line
-- Uses Tu-154 flight manual climb data when available
local function drawProfile(waypoints, distances, profile, graph_x, graph_y, graph_w, graph_h, min_alt, max_alt, max_dist)
    if #waypoints < 2 or not profile then return end

    local cruise_alt = profile.cruise_alt or 35000
    local dep_alt = profile.departure_alt or 0
    local dest_alt = profile.destination_alt or 0

    -- Calculate T/C using flight manual data if available
    -- Account for departure elevation - only need to climb from dep_alt to cruise_alt
    local tc_dist_nm = nil
    if getClimbDistanceKm then
        local weight_t = getAircraftWeightTons()
        local cruise_alt_m = cruise_alt * FT_TO_M
        local dep_alt_m = dep_alt * FT_TO_M

        -- Get climb distance to cruise altitude
        local climb_to_cruise_km = getClimbDistanceKm(cruise_alt_m, weight_t)

        -- Subtract climb distance to departure elevation (if significant)
        -- Flight manual tables start at 6000m, so only subtract if dep > 6000m
        local climb_from_dep_km = 0
        if dep_alt_m > 6000 then
            climb_from_dep_km = getClimbDistanceKm(dep_alt_m, weight_t) or 0
        end

        if climb_to_cruise_km then
            local net_climb_km = climb_to_cruise_km - climb_from_dep_km
            tc_dist_nm = net_climb_km * KM_TO_NM
        end
    end

    -- Fall back to legacy profile if no manual data
    if not tc_dist_nm and profile.tc then
        tc_dist_nm = profile.tc.distance_from_dep
    end

    -- Use legacy T/D calculation (descent data not yet in flight manual tables)
    local td_dist_nm = profile.td and profile.td.distance_from_dep or nil

    -- Build profile points
    local points = {}

    -- Start at departure
    table.insert(points, { dist = 0, alt = dep_alt, phase = "climb" })

    -- Add T/C if we have climb distance
    if tc_dist_nm and tc_dist_nm < max_dist then
        table.insert(points, { dist = tc_dist_nm, alt = cruise_alt, phase = "tc" })
    end

    -- Add T/D if exists
    if td_dist_nm and td_dist_nm < max_dist then
        table.insert(points, { dist = td_dist_nm, alt = cruise_alt, phase = "td" })
    end

    -- End at destination
    table.insert(points, { dist = max_dist, alt = dest_alt, phase = "descent" })

    -- Sort by distance
    table.sort(points, function(a, b) return a.dist < b.dist end)

    -- Draw profile segments
    for i = 1, #points - 1 do
        local p1 = points[i]
        local p2 = points[i + 1]

        local x1 = distanceToX(p1.dist, max_dist, graph_x, graph_w)
        local y1 = altitudeToY(p1.alt, min_alt, max_alt, graph_y, graph_h)
        local x2 = distanceToX(p2.dist, max_dist, graph_x, graph_w)
        local y2 = altitudeToY(p2.alt, min_alt, max_alt, graph_y, graph_h)

        -- Determine segment color based on phase
        local color = COLOR_CRUISE
        if p1.alt < cruise_alt - 100 then
            color = COLOR_CLIMB
        elseif p2.alt < cruise_alt - 100 then
            color = COLOR_DESCENT
        end

        -- Draw thick profile line
        sasl.gl.drawWideLine(x1, y1, x2, y2, 3, color)
    end

    -- Draw cruise altitude reference line (dashed)
    local cruise_y = altitudeToY(cruise_alt, min_alt, max_alt, graph_y, graph_h)
    local dash_len = 8
    for x = graph_x, graph_x + graph_w, dash_len * 2 do
        local x_end = math.min(x + dash_len, graph_x + graph_w)
        sasl.gl.drawLine(x, cruise_y, x_end, cruise_y, { 0.5, 0.5, 0.7, 0.4 })
    end
end

-- Draw T/C and T/D markers
-- Uses Tu-154 flight manual climb data when available
local function drawMarkers(profile, graph_x, graph_y, graph_w, graph_h, min_alt, max_alt, max_dist)
    if not profile then return end

    local cruise_alt = profile.cruise_alt or 35000
    local dep_alt = profile.departure_alt or 0

    -- Calculate T/C position using flight manual data if available
    -- Account for departure elevation
    local tc_dist_nm = nil
    if getClimbDistanceKm then
        local weight_t = getAircraftWeightTons()
        local cruise_alt_m = cruise_alt * FT_TO_M
        local dep_alt_m = dep_alt * FT_TO_M

        -- Get climb distance to cruise altitude
        local climb_to_cruise_km = getClimbDistanceKm(cruise_alt_m, weight_t)

        -- Subtract climb distance to departure elevation (if significant)
        local climb_from_dep_km = 0
        if dep_alt_m > 6000 then
            climb_from_dep_km = getClimbDistanceKm(dep_alt_m, weight_t) or 0
        end

        if climb_to_cruise_km then
            local net_climb_km = climb_to_cruise_km - climb_from_dep_km
            tc_dist_nm = net_climb_km * KM_TO_NM
        end
    end

    -- Fall back to legacy profile if no manual data
    if not tc_dist_nm and profile.tc then
        tc_dist_nm = profile.tc.distance_from_dep
    end

    -- T/C marker
    if tc_dist_nm and tc_dist_nm < max_dist then
        local x = distanceToX(tc_dist_nm, max_dist, graph_x, graph_w)
        local y = altitudeToY(cruise_alt, min_alt, max_alt, graph_y, graph_h)

        -- Triangle marker pointing up
        sasl.gl.drawTriangle(x - 6, y + 3, x + 6, y + 3, x, y + 14, COLOR_TC_TD)

        -- Label
        if avia_font then
            sasl.gl.drawText(avia_font, x, y + 17, t("vertical.label.tc"), 9, false, false, TEXT_ALIGN_CENTER,
                COLOR_TC_TD)
        end
    end

    -- T/D marker (uses legacy calculation, descent data not yet in flight manual tables)
    local td = profile.td
    if td then
        local x = distanceToX(td.distance_from_dep, max_dist, graph_x, graph_w)
        local y = altitudeToY(cruise_alt, min_alt, max_alt, graph_y, graph_h)

        -- Triangle marker pointing down
        sasl.gl.drawTriangle(x - 6, y + 14, x + 6, y + 14, x, y + 3, COLOR_TC_TD)

        -- Label
        if avia_font then
            sasl.gl.drawText(avia_font, x, y + 17, t("vertical.label.td"), 9, false, false, TEXT_ALIGN_CENTER,
                COLOR_TC_TD)
        end
    end
end

-- Draw waypoint markers
local function drawWaypoints(waypoints, distances, profile, graph_x, graph_y, graph_w, graph_h, min_alt, max_alt,
                             max_dist)
    if #waypoints < 1 or not profile then return end

    local wp_alts = profile.waypoint_altitudes or {}

    for i, wp in ipairs(waypoints) do
        local dist = distances[i] or 0
        local wp_alt_data = wp_alts[i]
        local alt = wp_alt_data and wp_alt_data.altitude or 0

        local x = distanceToX(dist, max_dist, graph_x, graph_w)
        local y = altitudeToY(alt, min_alt, max_alt, graph_y, graph_h)

        -- Waypoint dot
        sasl.gl.drawCircle(x, y, 3, true, COLOR_WAYPOINT)

        -- Constraint indicator (red circle if constraint not met)
        if wp_alt_data and wp_alt_data.constraint and not wp_alt_data.constraint_met then
            sasl.gl.drawCircle(x, y, 5, false, COLOR_CONSTRAINT)
        end

        -- Waypoint name (alternate above/below to avoid overlap)
        if avia_font and wp.name then
            local text_y = (i % 2 == 0) and (y + 6) or (y - 12)
            sasl.gl.drawText(avia_font, x, text_y, wp.name, 8, false, false, TEXT_ALIGN_CENTER, COLOR_WAYPOINT)
        end
    end
end

-- Draw legend
local function drawLegend(x, y, w)
    local spacing = 90
    local box_size = 10
    local items = {
        { color = COLOR_CLIMB,   label = t("vertical.legend.climb") },
        { color = COLOR_CRUISE,  label = t("vertical.legend.cruise") },
        { color = COLOR_DESCENT, label = t("vertical.legend.descent") },
    }

    local start_x = x + w - (#items * spacing) - 10

    for i, item in ipairs(items) do
        local ix = start_x + (i - 1) * spacing
        sasl.gl.drawRectangle(ix, y + 4, box_size, box_size, item.color)
        if avia_font then
            sasl.gl.drawText(avia_font, ix + box_size + 4, y + 5, item.label, 9, false, false, TEXT_ALIGN_LEFT,
                COLOR_AXIS_TEXT)
        end
    end
end

-- Draw climb performance info panel
-- Shows distance, time, and fuel to cruise altitude from flight manual tables
-- Accounts for departure elevation (only climb from dep_alt to cruise_alt)
local function drawClimbInfoPanel(panel_x, panel_y, cruise_alt_ft, dep_alt_ft)
    if not avia_font then return end
    if not getClimbPerformance then return end -- Function not loaded yet

    dep_alt_ft = dep_alt_ft or 0

    -- Get current aircraft weight in tons
    local weight_t = getAircraftWeightTons()

    -- Convert altitudes to meters for lookup
    local cruise_alt_m = cruise_alt_ft * FT_TO_M
    local dep_alt_m = dep_alt_ft * FT_TO_M

    -- Get climb performance data to cruise altitude
    local perf_cruise = getClimbPerformance(cruise_alt_m, weight_t, climb_mode)

    -- Get climb performance data to departure elevation (if above table minimum of 6000m)
    -- Subtract this from cruise values to get net climb performance
    local perf_dep = { s = 0, t = 0, q = 0 }
    if dep_alt_m > 6000 then
        local p = getClimbPerformance(dep_alt_m, weight_t, climb_mode)
        perf_dep.s = p.s or 0
        perf_dep.t = p.t or 0
        perf_dep.q = p.q or 0
    end

    -- Calculate net climb performance (from departure to cruise)
    local perf = {
        s = perf_cruise.s and (perf_cruise.s - perf_dep.s) or nil,
        t = perf_cruise.t and (perf_cruise.t - perf_dep.t) or nil,
        q = perf_cruise.q and (perf_cruise.q - perf_dep.q) or nil,
    }

    -- Get max altitude for this weight/mode
    local max_alt_m = getMaxClimbAltitude and getMaxClimbAltitude(weight_t, climb_mode) or 11600

    -- Check if requested altitude exceeds capability
    local exceeds_ceiling = cruise_alt_m > max_alt_m

    -- Draw panel background
    sasl.gl.drawRectangle(panel_x, panel_y, INFO_PANEL_WIDTH, INFO_PANEL_HEIGHT, COLOR_INFO_PANEL_BG)
    sasl.gl.drawFrame(panel_x, panel_y, INFO_PANEL_WIDTH, INFO_PANEL_HEIGHT, COLOR_INFO_PANEL_BORDER)

    -- Panel header
    local mode_name = (climb_mode == "mkr") and "MKr" or "MD"
    local header = string.format(t("vertical.info.climb_header"), mode_name)
    sasl.gl.drawText(avia_font, panel_x + 5, panel_y + INFO_PANEL_HEIGHT - 14, header, 10, false, false, TEXT_ALIGN_LEFT,
        COLOR_INFO_HEADER)

    -- Weight display (actual aircraft weight)
    local weight_str = string.format("%.1ft", weight_t)
    sasl.gl.drawText(avia_font, panel_x + INFO_PANEL_WIDTH - 5, panel_y + INFO_PANEL_HEIGHT - 14, weight_str, 10, false,
        false, TEXT_ALIGN_RIGHT, COLOR_INFO_LABEL)

    -- Ceiling warning
    if exceeds_ceiling then
        local ceiling_str
        if use_meters then
            ceiling_str = string.format(t("vertical.info.ceiling"), max_alt_m / 1000)
        else
            ceiling_str = string.format(t("vertical.info.ceiling_ft"), max_alt_m * M_TO_FT / 100)
        end
        sasl.gl.drawText(avia_font, panel_x + 5, panel_y + INFO_PANEL_HEIGHT - 28, ceiling_str, 9, false, false,
            TEXT_ALIGN_LEFT, COLOR_CONSTRAINT)
    end

    -- Data rows
    local row_y = panel_y + INFO_PANEL_HEIGHT - 42
    local row_spacing = 16
    local label_x = panel_x + 8
    local value_x = panel_x + INFO_PANEL_WIDTH - 8

    -- Distance (only available for MKr mode)
    local dist_label = t("vertical.info.distance")
    local dist_value = "-"
    if perf.s then
        if use_km then
            dist_value = string.format("%.0f km", perf.s)
        else
            dist_value = string.format("%.0f NM", perf.s * KM_TO_NM)
        end
    elseif climb_mode == "md" then
        dist_value = "N/A" -- MD mode doesn't provide distance
    end
    sasl.gl.drawText(avia_font, label_x, row_y, dist_label, 9, false, false, TEXT_ALIGN_LEFT, COLOR_INFO_LABEL)
    sasl.gl.drawText(avia_font, value_x, row_y, dist_value, 9, false, false, TEXT_ALIGN_RIGHT, COLOR_INFO_VALUE)
    row_y = row_y - row_spacing

    -- Time
    local time_label = t("vertical.info.time")
    local time_value = "-"
    if perf.t then
        time_value = string.format("%.1f min", perf.t)
    end
    sasl.gl.drawText(avia_font, label_x, row_y, time_label, 9, false, false, TEXT_ALIGN_LEFT, COLOR_INFO_LABEL)
    sasl.gl.drawText(avia_font, value_x, row_y, time_value, 9, false, false, TEXT_ALIGN_RIGHT, COLOR_INFO_VALUE)
    row_y = row_y - row_spacing

    -- Fuel
    local fuel_label = t("vertical.info.fuel")
    local fuel_value = "-"
    if perf.q then
        fuel_value = string.format("%.0f kg", perf.q)
    end
    sasl.gl.drawText(avia_font, label_x, row_y, fuel_label, 9, false, false, TEXT_ALIGN_LEFT, COLOR_INFO_LABEL)
    sasl.gl.drawText(avia_font, value_x, row_y, fuel_value, 9, false, false, TEXT_ALIGN_RIGHT, COLOR_INFO_VALUE)
end

-- Draw error/info message centered
local function drawMessage(x, y, w, h, msg)
    if avia_font then
        sasl.gl.drawText(avia_font, x + w / 2, y + h / 2, msg, 14, false, false, TEXT_ALIGN_CENTER, { 0.6, 0.6, 0.6, 1 })
    end
end

function draw()
    if not isVisible() then return end

    local pos = get(position)
    if not pos then return end

    local w, h = pos[3], pos[4]

    -- Draw background
    sasl.gl.drawRectangle(0, 0, w, h, COLOR_BACKGROUND)

    -- Draw legend at top right (same row as switches)
    drawLegend(0, h - CONTROLS_HEIGHT, w)

    -- Check if we have waypoints
    if not normal_fpln or not normal_fpln.waypoints or #normal_fpln.waypoints < 2 then
        drawMessage(0, 0, w, h - CONTROLS_HEIGHT, t("vertical.msg.no_waypoints"))
        drawAll(components)
        return
    end

    local waypoints = normal_fpln.waypoints

    -- Recalculate vertical profile using current cruise altitude and climb mode
    -- This ensures the profile updates when fpln_cruise_alt or climb_mode changes
    local dep_alt = waypoints[1] and waypoints[1].altitude or 0
    local dest_alt = waypoints[#waypoints] and waypoints[#waypoints].altitude or 0
    local cruise_alt = fpln_cruise_alt
    local profile = calculateVerticalProfile(waypoints, dep_alt, cruise_alt, dest_alt, climb_mode)

    -- Check for missing coordinates
    local valid_count = 0
    for _, wp in ipairs(waypoints) do
        if wp.lat and wp.lon then
            valid_count = valid_count + 1
        end
    end

    if valid_count < 2 then
        drawMessage(0, 0, w, h - CONTROLS_HEIGHT, t("vertical.msg.missing_coords"))
        drawAll(components)
        return
    end

    -- Calculate distances
    local distances = calculateDistances(waypoints)
    local max_dist = distances[#distances] or 0

    if max_dist <= 0 then
        drawMessage(0, 0, w, h - CONTROLS_HEIGHT, t("vertical.msg.no_waypoints"))
        drawAll(components)
        return
    end

    -- Determine altitude range (always in feet internally)
    -- Use values from the recalculated profile
    local min_alt = math.min(dep_alt, dest_alt, 0)
    local max_alt = math.max(cruise_alt + 2000, 40000)

    -- Round to nice values
    min_alt = math.floor(min_alt / 1000) * 1000
    max_alt = math.ceil(max_alt / 5000) * 5000

    -- Graph area (accounting for controls at top)
    local graph_x = MARGIN_LEFT
    local graph_y = MARGIN_BOTTOM + LEGEND_HEIGHT
    local graph_w = w - MARGIN_LEFT - MARGIN_RIGHT
    local graph_h = h - MARGIN_TOP - MARGIN_BOTTOM - LEGEND_HEIGHT - CONTROLS_HEIGHT

    -- Draw axes
    sasl.gl.drawLine(graph_x, graph_y, graph_x, graph_y + graph_h, COLOR_AXIS)
    sasl.gl.drawLine(graph_x, graph_y, graph_x + graph_w, graph_y, COLOR_AXIS)

    -- Axis unit labels
    if avia_font then
        local dist_unit = use_km and "km" or "NM"
        sasl.gl.drawText(avia_font, graph_x + graph_w / 2, 3, dist_unit, 10, false, false, TEXT_ALIGN_CENTER,
            COLOR_AXIS_TEXT)
    end

    -- Draw graph components
    drawGrid(graph_x, graph_y, graph_w, graph_h, min_alt, max_alt, max_dist)
    drawProfile(waypoints, distances, profile, graph_x, graph_y, graph_w, graph_h, min_alt, max_alt, max_dist)
    drawMarkers(profile, graph_x, graph_y, graph_w, graph_h, min_alt, max_alt, max_dist)
    drawWaypoints(waypoints, distances, profile, graph_x, graph_y, graph_w, graph_h, min_alt, max_alt, max_dist)

    -- Draw climb performance info panel (top-right corner of graph)
    local info_x = graph_x + graph_w - INFO_PANEL_WIDTH - 5
    local info_y = graph_y + graph_h - INFO_PANEL_HEIGHT - 5
    drawClimbInfoPanel(info_x, info_y, cruise_alt, dep_alt)

    -- Draw child components (switches)
    drawAll(components)
end

function update()
    -- Sync local variables from properties
    use_meters = get(verticalProps.useMeters)
    use_km = get(verticalProps.useKm)
    climb_mode = get(verticalProps.useMkr) and "mkr" or "md"

    updateAll(components)
end

-- Get component dimensions for positioning
local pos = get(position)
local w = pos[3] or 1000
local h = pos[4] or 300

components = {
    -- Altitude unit switch (ft/m) - top left (using gui framework with property)
    gui_switch {
        position = { 5, h - CONTROLS_HEIGHT + 3, 80, 22 },
        labelLeft = "ft",
        label = "m",
        data = verticalProps.useMeters,
        offColor = { 0.25, 0.3, 0.35, 1 },
        onColor = { 0.3, 0.5, 0.6, 1 },
        visible = isVisible,
    },
    -- Distance unit switch (NM/km) - next to altitude switch (using gui framework with property)
    gui_switch {
        position = { 100, h - CONTROLS_HEIGHT + 3, 90, 22 },
        labelLeft = "NM",
        label = "km",
        data = verticalProps.useKm,
        offColor = { 0.25, 0.3, 0.35, 1 },
        onColor = { 0.3, 0.5, 0.6, 1 },
        visible = isVisible,
    },
    -- Climb mode switch (MKr/MD) - center-left (using gui framework with property)
    gui_switch {
        position = { 205, h - CONTROLS_HEIGHT + 3, 100, 22 },
        labelLeft = "MD",
        label = "MKr",
        data = verticalProps.useMkr,
        offColor = { 0.3, 0.4, 0.35, 1 },
        onColor = { 0.3, 0.5, 0.4, 1 },
        visible = isVisible,
    },

}
