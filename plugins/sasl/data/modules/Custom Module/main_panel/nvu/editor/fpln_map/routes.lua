--------------------------------------------------------------------------------
-- Flight Planner Map - FPLN/NVU/procedure/aircraft route caches and rendering
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- The route overlays, each its own toggleable layer (config.route_layers):
--   fpln_route      - the normal flight plan (normal_fpln.waypoints), great-circle arcs.
--   nvu_route       - the NVU/Doppler leg plan (nvu_navplan.Legs), S/Z leg geometry, drawn
--                     chart-style: ППМ rings, ОЗМПУв / ОЗМПУп above and S below each leg.
--   nvu_construction - meridians, σ arcs and calculation boxes on the NVU route (debug, off).
--   procedure_route - SID/STAR/approach legs (+ optional missed-approach).
--   aircraft        - the live ownship symbol.
--
-- update*Cache : project a route to a screen cache when its key changes (buildNVURouteKey
--   detects NVU edits; route_cache_waypoints_key detects FPLN edits). render*Cache : draw
--   from the cache with a pan offset. toggle/get/isRouteLayerEnabled : layer state.
--------------------------------------------------------------------------------


--endregion

local fork_model = request("main_panel/nvu/vn/vn_fork_model.lua")

-- DME-arc endpoint labels are collected during procedure leg rendering and drawn
-- on top afterwards so they are not overpainted by later polylines. File-local
-- chunk upvalue (Rule 2): only used within routes.lua, reset every frame.
local pending_arc_labels = {}

-- Reference VOR/DME beacons of DME-arc legs, emphasised on top of the map so the
-- navaid the arc is flown around stands out. Keyed by ident to de-duplicate the
-- many arc legs that share one beacon. Reset every frame.
local pending_arc_navaids = {}

-- Update route cache with screen projections of waypoints
function updateRouteCache(waypoints, center_lat, center_lon, map_center_x, map_center_y, scale)
    if not waypoints or #waypoints == 0 then
        route_screen_cache.valid = true
        route_screen_cache.waypoint_count = 0
        route_screen_cache.legs = {}
        return
    end

    route_screen_cache.legs = {}
    route_screen_cache.waypoint_count = #waypoints

    local prev_wp = nil
    for i, wp in ipairs(waypoints) do
        if wp.lat and wp.lon then
            local px, py
            if map_view.projection == "mercator" then
                px, py = geoToMapMercator(center_lat, center_lon, wp.lat, wp.lon, map_center_x, map_center_y, scale)
            else
                px, py = geoToMap(center_lat, center_lon, wp.lat, wp.lon, map_center_x, map_center_y, scale)
            end

            if px and py then
                -- Store waypoint screen position
                route_screen_cache.legs[i] = {
                    wp_px = px,
                    wp_py = py,
                    wp_lat = wp.lat,
                    wp_lon = wp.lon,
                    wp_name = wp.name or tostring(i),
                    is_first = (i == 1),
                    screen_points = {}
                }

                if prev_wp and route_screen_cache.legs[i - 1] then
                    route_screen_cache.legs[i].prev_px = route_screen_cache.legs[i - 1].wp_px
                    route_screen_cache.legs[i].prev_py = route_screen_cache.legs[i - 1].wp_py
                end

                -- For Mercator and Perspective projections, pre-compute great circle arc
                -- (great circles appear curved in these projections)
                if prev_wp and (map_view.projection == "mercator" or map_view.projection == "perspective") then
                    local num_segs = getArcSegments(prev_wp.lat, prev_wp.lon, wp.lat, wp.lon)
                    local arc_points = subdivideGreatCircle(prev_wp.lat, prev_wp.lon, wp.lat, wp.lon, num_segs)
                    local screen_points = {}
                    for _, pt in ipairs(arc_points) do
                        local sx, sy
                        if map_view.projection == "mercator" then
                            sx, sy = geoToMapMercator(center_lat, center_lon, pt.lat, pt.lon,
                                map_center_x, map_center_y, scale)
                        else
                            sx, sy = geoToMap(center_lat, center_lon, pt.lat, pt.lon,
                                map_center_x, map_center_y, scale)
                        end
                        if sx and sy then
                            table.insert(screen_points, { x = sx, y = sy })
                        end
                    end
                    route_screen_cache.legs[i].screen_points = screen_points
                end

                prev_wp = wp
            end
        end
    end

    route_screen_cache.valid = true
end

function buildNVURouteKey(legs, init_pos)
    if not legs or #legs == 0 then
        return ""
    end
    local parts = {}
    local plan = nvu_navplan or {}
    parts[#parts + 1] = string.format("%s:%s:%s:%s:%s:%s", tostring(plan.vilka), tostring(plan.total_sigma),
        tostring(plan.magvar_departure), tostring(plan.magvar_arrival), tostring(plan.calcMode), tostring(legs[#legs].sigma))
    if init_pos and init_pos[1] and init_pos[2] then
        parts[#parts + 1] = string.format("init:%.6f:%.6f", init_pos[1], init_pos[2])
    end
    for i, leg in ipairs(legs) do
        local s_val = tonumber(leg.S) or 0
        local z_val = tonumber(leg.Z) or 0
        parts[#parts + 1] = string.format("%d:%s:%.3f:%.3f:%s:%s:%s:%s:%s:%s:%.6f:%.6f:%.6f:%.6f",
            i,
            tostring(leg.NAME or ""),
            s_val,
            z_val,
            tostring(leg.DTK), tostring(leg.OZMPU_v), tostring(leg.OZMPU_p),
            tostring(leg.prefix_sigma), tostring(leg.suffix_sigma), tostring(leg.calcMode),
            leg.startLat or 0,
            leg.startLon or 0,
            leg.endLat or 0,
            leg.endLon or 0)
    end
    return table.concat(parts, "|")
end

function resolveNVURouteStart(legs, ac_lat, ac_lon)
    local lat, lon = getMapRouteOrigin(legs)
    if lat then return lat, lon end
    return ac_lat, ac_lon
end

function updateNVURouteCache(legs, center_lat, center_lon, map_center_x, map_center_y, scale, ac_lat, ac_lon)
    nvu_route_screen_cache.transition = nil
    if not legs or #legs == 0 then
        nvu_route_screen_cache.valid = true
        nvu_route_screen_cache.leg_count = 0
        nvu_route_screen_cache.legs = {}
        return
    end

    local startLat, startLon = resolveNVURouteStart(legs, ac_lat, ac_lon)
    if not startLat or not startLon then
        nvu_route_screen_cache.valid = true
        nvu_route_screen_cache.leg_count = 0
        nvu_route_screen_cache.legs = {}
        return
    end

    local plan = nvu_navplan or {}
    local route_calc_mode = plan.calcMode
    local transition = fork_model.chartTransition(legs, plan.vilka)
    -- S/Z reconstruction always uses the original DTK and origin. Changing both
    -- gyro and course by the fork must not rotate the geographic path.
    local initMagVar = getMagVarEast(startLat, startLon)
    local e_prev = 0

    nvu_route_screen_cache.legs = {}
    nvu_route_screen_cache.leg_count = #legs
    nvu_route_screen_cache.transition = transition

    local currentLat, currentLon = startLat, startLon
    -- Separate tracking for grid route (no convergence correction)
    local gridCurrentLat, gridCurrentLon = startLat, startLon

    for i, leg in ipairs(legs) do
        local endLat, endLon, true_track
        local sLat, sLon
        local ipu
        local leg_mode = leg.calcMode or route_calc_mode
        local e_prev_used = e_prev
        local e_prev_next = e_prev

        if leg.endLat and leg.endLon then
            endLat, endLon = leg.endLat, leg.endLon
            if leg_mode == "xnvu" then
                true_track = calcBearing(currentLat, currentLon, endLat, endLon)
                e_prev_next = calcNVUConvergenceE(startLat, startLon, endLat, endLon)
                e_prev = e_prev_next
            end
        else
            if leg_mode == "xnvu" then
                endLat, endLon, true_track, e_prev, sLat, sLon, ipu = computeNVULegEndpoint_XNVU(
                    leg, currentLat, currentLon, startLat, startLon, initMagVar, e_prev)
                e_prev_next = e_prev
            else
                endLat, endLon, true_track, sLat, sLon = computeNVULegEndpoint(
                    leg, currentLat, currentLon, startLat, startLon, initMagVar)
            end
        end

        if endLat and endLon then
            local start_px, start_py
            local end_px, end_py
            local s_px, s_py
            if map_view.projection == "mercator" then
                start_px, start_py = geoToMapMercator(center_lat, center_lon, currentLat, currentLon,
                    map_center_x, map_center_y, scale)
                end_px, end_py = geoToMapMercator(center_lat, center_lon, endLat, endLon,
                    map_center_x, map_center_y, scale)
                if sLat and sLon then
                    s_px, s_py = geoToMapMercator(center_lat, center_lon, sLat, sLon,
                        map_center_x, map_center_y, scale)
                end
            else
                start_px, start_py = geoToMap(center_lat, center_lon, currentLat, currentLon,
                    map_center_x, map_center_y, scale)
                end_px, end_py = geoToMap(center_lat, center_lon, endLat, endLon,
                    map_center_x, map_center_y, scale)
                if sLat and sLon then
                    s_px, s_py = geoToMap(center_lat, center_lon, sLat, sLon,
                        map_center_x, map_center_y, scale)
                end
            end

            if start_px and start_py and end_px and end_py then
                local arrival = transition ~= nil and i > transition.leg
                local course = fork_model.chartCourse(leg, i, transition)
                local leg_entry = {
                    index = i,
                    arrival = arrival,
                    start_px = start_px,
                    start_py = start_py,
                    end_px = end_px,
                    end_py = end_py,
                    s_px = s_px,
                    s_py = s_py,
                    s_lat = sLat,
                    s_lon = sLon,
                    start_lat = currentLat,
                    start_lon = currentLon,
                    end_lat = endLat,
                    end_lon = endLon,
                    calc_mode = leg_mode,
                    name = tostring(leg.NAME or ""),
                    dtk = course or 0,
                    s_km = tonumber(leg.S) or 0,
                    z_km = tonumber(leg.Z) or 0,
                    true_track = true_track,
                    prefix_sigma = tonumber(leg.prefix_sigma),
                    suffix_sigma = tonumber(leg.suffix_sigma),
                    ipu = ipu,
                    e_prev_used = e_prev_used,
                    e_prev_next = e_prev_next,
                    screen_points = {}
                }

                -- Subdivide great circle for projections where they appear curved
                if map_view.projection == "mercator" or map_view.projection == "perspective" then
                    local num_segs = getArcSegments(currentLat, currentLon, endLat, endLon)
                    local arc_points = subdivideGreatCircle(currentLat, currentLon, endLat, endLon, num_segs)
                    local screen_points = {}
                    for _, pt in ipairs(arc_points) do
                        local sx, sy
                        if map_view.projection == "mercator" then
                            sx, sy = geoToMapMercator(center_lat, center_lon, pt.lat, pt.lon,
                                map_center_x, map_center_y, scale)
                        else
                            sx, sy = geoToMap(center_lat, center_lon, pt.lat, pt.lon,
                                map_center_x, map_center_y, scale)
                        end
                        if sx and sy then
                            table.insert(screen_points, { x = sx, y = sy })
                        end
                    end
                    leg_entry.screen_points = screen_points
                end

                -- Compute grid route: fly DTK as magnetic bearing referenced to initial meridian
                -- Convert to true using initial magvar only (no convergence correction)
                if leg.DTK ~= nil then
                    local dtk_mag = tonumber(leg.DTK) or 0
                    local grid_route_bearing_true = dtk_mag + initMagVar
                    local s_km = tonumber(leg.S) or 0
                    local z_km = tonumber(leg.Z) or 0
                    local s_nm = s_km / 1.852
                    local z_nm = z_km / 1.852

                    -- Fly DTK-derived true bearing (no convergence added)
                    local gridSLat, gridSLon = calcDest(gridCurrentLat, gridCurrentLon, grid_route_bearing_true, s_nm)
                    local gridEndLat, gridEndLon = gridSLat, gridSLon
                    if math.abs(z_nm) > 0.001 then
                        gridEndLat, gridEndLon = calcDest(gridEndLat, gridEndLon, grid_route_bearing_true + 90, z_nm)
                    end

                    if gridEndLat and gridEndLon then
                        -- Project grid route positions
                        local grid_start_px, grid_start_py, grid_end_px, grid_end_py
                        local grid_s_px, grid_s_py
                        if map_view.projection == "mercator" then
                            grid_start_px, grid_start_py = geoToMapMercator(center_lat, center_lon,
                                gridCurrentLat, gridCurrentLon, map_center_x, map_center_y, scale)
                            grid_end_px, grid_end_py = geoToMapMercator(center_lat, center_lon,
                                gridEndLat, gridEndLon, map_center_x, map_center_y, scale)
                            if gridSLat and gridSLon then
                                grid_s_px, grid_s_py = geoToMapMercator(center_lat, center_lon,
                                    gridSLat, gridSLon, map_center_x, map_center_y, scale)
                            end
                        else
                            grid_start_px, grid_start_py = geoToMap(center_lat, center_lon,
                                gridCurrentLat, gridCurrentLon, map_center_x, map_center_y, scale)
                            grid_end_px, grid_end_py = geoToMap(center_lat, center_lon,
                                gridEndLat, gridEndLon, map_center_x, map_center_y, scale)
                            if gridSLat and gridSLon then
                                grid_s_px, grid_s_py = geoToMap(center_lat, center_lon,
                                    gridSLat, gridSLon, map_center_x, map_center_y, scale)
                            end
                        end

                        leg_entry.grid_start_lat = gridCurrentLat
                        leg_entry.grid_start_lon = gridCurrentLon
                        leg_entry.grid_s_lat = gridSLat
                        leg_entry.grid_s_lon = gridSLon
                        leg_entry.grid_end_lat = gridEndLat
                        leg_entry.grid_end_lon = gridEndLon
                        leg_entry.grid_start_px = grid_start_px
                        leg_entry.grid_start_py = grid_start_py
                        leg_entry.grid_s_px = grid_s_px
                        leg_entry.grid_s_py = grid_s_py
                        leg_entry.grid_end_px = grid_end_px
                        leg_entry.grid_end_py = grid_end_py
                        leg_entry.grid_route_bearing_true = grid_route_bearing_true

                        -- Compute great circle arc points for Mercator
                        if map_view.projection == "mercator" then
                            local num_segs = getArcSegments(gridCurrentLat, gridCurrentLon, gridEndLat, gridEndLon)
                            local arc_points = subdivideGreatCircle(gridCurrentLat, gridCurrentLon, gridEndLat,
                                gridEndLon, num_segs)
                            local grid_screen_points = {}
                            for _, pt in ipairs(arc_points) do
                                local sx, sy = geoToMapMercator(center_lat, center_lon, pt.lat, pt.lon,
                                    map_center_x, map_center_y, scale)
                                if sx and sy then
                                    table.insert(grid_screen_points, { x = sx, y = sy })
                                end
                            end
                            leg_entry.grid_screen_points = grid_screen_points
                        end

                        -- Advance grid route position
                        gridCurrentLat, gridCurrentLon = gridEndLat, gridEndLon
                    end
                end

                -- A clipped departure must not hide projected arrival legs from ipairs.
                table.insert(nvu_route_screen_cache.legs, leg_entry)
            end

            currentLat, currentLon = endLat, endLon
        else
            break
        end
    end

    -- The arrival grid has zero convergence at destination. Its signed offset
    -- at a leg start is minus the remaining sum of sigma (including that leg).
    local arr_magvar = transition and (tonumber(plan.magvar_arrival) or getMagVarEast(currentLat, currentLon))
    for _, entry in ipairs(nvu_route_screen_cache.legs) do
        if entry.arrival then
            entry.ref_magvar = arr_magvar
            entry.convergence = entry.suffix_sigma and -entry.suffix_sigma
                or grid_convergence(currentLat, currentLon, entry.start_lat, entry.start_lon)
        else
            entry.ref_magvar = tonumber(plan.magvar_departure) or initMagVar
            entry.convergence = entry.prefix_sigma
                or grid_convergence(startLat, startLon, entry.start_lat, entry.start_lon)
        end
        if entry.calc_mode ~= "xnvu" then
            entry.grid_bearing = entry.true_track and (entry.true_track - entry.convergence) % 360
                or (entry.dtk + entry.ref_magvar) % 360
            entry.true_track = entry.true_track or (entry.grid_bearing + entry.convergence) % 360
        end
    end
    local last = legs[#legs]
    local prefix, sigma = tonumber(last.prefix_sigma), tonumber(last.sigma)
    nvu_route_screen_cache.end_sigma = transition and 0 or (prefix and sigma and prefix + sigma) or tonumber(plan.total_sigma)
        or grid_convergence(startLat, startLon, currentLat, currentLon)
    nvu_route_screen_cache.valid = true
end

-- Update aircraft position cache
function updateAircraftCache(ac_lat, ac_lon, ac_hdg, center_lat, center_lon, map_center_x, map_center_y, scale)
    local ac_x, ac_y
    if map_view.projection == "mercator" then
        ac_x, ac_y = geoToMapMercator(center_lat, center_lon, ac_lat, ac_lon, map_center_x, map_center_y, scale)
    else
        ac_x, ac_y = geoToMap(center_lat, center_lon, ac_lat, ac_lon, map_center_x, map_center_y, scale)
    end

    aircraft_cache.px = ac_x or 0
    aircraft_cache.py = ac_y or 0
    aircraft_cache.ac_hdg = ac_hdg or 0
    aircraft_cache.screen_hdg = getAircraftScreenHeading(ac_lat, ac_lon, ac_hdg, center_lat, center_lon,
        map_center_x, map_center_y, scale, ac_x, ac_y)
    aircraft_cache.valid = (ac_x ~= nil and ac_y ~= nil)
end

function projectProcedurePoint(point, center_lat, center_lon, map_center_x, map_center_y, scale,
                                     pan_offset_px_x, pan_offset_px_y)
    if not point or not point.lat or not point.lon then
        return nil, nil
    end
    local px, py
    if map_view.projection == "mercator" then
        px, py = geoToMapMercator(center_lat, center_lon, point.lat, point.lon, map_center_x, map_center_y, scale)
    else
        px, py = geoToMap(center_lat, center_lon, point.lat, point.lon, map_center_x, map_center_y, scale)
    end
    if not px or not py then
        return nil, nil
    end
    return px + pan_offset_px_x, py + pan_offset_px_y
end

-- Procedure line segments go into the current route stroke (renderProcedureLegList
-- opens and closes it), dashed ones as one stroke segment per dash.
function drawDashedProcedureLine(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    if len <= 0.1 then
        return
    end
    local dash = 9
    local gap = 6
    local pos = 0
    while pos < len do
        local a = pos / len
        local b = math.min(pos + dash, len) / len
        addRouteStrokeSegment(x1 + dx * a, y1 + dy * a, x1 + dx * b, y1 + dy * b)
        pos = pos + dash + gap
    end
end

local function addProcedureSegment(x1, y1, x2, y2, dashed)
    if dashed then
        drawDashedProcedureLine(x1, y1, x2, y2)
    else
        addRouteStrokeSegment(x1, y1, x2, y2)
    end
end

-- Draw a DME arc (AF/RF) leg as a smooth curve, reconstructing the arc geometry
-- from the CIFP arc center + radials via gis.buildArcRenderPoints (the same data
-- PA-3's chart model uses). Returns true when it handled the leg, false to let
-- the caller fall back to the plain polyline path. Also queues endpoint DME
function renderProcedureArcLeg(leg, color, dashed, center_lat, center_lon, map_center_x, map_center_y,
                              scale, pan_offset_px_x, pan_offset_px_y, x, y, w, h, context_only)
    local arc = gis and gis.buildArcRenderPoints and gis.buildArcRenderPoints(leg)
    if not arc or not arc.points or #arc.points < 2 then
        return false
    end

    local prev_x, prev_y, prev_point = nil, nil, nil
    local first_x, first_y, last_x, last_y = nil, nil, nil, nil
    for _, point in ipairs(arc.points) do
        local px, py = projectProcedurePoint(point, center_lat, center_lon, map_center_x, map_center_y, scale,
            pan_offset_px_x, pan_offset_px_y)
        if px and py then
            if not first_x then
                first_x, first_y = px, py
            end
            last_x, last_y = px, py
            if prev_x and prev_y and prev_point then
                addProcedureSegment(prev_x, prev_y, px, py, dashed)
                local min_x = math.min(prev_x, px)
                local max_x = math.max(prev_x, px)
                local min_y = math.min(prev_y, py)
                local max_y = math.max(prev_y, py)
                if not context_only and
                    max_x >= x - 80 and min_x <= x + w + 80 and max_y >= y - 80 and min_y <= y + h + 80 then
                    procedure_screen_cache.segments[#procedure_screen_cache.segments + 1] = {
                        x1 = prev_x,
                        y1 = prev_y,
                        x2 = px,
                        y2 = py,
                        mid_lat = (prev_point.lat + point.lat) * 0.5,
                        mid_lon = (prev_point.lon + point.lon) * 0.5,
                        leg = leg,
                        procedure = leg.procedure,
                        missed = dashed == true,
                    }
                end
            end
            prev_x, prev_y, prev_point = px, py, point
        else
            prev_x, prev_y, prev_point = nil, nil, nil
        end
    end

    if arc.startLabel and first_x then
        pending_arc_labels[#pending_arc_labels + 1] =
            { x = first_x, y = first_y, text = arc.startLabel, color = color, is_end = false,
                context = context_only == true }
    end
    if arc.endLabel and last_x then
        pending_arc_labels[#pending_arc_labels + 1] =
            { x = last_x, y = last_y, text = arc.endLabel, color = color, is_end = true,
                context = context_only == true }
    end

    if arc.center and arc.center.lat and arc.center.lon then
        local key = arc.navaid ~= "" and arc.navaid or (arc.center.lat .. "," .. arc.center.lon)
        pending_arc_navaids[key] = pending_arc_navaids[key] or {
            lat = arc.center.lat,
            lon = arc.center.lon,
            ident = arc.navaid or "",
        }
    end
    return true
end

function renderProcedureLegList(legs, color, dashed, center_lat, center_lon, map_center_x, map_center_y,
                                      scale, pan_offset_px_x, pan_offset_px_y, x, y, w, h, context_only)
    local width = context_only and 1 or (dashed and 1.5 or PROCEDURE_LINE_WIDTH)
    beginRouteStroke(color, width)
    for _, leg in ipairs(legs or {}) do
        local flags = leg.geometry and leg.geometry.flags
        local is_arc = leg.kind == "arc" or (flags and flags.arcCenter ~= nil)
        if is_arc and renderProcedureArcLeg(leg, color, dashed, center_lat, center_lon, map_center_x, map_center_y,
                scale, pan_offset_px_x, pan_offset_px_y, x, y, w, h, context_only) then
            -- arc leg handled by the arc renderer
        else
        local geometry = leg.geometry or {}
        local points = geometry.points or {}
        if context_only and leg.pathTerminator == "IF" and leg.contextLabelPoint and
            leg.contextLabelPoint.lat and leg.contextLabelPoint.lon then
            points = { leg.contextLabelPoint }
        end
        if #points >= 2 then
            local prev_x, prev_y, prev_point = nil, nil, nil
            for _, point in ipairs(points) do
                local px, py = projectProcedurePoint(point, center_lat, center_lon, map_center_x, map_center_y, scale,
                    pan_offset_px_x, pan_offset_px_y)
                if px and py then
                    if prev_x and prev_y and prev_point then
                        addProcedureSegment(prev_x, prev_y, px, py, dashed)
                        local min_x = math.min(prev_x, px)
                        local max_x = math.max(prev_x, px)
                        local min_y = math.min(prev_y, py)
                        local max_y = math.max(prev_y, py)
                        if not context_only and
                            max_x >= x - 80 and min_x <= x + w + 80 and max_y >= y - 80 and min_y <= y + h + 80 then
                            procedure_screen_cache.segments[#procedure_screen_cache.segments + 1] = {
                                x1 = prev_x,
                                y1 = prev_y,
                                x2 = px,
                                y2 = py,
                                mid_lat = (prev_point.lat + point.lat) * 0.5,
                                mid_lon = (prev_point.lon + point.lon) * 0.5,
                                leg = leg,
                                procedure = leg.procedure,
                                missed = dashed == true,
                            }
                        end
                    end
                    prev_x, prev_y, prev_point = px, py, point
                else
                    prev_x, prev_y, prev_point = nil, nil, nil
                end
            end
        elseif #points == 1 then
            local px, py = projectProcedurePoint(points[1], center_lat, center_lon, map_center_x, map_center_y, scale,
                pan_offset_px_x, pan_offset_px_y)
            if px and py then
                sasl.gl.drawCircle(px, py, 4, false, color)
                if context_only and leg.pathTerminator == "IF" then
                    pending_arc_labels[#pending_arc_labels + 1] = {
                        x = px,
                        y = py,
                        text = leg.contextLabel or leg.fix or "IF",
                        color = color,
                        is_end = false,
                        context = true,
                    }
                end
            end
        end
        end
    end
    endRouteStroke()
end

-- Draw the queued DME-arc endpoint labels on top of the arcs, with a light
-- collision suppression so overlapping start/end labels don't stack.
function drawPendingArcLabels(x, y, w, h, occupied, suppressed_text)
    occupied = occupied or {}
    suppressed_text = suppressed_text or {}
    local size = 8
    local seen = {}
    table.sort(pending_arc_labels, function(a, b)
        return (a.context == true and 1 or 0) < (b.context == true and 1 or 0)
    end)
    for _, lbl in ipairs(pending_arc_labels) do
        local duplicate = suppressed_text[lbl.text] == true
        if not duplicate then
            for _, previous in ipairs(seen) do
                local dx, dy = lbl.x - previous.x, lbl.y - previous.y
                if lbl.text == previous.text and dx * dx + dy * dy <= 36 then
                    duplicate = true
                    break
                end
            end
        end
        if not duplicate then
            seen[#seen + 1] = { x = lbl.x, y = lbl.y, text = lbl.text }
            local text_w = sasl.gl.measureText(font, lbl.text, size * 1.5, false, false)
            local text_h = 12
            local candidates = {
                { x = lbl.x + 10, y = lbl.y + (lbl.is_end and -14 or 4) },
                { x = lbl.x - text_w - 10, y = lbl.y + (lbl.is_end and -14 or 4) },
                { x = lbl.x + 10, y = lbl.y - text_h - 8 },
                { x = lbl.x - text_w - 10, y = lbl.y - text_h - 8 },
            }
            local placed = nil
            for _, candidate in ipairs(candidates) do
                local collides = candidate.x < x or candidate.x + text_w > x + w or
                    candidate.y < y or candidate.y + text_h > y + h
                if not collides then
                    for _, r in ipairs(occupied) do
                        if candidate.x < r.x2 and candidate.x + text_w > r.x1 and
                            candidate.y < r.y2 and candidate.y + text_h > r.y1 then
                            collides = true
                            break
                        end
                    end
                end
                if not collides then
                    placed = candidate
                    break
                end
            end
            if placed then
                local lx, ly = placed.x, placed.y
                local text_color = { lbl.color[1], lbl.color[2], lbl.color[3], lbl.color[4] or 1.0 }
                drawMapLabel(font, lx, ly, lbl.text, size, false, false, TEXT_ALIGN_LEFT, text_color)
                occupied[#occupied + 1] = { x1 = lx, y1 = ly, x2 = lx + text_w, y2 = ly + text_h }
            end
        end
    end
    return occupied
end

local function procedureAnnotationColor(class)
    if class == "context" then
        return PROCEDURE_CONTEXT_COLOR
    end
    if class == "missed" then
        return PROCEDURE_MISSED_COLOR
    end
    return PROCEDURE_COLOR
end

-- Callout chips: frameless dark plate, bold ident in the procedure colour, then the
-- constraint lines in a quieter neutral so the ident is what the eye lands on.
local CALLOUT_PAD = 4
local CALLOUT_LINE_H = 11
local CALLOUT_TITLE_SIZE = 9
local CALLOUT_TEXT_SIZE = 8
local CALLOUT_TEXT_COLOR = { 0.90, 0.91, 0.88, 1.0 }

local function procedureAnnotationRectFree(rect, occupied, x, y, w, h)
    if rect.x1 < x + 3 or rect.x2 > x + w - 3 or rect.y1 < y + 3 or rect.y2 > y + h - 3 then
        return false
    end
    for _, other in ipairs(occupied) do
        if rect.x1 < other.x2 and rect.x2 > other.x1 and rect.y1 < other.y2 and rect.y2 > other.y1 then
            return false
        end
    end
    return true
end

local function drawProcedureDirectionArrow(annotation, center_lat, center_lon, map_center_x, map_center_y, scale,
                                             pan_offset_px_x, pan_offset_px_y)
    local x1, y1 = projectProcedurePoint(annotation.from, center_lat, center_lon, map_center_x, map_center_y, scale,
        pan_offset_px_x, pan_offset_px_y)
    local x2, y2 = projectProcedurePoint(annotation.to, center_lat, center_lon, map_center_x, map_center_y, scale,
        pan_offset_px_x, pan_offset_px_y)
    if not (x1 and y1 and x2 and y2) then
        return
    end
    local dx, dy = x2 - x1, y2 - y1
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.5 then
        return
    end
    dx, dy = dx / length, dy / length
    local px, py = -dy, dx
    local mx, my = (x1 + x2) * 0.5, (y1 + y2) * 0.5
    local tip_x, tip_y = mx + dx * 6, my + dy * 6
    local base_x, base_y = mx - dx * 4, my - dy * 4
    local color = procedureAnnotationColor(annotation.class)
    sasl.gl.drawLine(base_x + px * 4, base_y + py * 4, tip_x, tip_y, color)
    sasl.gl.drawLine(base_x - px * 4, base_y - py * 4, tip_x, tip_y, color)
end

local function drawProcedureAnnotationBox(annotation, occupied, center_lat, center_lon, map_center_x, map_center_y,
                                            scale, pan_offset_px_x, pan_offset_px_y, x, y, w, h)
    local anchor_x, anchor_y = projectProcedurePoint(annotation.anchor, center_lat, center_lon,
        map_center_x, map_center_y, scale, pan_offset_px_x, pan_offset_px_y)
    if not anchor_x or not anchor_y then
        return
    end

    local lines = annotation.lines or {}
    if #lines == 0 then
        return
    end
    local pad = CALLOUT_PAD
    local line_h = CALLOUT_LINE_H
    local text_w = 0
    for index, line in ipairs(lines) do
        local font_size = index == 1 and CALLOUT_TITLE_SIZE or CALLOUT_TEXT_SIZE
        text_w = math.max(text_w, sasl.gl.measureText(font, line, font_size * 1.5, index == 1, false))
    end
    local box_w = text_w + pad * 2
    local box_h = #lines * line_h + pad * 2
    local candidates = {
        { x = anchor_x + 12, y = anchor_y + 10 },
        { x = anchor_x + 12, y = anchor_y - box_h - 10 },
        { x = anchor_x - box_w - 12, y = anchor_y + 10 },
        { x = anchor_x - box_w - 12, y = anchor_y - box_h - 10 },
        { x = anchor_x - box_w * 0.5, y = anchor_y + 15 },
        { x = anchor_x - box_w * 0.5, y = anchor_y - box_h - 15 },
    }

    local placed = nil
    for _, candidate in ipairs(candidates) do
        local rect = {
            x1 = candidate.x,
            y1 = candidate.y,
            x2 = candidate.x + box_w,
            y2 = candidate.y + box_h,
        }
        if procedureAnnotationRectFree(rect, occupied, x, y, w, h) then
            placed = rect
            break
        end
    end
    if not placed then
        return
    end

    local color = procedureAnnotationColor(annotation.class)
    local strength = annotation.context and 0.55 or 1.0
    local leader_x = math.max(placed.x1, math.min(anchor_x, placed.x2))
    local leader_y = math.max(placed.y1, math.min(anchor_y, placed.y2))
    sasl.gl.drawLine(anchor_x, anchor_y, leader_x, leader_y, withAlpha(color, (color[4] or 1) * 0.6))
    sasl.gl.drawRectangle(placed.x1, placed.y1, box_w, box_h, withAlpha(MAP_HALO_COLOR, 0.86 * strength))
    local text_x = placed.x1 + pad
    local value_color = withAlpha(CALLOUT_TEXT_COLOR, strength)
    for index, line in ipairs(lines) do
        local title = index == 1
        local text_y = placed.y2 - pad - index * line_h + 2
        drawMapText(font, text_x, text_y, line, title and CALLOUT_TITLE_SIZE or CALLOUT_TEXT_SIZE, title, false,
            TEXT_ALIGN_LEFT, title and color or value_color)
    end
    occupied[#occupied + 1] = placed
    return true
end

function renderProcedureAnnotations(center_lat, center_lon, map_center_x, map_center_y, scale,
                                    pan_offset_px_x, pan_offset_px_y, x, y, w, h)
    if not normal_fpln or not normal_fpln.procedureRoute or not procedure_annotation_model then
        return
    end
    local annotations_enabled = isRouteLayerEnabled("procedure_annotations")
    local dme_enabled = isRouteLayerEnabled("procedure_dme_labels")
    if not annotations_enabled and not dme_enabled then
        return
    end

    local source = normal_fpln.procedureRoute
    local visible_route = {
        contextLegs = isRouteLayerEnabled("procedure_route") and source.contextLegs or {},
        legs = isRouteLayerEnabled("procedure_route") and source.legs or {},
        missedApproach = isRouteLayerEnabled("procedure_missed") and source.missedApproach or {},
    }
    local built = procedure_annotation_model.buildForRoute(visible_route, { rangeKm = map_view.range_km })
    local occupied = {}
    local rendered_callout_text = {}

    if annotations_enabled then
        for _, annotation in ipairs(built.annotations or {}) do
            if annotation.kind == "arrow" then
                drawProcedureDirectionArrow(annotation, center_lat, center_lon, map_center_x, map_center_y, scale,
                    pan_offset_px_x, pan_offset_px_y)
            end
        end
        for _, annotation in ipairs(built.annotations or {}) do
            if annotation.kind == "callout" then
                local rendered = drawProcedureAnnotationBox(annotation, occupied, center_lat, center_lon,
                    map_center_x, map_center_y, scale, pan_offset_px_x, pan_offset_px_y, x, y, w, h)
                if rendered then
                    for _, line in ipairs(annotation.lines or {}) do
                        rendered_callout_text[line] = true
                    end
                end
            end
        end
    end

    if dme_enabled and built.detailLevel ~= "overview" then
        drawPendingArcLabels(x, y, w, h, occupied, rendered_callout_text)
    end

    if annotations_enabled then
        for _, annotation in ipairs(built.annotations or {}) do
            if annotation.kind == "leg_text" then
                drawProcedureAnnotationBox(annotation, occupied, center_lat, center_lon, map_center_x, map_center_y,
                    scale, pan_offset_px_x, pan_offset_px_y, x, y, w, h)
            end
        end
    end
end

-- Emphasise the VOR/DME beacon each DME arc is flown around: a bright double ring
-- plus the beacon ident, so it stands out from the regular navaid layer.
function drawArcNavaidEmphasis(center_lat, center_lon, map_center_x, map_center_y, scale,
                              pan_offset_px_x, pan_offset_px_y)
    local emphasis = { 0.25, 0.95, 1.0, 1.0 }
    for _, nav in pairs(pending_arc_navaids) do
        local px, py = projectProcedurePoint(nav, center_lat, center_lon, map_center_x, map_center_y, scale,
            pan_offset_px_x, pan_offset_px_y)
        if px and py then
            sasl.gl.drawCircle(px, py, 13, false, emphasis)
            sasl.gl.drawCircle(px, py, 9, false, emphasis)
            sasl.gl.drawCircle(px, py, 2, true, emphasis)
            if nav.ident and nav.ident ~= "" then
                drawMapLabel(font, px + 15, py + 6, nav.ident, 9, true, false, TEXT_ALIGN_LEFT, emphasis)
            end
        end
    end
end

function renderProcedureRoutes(center_lat, center_lon, map_center_x, map_center_y, scale,
                               pan_offset_px_x, pan_offset_px_y, x, y, w, h)
    procedure_screen_cache.segments = {}
    pending_arc_labels = {}
    pending_arc_navaids = {}
    if not normal_fpln or not normal_fpln.procedureRoute then
        return
    end

    local active_color = PROCEDURE_COLOR
    local context_color = PROCEDURE_CONTEXT_COLOR
    local missed_color = PROCEDURE_MISSED_COLOR

    if isRouteLayerEnabled("procedure_route") then
        renderProcedureLegList(normal_fpln.procedureRoute.contextLegs, context_color, true, center_lat, center_lon,
            map_center_x, map_center_y, scale, pan_offset_px_x, pan_offset_px_y, x, y, w, h, true)
        renderProcedureLegList(normal_fpln.procedureRoute.legs, active_color, false, center_lat, center_lon,
            map_center_x, map_center_y, scale, pan_offset_px_x, pan_offset_px_y, x, y, w, h)
    end
    if isRouteLayerEnabled("procedure_missed") then
        renderProcedureLegList(normal_fpln.procedureRoute.missedApproach, missed_color, true, center_lat, center_lon,
            map_center_x, map_center_y, scale, pan_offset_px_x, pan_offset_px_y, x, y, w, h)
    end

    drawArcNavaidEmphasis(center_lat, center_lon, map_center_x, map_center_y, scale,
        pan_offset_px_x, pan_offset_px_y)

end

-- Render route from cache
function renderRouteCache(pan_offset_px_x, pan_offset_px_y, font, theme, proj_type, x, y, w, h)
    if not route_screen_cache.valid or route_screen_cache.waypoint_count == 0 then
        return
    end

    local COLOR_ROUTE = ROUTE_COLOR_LINE
    local COLOR_WAYPOINT = ROUTE_COLOR_WAYPOINT
    local COLOR_FIRST_WPT = ROUTE_COLOR_FIRST_WPT
    local curved = proj_type == "mercator" or proj_type == "perspective"

    -- Lines first (all of them, so waypoint markers always sit on top). Great circles
    -- are curved in Mercator/perspective and straight in the gnomonic projections.
    beginRouteStroke(COLOR_ROUTE, ROUTE_LINE_WIDTH)
    for _, leg in pairs(route_screen_cache.legs) do
        if leg.wp_px and leg.wp_py and leg.prev_px and leg.prev_py then
            if curved and leg.screen_points and #leg.screen_points >= 2 then
                local offset_points = {}
                for _, pt in ipairs(leg.screen_points) do
                    table.insert(offset_points, { x = pt.x + pan_offset_px_x, y = pt.y + pan_offset_px_y })
                end
                drawCasedCurve(offset_points, COLOR_ROUTE, ROUTE_LINE_WIDTH)
            else
                addRouteStrokeSegment(leg.prev_px + pan_offset_px_x, leg.prev_py + pan_offset_px_y,
                    leg.wp_px + pan_offset_px_x, leg.wp_py + pan_offset_px_y)
            end
        end
    end
    endRouteStroke()

    for _, leg in pairs(route_screen_cache.legs) do
        if leg.wp_px and leg.wp_py then
            local px = leg.wp_px + pan_offset_px_x
            local py = leg.wp_py + pan_offset_px_y

            -- Viewport culling for waypoint markers and labels only
            local margin = 100
            local is_visible = px >= (x - margin) and px <= (x + w + margin) and
                py >= (y - margin) and py <= (y + h + margin)

            if is_visible then
                local wpt_color = leg.is_first and COLOR_FIRST_WPT or COLOR_WAYPOINT
                local wpt_size = leg.is_first and 6 or 5
                sasl.gl.drawCircle(px, py, wpt_size + 1.5, true, MAP_HALO_COLOR)
                sasl.gl.drawCircle(px, py, wpt_size, false, wpt_color)
                sasl.gl.drawCircle(px, py, 2, true, wpt_color)

                drawMapLabel(font, px + 9, py + 4, leg.wp_name, 10, true, false, TEXT_ALIGN_LEFT, wpt_color)
            end
        end
    end
end

function renderNVURouteCache(pan_offset_px_x, pan_offset_px_y, font, proj_type, x, y, w, h)
    if not nvu_route_screen_cache.valid or nvu_route_screen_cache.leg_count == 0 then
        return
    end

    -- Keep both portions magenta. A lighter stroke identifies the arrival
    -- reference even at ranges where only bare course numbers fit.
    local function routeColor(leg)
        return leg.arrival and NVU_LABEL_COLOR or NVU_ROUTE_COLOR
    end
    local dep_prefix = _G.t and _G.t("nvu.label.ozmpu_v") or "ОЗМПУв"
    local arr_prefix = _G.t and _G.t("nvu.label.ozmpu_p") or "ОЗМПУп"
    local COLOR_NVU_TEXT = { 1.0, 0.62, 0.96, 0.95 }
    local COLOR_NVU_ARC = { 1.0, 0.4, 1.0, 0.6 }
    local COLOR_NVU_INTERMEDIATE = { 1.0, 0.5, 1.0, 0.6 }
    local COLOR_NVU_MAG = { 1.0, 0.6, 1.0, 0.85 }
    local COLOR_NVU_GRID = { 0.5, 0.9, 1.0, 0.75 }
    local COLOR_NVU_MERIDIAN = { 0.7, 0.8, 1.0, 0.6 }
    local COLOR_NVU_REF_MERIDIAN = { 0.9, 0.95, 1.0, 0.85 }
    local COLOR_NVU_SIGMA = { 0.95, 0.85, 0.2, 0.8 }

    local center_lat, center_lon, scale, eff_center_x, eff_center_y, _, _, _, _, proj_func = getProjectionParams()
    local angle_dist_km = math.max(20, map_view.range_km * 0.04)
    local rose_base = 20
    local rose_scale = 1000 / math.max(10, map_view.range_km)
    rose_scale = math.max(0.8, math.min(4.4, rose_scale))
    local rose_radius = rose_base * rose_scale
    local map_center_x = eff_center_x - pan_offset_px_x
    local map_center_y = eff_center_y - pan_offset_px_y

    local function drawMeridianLine(lat, lon, bearing_deg, color, len_km)
        if not lat or not lon then return end
        local end_lat, end_lon = geodesic.destinationPoint(lat, lon, bearing_deg, len_km)
        local start_lat, start_lon = geodesic.destinationPoint(lat, lon, (bearing_deg + 180) % 360, len_km)
        if not end_lat or not end_lon or not start_lat or not start_lon then return end

        local num_segs = getArcSegments(start_lat, start_lon, end_lat, end_lon)
        local arc_points = subdivideGreatCircle(start_lat, start_lon, end_lat, end_lon, num_segs)
        local poly = {}
        for _, pt in ipairs(arc_points) do
            local sx, sy = proj_func(center_lat, center_lon, pt.lat, pt.lon, map_center_x, map_center_y, scale)
            if sx and sy then
                poly[#poly + 1] = sx + pan_offset_px_x
                poly[#poly + 1] = sy + pan_offset_px_y
            end
        end
        if #poly >= 4 then
            sasl.gl.drawPolyLine(poly, color)
        end
    end

    --- Draw arc between two bearings to visualize an angle
    -- @param lat, lon Waypoint position
    -- @param brg1 First bearing
    -- @param brg2 Second bearing
    -- @param radius_km Arc radius
    -- @param color Arc color
    -- @param label Optional label (nil = show angle value, string = custom label)
    local function drawAngleArc(lat, lon, brg1, brg2, radius_km, color, label)
        if not lat or not lon or brg1 == nil or brg2 == nil then return end
        local delta = brg2 - brg1
        while delta > 180 do delta = delta - 360 end
        while delta < -180 do delta = delta + 360 end
        if math.abs(delta) < 0.1 then return end

        local steps = math.max(6, math.floor(math.abs(delta) / 5))
        local arc = {}
        for i = 0, steps do
            local b = brg1 + delta * (i / steps)
            local alat, alon = geodesic.destinationPoint(lat, lon, b, radius_km)
            local px, py = proj_func(center_lat, center_lon, alat, alon, map_center_x, map_center_y, scale)
            if px and py then
                arc[#arc + 1] = px + pan_offset_px_x
                arc[#arc + 1] = py + pan_offset_px_y
            end
        end
        if #arc >= 4 then
            sasl.gl.drawPolyLine(arc, color)
        end

        -- Label at midpoint of arc (3x larger font)
        local mid_brg = brg1 + delta * 0.5
        local mlat, mlon = geodesic.destinationPoint(lat, lon, mid_brg, radius_km * 1.2)
        local mx, my = proj_func(center_lat, center_lon, mlat, mlon, map_center_x, map_center_y, scale)
        if mx and my then
            local text
            if label then
                text = label
            else
                local sign = delta >= 0 and "+" or ""
                text = string.format("%s%.1f°", sign, delta)
            end
            drawMapLabel(font, mx + pan_offset_px_x + 2, my + pan_offset_px_y + 2,
                text, NVU_CONSTRUCTION_LABEL_SIZE, false, false, TEXT_ALIGN_LEFT, color)
        end
    end

    --- Draw a labeled meridian line (great circle) with label at the end
    -- @param lat, lon Origin point
    -- @param bearing Bearing in degrees
    -- @param color Line color
    -- @param len_km Length in km
    -- @param label Text label for the meridian
    local function drawLabeledMeridian(lat, lon, bearing, color, len_km, label)
        if not lat or not lon then return end
        drawMeridianLine(lat, lon, bearing, color, len_km)

        -- Add label at the north end of the meridian
        local label_lat, label_lon = geodesic.destinationPoint(lat, lon, bearing, len_km * 0.95)
        if label_lat and label_lon and label then
            local lx, ly = proj_func(center_lat, center_lon, label_lat, label_lon, map_center_x, map_center_y, scale)
            if lx and ly then
                drawMapLabel(font, lx + pan_offset_px_x + 4, ly + pan_offset_px_y + 4,
                    label, NVU_CONSTRUCTION_LABEL_SIZE, false, false, TEXT_ALIGN_LEFT, color)
            end
        end
    end

    --- Draw DTK calculation visualization showing all angle components
    -- TC (True Course) = bearing to next waypoint
    -- Convergence = grid convergence from route origin to this point
    -- GTA (Grid Track Angle) = TC - Convergence (measured from grid north)
    -- DTK = GTA + initMagvar (measured from initial magnetic north)
    local function drawDTKVisualization(lat, lon, true_course, convergence, init_magvar, meridian_len)
        if not lat or not lon then return end
        if not true_course or not convergence then return end

        local grid_north = -convergence               -- Grid north direction from true north
        local gta = (true_course - convergence) % 360 -- Grid Track Angle

        -- Colors for different elements
        local COLOR_TRUE_NORTH = { 0.7, 0.8, 1.0, 0.6 }   -- Light blue - true meridian
        local COLOR_GRID_NORTH = { 0.9, 0.95, 1.0, 0.85 } -- White - grid/reference meridian
        local COLOR_TRACK = { 1.0, 0.8, 0.2, 0.9 }        -- Yellow - true course direction
        local COLOR_CONV_ARC = { 0.5, 0.9, 1.0, 0.75 }    -- Cyan - convergence arc
        local COLOR_GTA_ARC = { 0.2, 1.0, 0.5, 0.7 }      -- Green - GTA arc

        -- Get translated labels
        local label_tn = _G.t and _G.t("map.dtk.true_north") or "TN"
        local label_gn = _G.t and _G.t("map.dtk.grid_north") or "GN"
        local label_tc = _G.t and _G.t("map.dtk.true_course") or "TC"
        local label_conv = _G.t and _G.t("map.dtk.convergence") or "γ"
        local label_gta = _G.t and _G.t("map.dtk.gta") or "GTA"

        -- Draw labeled meridians (great circles)
        -- True North meridian
        drawLabeledMeridian(lat, lon, 0, COLOR_TRUE_NORTH, meridian_len, label_tn)
        -- Grid North meridian (reference)
        drawLabeledMeridian(lat, lon, grid_north, COLOR_GRID_NORTH, meridian_len, label_gn)
        -- True Course direction line
        drawLabeledMeridian(lat, lon, true_course, COLOR_TRACK, meridian_len * 0.7, label_tc)

        -- Draw angle arcs
        local arc_base = angle_dist_km * 0.35
        -- Convergence arc: from grid north to true north
        drawAngleArc(lat, lon, grid_north, 0, arc_base, COLOR_CONV_ARC,
            string.format("%s=%.1f°", label_conv, convergence))
        -- GTA arc: from grid north to true course
        drawAngleArc(lat, lon, grid_north, true_course, arc_base * 1.5, COLOR_GTA_ARC,
            string.format("%s=%.1f°", label_gta, gta))
    end

    local function drawCompassRose(px, py, radius, true_brg, mag_brg, grid_brg)
        sasl.gl.drawCircle(px, py, radius, false, COLOR_NVU_TEXT)
        -- North reference
        sasl.gl.drawLine(px, py, px, py + radius + 3, COLOR_NVU_TEXT)
        drawMapText(font, px + 2, py + radius + 2, "N", 7, false, false, TEXT_ALIGN_LEFT, COLOR_NVU_TEXT)

        local function drawBearing(bearing, color, label)
            if bearing == nil then return end
            local ang = math.rad(bearing)
            local ex = px + math.sin(ang) * radius
            local ey = py + math.cos(ang) * radius
            sasl.gl.drawLine(px, py, ex, ey, color)
            if label and label ~= "" then
                local lx = px + math.sin(ang) * (radius + 3)
                local ly = py + math.cos(ang) * (radius + 3)
                drawMapText(font, lx + 2, ly, label, 7, false, false, TEXT_ALIGN_LEFT, color)
            end
        end

        drawBearing(mag_brg, COLOR_NVU_MAG, "M")
        drawBearing(grid_brg, COLOR_NVU_GRID, "G")

        -- Legend at left-bottom
        local lx = px - radius - 24
        local ly = py - radius - 2
        local line_h = 8
        drawMapText(font, lx, ly, "M", 7, false, false, TEXT_ALIGN_LEFT, COLOR_NVU_MAG)
        drawMapText(font, lx, ly - line_h, "G", 7, false, false, TEXT_ALIGN_LEFT, COLOR_NVU_GRID)
    end

    local function drawSteerpointMeridians()
        local meridian_len_km = clampMeridianLengthKm(math.max(30, map_view.range_km * 1))

        local sigma_arc_km = angle_dist_km * 0.35

        local function drawAt(lat, lon, convergence)
            if not lat or not lon then return end
            drawLabeledMeridian(lat, lon, 0, COLOR_NVU_MERIDIAN, meridian_len_km, "N")
            if convergence ~= nil then
                local grid_north = convergence
                drawLabeledMeridian(lat, lon, grid_north, COLOR_NVU_REF_MERIDIAN, meridian_len_km, "Grid")
                drawAngleArc(lat, lon, grid_north, 0, sigma_arc_km, COLOR_NVU_SIGMA,
                    string.format("σ=%+.1f°", convergence))
            end
        end

        for _, leg in ipairs(nvu_route_screen_cache.legs) do
            drawAt(leg.start_lat, leg.start_lon, leg.convergence)
        end

        local last_leg = nvu_route_screen_cache.legs[#nvu_route_screen_cache.legs]
        if last_leg and last_leg.index == nvu_route_screen_cache.leg_count then
            drawAt(last_leg.end_lat, last_leg.end_lon, nvu_route_screen_cache.end_sigma)
        end
    end

    -- Construction aids (meridians, σ arcs, per-leg calculation boxes) are a debugging
    -- view behind their own route layer; the default draw is the chart-style route.
    local construction = isRouteLayerEnabled("nvu_construction")
    if construction then
        drawSteerpointMeridians()
    end

    local legs = nvu_route_screen_cache.legs
    local margin = 100
    local function onScreen(px, py)
        return px >= (x - margin) and px <= (x + w + margin) and py >= (y - margin) and py <= (y + h + margin)
    end

    -- Batch a cased stroke for each reference, joined at the fork waypoint.
    local stroke_color
    for _, leg in ipairs(legs) do
        local color = routeColor(leg)
        if stroke_color ~= color then
            if stroke_color then endRouteStroke() end
            beginRouteStroke(color, NVU_ROUTE_LINE_WIDTH)
            stroke_color = color
        end
        if leg.start_px and leg.start_py and leg.end_px and leg.end_py then
            if (proj_type == "mercator" or proj_type == "perspective") and leg.screen_points and #leg.screen_points >= 2 then
                local offset_points = {}
                for _, pt in ipairs(leg.screen_points) do
                    table.insert(offset_points, { x = pt.x + pan_offset_px_x, y = pt.y + pan_offset_px_y })
                end
                drawCasedCurve(offset_points, color, NVU_ROUTE_LINE_WIDTH)
            else
                addRouteStrokeSegment(leg.start_px + pan_offset_px_x, leg.start_py + pan_offset_px_y,
                    leg.end_px + pan_offset_px_x, leg.end_py + pan_offset_px_y)
            end
        end
    end
    if stroke_color then endRouteStroke() end

    -- Screen geometry per leg: endpoints, chord length, and the point the leg labels hang
    -- from with the unit direction there (the local tangent of a curved great-circle leg).
    local geo = {}
    for i, leg in ipairs(legs) do
        local sx, sy = leg.start_px + pan_offset_px_x, leg.start_py + pan_offset_px_y
        local ex, ey = leg.end_px + pan_offset_px_x, leg.end_py + pan_offset_px_y
        local mx, my = (sx + ex) * 0.5, (sy + ey) * 0.5
        local tx, ty = ex - sx, ey - sy
        local pts = leg.screen_points
        if (proj_type == "mercator" or proj_type == "perspective") and pts and #pts >= 3 then
            local k = math.floor(#pts / 2) + 1
            mx, my = pts[k].x + pan_offset_px_x, pts[k].y + pan_offset_px_y
            tx, ty = pts[k + 1 <= #pts and k + 1 or k].x - pts[k - 1].x, pts[k + 1 <= #pts and k + 1 or k].y - pts[k - 1].y
        end
        local tlen = math.sqrt(tx * tx + ty * ty)
        local cx, cy = ex - sx, ey - sy
        local len = math.sqrt(cx * cx + cy * cy)
        geo[i] = {
            sx = sx, sy = sy, ex = ex, ey = ey, mx = mx, my = my, len = len,
            ux = tlen > 0 and tx / tlen or 1, uy = tlen > 0 and ty / tlen or 0,
            cx = len > 0 and cx / len or 1, cy = len > 0 and cy / len or 0,
        }
    end

    -- Direction chevron on the line at each leg's label point.
    local chevron = 5
    for i, g in ipairs(geo) do
        if g.len > 40 and onScreen(g.mx, g.my) then
            local nx, ny = -g.uy, g.ux
            local tip_x, tip_y = g.mx + g.ux * chevron * 0.6, g.my + g.uy * chevron * 0.6
            local bx, by = tip_x - g.ux * chevron, tip_y - g.uy * chevron
            for pass = 1, 2 do
                local width = pass == 1 and NVU_ROUTE_LINE_WIDTH + ROUTE_CASING_WIDTH * 2 or NVU_ROUTE_LINE_WIDTH
                local color = pass == 1 and MAP_HALO_COLOR or routeColor(legs[i])
                sasl.gl.drawWideLine(bx + nx * chevron, by + ny * chevron, tip_x, tip_y, width, color)
                sasl.gl.drawWideLine(bx - nx * chevron, by - ny * chevron, tip_x, tip_y, width, color)
            end
        end
    end

    -- Along-leg labels as on a navigator's route chart: ОЗМПУ above the line, S (and Z
    -- when the leg has a lateral offset) below, laid along the leg and kept upright.
    -- A leg too short for the full text falls back to bare numbers, then to nothing.
    local leg_px = NVU_LEG_LABEL_SIZE * 1.5
    local km = _G.t and _G.t("map.unit.km") or "км"
    local clear = 2 * (NVU_PPM_RADIUS + 6)
    local function fits(g, top, bottom)
        local tw = sasl.gl.measureText(font, top, leg_px, false, false)
        local bw = sasl.gl.measureText(font, bottom, leg_px, false, false)
        return g.len >= math.max(tw, bw) + clear
    end
    for i, g in ipairs(geo) do
        local leg = legs[i]
        if onScreen(g.mx, g.my) then
            local dtk = (leg.dtk or 0) % 360
            local s_val = math.abs(leg.s_km or 0)
            local z_val = leg.z_km or 0
            local z_text = math.abs(z_val) > 0.05 and string.format("  Z %+.1f", z_val) or ""
            local top = string.format("%s %05.1f°", leg.arrival and arr_prefix or dep_prefix, dtk)
            local bottom = string.format("S %.1f %s%s", s_val, km, z_text)
            if not fits(g, top, bottom) then
                top = string.format("%05.1f°", dtk)
                bottom = string.format("%.1f%s", s_val, z_text)
            end
            if fits(g, top, bottom) then
                local dx, dy = g.ux, g.uy
                if dx < -1e-6 or (math.abs(dx) <= 1e-6 and dy < 0) then
                    dx, dy = -dx, -dy
                end
                local angle = -math.deg(math.atan2(dy, dx))
                local nx, ny = -dy, dx
                local gap = NVU_ROUTE_LINE_WIDTH + 4
                local below = gap + leg_px * 0.75
                drawRotatedMapLabel(font, g.mx + nx * gap, g.my + ny * gap, angle, top, NVU_LEG_LABEL_SIZE, false,
                    TEXT_ALIGN_CENTER, NVU_LABEL_COLOR)
                drawRotatedMapLabel(font, g.mx - nx * below, g.my - ny * below, angle, bottom, NVU_LEG_LABEL_SIZE,
                    false, TEXT_ALIGN_CENTER, NVU_LABEL_COLOR)
            end
        end
    end

    -- Turn points (ИПМ, ППМ, КПМ): a ring on the line, the route's first and last point
    -- with a centre dot, named from the leg NAME ("FROM-TO"). The name sits outside the
    -- turn, on the bisector away from the angle the route makes there.
    local function legEndpointNames(name)
        if not name or name == "" then return nil, nil end
        local from = name:match("^([^%-]+)%-")
        local to = name:match("%-([^%-]+)$")
        if not from then return nil, name end
        return from, to
    end

    local points = {}
    local transition = nvu_route_screen_cache.transition
    for i, g in ipairs(geo) do
        local leg = legs[i]
        local from, to = legEndpointNames(leg.name)
        local start = points[#points]
        if not start or start.index ~= leg.index then
            start = { x = g.sx, y = g.sy, index = leg.index }
            points[#points + 1] = start
        end
        start.name, start.dout, start.color = start.name or from, g, routeColor(leg)
        points[#points + 1] = { x = g.ex, y = g.ey, name = to, index = leg.index + 1,
            din = g, color = routeColor(leg) }
    end

    local ppm_px = NVU_PPM_LABEL_SIZE * 1.5
    local r = NVU_PPM_RADIUS
    for _, p in ipairs(points) do
        if onScreen(p.x, p.y) then
            local terminal = p.index == 1 or p.index == nvu_route_screen_cache.leg_count + 1
            local fork_point = transition and p.index == transition.leg + 1
            sasl.gl.drawCircle(p.x, p.y, r + 1 + ROUTE_CASING_WIDTH, true, MAP_HALO_COLOR)
            sasl.gl.drawCircle(p.x, p.y, r + 1, true, p.color)
            sasl.gl.drawCircle(p.x, p.y, r - 1, true, MAP_BACKGROUND_COLOR)
            if terminal then
                sasl.gl.drawCircle(p.x, p.y, 2, true, p.color)
            end

            local din, dout = p.din, p.dout
            local lx, ly
            if din and dout then
                lx, ly = din.cx - dout.cx, din.cy - dout.cy
                local l = math.sqrt(lx * lx + ly * ly)
                if l < 0.15 then
                    lx, ly = -dout.cy, dout.cx
                else
                    lx, ly = lx / l, ly / l
                end
            elseif dout then
                lx, ly = -dout.cx, -dout.cy
            else
                lx, ly = din.cx, din.cy
            end

            local label = p.name or tostring(p.index - 1)
            local off = r + (fork_point and 9 or 5)
            local align = TEXT_ALIGN_CENTER
            if lx > 0.3 then
                align = TEXT_ALIGN_LEFT
            elseif lx < -0.3 then
                align = TEXT_ALIGN_RIGHT
            end
            drawMapLabel(font, p.x + lx * off, p.y + ly * off - ppm_px * 0.35 + ly * ppm_px * 0.5, label,
                NVU_PPM_LABEL_SIZE, true, false, align, NVU_LABEL_COLOR)
            if fork_point then
                -- Lead the signed fork away from the waypoint name and course labels.
                local dir = dout or din
                local nx, ny = -dir.cy, dir.cx
                if nx * lx + ny * ly > 0 then nx, ny = -nx, -ny end
                local tx, ty = p.x + nx * 36, p.y + ny * 36
                local side = nx > 0.3 and TEXT_ALIGN_LEFT or (nx < -0.3 and TEXT_ALIGN_RIGHT or TEXT_ALIGN_CENTER)
                local caption = _G.t and _G.t("nvu.label.vilka") or "Вилка"
                sasl.gl.drawCircle(p.x, p.y, r + 4, false, NVU_LABEL_COLOR)
                local ax, ay = p.x + nx * (r + 4), p.y + ny * (r + 4)
                sasl.gl.drawWideLine(ax, ay, tx, ty, 3.5, MAP_HALO_COLOR)
                sasl.gl.drawWideLine(ax, ay, tx, ty, 1.5, NVU_LABEL_COLOR)
                drawMapLabel(font, tx + nx * 5, ty + ny * 9 - ppm_px * 0.35,
                    string.format("%s %+.2f°", caption, transition.fork), NVU_PPM_LABEL_SIZE, true, false,
                    side, NVU_LABEL_COLOR)
            end
        end
    end

    -- Per-leg calculation box near the leg start (construction view only).
    if construction then
        for _, leg in ipairs(legs) do
            local sx = leg.start_px + pan_offset_px_x
            local sy = leg.start_py + pan_offset_px_y
            if onScreen(sx, sy) then
                local lines = {}
                local mode = leg.calc_mode or "std"
                lines[#lines + 1] = string.format("Mode %s", mode)
                lines[#lines + 1] = string.format("%s %05.1f°", leg.arrival and arr_prefix or dep_prefix, leg.dtk % 360)
                if mode == "xnvu" then
                    if leg.ipu then
                        lines[#lines + 1] = string.format("IPU %.1f°", leg.ipu)
                    end
                    lines[#lines + 1] = string.format("e_prev %.2f°", leg.e_prev_used or 0)
                    lines[#lines + 1] = string.format("e_next %.2f°", leg.e_prev_next or 0)
                    lines[#lines + 1] = string.format("TT %.1f°", leg.true_track or 0)
                else
                    lines[#lines + 1] = string.format("GB %.1f°", leg.grid_bearing or 0)
                    lines[#lines + 1] = string.format("Conv %.2f°", leg.convergence or 0)
                    lines[#lines + 1] = string.format("TT %.1f°", leg.true_track or 0)
                end
                lines[#lines + 1] = string.format("MagVar %.1f°", leg.ref_magvar or 0)

                local text_x = sx + rose_radius + 10
                local text_y = sy + rose_radius + 6
                local line_h = 10
                local pad = 5
                local max_w = 0
                for i = 1, #lines do
                    local lw = sasl.gl.measureText(font, lines[i], 8, false, false)
                    if lw > max_w then max_w = lw end
                end
                local box_w = max_w + pad * 2
                local box_h = #lines * line_h + pad * 2
                local box_x = text_x - pad
                local box_y = text_y - box_h + pad
                sasl.gl.drawRectangle(box_x, box_y, box_w, box_h, { 0.05, 0.05, 0.07, 0.75 })
                sasl.gl.drawFrame(box_x, box_y, box_w, box_h, COLOR_NVU_TEXT)

                for i = 1, #lines do
                    drawMapText(font, text_x, text_y - (i - 1) * line_h, lines[i], 8, false, false,
                        TEXT_ALIGN_LEFT, COLOR_NVU_TEXT)
                end
            end
        end
    end
end

-- Render aircraft from cache
function renderAircraftCache(pan_offset_px_x, pan_offset_px_y, theme)
    if not aircraft_cache.valid then return end

    local ac_x = aircraft_cache.px + pan_offset_px_x
    local ac_y = aircraft_cache.py + pan_offset_px_y
    local ac_hdg = aircraft_cache.screen_hdg

    local ac_size = 10
    local hdg_rad = math.rad(ac_hdg)
    local tip_x = ac_x + math.sin(hdg_rad) * ac_size
    local tip_y = ac_y + math.cos(hdg_rad) * ac_size
    local left_x = ac_x + math.sin(hdg_rad - 2.5) * ac_size * 0.6
    local left_y = ac_y + math.cos(hdg_rad - 2.5) * ac_size * 0.6
    local right_x = ac_x + math.sin(hdg_rad + 2.5) * ac_size * 0.6
    local right_y = ac_y + math.cos(hdg_rad + 2.5) * ac_size * 0.6

    sasl.gl.drawTriangle(tip_x, tip_y, left_x, left_y, right_x, right_y, theme.colors.warning)
end

-- Toggle a route layer by ID (normal FPLN / NVU)
function toggleRouteLayer(layer_id)
    for _, layer in ipairs(route_layers) do
        if layer.id == layer_id then
            layer.enabled = not layer.enabled
            invalidateMapCaches({ "layer:routes" })
            return layer.enabled
        end
    end
    return false
end

function getRouteLayer(layer_id)
    for _, layer in ipairs(route_layers) do
        if layer.id == layer_id then
            return layer
        end
    end
    return nil
end

function isRouteLayerEnabled(layer_id)
    local layer = getRouteLayer(layer_id)
    return layer and layer.enabled
end

-- Baked layer: procedure routes + FPLN/NVU routes + procedure annotations (transparent
-- overlay). Bakes right after the backdrop so the flight plan shows immediately.
registerMapLayer({
    id = "routes",
    z = 40,
    bake_priority = 1,
    draw = function(ctx)
        renderProcedureRoutes(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y, ctx.scale,
            ctx.pan_offset_px_x, ctx.pan_offset_px_y, ctx.x, ctx.y, ctx.w, ctx.h)

        if isRouteLayerEnabled("fpln_route") then
            renderRouteCache(ctx.pan_offset_px_x, ctx.pan_offset_px_y, font, theme, map_view.projection, ctx.x, ctx.y, ctx.w, ctx.h)
        end
        if isRouteLayerEnabled("nvu_route") then
            renderNVURouteCache(ctx.pan_offset_px_x, ctx.pan_offset_px_y, font, map_view.projection, ctx.x, ctx.y, ctx.w, ctx.h)
        end
        renderProcedureAnnotations(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y, ctx.scale,
            ctx.pan_offset_px_x, ctx.pan_offset_px_y, ctx.x, ctx.y, ctx.w, ctx.h)
    end,
})
