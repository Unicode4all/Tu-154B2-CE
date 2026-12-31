--------------------------------------------------------------------------------
-- Flight Planner Map - mouse/key handlers and centering helpers
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- All pointer/keyboard input. The onMouse*/onKey* functions are picked up as SASL
-- component callbacks (found in the shared scope, not registered explicitly). Behaviour
-- depends on toolbar_state.active_tool: pan drags the view, add_waypoint inserts a point
-- (optionally snapped to the nearest navaid/waypoint/airway), the measure/angle/protractor
-- tools create or drag their instances. The right button is the same in every tool: a
-- click picks the feature(s) under the cursor for the info card (card input is delegated
-- to info.lua's handleInfoCard*), a drag pans; measuring tools let a right-click on a
-- handle delete that instance first. Shift+wheel rotates polar/equatorial projections;
-- Shift+drag rotates perspective and gnomonic views.
--
-- onMouseWheel : zoom (or rotate). onMouseDown/Move/Up : dispatch by active tool and drag
--   state. updateStartupCentering : centre on the aircraft on first show. fitMapToRoute / updateRouteAutoFit : frame a freshly loaded flight plan. centerMapOnAircraft / centerMapOnRoute
--   (+ get*Bounds) : the recentre buttons. findNearest*/resolveSnappedLatLon /
--   updateAddWaypointCursor : the add-waypoint snap machinery. resetPan : clear pan offset.
--------------------------------------------------------------------------------

-- Right-button press waiting to become a click (info pick) or, once it moves past
-- RMB_CLICK_SLOP_PX, a pan drag.
local rmb_press = { active = false, x = 0, y = 0 }

function centerMapOnAircraft()
    local ac_lat = get(latitude)
    local ac_lon = get(longitude)
    if not ac_lat or not ac_lon then return end

    if map_view.projection == "gnomonic" and map_view.center_mode == "start" then
        -- Clear a manual rotation but keep the chart anchored to the route.
        local fields = { projection = "gnomonic", center_mode = "start", start_lat = false, start_lon = false }
        fields.pan_x, fields.pan_y = getPanCenteringPoint(fields, ac_lat, ac_lon)
        if not fields.pan_x then
            -- The aircraft lies outside the route chart's disk.
            fields.start_lat, fields.start_lon = ac_lat, ac_lon
            fields.pan_x, fields.pan_y = 0, 0
        end
        setMapViewHard(fields)
        return
    elseif map_view.projection == "grid" then
        setMapViewHard({ start_lat = ac_lat, start_lon = ac_lon, pan_x = 0, pan_y = 0 })
        return
    end

    -- In perspective projection, recentering must rotate the globe view
    -- (move sub-satellite point), not just pan screen coordinates.
    if map_view.projection == "perspective" then
        setMapViewHard({ persp_lat = ac_lat, persp_lon = ac_lon, pan_x = 0, pan_y = 0 })
        return
    end

    local proj_func = getProjectionFunc(map_view.projection)
    local map_x, map_y, map_w, map_h = getMapViewportRect()
    local map_center_x = map_x + map_w / 2
    local map_center_y = map_y + map_h / 2
    local scale = math.min(map_w, map_h) / (2 * map_view.range_km)

    local center_lat, center_lon = getProjectionReference(map_view.projection, map_view.center_mode, map_view, ac_lat, ac_lon)

    local ac_px, ac_py = proj_func(center_lat, center_lon, ac_lat, ac_lon, map_center_x, map_center_y, scale)

    if ac_px and ac_py and map_funcs.isValidPoint(ac_px, ac_py) then
        sasl.logDebug("Centered aircraft at (" .. ac_px .. ", " .. ac_py .. ")")
        setMapPan((map_center_x - ac_px) / scale, (map_center_y - ac_py) / scale)
        return
    end

    -- Fallback: switch to a projection that guarantees the aircraft is centered
    if map_view.projection == "mercator" then
        setMapViewHard({ eq_rot = ac_lon, pan_x = 0, pan_y = 0 })
    else
        setMapViewHard({ center_mode = "start", start_lat = ac_lat, start_lon = ac_lon, pan_x = 0, pan_y = 0 })
    end
end

function addBounds(bounds, lat, lon)
    if not lat or not lon then return end
    if not bounds.min_lat then
        bounds.min_lat = lat
        bounds.max_lat = lat
        bounds.min_lon = lon
        bounds.max_lon = lon
        return
    end
    bounds.min_lat = math.min(bounds.min_lat, lat)
    bounds.max_lat = math.max(bounds.max_lat, lat)
    bounds.min_lon = math.min(bounds.min_lon, lon)
    bounds.max_lon = math.max(bounds.max_lon, lon)
end

function getNVURouteBounds(ac_lat, ac_lon)
    if not nvu_navplan or not nvu_navplan.Legs or #nvu_navplan.Legs == 0 then
        return nil
    end

    local bounds = {}
    local startLat, startLon = resolveNVURouteStart(nvu_navplan.Legs, ac_lat, ac_lon)
    local currentLat, currentLon = startLat, startLon
    addBounds(bounds, currentLat, currentLon)

    for _, leg in ipairs(nvu_navplan.Legs) do
        local endLat, endLon
        if leg.startLat and leg.startLon and leg.endLat and leg.endLon then
            endLat, endLon = leg.endLat, leg.endLon
        else
            endLat, endLon = computeNVULegEndpoint(leg, currentLat, currentLon, startLat, startLon, 0)
        end
        if not endLat or not endLon then break end
        addBounds(bounds, endLat, endLon)
        currentLat, currentLon = endLat, endLon
    end

    return bounds.min_lat and bounds or nil
end

function getFplnRouteBounds()
    if not normal_fpln or not normal_fpln.waypoints or #normal_fpln.waypoints == 0 then
        return nil
    end
    local bounds = {}
    for _, wp in ipairs(normal_fpln.waypoints) do
        addBounds(bounds, wp.lat, wp.lon)
    end
    return bounds.min_lat and bounds or nil
end

function getProcedureRouteBounds()
    if not normal_fpln or not normal_fpln.procedureRoute then
        return nil
    end
    local bounds = {}
    local function addLegs(legs)
        for _, leg in ipairs(legs or {}) do
            for _, point in ipairs((leg.geometry and leg.geometry.points) or {}) do
                addBounds(bounds, point.lat, point.lon)
            end
        end
    end
    if isRouteLayerEnabled("procedure_route") then
        addLegs(normal_fpln.procedureRoute.legs)
    end
    if isRouteLayerEnabled("procedure_missed") then
        addLegs(normal_fpln.procedureRoute.missedApproach)
    end
    return bounds.min_lat and bounds or nil
end

function centerMapOnRoute()
    local ac_lat = get(latitude)
    local ac_lon = get(longitude)
    if not ac_lat or not ac_lon then return end

    local bounds
    if isRouteLayerEnabled("nvu_route") then
        bounds = getNVURouteBounds(ac_lat, ac_lon)
    end
    if not bounds and isRouteLayerEnabled("fpln_route") then
        bounds = getFplnRouteBounds()
    end
    if not bounds then
        bounds = getProcedureRouteBounds()
    end
    if not bounds then return end

    centerMapOnPoint((bounds.min_lat + bounds.max_lat) * 0.5, (bounds.min_lon + bounds.max_lon) * 0.5)
end

-- Pan (or, in perspective, rotate) so (target_lat, target_lon) sits at the map centre.
function centerMapOnPoint(target_lat, target_lon)
    local ac_lat = get(latitude)
    local ac_lon = get(longitude)
    if not ac_lat or not ac_lon or not target_lat or not target_lon then return end

    -- In perspective projection, recentering must rotate the view center onto the point.
    if map_view.projection == "perspective" then
        setMapViewHard({ persp_lat = target_lat, persp_lon = target_lon, pan_x = 0, pan_y = 0 })
        return
    end

    local proj_func = getProjectionFunc(map_view.projection)
    local map_x, map_y, map_w, map_h = getMapViewportRect()
    local map_center_x = map_x + map_w / 2
    local map_center_y = map_y + map_h / 2
    local scale = math.min(map_w, map_h) / (2 * map_view.range_km)

    local center_lat, center_lon = getProjectionReference(map_view.projection, map_view.center_mode, map_view, ac_lat, ac_lon)

    local target_px, target_py = proj_func(center_lat, center_lon, target_lat, target_lon,
        map_center_x, map_center_y, scale)
    if target_px and target_py and map_funcs.isValidPoint(target_px, target_py) then
        setMapPan((map_center_x - target_px) / scale, (map_center_y - target_py) / scale)
        return
    end
end

-- Range (km) at which every point fits inside the map with a margin, measured from the
-- current (already re-centred) view. Screen offsets from the map centre scale with
-- 1 / range_km, so one projection pass at the current range is enough. nil = keep range.
function computeRouteFitRangeKm(points)
    local center_lat, center_lon, scale, eff_x, eff_y, map_x, map_y, map_w, map_h, proj_func = getProjectionParams()
    local cx, cy = map_x + map_w / 2, map_y + map_h / 2
    if not points or not scale or scale <= 0 then return nil end

    -- Usable half-extents: keep the outermost waypoint (and its label) off the frame.
    local FIT_MARGIN = 0.85
    local half_w = map_w * 0.5 * FIT_MARGIN
    local half_h = map_h * 0.5 * FIT_MARGIN
    if half_w <= 0 or half_h <= 0 then return nil end

    -- Largest offset relative to the usable half-extent on either axis; 1.0 = exactly fits.
    local max_ratio = 0
    local projected = 0
    for _, wp in ipairs(points) do
        if wp.lat and wp.lon then
            local px, py = proj_func(center_lat, center_lon, wp.lat, wp.lon, eff_x, eff_y, scale)
            if px and py and map_funcs.isValidPoint(px, py) then
                projected = projected + 1
                local ratio = math.max(math.abs(px - cx) / half_w, math.abs(py - cy) / half_h)
                if ratio > max_ratio then max_ratio = ratio end
            end
        end
    end
    -- Nothing projectable, or a single point at the centre: there is no extent to fit.
    if projected == 0 or max_ratio < 1e-6 then return nil end

    local range_km = map_view.range_km * max_ratio
    return math.max(MAP_RANGE_KM_MIN, math.min(MAP_RANGE_KM_MAX, range_km))
end

-- Centre on the flight plan and zoom so the whole route is on screen.
function fitMapToRoute()
    local bounds = getFplnRouteBounds()
    if not bounds then return end
    centerMapOnPoint((bounds.min_lat + bounds.max_lat) * 0.5, (bounds.min_lon + bounds.max_lon) * 0.5)
    local range_km = computeRouteFitRangeKm(normal_fpln.waypoints)
    if range_km then
        setMapRange(range_km)
    end
end

-- The first time the map is shown, centre it on the aircraft instead of the default
-- view (North Pole). Waits for a real position: lat/lon read 0/0 until the sim has
-- placed the aircraft.
local startup_centered = false

function updateStartupCentering(visible)
    if startup_centered or not visible then return end
    local ac_lat, ac_lon = get(latitude), get(longitude)
    if not ac_lat or not ac_lon or (ac_lat == 0 and ac_lon == 0) then return end
    startup_centered = true
    centerMapOnAircraft()
end

-- Loading a plan (FMS file, SimBrief, clear) replaces normal_fpln.waypoints with a new
-- table, while edits only mutate it in place, so a new table means "a plan was loaded".
-- The first table seen is the plan restored at startup and keeps the restored view. A
-- plan loaded while the map is hidden is framed the next time the map is shown.
local seen_fpln_waypoints = false
local route_fit_pending = false

function updateRouteAutoFit(visible)
    local wps = normal_fpln and normal_fpln.waypoints
    if not wps then return end
    if wps ~= seen_fpln_waypoints then
        route_fit_pending = seen_fpln_waypoints ~= false
        seen_fpln_waypoints = wps
        if route_fit_pending then
            clearInfoSelection("fpln_wp") -- the card would describe the previous plan
        end
    end
    if route_fit_pending and visible then
        route_fit_pending = false
        if #wps > 0 then
            fitMapToRoute()
        end
    end
end

function formatCursorCoords(lat, lon)
    if lat == nil or lon == nil then return nil end
    local use_dms = false
    local fplnProps_ref = rawget(_G, "fplnProps")
    local fpln_use_dms_ref = rawget(_G, "fpln_use_dms")
    if fplnProps_ref and fplnProps_ref.useDms ~= nil then
        use_dms = get(fplnProps_ref.useDms)
    elseif fpln_use_dms_ref ~= nil then
        use_dms = fpln_use_dms_ref
    end

    local decimalToDMS_ref = rawget(_G, "decimalToDMS")
    local truncateCoord_ref = rawget(_G, "truncateCoord")

    if use_dms and decimalToDMS_ref then
        return {
            "LAT: " .. decimalToDMS_ref(lat, true),
            "LON: " .. decimalToDMS_ref(lon, false),
        }
    end

    local lat_trunc = truncateCoord_ref and truncateCoord_ref(lat, 4) or lat
    local lon_trunc = truncateCoord_ref and truncateCoord_ref(lon, 4) or lon
    return {
        string.format("LAT: %.4f", lat_trunc),
        string.format("LON: %.4f", lon_trunc),
    }
end

function findNearestFplnWaypoint(mx, my, max_dist)
    if isProjectedCacheInteractionSuppressed() then return nil end
    if not route_screen_cache.valid or route_screen_cache.waypoint_count == 0 then return nil end
    local _, _, scale = getProjectionParams()
    local offset_x, offset_y = getStaticCacheScreenOffsets(scale)

    local best = nil
    local best_d = max_dist or 20
    for i, leg in pairs(route_screen_cache.legs) do
        if leg and leg.wp_px and leg.wp_py and leg.wp_lat and leg.wp_lon and isValidPoint(leg.wp_px, leg.wp_py) then
            local px = leg.wp_px + offset_x
            local py = leg.wp_py + offset_y
            local d = pointDistance(px, py, mx, my)
            if d < best_d then
                best_d = d
                best = {
                    kind = "fpln_wp",
                    lat = leg.wp_lat,
                    lon = leg.wp_lon,
                    name = leg.wp_name,
                    wp_index = i,
                    px = px,
                    py = py,
                }
            end
        end
    end
    return best
end

function findNearestNavaid(mx, my, max_dist)
    if isProjectedCacheInteractionSuppressed() then return nil end
    if not navaid_screen_cache.valid then return nil end
    local _, _, scale = getProjectionParams()
    local offset_x, offset_y = getStaticCacheScreenOffsets(scale)

    local best = nil
    local best_d = max_dist or 20
    for _, layer in pairs(navaid_screen_cache.layers or {}) do
        for _, item in ipairs(layer.items or {}) do
            if item.px and item.py and item.lat and item.lon and isValidPoint(item.px, item.py) then
                local px = item.px + offset_x
                local py = item.py + offset_y
                local d = pointDistance(px, py, mx, my)
                if d < best_d then
                    best_d = d
                    best = {
                        kind = "navaid",
                        lat = item.lat,
                        lon = item.lon,
                        name = item.id or item.label,
                        id = item.id,
                        nav_type = item.type,
                        nav = item.nav,
                        px = px,
                        py = py,
                    }
                end
            end
        end
    end
    return best
end

function findNearestAirwaySegment(mx, my, max_dist)
    if isProjectedCacheInteractionSuppressed() then return nil end
    if not airway_screen_cache.valid then return nil end
    local _, _, scale = getProjectionParams()
    local offset_x, offset_y = getStaticCacheScreenOffsets(scale)

    local best = nil
    local best_d = max_dist or 20
    for _, layer in pairs(airway_screen_cache.layers or {}) do
        for _, seg in ipairs(layer.segments or {}) do
            local x1 = seg.x1 + offset_x
            local y1 = seg.y1 + offset_y
            local x2 = seg.x2 + offset_x
            local y2 = seg.y2 + offset_y
            local d = pointToSegmentDistance(mx, my, x1, y1, x2, y2)
            if d < best_d then
                best_d = d
                best = {
                    kind = "airway",
                    seg = seg,
                    dist = d,
                    px = mx,
                    py = my,
                }
            end
        end
    end
    return best
end

function findNearestSnapTarget(mx, my, max_dist)
    local best = nil
    local best_d = max_dist or 20

    local fpln = findNearestFplnWaypoint(mx, my, best_d)
    if fpln then
        best = fpln
        best_d = pointDistance(fpln.px, fpln.py, mx, my)
    end

    local nav = findNearestNavaid(mx, my, best_d)
    if nav then
        best = nav
    end

    return best
end

function resolveAddWaypointTarget(mx, my)
    if toolbar_state.toggles.snap_waypoint then
        local nearest = findNearestSnapTarget(mx, my, ADD_WPT_SNAP_PX)
        if nearest then
            return nearest.lat, nearest.lon, true, nearest.name, nearest.px, nearest.py
        end
    end

    local center_lat, center_lon, scale, eff_center_x, eff_center_y = getProjectionParams()
    local reverse_proj = getReverseProjectionFunc(map_view.projection)
    local lat, lon = reverse_proj(center_lat, center_lon, mx, my, eff_center_x, eff_center_y, scale)
    if lat and lon then
        return lat, lon, false, nil, nil, nil
    end
    return nil, nil, false, nil, nil, nil
end

function resolveSnappedLatLon(mx, my)
    local lat, lon = nil, nil
    if toolbar_state.toggles.snap_waypoint then
        local nearest = findNearestSnapTarget(mx, my, ADD_WPT_SNAP_PX)
        if nearest then
            return nearest.lat, nearest.lon
        end
    end
    local center_lat, center_lon, scale, eff_center_x, eff_center_y = getProjectionParams()
    local reverse_proj = getReverseProjectionFunc(map_view.projection)
    lat, lon = reverse_proj(center_lat, center_lon, mx, my, eff_center_x, eff_center_y, scale)
    return lat, lon
end

function updateAddWaypointCursor(mx, my)
    if toolbar_state.active_tool ~= "add_waypoint" then
        add_wpt_cursor.active = false
        return
    end

    local map_x, map_y, map_w, map_h = getMapViewportRect()
    local in_map = mx >= map_x and mx <= map_x + map_w and my >= map_y and my <= map_y + map_h

    if not in_map then
        add_wpt_cursor.active = false
        return
    end

    local lat, lon, snapped, snap_name, snap_px, snap_py = resolveAddWaypointTarget(mx, my)
    add_wpt_cursor.active = lat ~= nil and lon ~= nil
    add_wpt_cursor.mx = mx
    add_wpt_cursor.my = my
    add_wpt_cursor.cx = snapped and snap_px or mx
    add_wpt_cursor.cy = snapped and snap_py or my
    add_wpt_cursor.lat = lat
    add_wpt_cursor.lon = lon
    add_wpt_cursor.snapped = snapped
    add_wpt_cursor.snap_name = snap_name
end

function drawAddWaypointCursorOverlay(x, y, w, h)
    if toolbar_state.active_tool ~= "add_waypoint" or not add_wpt_cursor.active then return end

    local mx = add_wpt_cursor.cx
    local my = add_wpt_cursor.cy
    local cursor_lat = add_wpt_cursor.lat
    local cursor_lon = add_wpt_cursor.lon
    local color = add_wpt_cursor.snapped and { 1.0, 0.9, 0.4, 0.8 } or { 0.7, 0.85, 1.0, 0.6 }

    if not cursor_lat or not cursor_lon then
        -- Fallback to simple screen-space lines if no geo coordinates
        sasl.gl.drawLine(x, my, x + w, my, color)
        sasl.gl.drawLine(mx, y, mx, y + h, color)
    else
        -- Draw projection-aware crosshairs
        local center_lat, center_lon, scale, eff_center_x, eff_center_y = getProjectionParams()

        -- Draw meridian (constant longitude) line through cursor
        local num_samples = 50
        local viewport_height_deg = (h / 2) / scale -- Approximate viewport extent in degrees
        local lat_start = math.max(-85, cursor_lat - viewport_height_deg)
        local lat_end = math.min(85, cursor_lat + viewport_height_deg)
        local lat_step = (lat_end - lat_start) / num_samples

        local prev_px, prev_py = nil, nil
        for i = 0, num_samples do
            local sample_lat = lat_start + i * lat_step
            local px, py = geoToMap(center_lat, center_lon, sample_lat, cursor_lon, eff_center_x, eff_center_y, scale)

            if px and py and px >= x and px <= x + w and py >= y and py <= y + h then
                if prev_px and prev_py then
                    sasl.gl.drawLine(prev_px, prev_py, px, py, color)
                end
                prev_px, prev_py = px, py
            else
                prev_px, prev_py = nil, nil
            end
        end

        -- Draw parallel (constant latitude) line through cursor
        -- Limit longitude extent to prevent drawing circles around poles
        local approx_deg_range = (math.max(w, h) / 2) / scale

        -- At high latitudes, parallels converge - limit the longitude extent
        -- to avoid drawing full circles around the pole
        local lat_factor = math.cos(math.rad(math.abs(cursor_lat)))
        local lon_extent = math.min(approx_deg_range * 1.2, 90) / math.max(lat_factor, 0.1)
        lon_extent = math.min(lon_extent, 150) -- Never sample more than В±150 degrees

        local num_parallel_samples = 80

        prev_px, prev_py = nil, nil
        local any_visible = false

        for i = 0, num_parallel_samples do
            local t = i / num_parallel_samples
            local sample_lon = cursor_lon - lon_extent + (lon_extent * 2) * t

            -- Normalize longitude to -180 to 180
            while sample_lon > 180 do sample_lon = sample_lon - 360 end
            while sample_lon < -180 do sample_lon = sample_lon + 360 end

            local px, py = geoToMap(center_lat, center_lon, cursor_lat, sample_lon, eff_center_x, eff_center_y, scale)

            if px and py then
                local is_visible = (px >= x - w * 0.5 and px <= x + w * 1.5 and py >= y - h * 0.5 and py <= y + h * 1.5)

                if prev_px and prev_py and is_visible then
                    sasl.gl.drawLine(prev_px, prev_py, px, py, color)
                    any_visible = true
                end
                prev_px, prev_py = px, py
            else
                -- Reset if projection fails
                prev_px, prev_py = nil, nil
            end
        end
    end

    local lines = {}
    if add_wpt_cursor.snapped and add_wpt_cursor.snap_name then
        table.insert(lines, add_wpt_cursor.snap_name)
    end
    local coord_lines = formatCursorCoords(add_wpt_cursor.lat, add_wpt_cursor.lon)
    if coord_lines then
        for _, line in ipairs(coord_lines) do
            table.insert(lines, line)
        end
    end
    if #lines == 0 then return end

    local font_size = 9
    local line_h = font_size + 2
    local max_w = 0
    for _, line in ipairs(lines) do
        local w_line = sasl.gl.measureText(font, line, font_size, false, false)
        max_w = math.max(max_w, w_line)
    end

    local box_w = max_w + CURSOR_LABEL_PAD * 2
    local box_h = (#lines * line_h) + CURSOR_LABEL_PAD * 2

    local box_x = add_wpt_cursor.mx + 10
    local box_y = add_wpt_cursor.my + 10
    if box_x + box_w > x + w then box_x = mx - box_w - 10 end
    if box_y + box_h > y + h then box_y = my - box_h - 10 end
    if box_x < x then box_x = x end
    if box_y < y then box_y = y end

    sasl.gl.drawRectangle(box_x, box_y, box_w, box_h, { 0.05, 0.08, 0.12, 0.85 })
    sasl.gl.drawFrame(box_x, box_y, box_w, box_h, theme.colors.border)

    local text_y = box_y + box_h - CURSOR_LABEL_PAD - line_h + 1
    for _, line in ipairs(lines) do
        drawMapText(font, box_x + CURSOR_LABEL_PAD, text_y, line, font_size, false, false,
            TEXT_ALIGN_LEFT, theme.colors.text)
        text_y = text_y - line_h
    end
end

-- SASL mouse events carry no modifier flags. Sample Shift only at gesture
-- boundaries, even when the map has no keyboard focus.
local function makeShiftReader()
    local ffi = require("ffi")
    if ffi.os == "Windows" then
        ffi.cdef[[short __stdcall GetKeyState(int);]]
        local user = ffi.load("user32")
        return function() return user.GetKeyState(0x10) < 0 end -- VK_SHIFT
    elseif ffi.os == "OSX" then
        ffi.cdef[[uint64_t CGEventSourceFlagsState(int);]]
        local bit = require("bit")
        local cg = ffi.load("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
        return function() return bit.band(tonumber(cg.CGEventSourceFlagsState(0)), 0x20000) ~= 0 end
    elseif ffi.os == "Linux" then
        ffi.cdef[[
            void *XOpenDisplay(const char *);
            int XCloseDisplay(void *);
            unsigned long XDefaultRootWindow(void *);
            int XQueryPointer(void *, unsigned long, unsigned long *, unsigned long *,
                              int *, int *, int *, int *, unsigned int *);
        ]]
        local x = ffi.load("libX11.so.6")
        local display = x.XOpenDisplay(nil)
        if display == nil then return end
        ffi.gc(display, function(d) x.XCloseDisplay(d) end)
        local root = x.XDefaultRootWindow(display)
        local windows, xy, mask = ffi.new("unsigned long[2]"), ffi.new("int[4]"), ffi.new("unsigned int[1]")
        return function()
            x.XQueryPointer(display, root, windows, windows+1, xy, xy+1, xy+2, xy+3, mask)
            return mask[0] % 2 == 1 -- ShiftMask
        end
    end
end

local ok, readShift = pcall(makeShiftReader)
local keyboardShift = false
function mapShiftDown()
    if ok and readShift then return readShift() end
    return keyboardShift
end

-- Fall back to SASL key flags if the platform reader is unavailable.
function onKeyDown(component, char, key, shift)
    keyboardShift = shift == true or shift == 1 or key == 0x10
    return false
end

function onKeyUp(component, char, key, shift)
    keyboardShift = key ~= 0x10 and (shift == true or shift == 1)
    return false
end

-- Mouse wheel handler for zoom and rotation
function onMouseWheel(component, mx, my, button, parentX, parentY, value)
    requestMapRedraw()
    if not isVisible() then return false end

    local dropdown = layers_panel_state.dropdown
    local dropdown_rect = dropdown and dropdown.rect
    if dropdown.key and dropdown_rect and mx >= dropdown_rect.x and mx <= dropdown_rect.x + dropdown_rect.w and
        my >= dropdown_rect.y and my <= dropdown_rect.y + dropdown_rect.h then
        local model = getHyperbolicChartDropdownModel(dropdown.key)
        local visible_rows = math.min(12, #model.rows)
        local max_scroll = math.max(1, #model.rows - visible_rows + 1)
        local delta = value > 0 and -1 or 1
        dropdown.scroll = math.max(1, math.min(max_scroll, (dropdown.scroll or 1) + delta))
        return true
    end

    if handleInfoCardWheel(mx, my, value) then
        return true
    end

    local x, y, w, h = getMapViewportRect()
    if mx >= x and mx <= x + w and my >= y and my <= y + h then
        local axisView = map_view.projection == "gnomonic" and map_view.center_mode ~= "start"
        if mapShiftDown() and (axisView or map_view.projection == "mercator" or map_view.projection == "perspective") then
            -- Rotation mode (Shift + wheel)
            local rotation_step = 5 -- degrees per wheel notch
            local delta = value > 0 and rotation_step or -rotation_step

            resetZoomPreviewState()
            if map_view.projection == "mercator" then
                setEquatorialRotation(map_view.eq_rot + delta, "projection")
            elseif map_view.projection == "perspective" then
                -- Shift+wheel tilts view (changes latitude, 10 degrees per notch)
                setPerspectiveCenter(map_view.persp_lat + delta * 2, map_view.persp_lon, "projection")
            elseif map_view.center_mode == "polar" then
                -- Rotate polar projection around the pole
                setPolarRotation(map_view.polar_rot + delta, "projection")
            elseif map_view.center_mode == "equatorial" then
                -- Rotate equatorial projection horizontally
                setEquatorialRotation(map_view.eq_rot + delta, "projection")
            end
            return true
        else
            local range = map_view.range_km
            setMapRange(value > 0 and range / 1.2 or range * 1.2, "zoom", mx, my)
            return true
        end
    end
    return false
end

-- Mouse click handler for projection mode toggle and pan drag start
function onMouseDown(component, mx, my, button, parentX, parentY)
    requestMapRedraw()
    if not isVisible() then return false end

    local dropdown = layers_panel_state.dropdown
    if dropdown and dropdown.key then
        if button == MB_LEFT then
            for key, rect in pairs(layers_panel_state.item_rects) do
                if key:sub(1, 7) == "hypsel:" and mx >= rect.x and mx <= rect.x + rect.w and
                    my >= rect.y and my <= rect.y + rect.h then
                    toggleHyperbolicChartDropdown(key:sub(8))
                    return true
                end
            end
        end

        for _, rect in pairs(dropdown.item_rects or {}) do
            if mx >= rect.x and mx <= rect.x + rect.w and my >= rect.y and my <= rect.y + rect.h then
                if button == MB_LEFT and not rect.row.disabled then
                    if not rect.row.id then
                        setHyperbolicChartAuto(dropdown.key)
                        if not rect.model.is_vlf then closeHyperbolicChartDropdown() end
                    elseif rect.model.is_vlf then
                        toggleHyperbolicVLFPair(dropdown.key, rect.row.id)
                    else
                        selectHyperbolicGRIChain(dropdown.key, rect.row.id)
                        closeHyperbolicChartDropdown()
                    end
                end
                return true
            end
        end

        local rect = dropdown.rect
        if rect and mx >= rect.x and mx <= rect.x + rect.w and my >= rect.y and my <= rect.y + rect.h then
            return true
        end
        closeHyperbolicChartDropdown()
        return true
    end

    -- Info card (buttons, or just swallow the click so it never reaches the map)
    if handleInfoCardMouseDown(mx, my, button) then
        return true
    end

    -- Toolbar hit test (consume click before anything else)
    local tb_item = hitTestToolbar(mx, my)
    if tb_item and button == MB_LEFT then
        toolbar_state.pressed_id = tb_item.id
        handleToolbarClick(tb_item)
        return true
    end

    local map_x, map_y, map_w, map_h = getMapViewportRect()

    -- Check if click is in map area
    local in_map = mx >= map_x and mx <= map_x + map_w and my >= map_y and my <= map_y + map_h

    -- Projection widget hit test
    local proj_x, proj_y, proj_w, proj_h = getProjectionWidgetRect(map_x, map_y, map_w, map_h)
    local proj_idx = hitTestProjectionWidget(mx, my, proj_x, proj_y, proj_w, proj_h)
    if proj_idx and button == MB_LEFT then
        applyProjectionChoice(proj_widget.choices[proj_idx])
        return true
    end

    -- Layers panel hit test
    if toolbar_state.toggles.layers and in_map and (button == MB_LEFT or button == MB_RIGHT) then
        for key, rect in pairs(layers_panel_state.item_rects) do
            if mx >= rect.x and mx <= rect.x + rect.w and my >= rect.y and my <= rect.y + rect.h then
                if key:sub(1, 7) == "hypsel:" then
                    if button == MB_LEFT then toggleHyperbolicChartDropdown(key:sub(8)) end
                elseif button ~= MB_LEFT then
                    return true
                elseif key:sub(1, 4) == "geo:" then
                    local layer_id = key:sub(5)
                    toggleVectorLayer(layer_id)
                elseif key:sub(1, 6) == "notam:" then
                    local layer_id = key:sub(7)
                    toggleNotamLayer(layer_id)
                elseif key:sub(1, 6) == "route:" then
                    local layer_id = key:sub(7)
                    toggleRouteLayer(layer_id)
                elseif key:sub(1, 4) == "apt:" then
                    local layer_id = key:sub(5)
                    toggleAirportSurfaceLayer(layer_id)
                elseif key:sub(1, 4) == "nav:" then
                    local layer_id = key:sub(5)
                    toggleNavaidLayer(layer_id)
                elseif key:sub(1, 4) == "hyp:" then
                    local layer_id = key:sub(5)
                    toggleHyperbolicLayer(layer_id)
                    local selector_keys = {
                        omega_grid = "omega",
                        alpha_grid = "alpha",
                        loran_grid = "loran",
                        chayka_grid = "chayka",
                    }
                    if layers_panel_state.dropdown.key == selector_keys[layer_id] then
                        closeHyperbolicChartDropdown()
                    end
                elseif key:sub(1, 4) == "awy:" then
                    local layer_id = key:sub(5)
                    toggleAirwayLayer(layer_id)
                elseif key:sub(1, 4) == "fra:" then
                    local layer_id = key:sub(5)
                    toggleFraLayer(layer_id)
                end
                return true
            end
        end
    end

    -- Measuring tools: grab an existing handle, or click-drag a new instance
    if in_map and button == MB_LEFT and isMeasuringTool(toolbar_state.active_tool) then
        beginToolPress(toolbar_state.active_tool, mx, my)
        return true
    end

    -- Reset-view button (bottom-left chrome) - only active if panned
    if map_view.pan_x ~= 0 or map_view.pan_y ~= 0 then
        local r = getMapChromeLayout(map_x, map_y, map_w, map_h).reset
        if mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h then
            resetPan()
            return true
        end
    end

    -- Right button, any tool. A measuring tool's handle under the cursor deletes that
    -- instance; otherwise the press resolves on release (click: info pick, again on the
    -- same spot: the next overlapping feature, on empty map: clear) or pans once dragged.
    if in_map and button == MB_RIGHT then
        if isMeasuringTool(toolbar_state.active_tool) then
            local idx = getToolHandleAt(toolbar_state.active_tool, mx, my, true)
            if idx then
                table.remove(getToolInstances(toolbar_state.active_tool), idx)
                clearToolHover()
                return true
            end
        end
        rmb_press.active = true
        rmb_press.x = mx
        rmb_press.y = my
        return true
    end

    -- Start dragging for pan or rotation (left mouse button in map area)
    if in_map and button == MB_LEFT and toolbar_state.active_tool == "pan" then
        if (map_view.projection == "perspective" or map_view.projection == "gnomonic") and mapShiftDown() then
            resetZoomPreviewState()
            is_rotating = true
            rotate_start_x, rotate_start_y = mx, my
            rotate_start_lat, rotate_start_lon = getProjectionReference(map_view.projection, map_view.center_mode, map_view)
            return true
        end
        -- Normal LMB starts panning
        beginPanDrag(mx, my)
        return true
    end

    -- Add waypoint tool: left-click adds waypoint
    if in_map and button == MB_LEFT and toolbar_state.active_tool == "add_waypoint" then
        local click_lat, click_lon, _, snap_name = resolveAddWaypointTarget(mx, my)
        if click_lat and click_lon then
            appendFplnWaypoint(snap_name, click_lat, click_lon)
            return true
        end
    end

    return false
end

function beginPanDrag(mx, my)
    is_dragging = true
    drag_start_x = mx
    drag_start_y = my
    drag_start_pan_x = map_view.pan_x
    drag_start_pan_y = map_view.pan_y
    interaction_preview_state.pan_active = true
    interaction_preview_state.last_pan_input_at = os.clock()
end

function endPanDrag()
    is_dragging = false
    interaction_preview_state.pan_active = false
    interaction_preview_state.last_pan_input_at = os.clock()
end

-- Append a waypoint to the flight plan (add-waypoint tool, info card). Without a name it
-- gets a rounded-coordinate one (N56E037); the airway is filled in when one joins it to
-- the previous point.
function appendFplnWaypoint(wp_name, lat, lon)
    if not wp_name or wp_name == "" then
        local lat_dir = lat >= 0 and "N" or "S"
        local lon_dir = lon >= 0 and "E" or "W"
        wp_name = string.format("%s%02d%s%03d",
            lat_dir, math.floor(math.abs(lat) + 0.5),
            lon_dir, math.floor(math.abs(lon) + 0.5))
    end

    local via = nil
    local prev_wp = normal_fpln.waypoints[#normal_fpln.waypoints]
    if prev_wp and prev_wp.name then
        via = getAirwayViaForLeg(prev_wp.name, wp_name)
    end

    table.insert(normal_fpln.waypoints, {
        name = wp_name,
        lat = lat,
        lon = lon,
        via = via
    })

    local updateVia = rawget(_G, "updateFplnViaFields")
    if updateVia then
        updateVia()
    end

    if setStatusLine then
        setStatusLine(t("map.waypoint_added", { name = wp_name }))
    end

    markStaticMapDirty()
end

--------------------------------------------------------------------------------
-- Measuring tools (measure / angles / angles_free / protractor)
--------------------------------------------------------------------------------
-- A press on an existing handle drags that handle (any instance, not only the newest);
-- a press elsewhere creates an instance and drags its free end. Free angles are made in
-- two drags: the first ray, then the second ray from the same vertex.

function isMeasuringTool(tool)
    return getToolInstances(tool) ~= nil
end

function clearToolHover()
    tool_hover.tool = false
    tool_hover.index = 0
    tool_hover.handle = false
end

function updateToolHover(tool, mx, my)
    local idx, handle = nil, nil
    if tool and isMeasuringTool(tool) then
        idx, handle = getToolHandleAt(tool, mx, my, true)
    end
    if idx then
        tool_hover.tool = tool
        tool_hover.index = idx
        tool_hover.handle = handle
    else
        clearToolHover()
    end
end

local function startToolDrag(tool, index, handle, creating, mx, my)
    tool_drag.active = true
    tool_drag.tool = tool
    tool_drag.index = index
    tool_drag.handle = handle
    tool_drag.creating = creating
    tool_drag.start_x = mx
    tool_drag.start_y = my
    tool_hover.tool = tool
    tool_hover.index = index
    tool_hover.handle = handle
end

function beginToolPress(tool, mx, my)
    local list = getToolInstances(tool)
    local idx, handle = getToolHandleAt(tool, mx, my, false)
    if idx and handle then
        startToolDrag(tool, idx, handle, false, mx, my)
        return
    end

    local lat, lon = resolveSnappedLatLon(mx, my)
    if not lat or not lon then return end

    if tool == "measure" or tool == "angles" then
        list[#list + 1] = { anchor_lat = lat, anchor_lon = lon, current_lat = lat, current_lon = lon }
        startToolDrag(tool, #list, "current", true, mx, my)
    elseif tool == "angles_free" then
        local pending = list[#list]
        if pending and pending.stage == "arm2" then
            pending.arm2_lat, pending.arm2_lon = lat, lon
            startToolDrag(tool, #list, "arm2", true, mx, my)
        else
            list[#list + 1] = {
                anchor_lat = lat, anchor_lon = lon,
                arm1_lat = lat, arm1_lon = lon,
                arm2_lat = lat, arm2_lon = lon,
                stage = "arm1",
            }
            startToolDrag(tool, #list, "arm1", true, mx, my)
        end
    elseif tool == "protractor" then
        list[#list + 1] = { center_lat = lat, center_lon = lon, radius_km = math.max(1, map_view.range_km * 0.15) }
        startToolDrag(tool, #list, "radius", true, mx, my)
    end
end

function dragToolHandle(mx, my)
    local inst = getToolInstances(tool_drag.tool)[tool_drag.index]
    if not inst then return end
    -- A fresh rose keeps its default size until the cursor has really moved.
    if tool_drag.creating and tool_drag.handle == "radius"
        and pointDistance(mx, my, tool_drag.start_x, tool_drag.start_y) < 6 then
        return
    end
    local lat, lon = resolveSnappedLatLon(mx, my)
    if not lat or not lon then return end
    if tool_drag.handle == "radius" then
        inst.radius_km = math.max(1, geodesic.haversineDistance(inst.center_lat, inst.center_lon, lat, lon))
    else
        inst[tool_drag.handle .. "_lat"] = lat
        inst[tool_drag.handle .. "_lon"] = lon
    end
end

local function toolLegKm(inst, handle)
    return geodesic.haversineDistance(inst.anchor_lat, inst.anchor_lon, inst[handle .. "_lat"], inst[handle .. "_lon"])
end

function endToolPress(mx, my)
    local tool, index, handle = tool_drag.tool, tool_drag.index, tool_drag.handle
    local list = getToolInstances(tool)
    local inst = list and list[index]
    if inst and tool_drag.creating then
        -- A click without a drag makes nothing (except a default-size rose).
        if tool == "measure" or tool == "angles" then
            if toolLegKm(inst, "current") < 0.1 then
                table.remove(list, index)
            end
        elseif tool == "angles_free" then
            if handle == "arm1" then
                if toolLegKm(inst, "arm1") < 0.1 then
                    table.remove(list, index)
                else
                    inst.stage = "arm2"
                end
            elseif toolLegKm(inst, "arm2") >= 0.1 then
                inst.stage = "done"
            end
        end
    end
    tool_drag.active = false
    tool_drag.tool = false
    tool_drag.index = 0
    tool_drag.handle = false
    tool_drag.creating = false
    updateToolHover(toolbar_state.active_tool, mx, my)
end

-- Each projection change cancels the previous cache build. Keep only the
-- latest pointer sample while a frame is being built, then flush on release.
local pending_x, pending_y
function updateRotationDrag(releasing)
    if not is_rotating or not pending_x then return end
    if not releasing and (static_map_refresh_state.worker or map_layers.base.bake_active) then return end
    local mx, my = pending_x, pending_y
    pending_x, pending_y = nil, nil
    local _, _, w, h = getMapViewportRect()
    if w <= 0 or h <= 0 then return end
    local dx, dy = mx - rotate_start_x, my - rotate_start_y
    if map_view.center_mode == "polar" then
        setPolarRotation(rotate_start_lon - dx * 360 / w, "projection")
    else
        -- Match ground motion near the centre at close zoom. Limit travel
        -- to one revolution across the viewport when zoomed far out.
        local degrees = math.deg(2 * map_view.range_km / (math.min(w, h) * EARTH_RADIUS_KM))
        local lon = rotate_start_lon - dx * math.min(360 / w, degrees / math.cos(math.rad(rotate_start_lat)))
        local lat = rotate_start_lat - dy * math.min(180 / h, degrees)
        if map_view.projection == "perspective" then
            setPerspectiveCenter(lat, lon, "projection")
        elseif map_view.center_mode == "equatorial" then
            setEquatorialRotation(lon, "projection")
        else
            setStartCenter(lat, lon)
        end
    end
end

-- Mouse move handler for pan dragging
function onMouseMove(component, mx, my, button, parentX, parentY)
    requestMapRedraw()
    if not isVisible() then return false end

    if is_rotating then
        pending_x, pending_y = mx, my
        updateRotationDrag(false)
        return true
    end

    local dropdown = layers_panel_state.dropdown
    if dropdown and dropdown.key then
        dropdown.hovered_row = false
        for row_index, rect in pairs(dropdown.item_rects or {}) do
            if mx >= rect.x and mx <= rect.x + rect.w and my >= rect.y and my <= rect.y + rect.h then
                dropdown.hovered_row = row_index
                add_wpt_cursor.active = false
                return true
            end
        end
        local rect = dropdown.rect
        if rect and mx >= rect.x and mx <= rect.x + rect.w and my >= rect.y and my <= rect.y + rect.h then
            add_wpt_cursor.active = false
            return true
        end
    end

    -- Toolbar hover detection
    local tb_item = hitTestToolbar(mx, my)
    if tb_item then
        toolbar_state.hovered_id = tb_item.id
        toolbar_state.tooltip_text = t(tb_item.tooltip)
        add_wpt_cursor.active = false
        return true -- prevent pan while hovering toolbar
    else
        toolbar_state.hovered_id = nil
        toolbar_state.tooltip_text = nil
    end

    local map_x, map_y, map_w, map_h = getMapViewportRect()
    local proj_x, proj_y, proj_w, proj_h = getProjectionWidgetRect(map_x, map_y, map_w, map_h)
    local proj_idx = hitTestProjectionWidget(mx, my, proj_x, proj_y, proj_w, proj_h)
    local in_map = mx >= map_x and mx <= map_x + map_w and my >= map_y and my <= map_y + map_h
    if proj_idx then
        proj_widget.state.hovered_index = proj_idx
        local tip_key = proj_widget.choices[proj_idx].tooltip
        local desc_key = "map.proj.desc." .. proj_widget.choices[proj_idx].id
        proj_widget.state.tooltip_title = t(tip_key)
        proj_widget.state.tooltip_text = t(desc_key)
        add_wpt_cursor.active = false
        return true -- prevent pan while hovering projection widget
    else
        proj_widget.state.hovered_index = nil
        proj_widget.state.tooltip_text = nil
    end

    if not is_dragging and not is_rotating and not tool_drag.active and updateInfoCardHover(mx, my) then
        add_wpt_cursor.active = false
        return true -- no hover ring / pan while over the card
    end
    if toolbar_state.active_tool == "pan" and in_map and not is_dragging and not rmb_press.active then
        updateInfoHover(mx, my)
    else
        info_state.hover = false
    end

    updateAddWaypointCursor(mx, my)

    if tool_drag.active then
        dragToolHandle(mx, my)
        return true
    end
    updateToolHover(in_map and toolbar_state.active_tool, mx, my)

    if rmb_press.active and not is_dragging and
        pointDistance(mx, my, rmb_press.x, rmb_press.y) > RMB_CLICK_SLOP_PX then
        beginPanDrag(rmb_press.x, rmb_press.y)
    end

    if is_dragging then
        local _, _, w, h = getMapViewportRect()
        local scale = math.min(w, h) / (2 * map_view.range_km)

        -- Calculate drag delta in pixels, convert to km
        local delta_x = mx - drag_start_x
        local delta_y = my - drag_start_y

        -- Update pan offset (invert because dragging moves the view, not the content)
        interaction_preview_state.pan_active = true
        interaction_preview_state.last_pan_input_at = os.clock()
        setMapPan(drag_start_pan_x + delta_x / scale, drag_start_pan_y + delta_y / scale, "pan")

        return true
    end

    return false
end

-- Mouse up handler to end dragging
function onMouseUp(component, mx, my, button, parentX, parentY)
    requestMapRedraw()
    toolbar_state.pressed_id = nil

    if tool_drag.active and button == MB_LEFT then
        endToolPress(mx, my)
        return true
    end

    if is_rotating and button == MB_LEFT then
        updateRotationDrag(true)
        is_rotating = false
        return true
    end

    if button == MB_RIGHT and rmb_press.active then
        rmb_press.active = false
        if is_dragging then
            endPanDrag()
        else
            selectInfoAt(rmb_press.x, rmb_press.y)
        end
        return true
    end

    if is_dragging and button == MB_LEFT then
        endPanDrag()
        return true
    end

    return false
end
